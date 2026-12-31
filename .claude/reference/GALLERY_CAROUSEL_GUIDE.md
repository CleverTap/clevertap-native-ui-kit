# Gallery / Carousel — Canonical Behaviour Guide

> **Source of truth for the GALLERY container across Android, iOS, and Flutter.**
> This file defines the *intended* behaviour all three platforms must converge to. Where a
> platform currently diverges, it is listed under **Current platform divergences** — those are
> bugs/gaps to fix, not the contract. When you change gallery behaviour, update this file first,
> then the platform implementations.

Android is the behavioural reference for everything here **except** the explicitly-noted
Android bugs (per-slide percent width, feature coverage) which must be fixed *toward* this spec.

---

## 1. What a gallery is

A gallery is a **container** (`containerType: "gallery"`) that lays its children out as a
scrollable carousel. Each direct child is one **slide**. Gallery-specific behaviour is driven by
the optional `galleryConfig` object; the container's own `layout` and `style` behave like any
other container (notably `aspectRatio` defines the carousel's box — see §6).

```json
{
  "type": "container",
  "id": "carousel",
  "containerType": "gallery",
  "layout": { "aspectRatio": 1.7778, "padding": { "all": 16 } },
  "style": { "background": { "type": "image", "url": "…" }, "borderRadius": { "value": 8, "unit": "percent" } },
  "galleryConfig": { "mode": "free_flow", "spacing": 8, "showIndicators": true },
  "children": [ /* slides */ ]
}
```

**Every slide must have a unique `id`.** Slides are keyed by `id` in the platform list/pager
primitives (Compose `LazyRow key`, SwiftUI `ForEach id: \.id`, Flutter `ValueKey`). Duplicate
ids crash on Android (LazyRow key assertion) and cause state-corruption/glitches on iOS &
Flutter. Validation should reject duplicate sibling ids.

---

## 2. The three modes

`galleryConfig.mode` selects one of three layout engines. They are genuinely different — a child's
own `width` means something different in each.

| Mode (JSON) | Enum | Slide width comes from | Scroll feel | Intended use |
|---|---|---|---|---|
| `snapping` | `SNAPPING` | **Forced to full page width** (viewport − peek). Child `width` ignored | One slide per viewport, snaps one at a time | Full-bleed hero carousels (programmatic) |
| `free_flow` | `FREE_FLOW` | **The slide's own `width`** (percent = % of carousel width) | Free horizontal scroll (optionally snap-to-viewport) | **Dashboard carousel** — per-slide widths with peek |
| `free_flow_grid` | `FREE_FLOW_GRID` | `(carouselWidth − totalSpacing) / itemsPerView` — all slides equal | Free horizontal scroll | Uniform grids (product tiles, posters) |

### 2.1 SNAPPING
- Each slide is pinned to the full page width (`viewport − peek.before − peek.after`); its own
  declared `width` is **ignored**. One slide = one snap stop.
- Peek of neighbours comes from `peek.before` / `peek.after` (fixed units), **not** from slide width.
- **Do not change this mode.** It is the full-page pager. New dashboard features are added to the
  flow modes instead (see §4).

### 2.2 FREE_FLOW
- Slides keep **their own `width`**. A `width` of `{value: 40, unit: percent}` must resolve to
  **40 % of the carousel content width** so narrower slides let neighbours peek
  (e.g. `40% + 40% + 40% + gaps` ⇒ ~2.5 slides visible, then horizontal scroll).
- Default scroll is continuous (free). An optional **snap-to-viewport** behaviour may be enabled
  (dashboard "snap to viewport" scrolling) — see §4 and Open Decision D2.
- This is the **target mode for the CleverTap dashboard carousel** (§5).

### 2.3 FREE_FLOW_GRID
- Item width is computed from `itemsPerView` (or `columns`): `(carouselWidth − spacing×(n−1)) / n`.
  Every slide is forced to that width; the slide's own `width` is ignored.
- The fractional part of `itemsPerView` (e.g. `2.5`) produces a half-item peek **once there are
  enough slides to peek** (3+ slides for a 2.5 view). With exactly 2 slides and 2.5/view, the
  spare half shows as centring padding, not a peek.

---

## 3. `galleryConfig` field reference

Actual model (Android is canonical): `mode, orientation, snapBehavior, peek{before,after},
itemsPerView, columns, spacing, showIndicators, indicatorStyle, autoScrollInterval,
infiniteScroll, showArrows, arrowStyle, initialPage`. `effectiveItemsPerView = columns ?? itemsPerView`.

| Field | Type / default | Meaning |
|---|---|---|
| `mode` | enum, `snapping` | layout engine (§2) |
| `orientation` | enum, `horizontal` | `horizontal` \| `vertical` |
| `spacing` | number, `8` | gap between slides |
| `snapBehavior` | enum, `center` | snap alignment: `none`/`start`/`center`/`end` |
| `peek` | `{before, after}`, `0/0` | SNAPPING neighbour reveal (fixed units) |
| `itemsPerView` | number, `1` | FREE_FLOW_GRID items visible (2.5 = 2 + half peek) |
| `columns` | int? | integer override of `itemsPerView` |
| `showArrows` | bool, `false` | prev/next arrows |
| `arrowStyle` | object? | arrow styling |
| `showIndicators` | bool, `false` | page dots |
| `indicatorStyle` | object? | dot styling + `position` |
| `autoScrollInterval` | ms, `0` | auto-advance interval (`0` = off) |
| `infiniteScroll` | bool, `false` | loop vs stop-at-end |
| `initialPage` | int, `0` | starting slide |

### 3.1 Which fields each mode honours — **target**

| Field | `snapping` | `free_flow` | `free_flow_grid` |
|---|---|---|---|
| per-slide `width` | ignored (full page) | **honoured (%)** | ignored (grid width) |
| `peek` | ✅ | — (peek via slide width) | — |
| `itemsPerView` / `columns` | — | — | ✅ |
| `spacing` | ✅ | ✅ | ✅ |
| `showArrows` | ✅ | ✅ *(to add)* | ✅ *(to add)* |
| `showIndicators` | ✅ | ✅ *(to add)* | ✅ *(to add)* |
| `autoScrollInterval` | ✅ | ✅ *(to add)* | ✅ *(to add)* |
| `infiniteScroll` (loop) | ✅ | ✅ *(to add)* | ✅ *(to add)* |
| snap-to-viewport | n/a (always snaps) | ✅ *(to add, optional)* | ✅ *(to add, optional)* |

*(to add)* = required by the dashboard contract but not yet implemented on all platforms (§7).

---

## 4. Key design decision: extend the flow modes, don't touch snapping

The dashboard carousel needs the **union** of what the SDK currently splits across modes:
per-slide `% width` (peek) **and** arrows + dots + autoscroll + loop. No single mode gives both today.

**Decision:** keep `snapping` exactly as-is (full-page pager). Add the carousel chrome
(`showArrows`, `showIndicators`, `autoScrollInterval`, `infiniteScroll`) **and** an optional
**snap-to-viewport** behaviour to **`free_flow`** (and `free_flow_grid`). The model fields already
exist; the flow renderers simply need to consume them.

This gives three distinct snap behaviours without overloading one mode:
- `snapping` → full-page pager (unchanged).
- `free_flow` + snap-to-viewport → per-slide % widths with peek, snaps per slide (**dashboard "snap to viewport"**).
- `free_flow` + no snap → continuous free scroll (**dashboard "continuous"**).

### 4.1 Flow-mode mechanics (locked with the Android reference, SDK-6455/6456)

iOS, Flutter, and RN must match these:

- **Snap trigger**: snap-to-viewport is enabled **iff `snapBehavior ∈ {start, end}`**. `none` and
  `center` — **including the model default `center`** — mean **continuous / no snap**. (A literal
  "any non-none = snap" would regress existing `free_flow` configs, since the model default is
  `center`.) Flow snap always uses **leading-edge (`start`)** alignment (D2), whichever non-continuous
  value is set. The gallery model default is NOT changed.
- **Dashboard emission**: the builder emits `snapBehavior: "start"` for **"snap to viewport"** and
  `none` (or omits it) for **"continuous"**.
- **Loop** (`infiniteScroll`): wrap-around on **arrows and autoscroll** only (advancing past the last
  slide returns to the first). It is **not** infinite duplicated content — a manual drag past the last
  slide still stops at the end. (True infinite drag would be a larger, separately-specced change.)
- **Full-height needs a bounded cross-axis**: the no-`height` → full-height rule (D1) applies only
  when the carousel cross-axis is bounded (the root's `aspectRatio` or a fixed height). A `free_flow`
  with an unbounded / `wrap_content` cross-axis (legacy tag/chip lists) keeps wrapping its content.
- **Programmatic per-slide `aspectRatio`**: a slide that sets its own `aspectRatio` derives height
  from its resolved (percent) box width and is **not** forced to full height. (Dashboard slides set
  only width, so they are unaffected.)

### 4.2 Cross-platform implementation notes (from W1–W5)

Behaviour-relevant truths observed while implementing all four platforms:

- **Flow snap is a post-fling settle-correction, not a native pager fling** — Android debounces
  `isScrollInProgress`, iOS debounces a per-slide offset `PreferenceKey` (iOS 15 has no scroll-end
  callback), RN uses `snapToOffsets`. Expect a small correction after the fling settles, not a
  Pager-style hard snap. This is intentional and consistent across platforms.
- **Percent resolves against the carousel *content* box** (inside padding, sized by the root
  `aspectRatio`). Flutter reaches this via `LayoutBuilder` after the gallery stopped self-applying
  style/padding (the renderer applies it once — a latent double-padding path was removed). RN reaches
  it by providing that box through `ParentSizeContext` (free_flow only); snapping/grid force slide
  size via the item wrapper and get no provider.
- **`free_flow_grid` + snap + fractional `itemsPerView`**: leading-edge (`start`) snap can drop the
  fractional peek inset at rest. The dashboard path is `free_flow` (inset 0), so this is an
  edge case for programmatic grid+snap only.
- **Loop is wrap-around** on arrows/autoscroll on every platform; a manual drag past the last slide
  still stops at the end (no infinite duplicated content).
- **Page indicator (from the W7 parity gate)**: the active dot tracks the **leading (first-visible)
  slide** — index 0 at rest for a left-aligned peek carousel — **NOT** the viewport-center slide. In a
  peek carousel the geometric center is the 2nd slide, which is not the "current" one (this was an
  Android off-by-one: the flow renderer reused the snapping `currentPageByViewportCenter`). The dot
  row is **evenly spaced and horizontally centered** (bottom-center per `IndicatorStyle.position`
  default) — iOS/Flutter initially left-anchored it with uneven spacing; the centered, even row is
  canonical.
- **Per-slide impressions (FR8)** — beyond the one unit-level `Notification Viewed`, a gallery fires a
  per-slide `Notification Viewed` as each slide settles (first slide on display, then each after a
  swipe/snap/autoscroll/arrow), attributed identity-only with `wzrk_element_id` + numeric `wzrk_index`,
  deduped per `(unitId, index)` per impression and reset on unit exit/re-entry. Android uses a
  `ViewedSlidesTracker`, iOS a process-level set + `pushSlideViewedEvent`; **RN** reports it through the
  host SDK's `pushDisplayUnitElementViewedEventForID` (requires `clevertap-react-native` 5.0.0+;
  graceful no-op below that), deduped via an inline Set on `NativeDisplayBridge`, fired from
  `GalleryContainer`'s `onViewableItemsChanged` with a tail-group at the physical end (parity with
  Flutter `_impressSettled`). RN surfaces each to the host via the `onNotificationSlideViewed(unitId,
  elementId, index, extras)` listener callback. Additive — the unit-level viewed still fires once.
