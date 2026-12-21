package com.clevertap.android.nativedisplay.bridge

import android.content.Context
import com.clevertap.android.nativedisplay.handler.ActionAttributionExtras
import com.clevertap.android.nativedisplay.internal.NDLogger
import com.clevertap.android.sdk.CleverTapAPI
import java.lang.ref.WeakReference
import java.lang.reflect.Method
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Main entry point for the CleverTap Core SDK bridge adapter.
 *
 * Provides two modes of operation:
 *
 * **Auto-wire mode** — detects the CleverTap Core SDK at runtime via reflection
 * and automatically registers as a display unit listener. If the Core SDK is not
 * present, this silently falls back to manual mode.
 * ```kotlin
 * val bridge = NativeDisplayBridge.initialize(applicationContext)
 * bridge.addListener(myListener)
 * ```
 *
 * **Manual mode** — no Core SDK detection; the client feeds JSON strings directly.
 * ```kotlin
 * val bridge = NativeDisplayBridge.create()
 * bridge.processDisplayUnits(jsonStrings)
 * ```
 *
 * Thread-safe. Listeners are held as [WeakReference] to avoid memory leaks.
 */
class NativeDisplayBridge private constructor() {

    private val parser = NativeDisplayConfigParser()

    // In-memory store of parsed Native Display units. Owned by the cache impl
    // so that storage and the Core-SDK-facing adapter share a single source
    // of truth — no duplicate caching.
    private val cache = NativeDisplayUnitCacheImpl()

    // Listeners stored as weak references to avoid leaking activities/fragments
    private val listeners = mutableListOf<WeakReference<NativeDisplayBridgeListener>>()
    private val listenersLock = Any()

    /**
     * Single-threaded dispatcher that serializes all display-unit JSON parsing
     * (and the subsequent cache writes) off the caller's thread.
     *
     * `Dispatchers.Default.limitedParallelism(1)` is deliberate — it gives FIFO
     * serialization across rapid back-to-back `processDisplayUnit*` calls.
     * A parallel dispatcher with a `Mutex` would not preserve submission order,
     * which would silently mis-order cache writes and listener notifications.
     *
     * Lifecycle: there is no bridge teardown / dispose entry point today
     * ([clear] only resets state). The scope lives for the process — acceptable
     * for a singleton bridge with bounded work per call. If a teardown hook is
     * added later, it should `parseScope.coroutineContext.cancel()`.
     */
    @OptIn(ExperimentalCoroutinesApi::class)
    private val parseScope = CoroutineScope(
        Dispatchers.Default.limitedParallelism(1) +
            SupervisorJob() +
            CoroutineName("nd-parse")
    )

    /**
     * CleverTapAPI instance used to push display unit attribution events.
     *
     * Reassignment (including back to `null`) invalidates the memoised reflection probes
     * below so a new attached instance is re-probed once on its first event. Both probes
     * depend only on the loaded `CleverTapAPI` class identity — which is invariant for a
     * given attached instance — so caching per-bridge is safe.
     */
    internal var cleverTapApi: CleverTapAPI? = null
        set(value) {
            field = value
            resetReflectionCaches()
        }

    /**
     * Resolved `pushDisplayUnitElementClickedEventForID` reflection target, or `null` when
     * the host Core SDK is too old to expose it. Written exactly once per attached
     * CleverTapAPI instance; subsequent reads return the cached value without re-probing.
     *
     * `@Volatile` plus the "write value before flag" ordering in [resolveElementClickedMethod]
     * gives a safe happens-before guarantee for readers without explicit synchronisation,
     * mirroring the one-shot probe pattern used in [CleverTapAutoWire].
     */
    @Volatile
    private var elementClickedMethod: Method? = null

    /**
     * Flips to `true` the first time [resolveElementClickedMethod] runs the probe, even when
     * the method is absent. Distinguishes "absent" (cached `null`) from "not yet probed"
     * (uninitialised) so absence does not get re-probed on every click.
     */
    @Volatile
    private var elementClickedResolved: Boolean = false

