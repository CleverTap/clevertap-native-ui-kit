# Changelog

## 1.1.0

- `bindCleverTap()` now also auto-wires **per-slide impressions (FR8)** for gallery
  carousels: the global `NativeDisplayAttribution.onSlideViewed` sink forwards to
  `CleverTapPlugin.pushDisplayUnitElementViewedEvent(unitId, extras)` (with
  `wzrk_element_id` + `wzrk_index`), so slide-level `Notification Viewed` fires with no
  per-widget wiring — matching how the native Android/iOS SDKs fire it internally.
  Requires `clevertap_native_display` **1.1.0+** and CleverTap Core SDK
  **Android 9.0.0+ / iOS 7.9.0+** (older Core: per-slide event skipped, unit-level
  `Notification Viewed` still fires).

## 1.0.0

Initial release.

- One-call `bindCleverTap()` auto-wiring that bridges `clevertap_plugin` (the
  CleverTap Core SDK) to the pure-Dart `clevertap_native_display` renderer.
- Feeds the `NativeDisplaySlotManager` from the Core SDK's display-unit delegate and
  wires attribution (Notification Viewed / Clicked) globally, so a host integrates in
  a few lines without touching each render site.
