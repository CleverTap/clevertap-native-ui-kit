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
| *(no height control)* | slides are expected to **fill the full carousel height** (§6, Decision D1) |

The dashboard exposes **only width** per slide. Slide height is implicit: full carousel height.

---

## 6. Slide width & height resolution

- **Width** (free_flow): a slide's `width.percent` resolves against the **carousel content width**
  (inside padding). This is a definite, bounded width — it must **not** collapse to zero.
- **Height**: the dashboard provides no slide height, yet intends full carousel height. Slides
  therefore fill the gallery's cross-axis extent **by default** (Decision D1). The gallery's own
  height is set by its `aspectRatio` on the root (full-width ÷ ratio).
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
| 3 | `free_flow` honours per-slide `% width` | ❌ **collapses to ~0** (unbounded main-axis `fillMaxWidth(frac)`→0) | ✅ (resolves vs `parentSize.width`) | ⚠️ via PageView, not a flow list |
| 4 | `free_flow_grid` width = `(w−spacing)/itemsPerView` | ✅ | ✅ | ❌ not implemented |
| 5 | flow-mode slide height fills carousel by default | ❌ wraps content unless explicit height | ❌ wraps unless explicit height | ❌ n/a |
| 6 | arrows/dots/autoscroll/loop on flow modes | ❌ snapping-only | ❌ snapping-only | ❌ none (no arrows/peek at all) |
| 7 | snap-to-viewport option on flow modes | ❌ | ❌ | ⚠️ always snaps (PageView) |
| 8 | `animation.type` strict (`instant` invalid) | ✅ throws | ✅ throws | ⚠️ lenient → silent `none` |
| 9 | duplicate slide ids rejected/safe | ❌ hard crash | ⚠️ state corruption | ⚠️ tolerated (index key in loop mode) |

**Required fixes, in priority order:**
1. **Android** — `free_flow` must resolve per-slide `% width` against carousel width (row #3). Without this the dashboard carousel cannot render.
2. **All** — add arrows/dots/autoscroll/loop to `free_flow` (+ `free_flow_grid`) (row #6); fields already in the model.
3. **All** — flow-mode slides default to full carousel height (row #5, Decision D1).
4. **All** — add optional snap-to-viewport to the flow modes (row #7, Decision D2).
5. **Flutter** — implement real per-mode rendering (rows #1, #4); it currently funnels every mode through one `PageView`.
6. **Validation** — reject duplicate sibling ids before render (row #9).

---

## 8. Open decisions (resolve before implementation)

- **D1 — Full-height slides.** The dashboard emits no slide height but intends full carousel
  height. **Proposed:** SDK defaults flow-mode slides to the full cross-axis extent, so dashboard
  payloads render correctly without an explicit `height`. *(Alternative: FE always emits
  `height: 100%`.)*
- **D2 — Snap-to-viewport alignment.** Which edge a slide snaps to. **Proposed:** leading-edge
  (`start`) align — most natural for peek carousels. *(Alternative: `center`.)*
- **D3 — Units.** The dashboard UI shows `px` for margins/gap/corner-radius but is documented to
  emit only `percent` + `aspectRatio`. Confirm how these serialize (raw number vs percent) and
  reconcile `corner radius 8px` vs the observed `borderRadius {value: 8, unit: percent}`.

---

## 9. Validation rules (summary)

- `containerType: "gallery"` requires `children`; `galleryConfig` optional (defaults apply).
- Sibling slide `id`s must be unique.
- `animation.type` is a strict enum (`none, fade_in, slide_in_left/right/top/bottom, scale_in,
  fade_scale_in, fade_slide_in`) — `instant` is **not** valid. Android/iOS reject it; Flutter
  silently defaults to `none` (align to strict or document the leniency).
- `aspectRatio` on the gallery root overrides `width/height` percent (defines the carousel box).
