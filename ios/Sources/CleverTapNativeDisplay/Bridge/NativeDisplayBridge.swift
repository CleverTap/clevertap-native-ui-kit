//
//  NativeDisplayBridge.swift
//  CleverTapNativeDisplay
//

// MARK: - Native Display Bridge
// Main entry point for integrating Native Display SDK with CleverTap Core SDK.
// Supports both auto-wire (runtime Core SDK detection) and manual JSON input modes.

import Foundation
import ObjectiveC

// MARK: - Core SDK Selector Constants
//
// Lifted out of the per-click hot path so that `NSSelectorFromString` parsing
// happens exactly once at module load instead of on every gesture handler call.
// These names are invariant — the Core SDK methods they reference never change
// for a given iOS Core SDK version.

/// New element-aware click attribution selector (Core SDK v7.0+).
/// Signature: `-recordDisplayUnitElementClickedEventForID:additionalProperties:`.
private let elementClickedSelector: Selector = NSSelectorFromString(
    "recordDisplayUnitElementClickedEventForID:additionalProperties:"
)

/// Legacy unit-level click attribution selector (all Core SDK versions).
/// Signature: `-recordDisplayUnitClickedEventForID:`.
private let legacyClickedSelector: Selector = NSSelectorFromString(
    "recordDisplayUnitClickedEventForID:"
)

/// New viewed-with-extras attribution selector (assumed on newer Core SDK builds).
/// Signature: `-recordDisplayUnitViewedEventForID:additionalProperties:`.
private let viewedWithExtrasSelector: Selector = NSSelectorFromString(
    "recordDisplayUnitViewedEventForID:additionalProperties:"
)

/// New element-aware VIEW attribution selector — the view counterpart of the
/// element-clicked selector (Core SDK iOS v7.9.0+).
/// Signature: `-recordDisplayUnitElementViewedEventForID:additionalProperties:`.
///
/// Used for FR8 per-slide gallery impressions: it raises `Notification Viewed`
/// for a single child element (carousel slide) of a Native Display unit, carrying
/// the slide attribution in `additionalProperties`. This is the dedicated
/// element-level view API — distinct from the unit-level
/// `recordDisplayUnitViewedEventForID:additionalProperties:` above.
private let elementViewedSelector: Selector = NSSelectorFromString(
    "recordDisplayUnitElementViewedEventForID:additionalProperties:"
)

/// Legacy unit-level viewed attribution selector (all Core SDK versions).
/// Signature: `-recordDisplayUnitViewedEventForID:`.
private let legacyViewedSelector: Selector = NSSelectorFromString(
    "recordDisplayUnitViewedEventForID:"
)

/// Bridge between CleverTap Core SDK and the Native Display SDK.
///
/// Provides two integration modes:
/// - **Auto-wire**: Detects CleverTap Core SDK at runtime and registers as a display unit
///   delegate automatically. Call `initialize()` once at app startup.
/// - **Manual**: Feed raw JSON strings directly via `processDisplayUnits(_:)`.
///   Works with any JSON source — no Core SDK required.
///
/// ## Usage
///
/// ### Auto-wire (recommended)
/// ```swift
/// // In AppDelegate or app startup
/// NativeDisplayBridge.shared.initialize()
/// NativeDisplayBridge.shared.addListener(self)
/// ```
///
/// ### Manual
/// ```swift
/// let bridge = NativeDisplayBridge.shared
/// bridge.addListener(self)
/// bridge.processDisplayUnits(jsonStrings)
/// ```
///
/// ### Rendering
/// ```swift
/// func onNativeDisplaysLoaded(_ units: [NativeDisplayUnit]) {
///     for unit in units {
///         // unit.config is a ResolvedConfig ready for NativeDisplayView
///         NativeDisplayView(config: unit.config)
///     }
/// }
/// ```
// MARK: - Public Log Level

/// Public log level enum for the Native Display SDK.
///
/// Maps 1-to-1 to CleverTap Core SDK debug levels:
/// - `off`     (-1) — suppress all SDK log output
/// - `info`    (0)  — lifecycle milestones, warnings, errors
/// - `debug`   (1)  — standard development output (default in DEBUG builds)
/// - `verbose` (2)  — fine-grained diagnostic detail
///
/// Pass to `NativeDisplayBridge.setLogLevel(_:)`:
/// ```swift
/// NativeDisplayBridge.setLogLevel(.off) // silence SDK in production
/// ```
public typealias CTNDLogLevel = NDLogLevel

