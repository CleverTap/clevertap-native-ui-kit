# Changelog

All notable changes to the CleverTap Native Display SDK are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

This is a multi-platform monorepo. Each platform SDK versions and releases on its
own line, so the same number can appear for different platforms. Entry headings
name the platform. Git tags follow the per-platform convention: iOS and Android
use a bare semver tag (e.g. `1.0.0`); React Native and Flutter use a prefixed tag
(e.g. `react-native-v1.0.0`).

## [React Native 1.1.0] - 2026-12-31

**Official support for Native Display carousels on React Native.**
Dashboard-authored carousels now render as fully native UI - no WebViews - with
per-slide layouts, chrome, and attribution handled by the SDK, matching the
Android and iOS SDKs.

### Added

- **Carousel (gallery) rendering.** Build horizontal or vertical carousels from a
  single JSON config. In free-flow mode each slide keeps its own `width` - a
  `percent` width resolves against the carousel content width - so slides of
  different widths sit side by side with neighbours peeking, and a full-width
  (`100%`) slide fills the carousel edge to edge. Supports page indicators
  (`showIndicators`), optional snap-to-slide (`snapBehavior`: `none` / `start` /
  `center` / `end`), navigation arrows, auto-scroll, looping, and a configurable
  initial page. The carousel settles cleanly at the end so the last slide and its
  indicator dot are always reachable, and keeps its position across re-render and
  rotation.
- **Per-slide impression analytics.** Alongside the carousel-level
  `Notification Viewed`, the SDK reports a `Notification Viewed` for each slide as
  it settles into view - attributed with `wzrk_element_id` (slide id) and
  `wzrk_index` (0-based slide index) - so reporting can measure which slides were
  actually seen. De-duplicated per slide per impression; re-counts when the unit
  leaves and re-enters the screen. Host apps can observe each per-slide impression
  through a new `onNotificationSlideViewed(unitId, elementId, index, extras)`
  listener callback. Requires `clevertap-react-native` **5.0.0+** (CleverTap Core
  Android **9.0.0+** / iOS **7.9.2+**, bundled by that wrapper); on older host
  versions per-slide reporting is skipped (no crash) while the carousel-level
  `Notification Viewed` continues to fire.

### Fixed

- Slide content is no longer clipped at the bottom when the carousel has a
  `borderWidth` or padding — slides size against the content box (inside the
  border + padding), not the full box.
- Page indicator dots overlay the carousel instead of taking layout height, so a
  bounded gallery no longer trims the slide bottom (and its buttons stay tappable).
- A full-width (`100%` / `match_parent`) slide fills the carousel edge-to-edge with
  no leftover strip at the trailing edge.
- Per-slide impressions fire from the real scroll position: rotating to landscape
  (or any relayout) no longer reports every remaining slide at once, and the last
  slide's impression is no longer missed on a fling straight to the end.
- `aspectRatio` honours a declared `width.percent` and derives height from the
  resolved width.
- Malformed `animation` values from the backend (unknown type/easing, non-numeric
  duration/delay) fall back safely and warn, instead of failing config parse.

## [Flutter 1.1.0] - 2026-12-23

**Official support for Native Display carousels on Flutter.** Dashboard-authored
carousels now render as fully native Flutter widgets — no WebViews — at parity with the
Android and iOS SDKs. Published as `clevertap_native_display` 1.1.0 (core) and
`clevertap_plugin_with_native_display` 1.1.0 (Core SDK auto-wiring). The `VIDEO` and
`HTML` add-ons are unchanged and remain at 1.0.0.

### Added

- **Carousel (gallery) rendering.** Horizontal or vertical carousels from a single JSON
  config. In free-flow mode each slide keeps its own `width` — a `percent` width
  resolves against the carousel content width — so slides of different widths sit side
  by side with neighbours peeking, and a full-width (`100%`) slide fills the carousel
  edge to edge. Supports page indicators (`showIndicators`, placed by position), snap
  (`none` / `start` / `center` / `end`), navigation arrows, auto-scroll, and looping.
  Settles cleanly at the end so the last slide and its indicator dot stay reachable, and
  resets to its initial slide when the config changes.
