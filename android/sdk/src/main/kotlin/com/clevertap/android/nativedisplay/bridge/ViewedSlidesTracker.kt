package com.clevertap.android.nativedisplay.bridge

/**
 * Tracks which individual gallery slides currently have a live impression on
 * screen, so a per-slide `Notification Viewed` (carrying `wzrk_index`) fires at
 * most once per `(unitId, slideIndex)` per unit impression (FR8).
 *
 * This is the per-slide sibling of [ViewedUnitsTracker]: that gates the single
 * unit-level impression; this gates the additional per-slide impressions.
 *
 * Keying: entries are stored as `"$unitId#$index"`.
 *
 * Lifecycle (mirrors [ViewedUnitsTracker]):
 *  - The gallery renderer calls [markViewedIfNew] when a slide settles as the
 *    current slide. If the call returns true, the caller fires the per-slide
 *    event.
 *  - The renderer calls [remove] from its DisposableEffect onDispose when the
 *    unit genuinely leaves the screen (NOT on an Activity configuration change),
 *    clearing ALL slide keys for that unit so a scrolled-out-and-back carousel
 *    re-fires its slide impressions as a fresh impression.
 *
 * The set is process-scoped (cleared on process death) and intentionally NOT
 * cleared on Activity destruction — a slide being viewed when rotation begins
 * should stay in the set so the post-rotation Activity sees the dedupe.
 */
internal object ViewedSlidesTracker {
    private val viewed = mutableSetOf<String>()

    private fun key(unitId: String, index: Int): String = "$unitId#$index"

    /**
     * Mark slide [index] of [unitId] as viewed. Returns true the first time it is
     * seen for this unit impression (caller should fire the event), false on every
     * subsequent call until [remove] / [clear] resets it.
     */
    @Synchronized
    fun markViewedIfNew(unitId: String, index: Int): Boolean = viewed.add(key(unitId, index))

    /**
     * Clear ALL slide keys for [unitId] (every index), called when the unit leaves
     * the screen so a re-entry re-fires its slide impressions.
     */
    @Synchronized
    fun remove(unitId: String) {
        val prefix = "$unitId#"
        viewed.removeAll { it.startsWith(prefix) }
    }

    /** Test-only: clear all entries. */
    @Synchronized
    internal fun clear() { viewed.clear() }
}