@objc public class NativeDisplayBridge: NSObject {

    /// Shared singleton instance.
    @objc public static let shared = NativeDisplayBridge()

    // MARK: - Log Level API

    /// Set the Native Display SDK log level.
    ///
    /// Call this before `initialize()` to ensure all startup messages respect the level.
    /// The default level is `.info`; when auto-wired the Core SDK's level is used as the default.
    ///
    /// ```swift
    /// // Silence all SDK output in production
    /// NativeDisplayBridge.setLogLevel(.off)
    ///
    /// // Match CleverTap Core SDK's own debug level
    /// NativeDisplayBridge.setLogLevel(.debug)
    /// ```
    ///
    /// - Parameter level: The desired log level.
    @objc public static func setLogLevel(_ level: CTNDLogLevel) {
        NDLogger.setLevel(level)
    }

    // MARK: - Private State

    /// In-memory store of parsed Native Display units. Owned by the cache
    /// impl so that storage and the Core-SDK-facing adapter share a single
    /// source of truth — no duplicate caching.
    private let cache = NativeDisplayUnitCacheImpl()

    /// Thread-safety lock for listener access.
    private let lock = NSLock()

    /// Weak listener references.
    private var listeners = NSHashTable<AnyObject>.weakObjects()

    /// Parser instance.
    private let parser = NativeDisplayConfigParser()

    /// Serial queue for off-main JSON parsing and cache writes.
    ///
    /// Why serial (not concurrent + lock): a serial queue gives FIFO ordering
    /// across rapid back-to-back `processDisplayUnits` calls. The cache's
    /// `NSLock` keeps the dictionary structurally consistent but does not
    /// preserve submission order between parse and cache-write work — a
    /// concurrent queue could silently re-order the final cache state when
    /// callers fire payloads in quick succession (e.g. Core SDK fan-out).
    private let parseQueue = DispatchQueue(
        label: "com.clevertap.nativedisplay.parse",
        qos: .userInitiated
    )

    /// Whether auto-wire has been attempted.
    private var isInitialized = false

    /// Set to `true` by `CleverTapAutoWire.attachCache` when `setDisplayUnitCache:` succeeds.
    /// Used by `seedIfNeeded` to skip reflective seeding — the cache adapter already serves lookups.
    internal var isCacheAttached = false

    /// Weak reference to the CleverTap Core SDK instance.
    /// Stored as NSObject to avoid a compile-time dependency on the CleverTap SDK.
    ///
    /// `didSet` invalidates the reflection caches whose results depend on the
    /// attached instance — the next click after a (re)bind re-probes once and
    /// repopulates the cache.
    internal weak var cleverTapInstance: NSObject? {
        didSet {
            // main-thread only; bind/unbind paths and tests assign on main.
            elementClickedResponds = nil
            viewedWithExtrasResponds = nil
            elementViewedResponds = nil
        }
    }

    /// Cached result of `cleverTapInstance.responds(to: elementClickedSelector)`.
    ///
    /// Three states:
    /// - `nil` — not yet probed (or invalidated by a `cleverTapInstance` change).
    /// - `true` — Core SDK exposes the new element-aware selector.
    /// - `false` — Core SDK is on an older version; bridge will use the legacy fallback.
    ///
    /// Read/written on the main thread only (gesture handler call sites). The
    /// legacy fallback selector is not cached — it's on the rare slow path.
    private var elementClickedResponds: Bool?

    /// Cached result of `cleverTapInstance.responds(to: viewedWithExtrasSelector)`.
    /// Same three-state contract and threading model as `elementClickedResponds`.
    private var viewedWithExtrasResponds: Bool?

    /// Cached result of `cleverTapInstance.responds(to: elementViewedSelector)`.
    /// Same three-state contract and threading model as `elementClickedResponds`.
    /// Gates FR8 per-slide impressions — when `false` (Core SDK < 7.9.0) the
    /// per-slide view is skipped entirely (no legacy fallback, see
    /// `invokeSlideViewedEvent`).
    private var elementViewedResponds: Bool?

    /// Event name for server fetch requests.
    static let wzrkFetch = "wzrk_fetch"