    /**
     * Resolved `pushDisplayUnitElementViewedEventForID` reflection target, or `null` when
     * the host Core SDK is too old to expose it (present on Core SDK 9.0.0+). Written exactly
     * once per attached CleverTapAPI instance; subsequent reads return the cached value without
     * re-probing. This is the view sibling of [elementClickedMethod] and backs the per-slide
     * impression (FR8) — same `(String, HashMap)` signature, same one-shot probe / sticky-cache
     * contract, same `@Volatile` "value before flag" ordering.
     */
    @Volatile
    private var elementViewedMethod: Method? = null

    /**
     * Flips to `true` the first time [resolveElementViewedMethod] runs the probe, even when
     * the method is absent. Distinguishes "absent" (cached `null`) from "not yet probed".
     */
    @Volatile
    private var elementViewedResolved: Boolean = false

    /**
     * Resolved 2-arg viewed-with-extras Core SDK method
     * (`pushDisplayUnitViewedEventForID(String, HashMap)`), or `null` when the host
     * Core SDK only exposes the legacy 1-arg overload. Same one-shot probe / sticky
     * cache contract as [elementClickedMethod].
     */
    @Volatile
    private var viewedWithExtrasMethod: Method? = null

    /**
     * Flips to `true` the first time [resolveViewedWithExtrasMethod] runs, even when
     * the 2-arg overload is absent. Distinguishes "absent" from "not yet probed".
     */
    @Volatile
    private var viewedWithExtrasResolved: Boolean = false

    /**
     * Memoised `CleverTapAPI.setDisplayUnitCache` availability probe used by [seedIfNeeded].
     * `null` means "not yet probed"; `true`/`false` are sticky cached results for the
     * lifetime of the currently attached CleverTapAPI instance.
     */
    @Volatile
    private var setDisplayUnitCacheAvailable: Boolean? = null

    /**
     * Clear both reflection caches. Invoked from the [cleverTapApi] setter so a freshly
     * attached instance gets a single fresh probe on its first event.
     */
    private fun resetReflectionCaches() {
        elementClickedMethod = null
        elementClickedResolved = false
        elementViewedMethod = null
        elementViewedResolved = false
        viewedWithExtrasMethod = null
        viewedWithExtrasResolved = false
        setDisplayUnitCacheAvailable = null
    }


