import 'package:clevertap_plugin/clevertap_plugin.dart';
import 'package:flutter/material.dart';
import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_native_display_video/clevertap_native_display_video.dart';
import 'package:clevertap_native_display_webview/clevertap_native_display_webview.dart';

import 'app.dart';

/// Set by the screenshot automation via `--dart-define=ND_AUTOMATION=true`.
/// When on, we discard CleverTap in-app notifications: the automation drives the
/// Flutter UI directly, and a native in-app overlay would cover it and break the
/// finders. Normal (human) runs leave in-apps enabled.
const _automation = bool.fromEnvironment('ND_AUTOMATION');

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Standard clevertap_plugin setup (per the official example app): create the
  // plugin instance once at startup. Its constructor registers the Flutter
  // library/version with the Core SDK (`lib`=Flutter / version), so every event
  // is tagged with the wrapper SDK. Android auto-registers this natively on
  // plugin attach, but on iOS it ONLY happens when the instance is created here —
  // without it, iOS events omit the `lib` fields. Also used to attach any
  // CleverTap handlers a host needs.
  CleverTapPlugin();

  // Enable CleverTap Core SDK verbose logging from the Flutter side (3 = VERBOSE
  // on Android / iOS). The Android SampleApplication also sets this natively
  // before Dart runs; this makes the intent explicit and Dart-controllable.
  CleverTapPlugin.setDebugLevel(3);

  // Surface the Native Display SDK's own logs while demoing. In a production
  // host you'd typically call NativeDisplayBridge.syncLogLevelFromCore(...)
  // with the CleverTap Core SDK debug level instead.
  NativeDisplayBridge.setLogLevel(NDLogLevel.verbose);

  // Enable the optional VIDEO and HTML elements. The core SDK doesn't bundle
  // video_player / webview_flutter; a host opts in by adding the add-on package
  // and calling its register function once at startup.
  registerClevertapVideoRenderer();
  registerClevertapHtmlRenderer();

  if (_automation) {
    // CleverTap auto-initialises natively before this runs, so the discard
    // registers ahead of the app-launch in-app being shown.
    CleverTapPlugin.discardInAppNotifications();
  }

  runApp(const NativeDisplaySampleApp());
}