    /// Fetch type constant for Native Display units.
    static let fetchTypeNativeDisplay = 9

    // MARK: - Init

    private override init() {
        super.init()
        cache.onServerUpdate = { [weak self] arr in
            self?.handleServerCacheUpdate(arr)
        }
    }

    /// Bridge-side handler invoked when Core SDK delivers a server response
    /// through the cache adapter's `updateDisplayUnits:` method. Parses the
    /// payload, replaces cache contents (via `replaceAll`) and notifies
    /// listeners — same pipeline as manual `processDisplayUnits(_:)`.
    ///
    /// Core SDK passes `NSArray<CleverTapDisplayUnit *>` — not raw dictionaries.
    /// JSON is extracted from each unit via `performSelector("json")` or
    /// `performSelector("jsonObject")`, matching what `CleverTapAutoWire.displayUnitsUpdated`
    /// does on the delegate fallback path.
    ///
    /// Defers all work to the parse queue so we never block Core SDK's thread.
    private func handleServerCacheUpdate(_ displayUnits: NSArray) {
        NDLogger.d(Self.self, "Server cache update received: \(displayUnits.count) raw unit(s)")
        parseQueue.async { [weak self] in
            guard let self else { return }
            #if DEBUG
            dispatchPrecondition(condition: .notOnQueue(.main))
            #endif
            let selJson = NSSelectorFromString("json")
            let selJsonObject = NSSelectorFromString("jsonObject")
            let jsonStrings: [String] = displayUnits.compactMap { element in
                guard let obj = element as? NSObject else { return nil }
                let dict: [String: Any]?
                if obj.responds(to: selJson) {
                    dict = obj.perform(selJson)?.takeUnretainedValue() as? [String: Any]
                } else if obj.responds(to: selJsonObject) {
                    dict = obj.perform(selJsonObject)?.takeUnretainedValue() as? [String: Any]
                } else {
                    dict = nil
                }
                guard let d = dict, let data = try? JSONSerialization.data(withJSONObject: d) else { return nil }
                return String(data: data, encoding: .utf8)
            }
            if jsonStrings.isEmpty {
                NDLogger.w(Self.self, "Server cache update: no valid JSON strings extracted from \(displayUnits.count) unit(s)")
                return
            }
            let parsed: [NativeDisplayUnit] = jsonStrings.compactMap { self.parser.tryParse($0) }
            NDLogger.d(Self.self, "Server cache update: parsed \(parsed.count)/\(jsonStrings.count) unit(s)")
            self.cache.replaceAll(parsed)
            self.notifyListeners(parsed)
        }
    }

    // MARK: - Auto-Wire

    /// Initialize the bridge with auto-wire support.
    /// Detects CleverTap Core SDK at runtime via `NSClassFromString`.
    /// Safe to call even without Core SDK — silently logs and continues in manual mode.
    @objc public func initialize() {
        lock.lock()
        defer { lock.unlock() }

        guard !isInitialized else {
            NDLogger.d(Self.self, "Already initialized")
            return
        }
        isInitialized = true

        CleverTapAutoWire.tryAutoWire(bridge: self)
    }

    // MARK: - Bind to CleverTap Instance

    /// Bind the bridge to a CleverTap instance directly.
    ///
    /// Registers a composite display unit delegate that forwards to both the bridge
    /// and an optional client callback. This avoids replacing the client's existing
    /// delegate, since the Core SDK only supports a single display unit delegate.
    ///
    /// ```swift
    /// // Without client callback
    /// NativeDisplayBridge.shared.bind(CleverTap.sharedInstance())
    ///
    /// // With client callback (both receive display units)
    /// NativeDisplayBridge.shared.bind(CleverTap.sharedInstance()) { displayUnits in
    ///     // Client's own display unit handling
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - cleverTap: A `CleverTap` instance (passed as `Any?` to avoid compile dependency).
    ///     If nil or not a valid CleverTap instance, this is a no-op.
    ///   - forwardTo: Optional closure that receives raw display unit objects from the Core SDK.
    ///     Called before the bridge processes units, preserving the client's existing handling.
    /// - Returns: `true` if binding succeeded, `false` otherwise.
    @discardableResult @objc
    public func bind(_ cleverTap: Any?, forwardTo clientHandler: (([AnyObject]) -> Void)? = nil) -> Bool {
        guard let instance = cleverTap as? NSObject else {
            NDLogger.w(Self.self, "bind() called with nil or non-NSObject, ignoring")
            return false
        }
        return CleverTapAutoWire.bindToInstance(instance, bridge: self, clientHandler: clientHandler)
    }