    companion object {
        private const val TAG = "NativeDisplayBridge"

        /** Event name for server fetch requests. */
        internal const val WZRK_FETCH = "wzrk_fetch"

        /** Fetch type constant for Native Display units. */
        internal const val FETCH_TYPE_NATIVE_DISPLAY = 9

        /**
         * Core SDK method name for the element-level clicked-attribution event.
         * Signature: `pushDisplayUnitElementClickedEventForID(String unitID,
         * HashMap<String, Object> additionalProperties)`.
         *
         * Attribution fields (`wzrk_element_id`, `wzrk_btn_text`, etc.) are injected by
         * the BE into each action's `metadata` field and flow to Core SDK via
         * `additionalProperties` — no dedicated `elementID` parameter is needed.
         */
        private const val METHOD_ELEMENT_CLICKED = "pushDisplayUnitElementClickedEventForID"

        /**
         * Core SDK method name for the element-level viewed-attribution event (FR8 per-slide
         * impression). Signature: `pushDisplayUnitElementViewedEventForID(String unitID,
         * HashMap<String, Object> additionalProperties)`.
         *
         * This is the view sibling of [METHOD_ELEMENT_CLICKED] and is present on Core SDK
         * 9.0.0+ (absent on 8.3.0). The settled slide's attribution (`wzrk_element_id`,
         * `wzrk_index`, …) flows through `additionalProperties`, exactly like element clicks —
         * no dedicated `elementID` parameter is needed.
         */
        private const val METHOD_ELEMENT_VIEWED = "pushDisplayUnitElementViewedEventForID"

        /**
         * Core SDK method name for the viewed-attribution event. The 1-arg overload
         * `pushDisplayUnitViewedEventForID(String unitID)` is the legacy entry point
         * present on every Core SDK version; the 2-arg overload
         * `pushDisplayUnitViewedEventForID(String unitID, HashMap<String, Object> additionalProperties)`
         * is assumed to exist on newer Core SDK builds and is invoked reflectively
         * when present so we can stamp the ND SDK version onto the event.
         */
        private const val METHOD_VIEWED = "pushDisplayUnitViewedEventForID"

        @Volatile
        private var instance: NativeDisplayBridge? = null

        /**
         * Initialize the bridge with auto-wire support.
         *
         * Attempts to detect the CleverTap Core SDK via reflection and register
         * as a display unit listener. If the Core SDK is absent, the bridge is
         * still created and works in manual mode.
         *
         * Safe to call multiple times — returns the existing instance if already initialized.
         *
         * @param context Application context (used for Core SDK instance lookup)
         * @return The singleton bridge instance
         */
        fun initialize(context: Context): NativeDisplayBridge {
            return instance ?: synchronized(this) {
                instance ?: NativeDisplayBridge().also { bridge ->
                    instance = bridge
                    CleverTapAutoWire.tryAutoWire(context.applicationContext, bridge)
                }
            }
        }

        /**
         * Create a bridge instance in manual mode (no Core SDK detection).
         *
         * Use this when you want full control over JSON input or when the
         * CleverTap Core SDK is not used.
         *
         * Safe to call multiple times — returns the existing instance if already created.
         *
         * @return The singleton bridge instance
         */
        fun create(): NativeDisplayBridge {
            return instance ?: synchronized(this) {
                instance ?: NativeDisplayBridge().also { bridge ->
                    instance = bridge
                }
            }
        }

        /**
         * Get the current bridge instance, or null if not yet initialized.
         */
        fun getInstance(): NativeDisplayBridge? = instance

        /**
         * Set the SDK log verbosity level.
         *
         * Call this before or after initialising the bridge — the level is stored in a
         * singleton and takes effect immediately.
         *
         * ```kotlin
         * // Silence all SDK logs in production
         * NativeDisplayBridge.setLogLevel(NDLogLevel.OFF)
         *
         * // Enable verbose output while debugging
         * NativeDisplayBridge.setLogLevel(NDLogLevel.VERBOSE)
         * ```
         *
         * @param level The desired [NDLogLevel]. Overrides any Core SDK auto-sync.
         */
        fun setLogLevel(level: NDLogLevel) {
            NDLogger.setLevel(level.toInternal())
        }
    }

    // --- Manual Mode: accept raw JSON ---

    /**
     * Parse and cache a list of display unit JSON strings.
     *
     * This **replaces** the entire cache (mirrors CleverTap Core SDK behavior where
     * each callback delivers the full current set of display units).
     *
     * Successfully parsed units are cached and listeners are notified.
     * Malformed or non-ND units are silently skipped (with a log warning).
     *
     * @param displayUnitJsonStrings List of raw JSON strings from display unit payloads
     */
    fun processDisplayUnits(displayUnitJsonStrings: List<String>) {
        // Snapshot the input before crossing the dispatcher boundary so a
        // mutating caller can't change the list out from under us.
        val payload = displayUnitJsonStrings.toList()
        parseScope.launch {
            val parsedUnits: List<NativeDisplayUnit> = payload.mapNotNull { jsonString ->
                parser.tryParse(jsonString)
            }

            cache.replaceAll(parsedUnits)

            NDLogger.d(TAG, "Server cache updated: received ${payload.size} unit(s), parsed ${parsedUnits.size} successfully")
            NDLogger.d(TAG, "Processed ${parsedUnits.size}/${payload.size} display units")
            withContext(Dispatchers.Main) {
                notifyListeners(parsedUnits)
            }
        }
    }

    /**
     * Parse and cache a single display unit JSON string.
     *
     * This **adds or updates** a single entry in the cache (does not replace).
     * Use this for incremental updates.
     *
     * @param displayUnitJsonString Raw JSON string from a display unit payload
     */
    fun processDisplayUnit(displayUnitJsonString: String) {
        parseScope.launch {
            val unit = parser.tryParse(displayUnitJsonString)
            if (unit == null) {
                NDLogger.w(TAG, "Failed to parse display unit, skipping")
                return@launch
            }

            cache.put(unit)

            NDLogger.d(TAG, "Processed display unit: ${unit.unitId}")
            withContext(Dispatchers.Main) {
                notifyListeners(listOf(unit))
            }
        }
    }

