# Gallery / Carousel — Cross-Platform Parity

**Spec ID**: gallery-carousel-cross-platform
**Status**: Draft
**Last Updated**: 2026-12-07
**Behaviour source of truth**: [`.claude/reference/GALLERY_CAROUSEL_GUIDE.md`](../reference/GALLERY_CAROUSEL_GUIDE.md)

> This is an **implementation-tracking** spec. It does **not** restate behaviour — the guide above is
> canonical. This file enumerates the work items (→ Jira tickets), per-platform status, acceptance
> criteria, and open points. Update the guide first for any behaviour change, then this file.

---

## Status Checklist

- [x] Spec approved
- [ ] Dashboard contract locked (real JSON captured; `free_flow`-only confirmed; units resolved) — W0/SDK-6454, share-and-align step
- [x] Android implementation — `feat/SDK-6455-gallery-freeflow` (build + 113 tests)
- [x] iOS implementation — `feat/SDK-6457-gallery-ios` (build)
- [x] Flutter implementation — `feat/SDK-6458-gallery-flutter` (analyze + 286 tests)
- [x] React Native implementation — `feat/SDK-6459-gallery-rn` (tsc + gallery tests)
- [x] Duplicate-id validation (all platforms) — W6/SDK-6460 (collision-safe keys, all 4 PRs)
- [x] Cross-platform screenshot parity verified — W7/SDK-6461 (Android/iOS/Flutter PASS; one indicator divergence found + fixed + re-verified. **RN visual check pending** — `example` build blocked by a jitpack 401)
- [x] Sample app carousel demos — W8/SDK-6462 (identical `carousel_parity.json`, `parity-carousel-demo`)
- [x] Docs finalised

> PRs: #96 Android, #97 iOS, #98 Flutter, #99 RN (against develop); docs #95. Integration branch
> `feat/gallery-carousel-integration` is verification-only (not for merge). W7 fix: free_flow page
> indicator → leading-edge active dot (index 0) + centered even row, verified on 3 platforms.
> Outstanding: RN visual check (jitpack 401), W0 backend contract alignment (SDK-6454), human PR review/merge.

---

## Overview

The CleverTap dashboard carousel builder emits a single layout model: a horizontally-scrolling
carousel of slides, each with its **own `% width`** (of the carousel), a **gap**, filling the
**full carousel height**, inside an **`aspectRatio`** box, with carousel-level **arrows / dots /
autoscroll / loop** and a **scrolling** toggle (`continuous` | `snap to viewport`).

That model maps entirely to the SDK's **`free_flow`** mode (continuous = no snap; snap-to-viewport =
snap on). `snapping` (full-page) and `free_flow_grid` (uniform `itemsPerView`) are **not** emitted
by the dashboard and remain SDK-only modes for programmatic authors. **Therefore `free_flow` is the
critical path for dashboard parity across all four platforms.**

Today the four render targets diverge (see guide §7). The goal: all four render the dashboard
carousel identically, driven from the guide.

---

## Scope decisions (locked)

- **Dashboard → `free_flow` only.** All dashboard carousel cases (including full-width = slide
  width 100% + snap) are `free_flow`. Do **not** route the dashboard through `snapping`/`free_flow_grid`.
- **Keep `snapping` unchanged** (full-page pager). Add carousel chrome + optional snap-to-viewport to
  the **flow modes** (`free_flow`, and `free_flow_grid` for parity). Model fields already exist.
- **Resolved gallery box ⇒ percent children valid in every mode.** The gallery's `aspectRatio`
  resolves width *and* height up front; per-slide `% width` resolves against the known carousel
  width (never collapses). (D1 decided.)
- **No slide `height` ⇒ fill full carousel height** (never wrap to content). (D1 decided.)

---

## Work items (→ tickets)

Each **Wn** becomes a Jira ticket under the epic.