- **Per-slide impression analytics.** Alongside the carousel-level `Notification
  Viewed`, a `Notification Viewed` fires for each slide as it settles — surfaced via the
  new `onNotificationSlideViewed(unitId, elementId, index, extras)` callback and the
  `NativeDisplayAttribution.onSlideViewed` sink, attributed with `wzrk_element_id` (slide
  id) and `wzrk_index` (0-based slide index). `bindCleverTap()` auto-wires it to
  `pushDisplayUnitElementViewedEvent`, so the recommended slot-based path reports slide
  impressions with no extra wiring. Requires CleverTap Core SDK **Android 9.0.0+** /
  **iOS 7.9.0+**; on older Core versions per-slide reporting is skipped (no crash) while
  the carousel-level `Notification Viewed` continues to fire.

### Fixed

- Free-flow slides no longer stretch full-width when the host gives the root gallery
  unbounded width (parity with native sizing).
- Gallery page indicators follow the indicator position, not the scroll axis.
- `aspectRatio` honours `width.percent` and derives height from the resolved width.
- Invalid `animation` / `easing` enum values from the backend fall back safely and warn,
  instead of failing config parse.

## [iOS & Android 1.1.0] - 2026-12-21

**Official support for Native Display carousels.** Dashboard-authored carousels now
render as fully native UI on Android and iOS — no WebViews — with per-slide layouts,
chrome, and attribution handled by the SDK.

### Added

- **Carousel (gallery) rendering.** Build horizontal or vertical carousels from a
  single JSON config. In free-flow mode each slide keeps its own `width` — a
  `percent` width resolves against the carousel content width — so slides of
  different widths sit side by side with neighbours peeking, and a full-width
  (`100%`) slide fills the carousel edge to edge. Supports page indicators
  (`showIndicators`), optional snap-to-slide (`snapBehavior`: `none` / `start` /
  `center` / `end`), navigation arrows, auto-scroll, and looping. The carousel
  settles cleanly at the end so the last slide and its indicator dot are always
  reachable, keeps its position across recomposition and rotation, and renders
  the full range of slide text styling (including bold, italic, and bold-italic).
- **Per-slide impression analytics.** Alongside the carousel-level
  `Notification Viewed`, the SDK reports a `Notification Viewed` for each slide as
  it settles into view — attributed with `wzrk_element_id` (slide id) and
  `wzrk_index` (0-based slide index) — so reporting can measure which slides were
  actually seen. De-duplicated per slide per impression; re-counts when the unit
  leaves and re-enters the screen. Requires CleverTap Core SDK **Android 9.0.0+**
  / **iOS 7.9.0+**; on older Core versions per-slide reporting is skipped (no
  crash) while the carousel-level `Notification Viewed` continues to fire.

## [iOS 1.0.1] - 2026-11-23

### Changed

- Podspec and README now carry a CocoaPods sunset notice. CocoaPods trunk becomes read-only on December 2, 2026. Add `source 'https://github.com/CleverTap/podspecs.git'` and `source 'https://cdn.cocoapods.org/'` to the top of your Podfile to keep receiving updates. Existing installs are unaffected.

## [Flutter 1.0.0] - 2026-11-04

Initial release.

### Added

- Flutter plugin (`clevertap_native_display`, package version 1.0.0). Renders
  CleverTap Native Display campaigns as native Flutter widgets from JSON, with no
  WebViews. Pure Dart — it adds no native module of its own and works standalone
  (manual JSON) or wired to the CleverTap Core SDK.
  - Public API: `NativeDisplayBridge`, `NativeDisplayView`, `NativeDisplaySlotManager`,
    `NativeDisplaySlot`, `NativeDisplayConfigParser`, `NativeDisplayAttribution`,
    `NDLogger` / `NDLogLevel`.
  - Containers (`VERTICAL`, `HORIZONTAL`, `BOX`, `GALLERY`) and elements (`TEXT`,
    `IMAGE`, `BUTTON`, `SPACER`, `DIVIDER`; `VIDEO` / `HTML` via optional add-ons).
  - Full layout system — `percent` / `dp` / `sp` / `px` / `wrap_content` /
    `match_parent` dimensions, `aspectRatio`, offsets, arrangements; theme +
    style classes + `{{variables}}` templating.
  - Cross-platform rendering parity with the native Android/iOS SDKs: rootHeight
    anchor for percent sizing, line-height defaults (1.2× percent / 1.5× raw),
    border stroke, and text font-box metrics.
  - Hermetic text rendering — ND text is isolated from the host app's Material
    theme (letterSpacing, font family, soft-wrap, max-lines, color), matching the
    self-contained native SDKs.
  - Client font API (`NativeDisplayFont`; `fontFamily` / `fontResolver` on
    `NativeDisplayView`) — set a default font / resolver for all ND text; composes
    with `google_fonts`, package/asset fonts, etc. Parity with native
    `LocalFontFamily` / `nativeDisplayFontResolver`.
  - Self-reported Notification Viewed, Notification Clicked, and element-level
    click attribution (flattened `action_type` / custom KVs / `wzrk_*`).
  - `open_url` actions open via `url_launcher` (external browser / app deeplinks),
    with a host opt-out hook (`onOpenUrl`) mirroring the native `onOpenUrl -> Bool`.
  - Slot-based placement (`NativeDisplaySlotManager` / `NativeDisplaySlot`) for
    server-driven feed/slot layouts.
  - Requires Flutter 3.x / Dart 3.x. Full setup:
    [docs/INTEGRATION_FLUTTER.md](docs/INTEGRATION_FLUTTER.md).

