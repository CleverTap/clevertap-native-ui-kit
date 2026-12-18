# Core SDK Integration Guide

← Back to the [project README](../README.md) · For step-by-step setup see [iOS Integration](INTEGRATION_IOS.md) / [Android Integration](INTEGRATION_ANDROID.md) / [Flutter Integration](INTEGRATION_FLUTTER.md) · For the campaign JSON schema see [JSON Structure Reference](JSON_STRUCTURE_REFERENCE.md).

> **This is a deeper reference for the bridge layer.** If you just want to wire the SDK up, start with the platform integration guides above — they cover the recommended slot-based and custom-rendering paths. Come here when you need the full picture of how the bridge talks to the CleverTap Core SDK: bind/initialize/manual wiring options, the server JSON format, the push/pull listener APIs, and standalone mode.

The Native Display SDK includes a bridge adapter for integrating with the CleverTap Core SDK. The bridge parses display unit responses from the Core SDK and converts them into `ResolvedConfig` objects ready for rendering.

The SDK works in two modes: **with** the CleverTap Core SDK (bridge mode) or **without** it (standalone mode).

---

## Standalone Mode (Without Core SDK)

When the CleverTap Core SDK is not present, the Native Display SDK works as a pure rendering engine. Create a bridge manually and push JSON to it yourself.

### Android

```kotlin
// Create a bridge with no Core SDK wiring
val bridge = NativeDisplayBridge.create()
bridge.addListener(myListener)

// Feed JSON from any source (assets, network, local file, etc.)
bridge.processDisplayUnits(listOf(jsonString))

// The listener fires and you render as normal
override fun onNativeDisplaysLoaded(units: List<NativeDisplayUnit>) {
    // units[0].config is ready for NativeDisplayView
}
```

### iOS

```swift
// Use the shared bridge with no Core SDK binding
NativeDisplayBridge.shared.addListener(self)

// Feed JSON from any source
NativeDisplayBridge.shared.processDisplayUnits([jsonString])

// The listener fires and you render as normal
func onNativeDisplaysLoaded(_ units: [NativeDisplayUnit]) {
    // units[0].config is ready for NativeDisplayView
}
```

No `initialize()` or `bind()` call is needed — just create the bridge and push JSON directly.

### Flutter

The Flutter renderer is pure Dart, so standalone mode needs **no bridge object at all** — parse the JSON and render it. Depend only on `clevertap_native_display` (no `clevertap_plugin`).

```dart
import 'dart:convert';
import 'package:clevertap_native_display/clevertap_native_display.dart';

// Feed JSON from any source (assets, network, local file, etc.)
final config = NativeDisplayConfig.fromJson(
  jsonDecode(jsonString) as Map<String, dynamic>,
);

// Render directly — no bridge, no Core SDK
NativeDisplayView(config: config);
```

To drive the slot system standalone, push raw display-unit JSON into the slot manager yourself:

```dart
await NativeDisplaySlotManager.instance.processDisplayUnits(rawUnits);
```

