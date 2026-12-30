/// Process-singleton set that gates per-slide "Notification Viewed" attribution
/// (FR8) for gallery/carousel units.
///
/// Mirrors Android's `ViewedSlidesTracker`. This is the per-slide sibling of
/// [ViewedUnitsTracker]: that gates the single unit-level impression; this gates
/// the additional per-slide impressions so a per-slide `Notification Viewed`
/// (carrying `wzrk_index`) fires at most once per `(unitId, slideIndex)` per unit
/// impression.
///
/// Keying: entries are stored as `"$unitId#$index"`.
///
/// Lifecycle (mirrors [ViewedUnitsTracker]):
///   - The gallery renderer calls [markViewedIfNew] when a slide settles as the
///     current slide. When it returns `true`, the caller fires the per-slide
///     event; `false` means the slide was already impressed this unit impression
///     (e.g. swiping back to an already-seen slide must NOT re-fire).
///   - The renderer calls [remove] from its gallery `State.dispose` when the unit
///     genuinely leaves the screen, clearing ALL slide keys for that unit so a
///     scrolled-out-and-back carousel re-fires its slide impressions as a fresh
///     impression.
///
/// The set is process-scoped (cleared on process death). Flutter does not destroy
/// the widget tree on rotation by default, so no spurious re-fire happens there.
class ViewedSlidesTracker {
  ViewedSlidesTracker._();

  static final Set<String> _viewed = <String>{};

  static String _key(String unitId, int index) => '$unitId#$index';

  /// Mark slide [index] of [unitId] as viewed. Returns `true` the first time it is
  /// seen for this unit impression (caller should fire the event), `false` on
  /// every subsequent call until [remove] / [resetForTesting] resets it.
  static bool markViewedIfNew(String unitId, int index) =>
      _viewed.add(_key(unitId, index));

  /// Clear ALL slide keys for [unitId] (every index), called when the unit leaves
  /// the screen so a re-entry re-fires its slide impressions. The `'#'` delimiter
  /// guards against a shared-prefix unit id (e.g. `unit-1` vs `unit-10`).
  static void remove(String unitId) {
    final prefix = '$unitId#';
    _viewed.removeWhere((e) => e.startsWith(prefix));
  }

  /// Visible for testing — clears all tracked slides.
  static void resetForTesting() => _viewed.clear();
}