- **Indicator dot strip row/column follows the indicator POSITION, not the scroll axis
  (SDK-6498)**: `left` / `right` → a vertical column; the default / `top` / `bottom` → a horizontal
  row — regardless of `orientation`. A VERTICAL carousel with the default indicator position shows a
  bottom-center horizontal row of dots, not a column over the content. Android:
  `asRow = position != LEFT && position != RIGHT`. Flutter drives this from
  `_indicatorIsColumn(style.position)` (not `_isVertical`); earlier it keyed off the scroll axis and
  rendered a column over vertical carousels.
- **Reset scroll + impressions on config change, keyed by slide keys (SDK-6497)**: when a NEW unit
  composes at the same slot, scroll resets to the initial slide and per-slide impressions re-arm; the
  SAME unit recomposing (identical slide ids, e.g. rotation) PRESERVES position. The reset key is
  `(node.id, ordered slide/child ids, initialPage)`. Android gets this from a `rememberSaveable`
  `LazyListState` keyed on those inputs (`rememberGalleryListState`); iOS resets per unit; Flutter
  reuses the gallery `State` across the swap via `didUpdateWidget`, so both engines compare the key
  (`_galleryIdentityChanged`) and reset explicitly (`_resetToInitial` for flow; `PageController`
  recreated at `initialPage` for snapping). Identical keys must never reset — don't regress
  keep-position-on-same-unit.
