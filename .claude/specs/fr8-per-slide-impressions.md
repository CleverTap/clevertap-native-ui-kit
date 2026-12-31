# FR8 — Per-slide impressions (gallery/carousel)

**Status:** Shipped on all platforms — Android + iOS (native 1.1.0) and Flutter (1.1.0). React Native 1.1.0 adds parity (PR #99) — RN was the last platform.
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

## Changes — React Native (mirror)
RN differs architecturally (FlatList-based gallery; dedup is an inline Set on the bridge, no
`ViewedSlidesTracker` class), but the contract and payload are identical.
- `handler/ActionAttributionExtras.ts`: `slideViewedExtras(elementId, index)` — identity-only
  `{ wzrk_element_id, wzrk_index: <number> }`, run through the existing `sanitizeExtras` (which
  stamps `nd_lib_v_name` / `nd_lib_v_code`). No action metadata; numeric `wzrk_index`.
- `bridge/NativeDisplayBridge.ts`: per-slide dedup Set keyed `` `${unitId}#${index}` `` beside the
  unit-level `_viewedUnits`; cleared in `releaseViewedUnit` (unmount) and `resetViewedTracker`
  (parity with Android `ViewedSlidesTracker.remove`). New `pushElementViewedEvent(unitId, elementId,
  index)` — dedup-gates, builds + sanitizes identity extras, then calls the bound host wrapper's
  `pushDisplayUnitElementViewedEventForID(unitID, props)` if present (graceful no-op on older hosts
  → requires `clevertap-react-native` 5.0.0+). Mirrors native reflection + min-version gate.
- `handler/ActionHandler.ts`: `fireSlideViewed(elementId, index)` → `bridge.pushElementViewedEvent(...)`
  + `actionListener?.onNotificationSlideViewed?.(unitId, elementId, index, extras)`.
- `listener/NativeDisplayActionListener.ts`: add `onNotificationSlideViewed?(unitId, elementId, index,
  extras)` (default no-op; alongside `onDisplayUnitViewed?` / `onDisplayUnitClicked?`).
- `renderer/containers/GalleryContainer.tsx`: fire per settled slide from `onViewableItemsChanged`;
  the `tracksViewability` gate is removed from the impression path (kept for indicator/arrow state)
  so impressions fire even without chrome. Impress the settled index; tail-group at the physical end
  (when the last item is viewable, impress all visible trailing indices — parity with Flutter's
  `_impressSettled`). Reset the per-slide dedup + `activeIndex` on gallery node-identity change
  (parity SDK-6497) and on unmount.
- Version/deps: `clevertap-react-native` floor `>=5.0.0` (bundles Core SDK Android 9.0.0+ / iOS 7.9.2+,
  which deliver `pushDisplayUnitElementViewedEventForID` end-to-end); RN SDK version → 1.1.0 / code 10100.
- Tests: `slideViewedExtras` identity-only (no `action_*`, numeric `wzrk_index`, `nd_lib` via sanitize);
  per-slide dedup + reset; gallery FR8 fire + tail-group.

## Out of scope (now)
- Flutter parity (in flight on PR #98).
- "≥50% visible" impression model (using settled current slide for v1).
- Any dedicated Core SDK element-viewed method (not needed; using viewed-with-extras).