    /// Request the CleverTap server to fetch Native Display units.
    ///
    /// Sends a `wzrk_fetch` event with fetch type `9` (Native Display) via the
    /// provided CleverTap instance. The server will respond with display units
    /// through the normal `adUnit_notifs` pipeline, which the bridge listener
    /// will pick up automatically.
    ///
    /// ```swift
    /// NativeDisplayBridge.shared.fetchNativeDisplays(CleverTap.sharedInstance())
    /// // Response arrives via NativeDisplayBridgeListener.onNativeDisplaysLoaded()
    /// ```
    ///
    /// - Parameter cleverTap: A `CleverTap` instance (passed as `Any?` to avoid compile dependency).
    /// - Returns: `true` if the fetch event was sent, `false` otherwise.
    @discardableResult @objc
    public func fetchNativeDisplays(_ cleverTap: Any?) -> Bool {
        guard let ct = cleverTap as? NSObject else {
            NDLogger.w(Self.self, "fetchNativeDisplays() called with nil or non-NSObject")
            return false
        }

        let recordEventSelector = NSSelectorFromString("recordEvent:withProps:")
        guard ct.responds(to: recordEventSelector) else {
            NDLogger.w(Self.self, "CleverTap instance does not support recordEvent:withProps:")
            return false
        }

        let props: [String: Any] = ["t": NativeDisplayBridge.fetchTypeNativeDisplay]
        ct.perform(recordEventSelector, with: NativeDisplayBridge.wzrkFetch, with: props)

        NDLogger.d(Self.self, "Sent wzrk_fetch request for Native Display (type=\(NativeDisplayBridge.fetchTypeNativeDisplay))")
        return true
    }

    // MARK: - Manual Mode: Process JSON

    /// Process multiple display unit JSON strings. Replaces the entire cache.
    ///
    /// Parsing (JSON deserialization, decoding into `ResolvedConfig`, and
    /// per-node style resolution) runs off the main thread on `parseQueue`.
    /// Listener notification then hops back to main via `notifyListeners`.
    /// The method is synchronous from the caller's POV — work is fire-and-forget;
    /// results are delivered through listeners.
    ///
    /// - Parameter displayUnitJsonStrings: Array of raw JSON strings from display unit payloads.
    @objc public func processDisplayUnits(_ displayUnitJsonStrings: [String]) {
        parseQueue.async { [weak self] in
            guard let self else { return }
            #if DEBUG
            dispatchPrecondition(condition: .notOnQueue(.main))
            #endif
            let parsed: [NativeDisplayUnit] = displayUnitJsonStrings.compactMap { self.parser.tryParse($0) }
            NDLogger.d(Self.self, "processDisplayUnits: parsed \(parsed.count)/\(displayUnitJsonStrings.count) unit(s)")
            self.cache.replaceAll(parsed)
            self.notifyListeners(parsed)
        }
    }

    /// Process a single display unit JSON string. Adds or updates the unit in cache.
    ///
    /// Parses off-main on `parseQueue`; listener notification hops to main.
    /// - Parameter displayUnitJsonString: Raw JSON string from a display unit payload.
    @objc public func processDisplayUnit(_ displayUnitJsonString: String) {
        parseQueue.async { [weak self] in
            guard let self else { return }
            #if DEBUG
            dispatchPrecondition(condition: .notOnQueue(.main))
            #endif
            guard let unit = self.parser.tryParse(displayUnitJsonString) else { return }
            NDLogger.d(Self.self, "processDisplayUnit: parsed unit '\(unit.unitId)'")
            self.cache.put(unit)
            self.notifyListeners(self.cache.getAll())
        }
    }

    /// Process multiple display unit JSON data objects. Replaces the entire cache.
    ///
    /// Parses off-main on `parseQueue`; listener notification hops to main.
    /// - Parameter data: Array of raw JSON data from display unit payloads.
    @objc public func processDisplayUnits(data: [Data]) {
        parseQueue.async { [weak self] in
            guard let self else { return }
            #if DEBUG
            dispatchPrecondition(condition: .notOnQueue(.main))
            #endif
            let parsed: [NativeDisplayUnit] = data.compactMap { jsonData in
                let rawJson = String(data: jsonData, encoding: .utf8)
                return self.parser.tryParse(data: jsonData, rawJson: rawJson)
            }
            self.cache.replaceAll(parsed)
            self.notifyListeners(parsed)
        }
    }