    // --- Pull API ---

    /**
     * Get all currently cached Native Display units.
     *
     * @return A snapshot list of all cached units (safe to iterate)
     */
    fun getAllNativeDisplays(): List<NativeDisplayUnit> = cache.getAll()

    /**
     * Get a specific Native Display unit by its ID.
     *
     * @param unitId The unit identifier (typically `wzrk_id`)
     * @return The matching unit, or null if not found
     */
    fun getNativeDisplayForId(unitId: String): NativeDisplayUnit? = cache.get(unitId)

    // --- Push API ---

    /**
     * Register a listener to receive display unit updates.
     *
     * Listeners are held as [WeakReference] — they will be automatically
     * cleaned up if the owning object is garbage collected.
     *
     * @param listener The listener to register
     */
    fun addListener(listener: NativeDisplayBridgeListener) {
        val added: Boolean
        synchronized(listenersLock) {
            // Avoid duplicate registration
            val alreadyRegistered = listeners.any { it.get() === listener }
            if (!alreadyRegistered) {
                listeners.add(WeakReference(listener))
                NDLogger.d(TAG, "Listener added: ${listener::class.simpleName}")
                added = true
            } else {
                NDLogger.d(TAG, "Listener already registered, skipping: ${listener::class.simpleName}")
                added = false
            }
        }

        // Replay the cached units to a freshly registered listener.
        // A rotation can recreate the host Activity. This happens when the
        // Activity does not declare android:configChanges for orientation.
        // The screen then registers a new listener. No fresh server response
        // follows the rotation. Without this replay the new listener would get
        // nothing. The canvas would look empty. NativeDisplaySlotManager already
        // replays cached units to a re-registered slot. This gives the listener
        // path the same behavior. A duplicate add gets no replay. An empty cache
        // gets no replay.
        if (added) {
            val cached = cache.getAll()
            if (cached.isNotEmpty()) {
                listener.onNativeDisplaysLoaded(cached)
            }
        }
    }

    /**
     * Unregister a previously registered listener.
     *
     * @param listener The listener to remove
     */
    fun removeListener(listener: NativeDisplayBridgeListener) {
        synchronized(listenersLock) {
            listeners.removeAll { it.get() === listener || it.get() == null }
        }
        NDLogger.d(TAG, "Listener removed: ${listener::class.simpleName}")
    }

    /**
     * Bind the bridge to a CleverTap API instance.
     *
     * Registers a composite display unit listener that forwards to both the bridge
     * and an optional client listener. This avoids replacing the client's existing
     * listener, since the Core SDK only supports a single `DisplayUnitListener`.
     *
     * ```kotlin
     * // Without client listener
     * bridge.bind(CleverTapAPI.getDefaultInstance(context)!!)
     *
     * // With client listener (both receive callbacks)
     * bridge.bind(CleverTapAPI.getDefaultInstance(context)!!, forwardTo = myListener)
     * ```
     *
     * @param cleverTapApi The [CleverTapAPI] instance to wire to.
     * @param forwardTo Optional client [DisplayUnitListener] to forward raw display units to.
     *                  If provided, it receives the same callback the Core SDK would normally
     *                  deliver, preserving the client's existing display unit handling.
     * @return true if binding succeeded, false otherwise
     */
    fun bind(
        cleverTapApi: CleverTapAPI,
        forwardTo: com.clevertap.android.sdk.displayunits.DisplayUnitListener? = null
    ): Boolean {
        return CleverTapAutoWire.bindToInstance(cleverTapApi, this, forwardTo)
    }

