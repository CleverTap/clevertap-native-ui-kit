import 'package:clevertap_native_display/src/internal/viewed_slides_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Unit tests for [ViewedSlidesTracker] — the process-singleton set that the
/// gallery renderer consults to gate per-slide `Notification Viewed` (FR8) across
/// scrolls and re-entry. Mirrors android .../bridge/ViewedSlidesTrackerTest.kt.
///
/// The tracker is process-scoped, so each test brackets itself with
/// [ViewedSlidesTracker.resetForTesting] to stay hermetic.
void main() {
  setUp(ViewedSlidesTracker.resetForTesting);
  tearDown(ViewedSlidesTracker.resetForTesting);

  test('markViewedIfNew returns true once per unit index then false', () {
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isFalse);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isFalse);
  });

  test('different indices of the same unit are tracked independently', () {
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 1), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 2), isTrue);

    // Swiping back to an already-seen slide does not re-fire.
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isFalse);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 1), isFalse);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 2), isFalse);
  });

  test('remove clears all slide keys for a unit so they re-fire', () {
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 1), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isFalse);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 1), isFalse);

    // Unit left the screen and re-entered → fresh impression for every slide.
    ViewedSlidesTracker.remove('unit-1');

    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 1), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isFalse);
  });

  test('remove affects only the target unit', () {
    expect(ViewedSlidesTracker.markViewedIfNew('unit-a', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-a', 1), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-b', 0), isTrue);

    ViewedSlidesTracker.remove('unit-a');

    // unit-a cleared entirely...
    expect(ViewedSlidesTracker.markViewedIfNew('unit-a', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-a', 1), isTrue);
    // ...unit-b untouched.
    expect(ViewedSlidesTracker.markViewedIfNew('unit-b', 0), isFalse);
  });

  test('prefix removal does not clear a unit whose id shares a prefix', () {
    // "unit-1#*" removal must not clobber "unit-10#*" (the '#' delimiter guards).
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-10', 0), isTrue);

    ViewedSlidesTracker.remove('unit-1');

    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue); // cleared
    expect(ViewedSlidesTracker.markViewedIfNew('unit-10', 0), isFalse); // untouched
  });

  test('remove on absent unit is a no-op', () {
    ViewedSlidesTracker.remove('never-added');
    expect(ViewedSlidesTracker.markViewedIfNew('never-added', 0), isTrue);
  });

  test('resetForTesting clears all tracked slides', () {
    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-2', 3), isTrue);

    ViewedSlidesTracker.resetForTesting();

    expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    expect(ViewedSlidesTracker.markViewedIfNew('unit-2', 3), isTrue);
  });
}