- **Lazy / unbounded-host sizing — pin the root width up front (SDK-6458 follow-up)**: a root
  `free_flow` gallery hosted in a lazy / unbounded-height viewport (bounded width, UNBOUNDED height)
  with no injected parent size can reach the gallery's inner measure with a 0 / unbounded main-axis
  width, turning off per-slide percent resolution so `40%` slides render full-width. Flutter matches
  Android with two rules: (a) the root **width falls back to the screen width** when the parent width
  is unknown (`_resolveRootWidth`; Android never needs this because `BoxWithConstraints` in the
  vertical-list sample always gives a bounded width, but Flutter hosts can propose unbounded width),
  and (b) for an `aspectRatio` root, **pin the resolved width with a `SizedBox` before** deriving
  height — never rely on the `AspectRatio` widget to bound an unbounded width — mirroring Android's
  `fillMaxWidth(f).aspectRatio(r)` (width first, ratio derives height).

---

## 5. CleverTap dashboard carousel contract

The dashboard builder emits a carousel at two levels. This is the real-world payload the SDKs must
render correctly (dashboard emits `percent` + `aspectRatio` for dimensions; see unit note in §8).

### 5.1 Outer "Carousel config" → the gallery root

| Dashboard control | JSON target |
|---|---|
| Div ID | placement / `slot_id` |
| Aspect ratio (e.g. 16:9 preset) | `root.layout.aspectRatio` |
| Number of slides | `root.children.length` |
| Background fill (color / image) | `root.style.background` |
| Margins | `root.layout.padding` |
| Gap | `galleryConfig.spacing` |
| Corner radius / Border | `root.style.borderRadius` / `borderWidth`+`borderColor` |
| **Scrolling: continuous \| snap to viewport** | `free_flow` + snap-to-viewport off / on (§4) |
| Nav arrows | `galleryConfig.showArrows` |
| Dots | `galleryConfig.showIndicators` |
| Autoscroll | `galleryConfig.autoScrollInterval` |
| **Loop \| stop at end** | `galleryConfig.infiniteScroll` |