    /**
     * Request the CleverTap server to fetch Native Display units.
     *
     * Sends a `wzrk_fetch` event with fetch type `9` (Native Display) via the
     * provided [CleverTapAPI] instance. The server will respond with display units
     * through the normal `adUnit_notifs` pipeline, which the bridge listener
     * will pick up automatically.
     *
     * ```kotlin
     * bridge.fetchNativeDisplays(CleverTapAPI.getDefaultInstance(context)!!)
     * // Response arrives via NativeDisplayBridgeListener.onNativeDisplaysLoaded()
     * ```
     *
     * @param cleverTapApi The [CleverTapAPI] instance to send the fetch event through.
     * @return true if the fetch event was sent successfully
     */
    fun fetchNativeDisplays(cleverTapApi: CleverTapAPI): Boolean {
        return try {
            val eventData = mapOf("t" to FETCH_TYPE_NATIVE_DISPLAY)
            cleverTapApi.pushEvent(WZRK_FETCH, eventData)
            NDLogger.d(TAG, "Sent wzrk_fetch request for Native Display (type=$FETCH_TYPE_NATIVE_DISPLAY)")
            true
        } catch (e: NoClassDefFoundError) {
            NDLogger.w(TAG, "CleverTap Core SDK not available for fetch")
            false
        } catch (e: Exception) {
            NDLogger.w(TAG, "fetchNativeDisplays() failed: ${e.message}")
            false
        }
    }

    /**
     * Push a display unit viewed (impression) attribution event to the CleverTap Core SDK.
     *
     * When the host Core SDK exposes the 2-arg overload
     * `pushDisplayUnitViewedEventForID(String unitID, HashMap<String, Object> additionalProperties)`,
     * it is invoked reflectively with the ND SDK version stamp (`nd_lib_v_name` /
     * `nd_lib_v_code`) so the server can attribute the impression to a specific SDK
     * build. On older Core SDK versions without the new overload, the legacy
     * single-arg `pushDisplayUnitViewedEventForID(unitId)` fires instead (graceful
     * degradation — version stamp is dropped).
     *
     * Impressions are inherently unit-level in ND (the root mount fires once); there
     * is no per-element view event, so no caller-supplied extras flow through here.
     *
     * @param unitId The ID of the display unit that was viewed
     * @return true if the event was pushed successfully, false if no CleverTapAPI is available
     */
    fun pushViewedEvent(unitId: String): Boolean {
        if (cleverTapApi == null) return false
        return try {
            seedIfNeeded(unitId)
            invokeViewedEvent(unitId)
            true
        } catch (e: Exception) {
            NDLogger.w(TAG, "pushViewedEvent failed: ${e.message}")
            false
        }
    }

    /**
     * Prefer the new 2-arg viewed-event overload when Core SDK exposes it; fall back
     * to the legacy 1-arg overload otherwise. Mirrors [invokeClickedEvent].
     */
    private fun invokeViewedEvent(unitId: String) {
        val ct = cleverTapApi ?: return
        val viewedMethod = resolveViewedWithExtrasMethod(ct)
        if (viewedMethod != null) {
            val stamp = HashMap<String, Any>(ActionAttributionExtras.versionStamp())
            viewedMethod.invoke(ct, unitId, stamp)
            return
        }
        // Fallback: legacy unit-level viewed attribution (version stamp dropped).
        ct.pushDisplayUnitViewedEventForID(unitId)
    }

    /**
     * Push a per-slide (gallery) viewed attribution event to the CleverTap Core SDK (FR8).
     *
     * Mirrors the element-clicked path [pushClickedEvent]/[invokeClickedEvent] exactly, but for
     * the view side: when the host Core SDK exposes
     * `pushDisplayUnitElementViewedEventForID(String unitID, HashMap<String, Object> additionalProperties)`
     * (Core SDK 9.0.0+), that method is invoked reflectively with the settled slide's sanitized
     * [extras] as `additionalProperties`. Those extras are built the same way element clicks are —
     * [ActionAttributionExtras.slideViewedExtras] spreads the slide action's BE-injected
     * `wzrk_*` metadata (or falls back to `wzrk_element_id` / `wzrk_index` basics), and
     * [ActionAttributionExtras.sanitize] stamps the ND SDK version. The Core SDK then enriches
     * the event with the unit's own `wzrk_*` keys from its cached unit JSON.
     *
     * No-op (returns false) when no CleverTapAPI is wired. When the host Core SDK is too old to
     * expose the element-viewed method, the call is skipped entirely — we deliberately do NOT
     * fall back to the unit-level viewed, which would double-count the unit-level impression with
     * no slide attribution.
     *
     * @param unitId The ID of the display unit whose slide was viewed
     * @param elementId The id of the settled gallery child (slide) — used for the skip log and
     *                  the fallback payload baked into [extras]
     * @param index The 0-based index of the settled slide — used for the skip log
     * @param extras The per-slide attribution extras built by
     *               [ActionAttributionExtras.slideViewedExtras]; sanitized (and version-stamped)
     *               here before the reflective call
     * @return true if the event was pushed successfully, false if no CleverTapAPI is available
     */
    @JvmOverloads
    fun pushSlideViewedEvent(
        unitId: String,
        elementId: String,
        index: Int,
        extras: Map<String, Any?>? = null
    ): Boolean {
        val ct = cleverTapApi ?: return false
        return try {
            seedIfNeeded(unitId)
            invokeSlideViewedEvent(ct, unitId, elementId, index, extras)
            true
        } catch (e: Exception) {
            NDLogger.w(TAG, "pushSlideViewedEvent failed: ${e.message}")
            false
        }
    }

