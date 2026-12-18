package com.clevertap.android.nativedisplay.bridge

import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * Unit tests for [ViewedSlidesTracker] — the process-singleton set that the gallery
 * renderer consults to gate per-slide `Notification Viewed` (FR8) across scrolls and
 * Activity configuration changes.
 *
 * The tracker is process-scoped, so each test brackets itself with [clear] to stay hermetic.
 */
class ViewedSlidesTrackerTest {

    @Before
    fun setUp() {
        ViewedSlidesTracker.clear()
    }

    @After
    fun tearDown() {
        ViewedSlidesTracker.clear()
    }

    @Test
    fun `markViewedIfNew returns true once per unit index then false`() {
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
    }

    @Test
    fun `different indices of the same unit are tracked independently`() {
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 1))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 2))

        // Swiping back to an already-seen slide does not re-fire.
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 1))
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 2))
    }

    @Test
    fun `remove clears all slide keys for a unit so they re-fire`() {
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 1))
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 1))

        // Unit left the screen and re-entered → fresh impression for every slide.
        ViewedSlidesTracker.remove("unit-1")

        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 1))
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
    }

    @Test
    fun `remove affects only the target unit`() {
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-a", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-a", 1))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-b", 0))

        ViewedSlidesTracker.remove("unit-a")

        // unit-a cleared entirely...
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-a", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-a", 1))
        // ...unit-b untouched.
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-b", 0))
    }

    @Test
    fun `prefix removal does not clear a unit whose id shares a prefix`() {
        // "unit-1#*" removal must not clobber "unit-10#*" (the '#' delimiter guards this).
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-10", 0))

        ViewedSlidesTracker.remove("unit-1")

        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))   // cleared → new again
        assertFalse(ViewedSlidesTracker.markViewedIfNew("unit-10", 0)) // untouched
    }

    @Test
    fun `remove on absent unit is a no-op`() {
        ViewedSlidesTracker.remove("never-added")
        assertTrue(ViewedSlidesTracker.markViewedIfNew("never-added", 0))
    }

    @Test
    fun `clear resets all tracked slides`() {
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-2", 3))

        ViewedSlidesTracker.clear()

        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-1", 0))
        assertTrue(ViewedSlidesTracker.markViewedIfNew("unit-2", 3))
    }
}
