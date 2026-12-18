//
//  ViewedSlidesTracker.swift
//  CleverTapNativeDisplay
//

import Foundation

/// Process-level dedupe for per-slide gallery impressions (FR8).
///
/// Keyed by `"unitId#index"` so each gallery slide fires an extra, slide-level
/// `Notification Viewed` exactly once per unit impression. Entries for a unit are
/// removed when its gallery leaves the hierarchy (see ``remove(unitId:)``), so a
/// leave + re-enter re-fires every slide impression; swiping back to an
/// already-seen slide within the same impression does not re-fire.
///
/// Mirrors Android's `ViewedUnitsTracker` (same process-scoped, thread-safe
/// contract) but keyed per slide rather than per unit. The set is process-scoped
/// and cleared on process death; it is intentionally not reset on view teardown
/// beyond the explicit per-unit removal above.
enum ViewedSlidesTracker {

    private static let lock = NSLock()
    private static var viewed = Set<String>()

    /// Composite dedupe key. The `#` delimiter separates the unit id from the
    /// 0-based slide index and anchors the prefix match in ``remove(unitId:)``.
    static func key(unitId: String, index: Int) -> String { "\(unitId)#\(index)" }

    /// Marks `(unitId, index)` as viewed. Returns `true` the first time it is seen
    /// this impression — the caller then fires the per-slide event — and `false`
    /// on every repeat (deduped).
    @discardableResult
    static func markViewedIfNew(unitId: String, index: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return viewed.insert(key(unitId: unitId, index: index)).inserted
    }

    /// Removes all slide entries for a unit (its gallery left the hierarchy) so a
    /// subsequent re-entry re-fires every slide impression.
    static func remove(unitId: String) {
        lock.lock(); defer { lock.unlock() }
        let prefix = "\(unitId)#"
        viewed = viewed.filter { !$0.hasPrefix(prefix) }
    }

    /// Test-only: clear all entries.
    static func clear() {
        lock.lock(); defer { lock.unlock() }
        viewed.removeAll()
    }

    /// Test-only: whether `(unitId, index)` is currently marked viewed.
    static func contains(unitId: String, index: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return viewed.contains(key(unitId: unitId, index: index))
    }
}