    /**
     * Invoke the element-viewed method with the per-slide attribution payload. Mirrors
     * [invokeClickedEvent]: resolve the element-aware method, sanitize the caller's extras
     * (which also stamps the ND SDK version), and hand them to Core SDK as a `HashMap`.
     * When the method is absent (older Core SDK), the per-slide impression is skipped —
     * NOT degraded to a unit-level viewed (that would double-count the unit impression).
     */
    private fun invokeSlideViewedEvent(
        ct: CleverTapAPI,
        unitId: String,
        elementId: String,
        index: Int,
        extras: Map<String, Any?>?
    ) {
        val viewedMethod = resolveElementViewedMethod(ct)
        if (viewedMethod != null) {
            val sanitized = ActionAttributionExtras.sanitize(extras)
            viewedMethod.invoke(ct, unitId, HashMap<String, Any>(sanitized))
            return
        }
        NDLogger.d(TAG, "Slide-viewed skipped for $unitId#$index ($elementId) — element-viewed method absent")
    }

    /**
     * Push a display unit clicked attribution event to the CleverTap Core SDK.
     *
     * When the host Core SDK exposes
     * `pushDisplayUnitElementClickedEventForID(String unitID, HashMap<String, Object> additionalProperties)`,
     * that method is invoked reflectively with all sanitized [extras] as `additionalProperties`.
     * Attribution fields (`wzrk_element_id`, `wzrk_btn_text`, etc.) are injected by the BE into
     * each action's `metadata` and already flow through [extras] via [ActionAttributionExtras.from].
     *
     * On older Core SDK versions without the new method, the legacy single-arg
     * `pushDisplayUnitClickedEventForID(unitId)` fires instead — the campaign click is still
     * attributed but per-element context is lost (graceful degradation). Clients receive coarse
     * unit-level attribution until they upgrade Core SDK.
     *
     * @param unitId The ID of the display unit that was clicked
     * @param extras Optional event extras built by [ActionAttributionExtras.from]. Non-scalar /
     *               null values are dropped by [ActionAttributionExtras.sanitize].
     * @return true if the event was pushed successfully, false if no CleverTapAPI is available
     */
    @JvmOverloads
    fun pushClickedEvent(unitId: String, extras: Map<String, Any?>? = null): Boolean {
        val ct = cleverTapApi ?: return false
        return try {
            seedIfNeeded(unitId)
            invokeClickedEvent(ct, unitId, extras)
            true
        } catch (e: Exception) {
            NDLogger.w(TAG, "pushClickedEvent failed: ${e.message}")
            false
        }
    }

    /**
     * Prefer the new element-aware method when Core SDK exposes it; fall back to the legacy
     * unit-level method otherwise.
     *
     * The reflection probe targets the 2-arg signature
     * `pushDisplayUnitElementClickedEventForID(String, HashMap)` — if it's absent
     * (older Core SDK), `getMethod` throws and we degrade gracefully.
     */
    private fun invokeClickedEvent(
        ct: CleverTapAPI,
        unitId: String,
        extras: Map<String, Any?>?
    ) {
        val elementMethod = resolveElementClickedMethod(ct)
        if (elementMethod != null) {
            // Use the element-aware path whenever available, even when extras is empty.
            // An empty map is a valid additionalProperties argument — Core SDK still
            // enriches the event from its own cached unit JSON.
            val sanitized = ActionAttributionExtras.sanitize(extras)
            elementMethod.invoke(ct, unitId, HashMap<String, Any>(sanitized))
            return
        }
        // Fallback: legacy unit-level click attribution (no per-element data).
        ct.pushDisplayUnitClickedEventForID(unitId)
    }