    // MARK: - Pull API

    /// Get all currently cached native display units.
    /// - Returns: Array of all parsed native display units.
    @objc public func getAllNativeDisplays() -> [NativeDisplayUnit] {
        return cache.getAll()
    }

    /// Get a specific native display unit by its ID.
    /// - Parameter unitId: The `wzrk_id` of the display unit.
    /// - Returns: The matching `NativeDisplayUnit`, or `nil` if not found.
    @objc public func getNativeDisplayForId(_ unitId: String) -> NativeDisplayUnit? {
        return cache.get(unitId)
    }

    // MARK: - Push API (Listeners)

    /// Add a listener to receive native display unit updates.
    /// Listeners are held as weak references — no need to remove on deallocation.
    /// - Parameter listener: The listener to add.
    @objc public func addListener(_ listener: NativeDisplayBridgeListener) {
        lock.lock()
        let isNew = !listeners.contains(listener)
        listeners.add(listener)
        lock.unlock()
        NDLogger.d(Self.self, "Listener added: \(type(of: listener))")

        // Replay the cached units to a freshly registered listener.
        // On iOS the view is not recreated on rotation. A listener can still
        // register after units were cached. One example is a screen that appears
        // again. This delivery keeps the listener path the same as the Android
        // replay. It also matches NativeDisplaySlotManager. A duplicate add gets
        // no replay. An empty cache gets no replay.
        guard isNew else { return }
        let cached = cache.getAll()
        if !cached.isEmpty {
            DispatchQueue.main.async {
                listener.onNativeDisplaysLoaded(cached)
            }
        }
    }

    /// Remove a previously added listener.
    /// - Parameter listener: The listener to remove.
    @objc public func removeListener(_ listener: NativeDisplayBridgeListener) {
        lock.lock(); defer { lock.unlock() }
        listeners.remove(listener)
        NDLogger.d(Self.self, "Listener removed: \(type(of: listener))")
    }

    /// Internal accessor used by `CleverTapAutoWire` when binding to a
    /// CleverTap instance via `setDisplayUnitCache:`. Returns this bridge's
    /// own cache instance so storage and Core SDK share a single source of
    /// truth.
    internal var coreSdkCacheAdapter: NativeDisplayUnitCacheImpl { cache }

    // MARK: - Test-Only Helpers

    /// Test-only helper: blocks the caller until any in-flight parse work has
    /// finished. The serial parse queue's FIFO ordering means a sync barrier
    /// here drains every previously-submitted task. Used by unit tests that
    /// rely on synchronous cache observation immediately after submitting JSON.
    internal func _waitUntilIdle() {
        parseQueue.sync { /* drain */ }
    }

    /// Test-only helper: synchronously runs `block` on the parse queue and
    /// returns its result. Used by unit tests to inspect queue identity
    /// (label, main-thread-ness) without exposing the queue itself.
    internal func _runOnParseQueue<T>(_ block: () -> T) -> T {
        return parseQueue.sync(execute: block)
    }

    /// Test-only helper: asynchronously runs `block` on the parse queue. Tests
    /// that inspect thread identity must use this — `parseQueue.sync` from the
    /// main thread can be GCD-optimized to execute inline on the caller, which
    /// would defeat any `Thread.isMainThread` check.
    internal func _runOnParseQueueAsync(_ block: @escaping () -> Void) {
        parseQueue.async(execute: block)
    }

    /// Test-only constant: the parse queue label. Must match the label used
    /// when constructing `parseQueue`.
    internal static let _parseQueueLabel = "com.clevertap.nativedisplay.parse"

    // MARK: - Attribution Push Methods