See [Flutter Integration](INTEGRATION_FLUTTER.md#approach-2--custom-rendering) for the full standalone and custom-rendering paths.

> **Flutter package split.** Unlike Android (`compileOnly`) and iOS (Obj-C runtime lookup), Dart cannot optionally depend on the Core SDK. So the Flutter integration is split: `clevertap_native_display` is the standalone-safe core, and `clevertap_plugin_with_native_display` adds the CleverTap wiring (`bindCleverTap()`). Install the add-on only when you want bridge mode.

---

## Bridge Mode (With Core SDK)

When the CleverTap Core SDK is present, the bridge listens for display unit responses and automatically parses Native Display configs from them.

### How It Works

1. The CleverTap server sends display units via the `adUnit_notifs` response key
2. Each display unit may contain a Native Display config under the `native_display_config` key
3. The bridge extracts and parses these configs into `NativeDisplayUnit` objects
4. Clients receive parsed units via a listener callback or pull API

### Server JSON Format

The bridge expects the Native Display config to be embedded in the display unit JSON:

```json
{
  "wzrk_id": "unit_123",
  "slot_id": "hero_banner",
  "type": "native_display",
  "native_display_config": {
    "version": "1.0",
    "theme": { "name": "default", "defaults": {} },
    "styleClasses": [],
    "variables": {},
    "root": {
      "type": "container",
      "containerType": "vertical",
      "children": [ ... ]
    }
  },
  "custom_kv": {
    "key1": "value1"
  }
}
```

`slot_id` is optional — present only when the unit should route to a placement slot (`NativeDisplaySlot`). It lives at the root of the display-unit object, alongside `wzrk_id`.

The parser also supports two fallback strategies:
- `custom_kv["nd_config"]` containing the config as a JSON string
- The display unit JSON itself having a `root` key (entire unit is the config)

---

## Integration Options

There are three ways to wire the bridge to the Core SDK, from simplest to most flexible.

### Option 1: `bind()` (Recommended)

The simplest approach. Pass your `CleverTapAPI` instance directly.

**Android:**

```kotlin
// In your Application class or Activity
val bridge = NativeDisplayBridge.create()
bridge.addListener(myListener)
bridge.bind(CleverTapAPI.getDefaultInstance(applicationContext)!!)
```

**iOS:**

```swift
// In AppDelegate or SceneDelegate
let bridge = NativeDisplayBridge.shared
bridge.addListener(self)
bridge.bind(CleverTap.sharedInstance())
```

The bridge registers a composite listener on the Core SDK instance. When display units arrive, they are automatically parsed and forwarded to your bridge listener.

**Flutter:**

```dart
import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_plugin_with_native_display/clevertap_plugin_with_native_display.dart'
    show CleverTapNativeDisplayBinding;

// One call wires the display-units handler (push), the cached-units pull,
// slot-sync, and the global attribution sink.
await NativeDisplaySlotManager.instance.bindCleverTap();
```

`bindCleverTap()` is an extension method from the `clevertap_plugin_with_native_display` add-on (there is no `clevertap_plugin` dependency in the core). Pass `onUnits:` to also observe every raw display-unit batch; call `unbindCleverTap()` to tear the wiring down. This is the Flutter equivalent of the native `CleverTapAutoWire`. See [Flutter Integration — Approach 1](INTEGRATION_FLUTTER.md#approach-1--slot-based-integration-recommended).

> **Important: Preserving your existing DisplayUnitListener**
>
> The Core SDK only supports a single `DisplayUnitListener` / display unit delegate.
> Calling `bind()` replaces any previously set listener. If you have your own listener
> for handling old-style display units, pass it to `bind()` via `forwardTo` so both
> the bridge and your listener receive callbacks:
>
> **Android:**
> ```kotlin
> bridge.bind(
>     CleverTapAPI.getDefaultInstance(applicationContext)!!,
>     forwardTo = myExistingDisplayUnitListener
> )
> ```
>
> **iOS:**
> ```swift
> bridge.bind(CleverTap.sharedInstance()) { displayUnits in
>     // Your existing display unit handling
>     self.handleLegacyDisplayUnits(displayUnits)
> }
> ```

### Option 2: `initialize()` (Auto-Detection)

The bridge detects the Core SDK at runtime and wires itself automatically.

**Android:**

```kotlin
val bridge = NativeDisplayBridge.initialize(applicationContext)
bridge.addListener(myListener)
```

**iOS:**

```swift
NativeDisplayBridge.shared.initialize()
NativeDisplayBridge.shared.addListener(self)
```

- On Android, uses the default `CleverTapAPI` instance via `getDefaultInstance(context)`
- On iOS, uses `NSClassFromString("CleverTap")` to detect the SDK and `sharedInstance()` to get the instance
- If the Core SDK is not present, initialization silently succeeds and the bridge works in manual mode

### Option 3: Manual JSON Input

For full control or when using a custom data source. You extract JSON from the Core SDK yourself and pass it to the bridge.

**Android:**

```kotlin
val bridge = NativeDisplayBridge.create()
bridge.addListener(myListener)

// Wire Core SDK manually
cleverTapApi.setDisplayUnitListener { units ->
    val jsonStrings = units.map { it.jsonObject.toString() }
    bridge.processDisplayUnits(jsonStrings)
}
```

**iOS:**

```swift
let bridge = NativeDisplayBridge.shared
bridge.addListener(self)

// Wire Core SDK manually
func displayUnitsUpdated(_ displayUnits: [CleverTapDisplayUnit]) {
    let jsonStrings = displayUnits.compactMap { unit -> String? in
        guard let json = unit.json,
              let data = try? JSONSerialization.data(withJSONObject: json),
              let str = String(data: data, encoding: .utf8) else { return nil }
        return str
    }
    bridge.processDisplayUnits(jsonStrings)
}
```

---

## Fetching Native Displays from Server

In addition to listening for server-pushed display units, you can explicitly request
the server to send Native Display units using `fetchNativeDisplays()`.

This sends a `wzrk_fetch` event with fetch type `9` (Native Display) to the CleverTap
server. The response arrives through the normal display unit pipeline and is picked up
by the bridge listener automatically.

**Android:**

```kotlin
bridge.fetchNativeDisplays(CleverTapAPI.getDefaultInstance(context)!!)

// Response arrives via your NativeDisplayBridgeListener
override fun onNativeDisplaysLoaded(units: List<NativeDisplayUnit>) {
    // Handle the fetched units
}
```

**iOS:**

```swift
NativeDisplayBridge.shared.fetchNativeDisplays(CleverTap.sharedInstance())

// Response arrives via your NativeDisplayBridgeListener
func onNativeDisplaysLoaded(_ units: [NativeDisplayUnit]) {
    // Handle the fetched units
}
```

The CleverTap instance is passed directly — the bridge does not store it.

---

## Listening for Native Display Updates

### Push API (Listener)

Register a listener to be notified when new Native Display units arrive.

**Android:**

```kotlin
class MyActivity : AppCompatActivity(), NativeDisplayBridgeListener {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bridge = NativeDisplayBridge.create()
        bridge.addListener(this)
        bridge.bind(CleverTapAPI.getDefaultInstance(this)!!)
    }

    override fun onNativeDisplaysLoaded(units: List<NativeDisplayUnit>) {
        // Called whenever new display units are parsed
        for (unit in units) {
            Log.d("ND", "Received unit: ${unit.unitId}")
            // unit.config is a ResolvedConfig — render it
            // unit.customExtras contains custom_kv pairs
        }
    }
}
```

**iOS:**

```swift
class MyViewController: UIViewController, NativeDisplayBridgeListener {

    override func viewDidLoad() {
        super.viewDidLoad()
        NativeDisplayBridge.shared.addListener(self)
        NativeDisplayBridge.shared.bind(CleverTap.sharedInstance())
    }

    func onNativeDisplaysLoaded(_ units: [NativeDisplayUnit]) {
        // Called on the main thread
        for unit in units {
            print("Received unit: \(unit.unitId)")
            // unit.config is a ResolvedConfig — render it
        }
    }
}
```

Listeners are held as weak references — they are automatically cleaned up when the owning object is deallocated. You do not need to call `removeListener()` on deallocation, though you can if you want to stop receiving updates early.

**iOS — Objective-C:** `NativeDisplayBridgeListener` is an `@objc` protocol and `NativeDisplayUnit` is an `@objc` class, so Obj-C hosts can implement the listener directly:

```objc
@interface MyViewController () <NativeDisplayBridgeListener>
@end

@implementation MyViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    [[NativeDisplayBridge shared] addListener:self];
    [[NativeDisplayBridge shared] bind:[CleverTap sharedInstance] forwardTo:nil];
}

- (void)onNativeDisplaysLoaded:(NSArray<NativeDisplayUnit *> *)units {
    for (NativeDisplayUnit *unit in units) {
        // unit.unitId, unit.slotId, unit.customExtras — render with NativeDisplayUIView
    }
}

@end
```

> If the listener lives on a long-lived screen (e.g. a `UITabBarController` tab), add it in `viewWillAppear:` and remove it in `viewWillDisappear:` — the bridge replays its whole cache to every listener, so units fetched elsewhere would otherwise appear on your screen.

### Pull API (Fetch on Demand)

Retrieve cached units at any time without waiting for a callback.

**Android:**

```kotlin
// Get all cached units
val allUnits = bridge.getAllNativeDisplays()

// Get a specific unit by ID (wzrk_id)
val unit = bridge.getNativeDisplayForId("unit_123")
```

**iOS:**

```swift
let allUnits = NativeDisplayBridge.shared.getAllNativeDisplays()
let unit = NativeDisplayBridge.shared.getNativeDisplayForId("unit_123")
```

The cache is populated whenever `processDisplayUnits()` is called (either by the bridge internally or by you manually). Calling `processDisplayUnits()` replaces the entire cache. Calling `processDisplayUnit()` (singular) adds or updates a single entry.

---

## Rendering

Once you have a `NativeDisplayUnit`, pass its `config` to the SDK's rendering components.

**Android (Compose):**

```kotlin
@Composable
fun NativeDisplayScreen(units: List<NativeDisplayUnit>) {
    LazyColumn {
        items(units) { unit ->
            // Use the unit: overload so Notification Viewed / Clicked attribution
            // fires automatically. The config: overload is render-only.
            NativeDisplayView(
                unit = unit,
                actionListener = myActionListener,
                componentListener = myComponentListener
            )
        }
    }
}
```

**Android (XML / RecyclerView):**

```kotlin
class NDViewHolder(parent: ViewGroup) : RecyclerView.ViewHolder(
    NativeDisplayViewGroup(parent.context)
) {
    fun bind(unit: NativeDisplayUnit) {
        // setUnit() consumes the pre-resolved style map and wires the unitId
        // so Notification Viewed/Clicked attribution fires. Prefer it over
        // setConfig(unit.config) whenever a NativeDisplayUnit is available.
        (itemView as NativeDisplayViewGroup).setUnit(unit)
    }
}
```

**iOS (SwiftUI):**

```swift
struct NativeDisplayList: View {
    let units: [NativeDisplayUnit]

    var body: some View {
        ScrollView {
            ForEach(units, id: \.unitId) { unit in
                // Use the unit: initializer so Notification Viewed / Clicked
                // attribution fires automatically. config: is render-only.
                NativeDisplayView(unit: unit)
            }
        }
    }
}
```

**iOS (UIKit):**

```swift
let unit = bridge.getNativeDisplayForId("unit_123")!
// NativeDisplayUIView has a unit: initializer, so Notification Viewed / Clicked
// attribution fires automatically. NativeDisplayViewController is config:/jsonData:
// only (render-only — no attribution).
let banner = NativeDisplayUIView(unit: unit, actionListener: myActionListener)
view.addSubview(banner)
```

**iOS (UIKit — Objective-C):** `NativeDisplayUIView` exposes an `@objc` unit-based initializer for the attributed path, and the UIKit components also expose `@objc` JSON entry points for rendering raw config data directly (render-only — no `NativeDisplayUnit`, so no attribution):

```objc
// Attributed — from a NativeDisplayUnit delivered by the bridge:
NativeDisplayUIView *banner = [[NativeDisplayUIView alloc]
    initWithUnit:unit
     parentWidth:self.view.bounds.size.width
  actionListener:self.myActionListener
componentListener:nil];

// Render-only — straight from JSON (no attribution events fire):
NativeDisplayViewController *vc = [[NativeDisplayViewController alloc]
    initWithJsonData:jsonData actionListener:nil componentListener:nil];
[tableCell      configureWithJsonData:jsonData actionListener:nil componentListener:nil];
[collectionCell configureWithJsonData:jsonData actionListener:nil componentListener:nil];
```

---

## Attribution Events

On the attributed render path (the `unit:` initializers / slot-based integration),
the SDK fires CleverTap system events automatically through the Core SDK:

- **`Notification Viewed`** — once per unit impression (the whole carousel / card).
- **`Notification Clicked`** — when an element with an `onClick` action is tapped,
  attributed with the element id.

### Per-slide impressions (gallery carousels)

For `gallery` units, the SDK additionally fires a **`Notification Viewed` per slide**
as each slide settles into view, so reporting can count which slides were seen:

- Attributed with `wzrk_element_id` (the slide's node id) and `wzrk_index` (the
  0-based slide index), alongside the unit's own `wzrk_*` enrichment.
- De-duplicated per `(unit, slide)` per impression. Swiping back to an already-seen
  slide does **not** re-fire; it re-fires when the unit leaves and re-enters screen.
- Additive — the carousel-level `Notification Viewed` still fires once.

> **Core SDK version requirement.** Per-slide impressions use the Core SDK's
> element-viewed attribution method, available in **CleverTap Android Core SDK
> 9.0.0+** and **iOS Core SDK 7.9.0+**. On older Core versions the per-slide event
> is skipped gracefully (no crash) and the carousel-level `Notification Viewed`
> still fires. Reporting must read `wzrk_index` to break impressions out per slide.

---

## NativeDisplayUnit Properties

| Property | Type | Description |
|----------|------|-------------|
| `unitId` | `String` | The `wzrk_id` from the display unit payload |
| `config` | `ResolvedConfig` | Parsed config ready for `NativeDisplayView` |
| `slotId` | `String?` | Top-level `slot_id` from the payload, used by `NativeDisplaySlotManager` to route the unit to a registered slot. `null` when absent. |
| `customExtras` | `Map<String, String>` | Key-value pairs from `custom_kv` |
| `rawJson` | `String?` | The original ND config JSON (for debugging) |

---

## Platform Differences

| Aspect | Android | iOS | Flutter |
|--------|---------|-----|---------|
| Core SDK dependency | `compileOnly` — typed `CleverTapAPI` import, not bundled | No compile dependency — uses `Any?` + Obj-C runtime | Separate add-on package (`clevertap_plugin_with_native_display`); core has no `clevertap_plugin` dep |
| `bind()` equivalent | `bind(cleverTapApi: CleverTapAPI)` | `bind(_ cleverTap: Any?)` | `NativeDisplaySlotManager.instance.bindCleverTap()` (extension) |
| Auto-detection | `CleverTapAPI.getDefaultInstance(context)` | `NSClassFromString("CleverTap")` + `performSelector` | N/A — the add-on calls `clevertap_plugin` directly |
| Runtime safety | `NoClassDefFoundError` catch | `NSClassFromString` returns nil | Standalone-safe by omission (core never imports `clevertap_plugin`) |
| Listener threading | Called on the thread the Core SDK uses | Dispatched to main thread | Root isolate event loop (single-threaded) |
| Singleton pattern | `NativeDisplayBridge.create()` / `.initialize()` / `.getInstance()` | `NativeDisplayBridge.shared` | `NativeDisplaySlotManager.instance` |

---

## Error Handling

- **Malformed JSON**: Logged and skipped. Only successfully parsed units appear in the cache and listener callbacks.
- **Missing `root` node**: Unit is skipped. `ResolvedConfig` requires a root node.
- **Core SDK absent at runtime**: `bind()` and `initialize()` return `false` / no-op. No crashes.
- **Mixed display units**: The bridge filters only units containing Native Display configs. Old-format display units pass through the Core SDK normally and are ignored by the bridge.
