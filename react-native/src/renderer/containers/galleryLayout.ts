import type { Layout, Dimension } from '../../models/Layout';
import type { GalleryConfig } from '../../models/GalleryConfig';
import type { GalleryMode, SnapBehavior } from '../../models/enums';
import { resolveBoxDimensionsPx } from './boxDimensions';

/**
 * Pure gallery layout helpers (no React / react-native imports) so they can be
 * unit-tested in a plain node environment, like boxDimensions.ts.
 *
 * These encode the locked flow-mode mechanics from
 * `.claude/reference/GALLERY_CAROUSEL_GUIDE.md` (§4.1, §6).
 */

export interface CarouselContent {
  /** Carousel content width in px (inside the gallery's own padding). */
  width: number;
  /** Carousel content height in px (inside the gallery's own padding). */
  height: number;
  /**
   * `false` when the cross-axis extent is NOT author-bounded (no `aspectRatio`
   * and no `height` on the gallery root). A slide with no `height` then keeps
   * wrapping its content instead of filling the carousel height (guide §4.1, D1).
   */
  heightBounded: boolean;
}

/**
 * Resolve the carousel's content box (inside its own padding) in pixels.
 *
 * `aspectRatio` / fixed / percent on the gallery root are honoured exactly as a
 * BOX resolves its own size, so per-slide percent widths always have a definite
 * reference and never collapse (guide §6). This is the value provided to slides
 * via `ParentSizeContext`.
 */
export function resolveCarouselContent(
  layout: Layout,
  rootWidth: number,
  rootHeight: number,
  padH: number,
  padV: number,
): CarouselContent {
  const box = resolveBoxDimensionsPx(layout, rootWidth, rootHeight);
  const heightBounded =
    (layout.aspectRatio != null && layout.aspectRatio > 0) || layout.height != null;
  return {
    width: Math.max(0, box.width - padH),
    height: Math.max(0, box.height - padV),
    heightBounded,
  };
}

/**
 * Snap-to-viewport is enabled iff `snapBehavior ∈ {start, end}`. `none` and
 * `center` — including the model default `center` — mean continuous / no snap
 * (guide §4.1). Only the flow modes consult this; `snapping` has its own paging.
 */
export function isFlowSnapEnabled(
  mode: GalleryMode,
  snapBehavior: SnapBehavior | undefined,
  showIndicators = false,
): boolean {
  if (mode !== 'free_flow' && mode !== 'free_flow_grid') return false;
  // Indicators imply paged scroll: a fling snaps to items so each dot maps to a
  // slide. Indicator-less free_flow uses natural fling (unless start/end is set).
  // BE sends snapBehavior only with indicators, 'none' otherwise.
  return showIndicators || snapBehavior === 'start' || snapBehavior === 'end';
}

/**
 * Leading-edge (`start`) snap offsets (D2): one offset per slide, each the
 * cumulative sum of preceding slide main-axis extents + gaps.
 */
export function computeFlowSnapOffsets(
  slideMainExtents: number[],
  spacing: number,
): number[] {
  const offsets: number[] = [];
  let acc = 0;
  for (let i = 0; i < slideMainExtents.length; i++) {
    offsets.push(acc);
    acc += slideMainExtents[i]! + spacing;
  }
  return offsets;
}

/** `effectiveItemsPerView = columns ?? itemsPerView` (guide §3). */
export function effectiveItemsPerView(config: GalleryConfig | undefined): number {
  const v = config?.columns ?? config?.itemsPerView ?? 1;
  return v > 0 ? v : 1;
}

/**
 * The main-axis extent a free_flow slide's own `percent` / `match_parent` size
 * should resolve against (parity with native `slideMainAxisDp`, SDK-6499):
 *  - `match_parent` or `percent >= 100` → the FULL carousel extent, so a hero /
 *    edge-to-edge slide fills the viewport at rest with no spacing-sized strip.
 *  - `percent < 100` → the carousel extent LESS one inter-item gap, so e.g. two
 *    50% slides plus the gap between them fit the carousel exactly instead of
 *    overflowing by `spacing` (the gap is added back by the ItemSeparator).
 *  - anything else (dp/px/wrap/undeclared) → the gap-reserved extent; those
 *    slides size themselves and don't consume this reference anyway.
 */
export function slideMainRef(
  dim: Dimension | undefined,
  carouselMain: number,
  spacing: number,
): number {
  const fillsFull =
    dim != null &&
    (dim.special === 'match_parent' || (dim.unit === 'percent' && dim.value >= 100));
  return fillsFull ? carouselMain : Math.max(0, carouselMain - spacing);
}

/** Grid item main-axis size: `(contentMain − spacing×(n−1)) / n` (guide §2.3). */
export function gridItemMainSize(
  contentMain: number,
  spacing: number,
  n: number,
): number {
  const count = n > 0 ? n : 1;
  return (contentMain - spacing * (count - 1)) / count;
}