    /// Push a display unit viewed event to the CleverTap Core SDK.
    ///
    /// When the host Core SDK responds to the new selector
    /// `-recordDisplayUnitViewedEventForID:additionalProperties:`, that selector is
    /// invoked with the ND SDK version stamp (`nd_lib_v_name` / `nd_lib_v_code`) so
    /// the server can attribute the impression to a specific SDK build. On older
    /// Core SDK versions without the new selector, the legacy
    /// `-recordDisplayUnitViewedEventForID:` fires instead (graceful degradation —
    /// version stamp is dropped).
    ///
    /// Impressions are inherently unit-level in ND (the root mount fires once);
    /// there is no per-element view event, so no caller-supplied extras flow here.
    ///
    /// - Parameter unitId: The `wzrk_id` of the display unit that was viewed.
    /// - Returns: `true` if the event was sent, `false` if no CleverTap instance is available.
    @discardableResult @objc
    public func pushViewedEvent(unitId: String) -> Bool {
        guard let ct = cleverTapInstance else {
            NDLogger.d(Self.self, "pushViewedEvent: no CleverTap instance attached, skipping (unitId: \(unitId))")
            return false
        }
        seedIfNeeded(unitId: unitId, instance: ct)
        return invokeViewedEvent(on: ct, unitId: unitId)
    }

    /// Prefer the new viewed-with-extras selector when Core SDK exposes it; fall
    /// back to the legacy unit-level selector otherwise. Mirrors `invokeClickedEvent`.
    /// Takes `ct` as a parameter so the caller's already-captured instance flows
    /// through — re-reading `cleverTapInstance` here would race with `attach`/`detach`.
    private func invokeViewedEvent(on ct: NSObject, unitId: String) -> Bool {
        if isViewedWithExtrasAvailable(on: ct) {
            let stamp = ActionAttributionExtras.versionStamp()
            // perform(_:with:with:) misinterprets the return register for void ObjC
            // methods — resolve the IMP directly and call with the correct signature.
            typealias ViewedWithExtrasIMP = @convention(c) (AnyObject, Selector, NSString, NSDictionary) -> Void
            if let imp = class_getMethodImplementation(type(of: ct), viewedWithExtrasSelector) {
                let fn = unsafeBitCast(imp, to: ViewedWithExtrasIMP.self)
                fn(ct, viewedWithExtrasSelector, unitId as NSString, stamp as NSDictionary)
            }
            return true
        }
        // Fallback: legacy unit-level viewed attribution (version stamp dropped).
        guard ct.responds(to: legacyViewedSelector) else {
            NDLogger.w(Self.self, "pushViewedEvent: CleverTap instance does not respond to recordDisplayUnitViewedEventForID:")
            return false
        }
        ct.perform(legacyViewedSelector, with: unitId)
        return true
    }

    /// Push a per-slide gallery impression to the CleverTap Core SDK (FR8).
    ///
    /// Invokes the dedicated element-level VIEW selector
    /// `-recordDisplayUnitElementViewedEventForID:additionalProperties:` — the view
    /// counterpart of the element-clicked selector, added in iOS Core SDK v7.9.0.
    /// The caller-built `extras` carry the slide attribution the same way clicks do
    /// (the settled slide's BE-injected `wzrk_*` action metadata, else a
    /// `wzrk_element_id` / `wzrk_index` fallback); `sanitize(_:)` layers the ND SDK
    /// version stamp on top here, and Core SDK enriches the rest of the `wzrk_*`
    /// namespace from its cached unit JSON. This is additive — the unit-level
    /// `Notification Viewed` still fires once via `pushViewedEvent`.
    ///
    /// No-op (returns `false`) when no CleverTap instance is attached, or when the
    /// attached Core SDK is too old to expose the element-viewed selector
    /// (< 7.9.0): without it the slide attribution cannot be delivered, and we do
    /// NOT fall back to the unit-level viewed selector (that would double-count the
    /// unit impression and carry no slide attribution), so the per-slide event is
    /// simply dropped on legacy Core SDK.
    ///
    /// - Parameters:
    ///   - unitId: The `wzrk_id` of the display unit whose slide was viewed.
    ///   - extras: Per-slide attribution built by `ActionAttributionExtras.slideViewed`.
    /// - Returns: `true` if the event was sent, `false` otherwise.
    @discardableResult @objc
    public func pushSlideViewedEvent(unitId: String, extras: [String: Any]? = nil) -> Bool {
        guard let ct = cleverTapInstance else {
            NDLogger.d(Self.self, "pushSlideViewedEvent: no CleverTap instance attached, skipping (unitId: \(unitId))")
            return false
        }
        seedIfNeeded(unitId: unitId, instance: ct)
        return invokeSlideViewedEvent(on: ct, unitId: unitId, extras: extras)
    }