Arrows / dots / autoscroll / loop are **carousel-level** (track the whole carousel), not per-slide.

### 5.2 Per-slide → each child `box`

| Dashboard control | JSON target |
|---|---|
| **Slide width (%)** | `child.layout.width` `{unit: percent}` — **% of the carousel width** |
| Background fill | `child.style.background` |
| Corner radius / Border | `child.style.*` |
| On Tap | `child.actions.onClick` |
| *(no height control)* | slides with no `height` **fill the full carousel height** — never wrapped (§6) |

The dashboard exposes **only width** per slide. Slide height is implicit: full carousel height.

---

## 6. Slide width & height resolution

**The gallery container has a resolved, bounded box.** Its `aspectRatio` (or explicit width/height)
fixes the carousel's width *and* height before children are laid out. Slides therefore always have a
known reference box to size against — this is what makes percent-based children valid in **every**
mode, including `free_flow` and `free_flow_grid`.

- **Width — percent resolves against the carousel content width in ALL modes.** A slide's
  `width.percent` = `carouselContentWidth × percent / 100` (content width = root width inside
  padding). Because the container width is resolved up front, this is a definite value — it must
  **not** collapse to zero. The Android `free_flow` collapse is a bug (it applies a fill-fraction
  against the LazyRow's *unbounded* main axis); the fix is to compute the child width explicitly
  from the known carousel width, not via `fillMaxWidth(fraction)` in a scrollable row.
- **Height — a slide with no `height` fills the full carousel height. Do NOT wrap to content.**
  Since the container height is resolved (via `aspectRatio` on the root), a child without an
  explicit `height` occupies the full carousel cross-axis extent. Only wrap/size to content when
  the child declares its own `height`. (This is the decided default — see D1.)
- **`aspectRatio` precedence**: when set on a node, it uses full available parent width and derives
  height = width ÷ ratio, overriding `width.percent`/`height.percent` (consistent with the global
  aspectRatio rule). On the gallery root this defines the carousel box.

---

## 7. Current platform divergences (fix toward §2–§6)

Established by code audit + on-device verification (Android). These are the gaps to close.

| # | Behaviour | Android | iOS | Flutter |
|---|---|---|---|---|
| 1 | 3 modes with distinct engines | ✅ | ✅ | ❌ **single `PageView` for all modes** (no mode branching) |
| 2 | `snapping` forces full-page width | ✅ | ✅ | ⚠️ `viewportFraction = 1/itemsPerView` |
| 3 | per-slide `% width` resolves vs carousel width (all modes) | ❌ **collapses to ~0** (fill-fraction against unbounded LazyRow main axis) | ✅ (resolves vs `parentSize.width`) | ⚠️ via PageView, not a flow list |
| 4 | `free_flow_grid` width = `(w−spacing)/itemsPerView` | ✅ | ✅ | ❌ not implemented |
| 5 | slide with no `height` fills carousel height (never wraps) | ❌ wraps content | ❌ wraps content | ❌ n/a |
| 6 | arrows/dots/autoscroll/loop on flow modes | ❌ snapping-only | ❌ snapping-only | ❌ none (no arrows/peek at all) |
| 7 | snap-to-viewport option on flow modes | ❌ | ❌ | ⚠️ always snaps (PageView) |
| 8 | `animation.type` strict (`instant` invalid) | ✅ throws | ✅ throws | ⚠️ lenient → silent `none` |
| 9 | duplicate slide ids rejected/safe | ❌ hard crash | ⚠️ state corruption | ⚠️ tolerated (index key in loop mode) |

**Required fixes, in priority order:**
1. **Android** — resolve per-slide `% width` against the (aspectRatio-resolved) carousel width in `free_flow`/`free_flow_grid` (row #3). Compute child width explicitly from the known carousel width; do not use a fill-fraction against the scrollable row's unbounded axis. Without this the dashboard carousel cannot render.
2. **All** — add arrows/dots/autoscroll/loop to `free_flow` (+ `free_flow_grid`) (row #6); fields already in the model.
3. **All** — a slide with no `height` fills the full carousel height; only wrap/size to content when the child declares its own `height` (row #5, D1 — **decided**).
4. **All** — add optional snap-to-viewport to the flow modes (row #7, Decision D2).
5. **Flutter** — implement real per-mode rendering (rows #1, #4); it currently funnels every mode through one `PageView`.
6. **Validation** — reject duplicate sibling ids before render (row #9).

---

## 8. Decisions

- **D1 — Full-height slides. ✅ DECIDED.** The gallery container's box is resolved (via
  `aspectRatio`), so a slide with **no `height` fills the full carousel height** — it is never
  wrapped to content. Content-sizing applies only when the child declares its own `height`. This
  also means percent children are valid in every mode (the container width/height are both known).
- **D2 — Snap-to-viewport alignment. ✅ DECIDED.** Leading-edge (`start`) align — each slide snaps
  so its leading edge aligns to the carousel's content start. (Most natural for peek carousels.)
- **Contract ownership. ✅ DECIDED.** The `galleryConfig` keys defined in this guide are
  **SDK-authoritative**. We build to them now; the backend/dashboard aligns to these keys (or we
  rename at the end). So capturing the exact dashboard JSON (W0) **does not block implementation** —
  it is a share-and-align step, not a prerequisite.

### Still open

- **D3 — Units.** The dashboard UI shows `px` for margins/gap/corner-radius but is documented to
  emit only `percent` + `aspectRatio`. Confirm how these serialize (raw number vs percent) and
  reconcile `corner radius 8px` vs the observed `borderRadius {value: 8, unit: percent}`. Low risk:
  the SDK already supports all units; this only affects what the dashboard emits.

---

## 9. Validation rules (summary)

- `containerType: "gallery"` requires `children`; `galleryConfig` optional (defaults apply).
- Sibling slide `id`s must be unique.
- `animation.type` values are `none, fade_in, slide_in_left/right/top/bottom, scale_in,
  fade_scale_in, fade_slide_in`. An **invalid** value (e.g. `instant`) no longer fails the
  parse — all platforms fall back to `none` + a warning (and invalid `easing` → `linear`).
  Full contract → `ANIMATION_GUIDE.md`.
- `aspectRatio` resolves a node's box **width-first**: `width%` is **honoured** (resolved vs the
  parent; `100%` → full available width), then `height = resolvedWidth / aspectRatio`; any
  explicit `height%` is ignored. On the gallery root this defines the carousel box. Full rule →
  `CLAUDE_CODE_REFERENCE_ACTUAL.md` (aspectRatio Sizing Resolution Priority).