    /**
     * Memoised lookup of the new element-clicked Core SDK method. Probes the class exactly
     * once per attached CleverTapAPI instance — the result (including `null` for absent)
     * is cached until [resetReflectionCaches] runs.
     *
     * The write order — value before the resolved flag — keeps concurrent readers safe with
     * `@Volatile` alone (a reader that observes `elementClickedResolved == true` is
     * guaranteed to observe the prior write to `elementClickedMethod`). Mirrors the
     * one-shot probe pattern in [CleverTapAutoWire.tryAttachCache].
     */
    private fun resolveElementClickedMethod(ct: CleverTapAPI): Method? {
        if (elementClickedResolved) return elementClickedMethod
        val resolved = runCatching {
            ct.javaClass.getMethod(
                METHOD_ELEMENT_CLICKED,
                String::class.java,
                HashMap::class.java
            )
        }.onFailure { e ->
            NDLogger.d(TAG, "Element-clicked method not found (${ct.javaClass.name}): ${e.message} — using legacy fallback")
        }.getOrNull()
        elementClickedMethod = resolved
        elementClickedResolved = true
        NDLogger.d(TAG, if (resolved != null) "Element-clicked method resolved: $METHOD_ELEMENT_CLICKED(String, HashMap)" else "Element-clicked method absent — legacy fallback active")
        return resolved
    }

    /**
     * Memoised lookup of the element-viewed Core SDK method (FR8 per-slide impression).
     * The view sibling of [resolveElementClickedMethod] — identical `(String, HashMap)` probe,
     * one-shot sticky cache (including `null` for absent), and `@Volatile` "value before flag"
     * write ordering. Present on Core SDK 9.0.0+; absent on older builds, in which case the
     * per-slide impression is skipped (no unit-level fallback — that would double-count).
     * The cache is cleared only by [resetReflectionCaches].
     */
    private fun resolveElementViewedMethod(ct: CleverTapAPI): Method? {
        if (elementViewedResolved) return elementViewedMethod
        val resolved = runCatching {
            ct.javaClass.getMethod(
                METHOD_ELEMENT_VIEWED,
                String::class.java,
                HashMap::class.java
            )
        }.onFailure { e ->
            NDLogger.d(TAG, "Element-viewed method not found (${ct.javaClass.name}): ${e.message} — per-slide impression skipped")
        }.getOrNull()
        elementViewedMethod = resolved
        elementViewedResolved = true
        NDLogger.d(TAG, if (resolved != null) "Element-viewed method resolved: $METHOD_ELEMENT_VIEWED(String, HashMap)" else "Element-viewed method absent — per-slide impression skipped")
        return resolved
    }

    /**
     * Memoised lookup of the 2-arg viewed-event Core SDK overload. Same one-shot
     * probe / sticky cache contract as [resolveElementClickedMethod] — runs once per
     * attached CleverTapAPI instance and caches the result (including "absent"),
     * cleared only by [resetReflectionCaches].
     */
    private fun resolveViewedWithExtrasMethod(ct: CleverTapAPI): Method? {
        if (viewedWithExtrasResolved) return viewedWithExtrasMethod
        val resolved = runCatching {
            ct.javaClass.getMethod(
                METHOD_VIEWED,
                String::class.java,
                HashMap::class.java
            )
        }.onFailure { e ->
            NDLogger.d(TAG, "Viewed-with-extras method not found (${ct.javaClass.name}): ${e.message} — using legacy 1-arg fallback")
        }.getOrNull()
        viewedWithExtrasMethod = resolved
        viewedWithExtrasResolved = true
        NDLogger.d(TAG, if (resolved != null) "Viewed-with-extras method resolved: $METHOD_VIEWED(String, HashMap)" else "Viewed-with-extras method absent — legacy 1-arg fallback active")
        return resolved
    }

