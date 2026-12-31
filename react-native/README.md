# CleverTap Native Display for React Native

Package: `@clevertap/native-display-sdk`

## What this is

CleverTap lets you design UI campaigns (banners, cards, carousels, and more) on
the CleverTap dashboard and send them to your app. This package draws those
campaigns as real, native React Native screens - no WebViews. You design once on
the dashboard; the app shows it without an app-store update.

This package is only the part that draws the campaign. The campaign itself is
delivered by the main CleverTap SDK (`clevertap-react-native`). So you always set
up CleverTap first, then add this package on top.

Works with both kinds of React Native apps: plain ("bare") React Native and Expo.

## Quick facts

| Question | Answer |
|---|---|
| Which platforms? | iOS and Android |
| Minimum versions | React Native 0.73+, React 18+, `clevertap-react-native` 5.0+ |
| Does it add native code of its own? | No. This package is pure TypeScript. (The main CleverTap SDK does have native code.) |
| Does it work with Expo? | Yes, with `expo prebuild` or EAS Build. **Not** with Expo Go. |
| Where are campaigns designed? | On the CleverTap dashboard, not in code. |
| Who authors the JSON? | The dashboard does. App developers normally never write it by hand. |

## Contents

- [Before you start](#before-you-start)
- [Which setup do I need?](#which-setup-do-i-need)
- [Set up - bare React Native](#set-up---bare-react-native)
- [Set up - Expo](#set-up---expo)
- [Optional UI features](#optional-ui-features)
- [Using it in your code](#using-it-in-your-code)
- [Carousels and galleries](#carousels-and-galleries)
- [FAQ and troubleshooting](#faq-and-troubleshooting)
- [Reference and advanced](#reference-and-advanced)

## Before you start

Check off these first. They are not part of this package, but nothing works
without them:

1. **A CleverTap account.** You need an Account ID, an Account Token, and a
   Region (for example `in1`). These come from the CleverTap dashboard.
2. **The main CleverTap SDK set up in the app.** That is `clevertap-react-native`,
   installed and initialized with the credentials above. This package listens to
   it. See the [CleverTap React Native docs](https://developer.clevertap.com/docs/react-native).

   **Already using CleverTap?** Keep your existing setup as it is. Your init code,
   your credentials, and your native config do not change. You only add this
   package on top. One thing to check first: `clevertap-react-native` must be
   `5.0.0` or newer (it bundles CleverTap Core Android 9.0.0+ / iOS 7.9.2+, which
   per-slide carousel impressions need). Older apps are often on an earlier
   version, so confirm yours before you start. An out-of-date Core SDK is a common
   reason nothing renders.
3. **Know which kind of app you have** - bare React Native or Expo. If you are
   not sure and your project has `ios/` and `android/` folders you edit by hand,
   it is bare. If you run `npx expo ...` commands, it is Expo.

## Which setup do I need?

Follow **one** of the two tracks below - the one that matches your app. Do
**not** do both. They install different packages and set CleverTap up in
different ways, so mixing them will break the build.

| Your app | Follow |
|---|---|
| Plain React Native (has `ios/` and `android/` folders) | [Set up - bare React Native](#set-up---bare-react-native) |
| Expo | [Set up - Expo](#set-up---expo) |

## Set up - bare React Native

> Bare React Native only. If your app uses Expo, skip this section and go to
> [Set up - Expo](#set-up---expo) instead.

### 1. Install

```bash
npm install @clevertap/native-display-sdk clevertap-react-native
```

`clevertap-react-native` is the main CleverTap SDK. If you already have it, you
only need the first package.

### 2. Wire it up at app startup

Add this once, where your app starts (usually `App.tsx`):

```ts
import CleverTap from 'clevertap-react-native';
import { NativeDisplayBridge } from '@clevertap/native-display-sdk';

// Connect this renderer to the main CleverTap SDK.
NativeDisplayBridge.shared.bind(CleverTap);

// Ask CleverTap for any campaigns waiting for this user.
NativeDisplayBridge.shared.fetchNativeDisplays(CleverTap);
```

> If your campaigns use gradients, video, web content, or blur, you also need to
> register the libraries that draw them - see
> [Optional UI features](#optional-ui-features). Text-only campaigns need nothing
> extra.

### 3. Show the campaign

Render campaigns with `<NativeDisplayView />`. See
[Using it in your code](#using-it-in-your-code) for a full example, and the
runnable app in [`example/`](https://github.com/CleverTap/clevertap-native-ui-kit/tree/main/react-native/example).

### 4. Check that it works

When a campaign's trigger event fires, your app receives the campaign and draws
it. To watch this happen in the console, turn on debug logs:

```ts
import { NativeDisplayBridge, NDLogLevel } from '@clevertap/native-display-sdk';

NativeDisplayBridge.shared.setLogLevel(NDLogLevel.DEBUG);
```

If nothing shows up, see [FAQ and troubleshooting](#faq-and-troubleshooting).

## Set up - Expo

> Expo only. If your app is plain React Native, skip this section and use
> [Set up - bare React Native](#set-up---bare-react-native) instead.

This package is pure JavaScript, so it needs no special Expo config of its own.
You set up the main CleverTap SDK for Expo, then add this package like any other
JavaScript library.

### 1. Install

```bash
npx expo install @clevertap/native-display-sdk clevertap-react-native @clevertap/clevertap-expo-plugin
```

- `@clevertap/clevertap-expo-plugin` sets up CleverTap's native pieces during
  `expo prebuild` (Podfile, Info.plist, AndroidManifest, lifecycle hooks).
- `clevertap-react-native` must be `5.0.0` or newer.

> **Already have CleverTap set up in your Expo app?** You only need
> `@clevertap/native-display-sdk`. The plugin and the `app.json` block below are
> already in place, so install just that one package, then skip to
> [step 3](#3-prebuild-and-run).

### 2. Add the plugin to `app.json`

```jsonc
{
  "expo": {
    "plugins": [
      ["@clevertap/clevertap-expo-plugin", {
        "accountId":    "...",
        "accountToken": "...",
        "accountRegion": "in1",
        "ios":     { "mode": "development" },
        "android": { "registerActivityLifecycleCallbacks": true }
      }]
    ]
  }
}
```

### 3. Prebuild and run

```bash
npx expo prebuild --clean
npx expo run:ios       # or run:android
```

### 4. Wire it up and show the campaign

The JavaScript code to start the SDK and draw a campaign is identical on both
tracks. Reuse the snippets from
[step 2](#2-wire-it-up-at-app-startup) and [step 3](#3-show-the-campaign) above -
just the code, not the bare install commands. A runnable Expo app lives in
[`expo-example/`](https://github.com/CleverTap/clevertap-native-ui-kit/tree/main/react-native/expo-example).

> **Expo Go will not work.** The main CleverTap SDK needs native code that Expo
> Go cannot load. You must use `expo prebuild` + `expo run:*`, or EAS Build.

## Optional UI features

Some features of a native display template - gradients, video, web content,
blur - are drawn using well-known React Native libraries. Wiring one up takes
two steps: **install** the library, then **register** it with the SDK at startup
(see [Register them at startup](#register-them-at-startup) below). You do both
only for the libraries your campaigns actually use.

The SDK never imports these libraries itself. It uses only the ones you hand it
through `registerComponents`. If a feature's library is not registered, the SDK
falls back to a simpler look (for example, a gradient becomes a solid color)
instead of crashing. So it is safe to start with none and add a library later if
a template feature does not look right - just remember the second step, register
it, or installing alone changes nothing.

### Install all of them at once (optional)

If you would rather not think about which template feature needs which library,
install the whole set in one command. Pick the block that matches your app.

Bare React Native:

```bash
npm install react-native-linear-gradient react-native-svg react-native-reanimated \
  react-native-webview react-native-video @react-native-masked-view/masked-view \
  @react-native-community/blur react-native-fast-image
```

> **Pick versions that match your React Native version.** These libraries have
> native code, and each supports its own range of React Native versions. The
> command above installs the latest of each, which may be too new - or too new
> to build - for your React Native version. Three known traps:
>
> - `react-native-reanimated` 4.x supports only recent React Native (4.3.1
>   declares a React Native peer range of `0.81 - 0.85`), so on React Native 0.76
>   you install `react-native-reanimated@~3.18` instead.
> - On React Native 0.76 - 0.80 (New Architecture on by default), recent
>   `react-native-svg` (15.16.0 and newer) and `react-native-fast-image` (10.x)
>   fail the codegen build step with an `Unknown prop type ... "undefined"`
>   error. Pin the versions the sample apps use instead:
>   `react-native-svg@15.15.5` and `react-native-fast-image@8.6.3`.
> - `react-native-fast-image@8.6.3` has a React peer range of `^17 || ^18` - see
>   the React 19 note below.
>
> The least-surprise path is to copy the pinned versions from the sample app that
> matches your React Native version:
> [`example-rn076/package.json`](https://github.com/CleverTap/clevertap-native-ui-kit/blob/main/react-native/example-rn076/package.json)
> for React Native 0.76.x, or
> [`example/package.json`](https://github.com/CleverTap/clevertap-native-ui-kit/blob/main/react-native/example/package.json)
> for React Native 0.85.x. If a native library fails to build or the app will not
> start after adding one, check that library's supported React Native range and
> install a version that fits. Expo users avoid this: `expo install` (below)
> picks matching versions for you.

Expo (uses `expo install` so versions match your Expo SDK, and swaps in the
Expo-native gradient and image libraries):

```bash
npx expo install expo-linear-gradient react-native-svg react-native-reanimated \
  react-native-webview react-native-video @react-native-masked-view/masked-view \
  @react-native-community/blur expo-image
```

Two things to know:

- **React 19 and `react-native-fast-image`.** The version the sample apps pin,
  `react-native-fast-image@8.6.3`, declares a React peer range of `^17 || ^18`,
  so on a React 19 project `npm install` rejects it unless you add
  `--legacy-peer-deps`. Installing it unpinned avoids the peer range - the
  current npm latest is 10.x with a React peer of `*` - but that 10.x release
  fails the New Architecture codegen build (see the version note above), which is
  why the sample apps stay on 8.6.3. You can also just drop fast-image: image
  loading still works through the built-in image view, only without the
  fast-image speedup. The Expo command avoids all of this by using `expo-image`
  instead.
- **`react-native-reanimated` needs a Babel plugin.** After installing it, add
  the plugin as the last entry in `babel.config.js` and rebuild - see the
  reanimated note in [FAQ and troubleshooting](#faq-and-troubleshooting).

### Register them at startup

Installing a library is not enough on its own. The SDK does not import these
libraries. You import each one and hand it to the SDK with `registerComponents`.
Do this once, in your app's entry file (`index.js`), before any campaign
renders. Register only the libraries you installed.

```js
import Video from 'react-native-video';
import LinearGradient from 'react-native-linear-gradient';
import * as Svg from 'react-native-svg';
import * as Reanimated from 'react-native-reanimated';
import { WebView } from 'react-native-webview';
import MaskedView from '@react-native-masked-view/masked-view';
import { BlurView } from '@react-native-community/blur';
import FastImage from 'react-native-fast-image';
import { registerComponents } from '@clevertap/native-display-sdk';

registerComponents({
  Video,
  LinearGradient,
  Svg,
  Reanimated,
  WebView,
  MaskedView,
  BlurView,
  FastImage,
});
```

Each value must match the shape the SDK reads back:

- **Default export** - `Video`, `LinearGradient`, `MaskedView`, `FastImage`.
- **Named export** - `WebView`, `BlurView`.
- **Whole module namespace** (`import * as`) - `Svg`, `Reanimated`.

**On Expo**, swap the two libraries that have Expo-native equivalents and register
them under their own keys:

```js
import LinearGradient from 'react-native-linear-gradient'; // or expo-linear-gradient
import { Image as ExpoImage } from 'expo-image'; // named export, key "ExpoImage"

registerComponents({
  // ... the rest as above ...
  LinearGradient,
  ExpoImage, // replaces FastImage under Expo
});
```

The SDK prefers `ExpoImage` over `FastImage` when both are registered. Since you
choose which keys to register, register the one you installed. For a complete
entry file, see [`example/index.js`](https://github.com/CleverTap/clevertap-native-ui-kit/blob/main/react-native/example/index.js) (bare) or
[`expo-example/index.js`](https://github.com/CleverTap/clevertap-native-ui-kit/blob/main/react-native/expo-example/index.js) (Expo).

<details>
<summary><b>Which library powers which feature</b></summary>

| Library | Powers | Expo equivalent |
|---|---|---|
| `react-native-linear-gradient` | linear gradient backgrounds | `expo-linear-gradient` (preferred under Expo) |
| `react-native-svg` | radial, sweep, and pattern backgrounds | - |
| `react-native-reanimated` | animated gradient, shimmer, pulse, particle backgrounds | - |
| `react-native-webview` | `HTML` elements | - |
| `react-native-video` | `VIDEO` elements | - |
| `@react-native-masked-view/masked-view` | gradient-filled text | - |
| `@react-native-community/blur` | blur effects | - |
| `react-native-fast-image` | faster image loading | `expo-image` (preferred under Expo) |

Minimum versions are listed as peer dependencies in
[`package.json`](package.json). Under Expo you register the Expo-native gradient
and image libraries in place of the bare ones - see
[Register them at startup](#register-them-at-startup).

</details>

## Using it in your code

Listen for campaigns, then draw each one with `<NativeDisplayView />`:

```tsx
import React, { useEffect, useState } from 'react';
import { ScrollView } from 'react-native';
import {
  NativeDisplayBridge,
  NativeDisplayView,
} from '@clevertap/native-display-sdk';
import type {
  NativeDisplayUnit,
  NativeDisplayBridgeListener,
} from '@clevertap/native-display-sdk';

export function Campaigns() {
  const [units, setUnits] = useState<NativeDisplayUnit[]>([]);

  useEffect(() => {
    const listener: NativeDisplayBridgeListener = {
      onNativeDisplaysLoaded(incoming) {
        setUnits(incoming);
      },
    };
    NativeDisplayBridge.shared.addListener(listener);
    return () => NativeDisplayBridge.shared.removeListener(listener);
  }, []);

  return (
    <ScrollView>
      {units.map((unit) => (
        <NativeDisplayView key={unit.unitId} unit={unit} />
      ))}
    </ScrollView>
  );
}
```

For placing campaigns into named slots, or handling taps and custom actions, see
the runnable [`example/`](https://github.com/CleverTap/clevertap-native-ui-kit/tree/main/react-native/example) app, which shows every integration pattern.

## Carousels and galleries

A campaign can be a **carousel** (also called a gallery) - a row or column of
slides the user swipes through. You do not build it. As with every other
campaign, it is designed on the CleverTap dashboard and arrives as JSON; the SDK
draws it as a native, swipeable carousel. You render it exactly like any other
unit - `<NativeDisplayView unit={unit} />` - and nothing in your code changes
whether the unit is a single banner or a carousel.

Carousels are described by a `GALLERY` container in the JSON. The dashboard sets
how it behaves; the SDK already supports the full set of controls:

| Control | What it does |
|---|---|
| `mode` | `snapping` (one full-width slide per page), `free_flow` (each slide keeps its own width, with neighbouring slides peeking at the edges - the dashboard carousel), or `free_flow_grid` (a fixed number of equal-width columns per view). |
| `peek` | `{ before, after }` - how much of the previous / next slide peeks in at the edges in `free_flow`. |
| `snapBehavior` | Whether and how a swipe snaps to a slide: `none`, `start`, `center`, or `end`. |
| `showIndicators` | Show the page-dot indicators. |
| `indicatorStyle.position` | Where the dots sit: `top`, `bottom`, `left`, or `right` (plus size, spacing, and colours). |
| `initialPage` | Which slide is shown first. |
| `infiniteScroll` | Loop from the last slide back to the first. |
| `autoScrollInterval` | Auto-advance slides after this many milliseconds. |
| `itemsPerView` | Columns per view in `free_flow_grid`. |

These are authored on the dashboard - you only need to know they exist when you
are reasoning about how a campaign will look. Carousels that use gradients or
other rich backgrounds still rely on the optional libraries described in
[Optional UI features](#optional-ui-features).

### Per-slide impressions

A carousel reports impressions at two levels. As with any unit, it fires one
**Notification Viewed** for the carousel as a whole when it first appears. In
addition, it fires a **Notification Viewed** for each individual slide as that
slide settles into view - so reporting can measure which slides were actually
seen, not just that the carousel was shown. Each per-slide event is attributed
with the slide's element id (`wzrk_element_id`) and its 0-based position
(`wzrk_index`). A slide is counted once per impression; swiping back to a slide
you have already seen does not re-count it, and the whole carousel re-counts if
it leaves the screen and comes back.

If you run your own analytics, you can observe each per-slide impression with a
new listener callback:

```ts
import type { NativeDisplayActionListener } from '@clevertap/native-display-sdk';

const listener: NativeDisplayActionListener = {
  // ...your other callbacks...
  onNotificationSlideViewed(unitId, elementId, index, extras) {
    // The SDK has ALREADY reported this to CleverTap. This is just a heads-up
    // for your own analytics - do not push the event again yourself.
    console.log(`slide ${index} (${elementId}) of ${unitId} seen`, extras);
  },
};
```

As with `onDisplayUnitViewed`, the SDK has already sent the event to CleverTap;
the callback is only a notification for the host.

> **Per-slide impressions need `clevertap-react-native` 5.0.0 or newer.** The
> per-slide event is reported through the main CleverTap SDK's
> `pushDisplayUnitElementViewedEventForID`, which is delivered end-to-end by the
> Core SDK versions (Android 9.0.0+ / iOS 7.9.2+) bundled with
> `clevertap-react-native` 5.0.0. On an older host SDK, per-slide reporting is
> simply skipped - nothing crashes, and the carousel-level Notification Viewed
> still fires as usual. This is the same minimum this package already requires
> (see [Before you start](#before-you-start)).

## FAQ and troubleshooting

**Do we need to change native (iOS/Android) code to use this package?**
No. This package is pure TypeScript. The main CleverTap SDK does need native
setup - on Expo that is handled by `expo prebuild`.

**Can we test in Expo Go?**
No. See the [Expo Go note](#set-up---expo). Use `expo prebuild` + `expo run:*` or
EAS Build.

**We do not use video (or gradients). Do we still install those libraries?**
No. Everything under [Optional UI features](#optional-ui-features) is optional.
Install only what your campaigns use.

**Which platforms are supported?**
iOS and Android.

**Nothing is showing up. What do I check?**

1. Is the main CleverTap SDK installed and initialized with valid credentials?
2. Did you call both `NativeDisplayBridge.shared.bind(CleverTap)` and
   `fetchNativeDisplays(CleverTap)` at startup?
3. Did you register a listener with `addListener` and render
   `<NativeDisplayView />` for the units you receive? Fetching alone does not
   draw anything on screen - see [Using it in your code](#using-it-in-your-code).
4. Did the event that the campaign targets actually fire for this user?
5. Did you rebuild the app after installing? On bare React Native run
   `cd ios && pod install` for iOS, then rebuild. On Expo run
   `npx expo prebuild --clean` again.
6. Watch the SDK's own logs. The SDK prints a warning whenever a feature
   degrades - for example, an optional library that is not registered. These
   warnings show at the default level, so you do not need to raise it. To be
   sure the level is not turned off, set it once at startup:
   `NativeDisplayBridge.shared.setLogLevel(NDLogLevel.INFO)`. Use
   `NDLogLevel.DEBUG` only if you want extra tracing detail. If you still see no
   SDK logs at all, read the next entry.

**I see no SDK logs, or an optional feature silently does not render.**
The SDK reports these problems through warnings, but two things can hide them:

1. **You are running a release build.** The SDK's logs are JavaScript
   `console` output. React Native release builds usually do not forward
   `console` output to logcat (Android) or the Xcode console (iOS). So a warning
   that a library is missing will not appear in a release build, even though the
   fallback still happens on screen. To read SDK logs, run a **debug** build.
2. **The log level was turned off by the main CleverTap SDK.** Until you set a
   level yourself, this SDK follows the main CleverTap SDK's debug level. If that
   is off, this SDK goes quiet too. Set the level once at startup to force logs
   on: `NativeDisplayBridge.shared.setLogLevel(NDLogLevel.INFO)`. An explicit
   call always wins over the main SDK's level.

If a feature is missing but you cannot see logs, first confirm the library is
installed **and** registered - see the entry "I installed a UI library ... but
the feature still does not appear" further down in this section.

**I get "Unable to resolve module ..." or a red error screen right after installing.**
Metro (the JavaScript bundler) is using a stale list of packages. Stop it and
restart with a clean cache: `npx react-native start --reset-cache` on bare React
Native, or `npx expo start --clear` on Expo.

**I installed a UI library (video, gradient, ...) but the feature still does not appear.**
Two things to check. First, did you register it? Installing a library does not
wire it to the SDK on its own - you must also pass it to `registerComponents` at
startup. See [Register them at startup](#register-them-at-startup). Second,
libraries with native code need a full app rebuild, not just a JavaScript reload.
Stop the app and rebuild it. On iOS run `cd ios && pod install` first (bare React
Native) or `npx expo prebuild --clean` (Expo).

If you installed `react-native-reanimated` for animated backgrounds, you must
also add its Babel plugin as the **last** entry in `babel.config.js`, or the app
can silently fail to mount on Android. The plugin name depends on your Reanimated
version: for Reanimated 4 it is `react-native-worklets/plugin`; for Reanimated 3
it is `react-native-reanimated/plugin`. Rebuild after changing `babel.config.js`.

**A gradient or video looks wrong or is missing.**
The library that draws it is either not installed or not registered. Installing
alone is not enough - you must also pass it to `registerComponents` at startup.
See [Optional UI features](#optional-ui-features) and
[Register them at startup](#register-them-at-startup).

## Reference and advanced

- **Campaign JSON schema** - the full structure the SDK draws:
  [JSON_STRUCTURE_REFERENCE.md](https://github.com/CleverTap/clevertap-native-ui-kit/blob/main/docs/JSON_STRUCTURE_REFERENCE.md).
- **How it works internally** - architecture and the end-to-end render flow:
  [ARCHITECTURE.md](https://github.com/CleverTap/clevertap-native-ui-kit/blob/main/react-native/docs/ARCHITECTURE.md) and
  [HAPPY_FLOW.md](https://github.com/CleverTap/clevertap-native-ui-kit/blob/main/react-native/docs/HAPPY_FLOW.md).
- **How optional libraries reach the SDK** - the SDK never imports the optional
  peer libraries. The app imports each one and passes it to `registerComponents`
  at startup. The SDK reads them back from that registry
  (`src/optional/componentRegistry.ts`). A key that was never registered means
  the feature degrades gracefully. This keeps the SDK bundler-agnostic - it works
  on Metro of any version, on Expo, and on Re.Pack, with no `require` of a native
  library from inside the SDK.
- **Expo image preference** - when both `ExpoImage` and `FastImage` are
  registered, the SDK uses `ExpoImage`
  (`src/renderer/elements/ImageElement.tsx`). Since you choose which keys to
  register, register the one you installed.
- **Exported API** - `NativeDisplayBridge`, `NativeDisplayView`,
  `NativeDisplaySlotManager`, `NativeDisplaySlot`, `wireCleverTap`, `NDLogLevel`,
  and supporting types. See [`src/index.ts`](src/index.ts).

## License

MIT