    /// Invoke the element-viewed selector with the slide attribution dict.
    /// No-op when the selector is unavailable (Core SDK < 7.9.0) — see
    /// `pushSlideViewedEvent` for why we do not fall back to the unit-level selector.
    /// Mirrors `invokeClickedEvent` (sanitize → resolve IMP → call).
    private func invokeSlideViewedEvent(
        on ct: NSObject,
        unitId: String,
        extras: [String: Any]?
    ) -> Bool {
        guard isElementViewedAvailable(on: ct) else {
            NDLogger.d(Self.self, "pushSlideViewedEvent: element-viewed selector unavailable (Core SDK < 7.9.0); skipping per-slide impression (unitId: \(unitId))")
            return false
        }
        // Sanitize to Core-SDK-friendly scalars and stamp the ND version — the same
        // final step the clicked-event path applies before handing off extras.
        let sanitized = ActionAttributionExtras.sanitize(extras)
        // perform(_:with:with:) misinterprets the return register for void ObjC
        // methods — resolve the IMP directly and call with the correct signature.
        typealias ElementViewedIMP = @convention(c) (AnyObject, Selector, NSString, NSDictionary) -> Void
        guard let imp = class_getMethodImplementation(type(of: ct), elementViewedSelector) else { return false }
        let fn = unsafeBitCast(imp, to: ElementViewedIMP.self)
        fn(ct, elementViewedSelector, unitId as NSString, sanitized as NSDictionary)
        return true
    }

    /// Lazily resolve and cache whether the attached Core SDK responds to the
    /// element-viewed selector. Same threading and invalidation contract as
    /// `isElementClickedAvailable`.
    private func isElementViewedAvailable(on ct: NSObject) -> Bool {
        if let cached = elementViewedResponds { return cached }
        let responds = ct.responds(to: elementViewedSelector)
        elementViewedResponds = responds
        return responds
    }

    /// Lazily resolve and cache whether the attached Core SDK responds to the
    /// unit-level viewed-with-extras selector. Same threading and invalidation
    /// contract as `isElementClickedAvailable`. Used by the unit-level
    /// `invokeViewedEvent` path (not the per-slide FR8 path).
    private func isViewedWithExtrasAvailable(on ct: NSObject) -> Bool {
        if let cached = viewedWithExtrasResponds { return cached }
        let responds = ct.responds(to: viewedWithExtrasSelector)
        viewedWithExtrasResponds = responds
        return responds
    }

    /// Push a display unit clicked event to the CleverTap Core SDK.
    ///
    /// When the host Core SDK responds to the new selector
    /// `-recordDisplayUnitElementClickedEventForID:additionalProperties:`,
    /// that selector is invoked with all sanitized `extras` as `additionalProperties`.
    /// Attribution fields (`wzrk_element_id`, `wzrk_c2a`, etc.) are injected by
    /// the BE into each action's `metadata` and already flow through `extras` via
    /// `ActionAttributionExtras.from` — no dedicated `elementID:` argument is needed.
    ///
    /// On older Core SDK versions without the new selector, the legacy
    /// `-recordDisplayUnitClickedEventForID:` fires instead — the campaign click is
    /// still attributed but per-element context is lost (graceful degradation).
    /// Clients receive coarse unit-level attribution until they upgrade Core SDK.
    ///
    /// - Parameters:
    ///   - unitId: The `wzrk_id` of the display unit that was clicked.
    ///   - extras: Optional event extras built by `ActionAttributionExtras.from`.
    /// - Returns: `true` if the event was sent, `false` if no CleverTap instance is available.
    @discardableResult @objc
    public func pushClickedEvent(unitId: String, extras: [String: Any]? = nil) -> Bool {
        guard let ct = cleverTapInstance else {
            NDLogger.d(Self.self, "pushClickedEvent: no CleverTap instance attached, skipping (unitId: \(unitId))")
            return false
        }
        NDLogger.d(Self.self, "Pushing clicked event to Core SDK (unitId: \(unitId))")
        seedIfNeeded(unitId: unitId, instance: ct)
        return invokeClickedEvent(on: ct, unitId: unitId, extras: extras)
    }

