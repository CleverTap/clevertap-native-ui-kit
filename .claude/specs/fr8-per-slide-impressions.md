# FR8 — Per-slide impressions (gallery/carousel)

**Status:** in progress (Android + iOS first; Flutter/RN parity later)
**Origin:** QA sheet SDK-6495, QA-47 — "Notification Viewed is per unit ({wzrk_id, wzrk_pivot}), no slide index; PRD FR8 asks for per-slide impressions."

## Problem
Today the SDK fires exactly one unit-level `Notification Viewed` per carousel impression
(`ViewedUnitsTracker` + `TrackNotificationViewed`). There is no per-slide impression, so
the dashboard can't report which slides were actually seen.

## Decision / contract
- **No Core SDK change.** Reuse the existing `pushDisplayUnitViewedEventForID(unitId, HashMap)`
  (viewed-with-extras), attributing the slide via `additionalProperties` — exactly how
  element **clicks** attribute via `pushDisplayUnitElementClickedEventForID`.
- Per-slide impression event = `Notification Viewed` carrying:
  - `wzrk_element_id` = the slide (gallery child) id
  - `wzrk_index` = 0-based slide index
  - + ND SDK version stamp (same as unit-level viewed-with-extras)
  - + the unit's `wzrk_*` enrichment (added by Core SDK from the cached unit)
- **Additive**: the unit-level `Notification Viewed` still fires once (overall carousel
  impression); per-slide impressions are in addition.
- **Trigger**: a slide is impressed when it becomes the **settled current slide**
  (`currentPage`): the first slide on initial display, and each subsequent slide as it
  settles after a scroll/snap/autoscroll/arrow. Gallery-only (non-gallery units unaffected).
- **Dedup**: once per `(unitId, slideIndex)` per unit impression. Re-fires as a fresh
  impression when the unit leaves and re-enters the screen (mirror `ViewedUnitsTracker`
  lifecycle). Swiping back to an already-seen slide does NOT re-fire.
- **BE/analytics alignment (flag, non-blocking for SDK):** reporting must read `wzrk_index`
  on `Notification Viewed` to count per-slide impressions.

## Changes — Android
- `bridge/ViewedSlidesTracker.kt` (new): dedup set keyed by `"$unitId#$index"`;
  `markViewedIfNew`, `remove(unitId)` clears all slides for a unit on unit exit.
- `bridge/NativeDisplayBridge.kt`: `pushSlideViewedEvent(unitId, elementId, index)` →
  invoke `METHOD_VIEWED` 2-arg with HashMap{wzrk_element_id, wzrk_index, ND version}.
- `handler/ActionHandler.kt`: `fireSlideViewed(index, elementId)` → `listener?.onDisplaySlideViewed(...)` + bridge push; mirror the `fireSystemEvent("Notification Viewed")` gating pattern.
- `listener/NativeDisplayComponentListener.kt` (or action listener): add
  `onDisplaySlideViewed(unitId, index, elementId)` (default no-op).
- `renderer/GalleryRenderer.kt`: when `currentPage` settles on an index not yet impressed
  for this unit, call `fireSlideViewed(index, children[index].id)` gated by
  `ViewedSlidesTracker`. Clear the unit's slides in the gallery/root `onDispose` (align with
  `ViewedUnitsTracker.remove`).
- Tests: tracker dedup + re-entry; HashMap payload keys/values.

## Changes — iOS (mirror)
- `ViewedSlidesTracker` (process-level set, same keying) in the bridge layer.
- `NativeDisplayBridge`: `pushSlideViewedEvent(unitId:elementId:index:)` → Core
  `recordDisplayUnitViewedEventForID:additionalProperties:` (viewed-with-extras) with the
  same keys. (iOS Core selector family per existing attribution code.)
- ActionHandler/renderer: fire on `currentPage` change in `GalleryRenderer.swift`
  (`updateCurrentPage`), gated by the tracker; clear on disappear.
- Component listener callback `onDisplaySlideViewed`.
- Unit tests for the tracker + the extras dictionary (parallel to FlowEndDetectionTests).

## Out of scope (now)
- Flutter / RN parity (follow-up).
- "≥50% visible" impression model (using settled current slide for v1).
- Any dedicated Core SDK element-viewed method (not needed; using viewed-with-extras).