    /**
     * Older-Core-SDK fallback: when the v7.x [setDisplayUnitCache] attach API
     * is unavailable (so [CleverTapAutoWire.tryAttachCache] returned false),
     * inject the unit's raw JSON directly into Core SDK's display-unit cache
     * just before pushing the event so that
     * `pushDisplayUnit*EventForID`'s mandatory cache lookup succeeds.
     *
     * No-op when running against a Core SDK with the cache-attachment API
     * (the cache adapter already serves the lookup).
     */
    private fun seedIfNeeded(unitId: String) {
        val ct = cleverTapApi ?: return
        if (isSetDisplayUnitCacheAvailable(ct)) return
        val raw = cache.get(unitId)?.rawJson ?: return
        try {
            ReflectionSeeder.seed(ct, listOf(org.json.JSONObject(raw)))
        } catch (_: Throwable) {
            // logged inside ReflectionSeeder
        }
    }

    /**
     * Memoised lookup of `CleverTapAPI.setDisplayUnitCache(DisplayUnitCache)`. Probes the
     * class (including the `Class.forName` interface lookup) exactly once per attached
     * CleverTapAPI instance and caches the result — including `false` for absent — until
     * [resetReflectionCaches] runs. Previously this probe ran on every click, even on the
     * upgraded-Core-SDK happy path where it always returns `true`.
     */
    private fun isSetDisplayUnitCacheAvailable(ct: CleverTapAPI): Boolean {
        setDisplayUnitCacheAvailable?.let { return it }
        val available = try {
            val ifaceClass = Class.forName("com.clevertap.android.sdk.displayunits.DisplayUnitCache")
            ct.javaClass.getMethod("setDisplayUnitCache", ifaceClass)
            true
        } catch (_: Throwable) {
            false
        }
        setDisplayUnitCacheAvailable = available
        return available
    }

    /**
     * Clear all cached display units and remove all listeners.
     */
    fun clear() {
        cache.clear()
        synchronized(listenersLock) {
            listeners.clear()
        }
        NDLogger.d(TAG, "Bridge cleared")
    }

    /**
     * Build the Core SDK `DisplayUnitCache` proxy backed by this bridge's
     * [cache]. Returns null when Core SDK is not on the runtime classpath.
     * Used by [CleverTapAutoWire] when binding to a CleverTap instance that
     * supports `setDisplayUnitCache(...)`.
     */
    internal fun coreSdkCacheProxy(): Any? = cache.asProxy(
        onServerUpdate = { jsonStrings -> processDisplayUnits(jsonStrings) },
        onReset = { cache.clear() }
    )

    // --- Internal ---

    /**
     * Submit a sentinel job to [parseScope] and suspend until it runs.
     *
     * Because [parseScope] is single-threaded with FIFO ordering, awaiting this
     * sentinel guarantees every previously-submitted parse job has completed its
     * cache write. The sentinel does NOT wait on the `withContext(Dispatchers.Main)`
     * leg used for listener delivery — callers that need to observe listener
     * effects must drain the main dispatcher separately
     * (e.g. `advanceUntilIdle()` under `Dispatchers.setMain(...)`).
     *
     * Visible only to internal callers (tests + intra-package code).
     */
    internal suspend fun awaitParseIdle() {
        val sentinel = CompletableDeferred<Unit>()
        parseScope.launch { sentinel.complete(Unit) }
        sentinel.await()
    }

    /**
     * Notify all active listeners. Cleans up dead weak references during iteration.
     */
    private fun notifyListeners(units: List<NativeDisplayUnit>) {
        val activeListeners: List<NativeDisplayBridgeListener>
        synchronized(listenersLock) {
            listeners.removeAll { it.get() == null }
            activeListeners = listeners.mapNotNull { it.get() }
        }

        for (listener in activeListeners) {
            try {
                listener.onNativeDisplaysLoaded(units)
            } catch (e: Exception) {
                NDLogger.w(TAG, "Listener threw exception: ${e.message}")
            }
        }
    }
}