    /// Prefer the new element-aware selector when Core SDK exposes it; fall back to
    /// the legacy unit-level selector otherwise.
    private func invokeClickedEvent(
        on ct: NSObject,
        unitId: String,
        extras: [String: Any]?
    ) -> Bool {
        if isElementClickedAvailable(on: ct) {
            // Use the element-aware path whenever available, even when extras is empty.
            // An empty dict is a valid additionalProperties argument — the Core SDK
            // still enriches the event from its own cached unit JSON.
            let sanitized = ActionAttributionExtras.sanitize(extras)
            // perform(_:with:with:) is unsafe for void-returning ObjC methods in Swift —
            // its Unmanaged<AnyObject>? return type misinterprets the empty return register.
            // Resolve the IMP directly and call it with the correct C signature.
            typealias ElementClickedIMP = @convention(c) (AnyObject, Selector, NSString, NSDictionary) -> Void
            if let imp = class_getMethodImplementation(type(of: ct), elementClickedSelector) {
                let fn = unsafeBitCast(imp, to: ElementClickedIMP.self)
                fn(ct, elementClickedSelector, unitId as NSString, sanitized as NSDictionary)
            }
            return true
        }
        // Fallback: legacy unit-level click attribution (no per-element data).
        guard ct.responds(to: legacyClickedSelector) else { return false }
        ct.perform(legacyClickedSelector, with: unitId)
        return true
    }

    /// Lazily resolve and cache whetherin the attached Core SDK responds to the
    /// element-aware click selector. The cache is invalidated whenever
    /// `cleverTapInstance` is (re)set — see its `didSet`.
    ///
    /// main-thread only; gesture handler call sites are serialised on main.
    private func isElementClickedAvailable(on ct: NSObject) -> Bool {
        if let cached = elementClickedResponds { return cached }
        let responds = ct.responds(to: elementClickedSelector)
        elementClickedResponds = responds
        return responds
    }

    /// Older-Core-SDK fallback: when the v7.x `setDisplayUnitCache:` attach
    /// API is unavailable (so `CleverTapAutoWire.attachCache` returned false),
    /// inject the unit's raw JSON directly into Core SDK's display-unit cache
    /// just before pushing the event so that `recordDisplayUnit*EventForID:`'s
    /// mandatory cache lookup succeeds.
    ///
    /// No-op when the cache is attached (the cache adapter already serves
    /// lookups).
    private func seedIfNeeded(unitId: String, instance ct: NSObject) {
        if isCacheAttached { return }
        guard let raw = getNativeDisplayForId(unitId)?.rawJson,
              let data = raw.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return }
        ReflectionSeeder.seed(cleverTapInstance: ct, unitDicts: [dict])
    }

    // MARK: - Clear

    /// Clear all cached display units, tear down auto-wire, and reset state.
    ///
    /// Drains any in-flight parse work before clearing storage so that pending
    /// `cache.replaceAll`/`cache.put` writes from earlier `processDisplayUnit(s)`
    /// calls cannot land after the cache is cleared. `parseQueue.sync` blocks
    /// the caller until the queue is empty (FIFO drain).
    @objc public func clear() {
        // Drain any outstanding parse work first so it cannot resurrect cache
        // state after we wipe it.
        parseQueue.sync { /* drain */ }
        cache.clearStorage()
        lock.lock()
        listeners.removeAllObjects()
        isInitialized = false
        lock.unlock()

        CleverTapAutoWire.tearDown()
        NDLogger.d(Self.self, "Cleared all cached units and listeners")
    }

    // MARK: - Private

    /// Notify all registered listeners on the main thread.
    ///
    /// Callers may invoke this from any queue (typically `parseQueue` after
    /// parsing finishes). The single `DispatchQueue.main.async` hop is the
    /// only main-thread transition in the entire process pipeline.
    private func notifyListeners(_ units: [NativeDisplayUnit]) {
        lock.lock()
        let currentListeners = listeners.allObjects.compactMap { $0 as? NativeDisplayBridgeListener }
        lock.unlock()

        if currentListeners.isEmpty { return }

        NDLogger.d(Self.self, "Notifying \(currentListeners.count) listener(s) with \(units.count) unit(s)")
        DispatchQueue.main.async {
            #if DEBUG
            dispatchPrecondition(condition: .onQueue(.main))
            #endif
            for listener in currentListeners {
                listener.onNativeDisplaysLoaded(units)
            }
        }
    }
}