- Optional add-on packages (each opt-in; the core never imports them, so a feature
  whose library is not registered degrades gracefully):
  - `clevertap_native_display_video` (1.0.0) — `VIDEO` element via `video_player`,
    with a custom overlay control set (play/pause, mute, fullscreen, open-url).
  - `clevertap_native_display_webview` (1.0.0) — `HTML` element via `webview_flutter`.
  - `clevertap_plugin_with_native_display` (1.0.0) — one-call `bindCleverTap()`
    auto-wiring that bridges `clevertap_plugin` (Core SDK) to the pure-Dart renderer
    and feeds the slot manager.

## [React Native 1.0.0] - 2026-11-03

Initial release.

### Added

- React Native SDK (`@clevertap/native-display-sdk`, package version 1.0.0).
  Renders CleverTap Native Display campaigns as native React Native components
  from JSON, with no WebViews. Works with both bare React Native and Expo (via
  `expo prebuild` or EAS Build, not Expo Go). Pure TypeScript - it adds no native
  module of its own.
  - Public API: `NativeDisplayBridge`, `NativeDisplayView`,
    `NativeDisplaySlotManager`, `NativeDisplaySlot`, `wireCleverTap`, `NDLogLevel`.
  - Optional UI features through `registerComponents` - linear gradient, SVG,
    Reanimated, WebView, video, masked view, blur, and fast image (or
    `expo-image` under Expo). The SDK never imports these itself, so a feature
    whose library is not registered degrades gracefully.
  - Console log levels through `NDLogger` / `NDLogLevel`.
  - Self-reported Notification Viewed and Notification Clicked events, so host
    apps do not double-report.
  - Element-level click attribution (`action_type`, `action_url`, `wzrk_*`).
  - Requires React Native 0.73+, React 18+, `clevertap-react-native` 4.5+.
  - Full setup: [react-native/README.md](react-native/README.md).

## [iOS & Android 1.0.0] - 2026-06-25

Initial release.

### Added

- Server-driven Native Display rendering for Android and iOS. Draws CleverTap
  Native Display campaigns (banners, cards, carousels, and more) from a JSON
  config delivered by the CleverTap Core SDK, as fully native UI. No WebViews.
- Android renderer built on Jetpack Compose, with XML / View wrappers that host a
  `ComposeView`. Requires API 23+ and Kotlin 1.9+.
- iOS renderer built on SwiftUI, with UIKit and Objective-C wrappers that host a
  `UIHostingController`. Requires iOS 15+ and Swift 5.5+.
- Containers: `VERTICAL`, `HORIZONTAL`, `BOX`, `GALLERY`. Elements: `TEXT`,
  `IMAGE`, `BUTTON`, `VIDEO`, `HTML`, `SPACER`, `DIVIDER`.
- Theming, style classes, variables, and `{{variable}}` template bindings, all
  controlled server-side without app updates.
- Two integration paths on each platform: slot-based rendering (recommended) and
  custom / standalone rendering where you feed JSON yourself.

[React Native 1.1.0]: https://github.com/CleverTap/clevertap-native-ui-kit/releases/tag/react-native-v1.1.0
[Flutter 1.1.0]: https://github.com/CleverTap/clevertap-native-ui-kit/releases/tag/flutter-v1.1.0
[iOS & Android 1.1.0]: https://github.com/CleverTap/clevertap-native-ui-kit/releases/tag/1.1.0
[iOS 1.0.1]: https://github.com/CleverTap/clevertap-native-ui-kit/releases/tag/1.0.1
[React Native 1.0.0]: https://github.com/CleverTap/clevertap-native-ui-kit/releases/tag/react-native-v1.0.0
[iOS & Android 1.0.0]: https://github.com/CleverTap/clevertap-native-ui-kit/releases/tag/1.0.0
