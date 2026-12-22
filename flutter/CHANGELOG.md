# Changelog

## 1.1.0

Official support for Native Display **carousels** — dashboard-authored galleries now
render as fully native Flutter widgets, at parity with the Android and iOS SDKs.

- **Carousel (gallery) rendering.** Horizontal and vertical carousels from a single
  JSON config. In `free_flow` mode each slide keeps its own `width` (a `percent`
  width resolves against the carousel content width), so slides of different widths
  sit side by side with neighbours peeking and a `100%` slide fills the carousel edge
  to edge. Page indicators (`showIndicators`, placed by `indicatorPosition`), snap
  (`none` / `start` / `center` / `end`), navigation arrows, auto-scroll, and looping.
  The carousel settles cleanly at the end so the last slide and its indicator dot stay
  reachable, and resets to its initial slide when the config changes.
- **Per-slide impression analytics (FR8).** Alongside the carousel-level
  `Notification Viewed`, a `Notification Viewed` fires for each slide as it settles —
  surfaced via the new `onNotificationSlideViewed(unitId, elementId, index, extras)`
  callback (and the global `NativeDisplayAttribution.onSlideViewed` sink). Forward it
  to `clevertap_plugin.pushDisplayUnitElementViewedEvent(id, extras)`; `extras` carry
  `wzrk_element_id` (slide id) and `wzrk_index` (0-based slide index). De-duplicated
  per slide per impression. Requires CleverTap Core SDK **Android 9.0.0+** /
  **iOS 7.9.0+**; on older Core the per-slide event is skipped (no crash) while the
  carousel-level `Notification Viewed` still fires.

### Fixed

- Per-slide `Notification Viewed` now fires for every visible slide, including the
  last two at the carousel's physical end (no longer skips the 2nd-last slide of a
  peek carousel).
- Per-slide `Notification Viewed` carries only the slide identity —
  `wzrk_element_id` and a numeric `wzrk_index` — and no longer inherits a slide
  button's click-action metadata (`wzrk_act` / `wzrk_data`) or a string index. Click
  attribution rides the `Notification Clicked` event, not the view.
- `free_flow` slides no longer stretch full-width when the host gives the root gallery
  unbounded width (screen-width fallback + aspect-ratio width pinning) — parity with
  native sizing.
- Gallery page indicators follow the indicator **position** (left/right → column, else
  → row) rather than the scroll axis (parity with native).
- `aspectRatio` honours `width.percent` and derives height from the resolved width
  (parity with the native root contract).
- Invalid `animation` / `easing` enum values from the backend fall back to the safe
  default (no animation / linear) and log a warning instead of failing config parse.

## 1.0.0

Initial release.

- Pure-Dart renderer for CleverTap Native Display campaigns — JSON → native Flutter
  widgets, no WebViews. Works standalone (manual JSON) or wired to the CleverTap
  Core SDK.
- Containers (`VERTICAL`, `HORIZONTAL`, `BOX`, `GALLERY`) and elements (`TEXT`,
  `IMAGE`, `BUTTON`, `SPACER`, `DIVIDER`; `VIDEO` / `HTML` via optional add-ons).
- Layout system: `percent` / `dp` / `sp` / `px` / `wrap_content` / `match_parent`
  dimensions, `aspectRatio`, offsets, arrangements; theme + style classes +
  `{{variables}}` templating.
- Cross-platform rendering parity with the native Android/iOS SDKs — rootHeight
  anchor for percent sizing, line-height defaults (1.2× percent / 1.5× raw), border
  stroke, and text font-box metrics.
- Hermetic text rendering — ND text is isolated from the host app's Material theme
  (letterSpacing, font family, soft-wrap, max-lines, color).
- Client font API (`NativeDisplayFont`; `fontFamily` / `fontResolver` on
  `NativeDisplayView`) — composes with `google_fonts`, package/asset fonts, etc.
- Self-reported Notification Viewed, Notification Clicked, and element-level click
  attribution.
- `open_url` actions open via `url_launcher` (external browser / app deeplinks), with
  a host opt-out hook (`onOpenUrl`).
- Slot-based placement (`NativeDisplaySlotManager` / `NativeDisplaySlot`).