| ID | Work item | Platforms | Notes |
|----|-----------|-----------|-------|
| **W0** | **Dashboard contract lock-in** | — | Capture the real builder JSON for 2–3 carousels; confirm it only emits `free_flow` (no `snapping`/`itemsPerView`); resolve **D3** (px vs percent serialization for margins/gap/corner-radius). Sign off the guide + this spec. |
| **W1** | **Android — `free_flow` per-slide % width fix** | Android | **Blocker.** Compute child width from the resolved carousel width; stop using a fill-fraction against the LazyRow's unbounded main axis. (guide §6, §7 row 3) |
| **W2** | **Android — flow-mode chrome + full-height + snap-to-viewport** | Android | Render arrows/dots/autoscroll/loop in `free_flow`(+grid); default no-height slides to full height; add optional snap-to-viewport. |
| **W3** | **iOS — flow-mode chrome + full-height + snap-to-viewport** | iOS | Width already honoured; add arrows/dots/autoscroll/loop + full-height default + snap-to-viewport to flow modes. |
| **W4** | **Flutter — real per-mode rendering** | Flutter | Replace single-`PageView`-for-all-modes with distinct `snapping` / `free_flow` / `free_flow_grid` engines; then chrome + full-height + snap-to-viewport. Largest lift. |
| **W5** | **React Native — audit + `free_flow` parity** | RN | **Done (1.1.0, PR #99).** `free_flow` parity (width, full-height, chrome, snap) + per-slide impressions implemented; verified on-device (Android + iOS). |
| **W6** | **Validation — reject duplicate sibling ids** | All | Pre-render validation; Android currently hard-crashes, others corrupt state. |
| **W7** | **Cross-platform screenshot parity** | Testing | `/nd-screenshot-compare` across Android+iOS (Flutter/native/RN) for a canonical carousel set; sign-off gate. |
| **W8** | **Sample app carousel demos** | Samples | Add/refresh a dashboard-style carousel demo in each sample app. |

---

## Jira tracking

Epic **[SDK-5691](https://wizrocket.atlassian.net/browse/SDK-5691)** — Native Display templates - Banner Carousel & Image Carousel

| Work item | Ticket |
|---|---|
| W0 — Dashboard contract lock-in | [SDK-6454](https://wizrocket.atlassian.net/browse/SDK-6454) |
| W1 — Android free_flow % width fix | [SDK-6455](https://wizrocket.atlassian.net/browse/SDK-6455) |
| W2 — Android chrome + full-height + snap | [SDK-6456](https://wizrocket.atlassian.net/browse/SDK-6456) |
| W3 — iOS chrome + full-height + snap | [SDK-6457](https://wizrocket.atlassian.net/browse/SDK-6457) |
| W4 — Flutter per-mode rendering + above | [SDK-6458](https://wizrocket.atlassian.net/browse/SDK-6458) |
| W5 — React Native audit + parity | [SDK-6459](https://wizrocket.atlassian.net/browse/SDK-6459) |
| W6 — Duplicate-id validation | [SDK-6460](https://wizrocket.atlassian.net/browse/SDK-6460) |
| W7 — Cross-platform screenshot parity | [SDK-6461](https://wizrocket.atlassian.net/browse/SDK-6461) |
| W8 — Sample app carousel demos | [SDK-6462](https://wizrocket.atlassian.net/browse/SDK-6462) |

---

## Per-platform summary (from guide §7)

| Behaviour | Android | iOS | Flutter | RN |
|---|---|---|---|---|
| per-slide % width (free_flow) | ❌ fix (W1) | ✅ | ⚠️ (W4) | ❓ audit (W5) |
| full-height no-height slide | ❌ (W2) | ❌ (W3) | ❌ (W4) | ❓ (W5) |
| arrows/dots/autoscroll/loop on flow modes | ❌ (W2) | ❌ (W3) | ❌ (W4) | ❓ (W5) |
| snap-to-viewport on flow modes | ❌ (W2) | ❌ (W3) | ⚠️ (W4) | ❓ (W5) |
| distinct per-mode engines | ✅ | ✅ | ❌ (W4) | ❓ (W5) |
| duplicate-id safety | ❌ (W6) | ⚠️ (W6) | ⚠️ (W6) | ❓ (W6) |

---

## Open points (discuss before implementation)

- **D2 — snap-to-viewport alignment**: leading-edge (`start`) vs `center`. *Proposed: leading-edge.*
- **D3 — dashboard units**: how the builder serializes px fields (margins/gap/corner-radius) and
  whether `corner radius 8px` becomes `borderRadius {value:8, unit:percent}`. Resolve via W0 (real JSON).
- **RN agent**: no dedicated `react-native-sdk` agent in the roster; RN work (W5) runs via a
  general/Explore agent unless an RN agent is added.

---

## Acceptance criteria

1. A dashboard-style `free_flow` carousel (per-slide `% width`, gap, no slide height, arrows/dots/
   autoscroll/loop, snap-to-viewport) renders **visually identically** on Android, iOS, Flutter, RN.
2. Per-slide `% width` is honoured (no collapse) on all four; `40%+40%+40%` shows ~2.5 slides.
3. Slides with no `height` fill the full carousel height on all four.
4. Duplicate sibling ids are rejected gracefully (no crash) on all four.
5. `snapping` mode behaviour is unchanged.
6. `/nd-screenshot-compare` parity set signed off (W7).

---

## Out of scope

- Dashboard-driven `snapping` / `free_flow_grid` (not emitted by the builder).
- Vertical galleries beyond existing support.
- New `galleryConfig` fields not already in the model.
