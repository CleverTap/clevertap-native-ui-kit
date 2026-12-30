import {
  resolveCarouselContent,
  isFlowSnapEnabled,
  computeFlowSnapOffsets,
  effectiveItemsPerView,
  gridItemMainSize,
  slideMainRef,
} from '../src/renderer/containers/galleryLayout';
import { resolveBoxDimensionsPx } from '../src/renderer/containers/boxDimensions';
import type { Dimension, Layout } from '../src/models/Layout';
import type { GalleryConfig } from '../src/models/GalleryConfig';

const pct = (value: number): Dimension => ({ value, unit: 'percent' });
const dp = (value: number): Dimension => ({ value, unit: 'dp' });

const ROOT_W = 1000;
const ROOT_H = 800;

// ─── Carousel content box (the reference slides resolve against) ───────────────

describe('resolveCarouselContent — carousel content box', () => {
  it('aspectRatio root: full root width / derived height, minus padding; bounded', () => {
    // 16:9-ish carousel with 16px padding all around.
    const layout: Layout = { aspectRatio: 2, padding: { all: 16 } };
    const c = resolveCarouselContent(layout, ROOT_W, ROOT_H, 32, 32);
    expect(c.width).toBe(ROOT_W - 32); // 968
    expect(c.height).toBeCloseTo(ROOT_W / 2 - 32); // 468
    expect(c.heightBounded).toBe(true);
  });

  it('no aspectRatio and no height: cross-axis is NOT bounded (slides keep wrapping)', () => {
    const layout: Layout = { width: pct(100) };
    const c = resolveCarouselContent(layout, ROOT_W, ROOT_H, 0, 0);
    expect(c.heightBounded).toBe(false);
  });

  it('explicit height: bounded', () => {
    const layout: Layout = { height: dp(300) };
    const c = resolveCarouselContent(layout, ROOT_W, ROOT_H, 0, 0);
    expect(c.heightBounded).toBe(true);
  });
});

// ─── Per-slide percent width resolves against the carousel, not the app root ───

describe('per-slide % width resolves against the carousel content width (guide §6)', () => {
  // The carousel: aspectRatio 2, 16px padding -> content 968 x 468.
  const carouselLayout: Layout = { aspectRatio: 2, padding: { all: 16 } };
  const carousel = resolveCarouselContent(carouselLayout, ROOT_W, ROOT_H, 32, 32);

  it('a 40% slide is 40% of the carousel content width (NOT 40% of the root)', () => {
    const slide: Layout = { width: pct(40) };
    const box = resolveBoxDimensionsPx(slide, carousel.width, carousel.height);
    expect(box.width).toBeCloseTo(0.4 * 968); // 387.2 — against carousel, not root (400)
    expect(box.width).not.toBeCloseTo(0.4 * ROOT_W);
  });

  it('three 40% slides overflow the viewport -> horizontal scroll / peek', () => {
    const total = 3 * 0.4 * carousel.width + 2 * 8; // 3 slides + 2 gaps
    expect(total).toBeGreaterThan(carousel.width); // ~2.5 slides visible
  });

  it('full-height default: a slide with no height fills the carousel height', () => {
    const slide: Layout = { width: pct(40) }; // no height
    const box = resolveBoxDimensionsPx(slide, carousel.width, carousel.height);
    expect(box.height).toBeCloseTo(carousel.height); // 468, not wrapped
  });
});

// ─── Snap trigger (guide §4.1) ─────────────────────────────────────────────────

describe('isFlowSnapEnabled — snap iff snapBehavior ∈ {start, end}', () => {
  it('free_flow + start -> snap', () => {
    expect(isFlowSnapEnabled('free_flow', 'start')).toBe(true);
  });
  it('free_flow + end -> snap', () => {
    expect(isFlowSnapEnabled('free_flow', 'end')).toBe(true);
  });
  it('free_flow + center (model default) -> continuous', () => {
    expect(isFlowSnapEnabled('free_flow', 'center')).toBe(false);
  });
  it('free_flow + none -> continuous', () => {
    expect(isFlowSnapEnabled('free_flow', 'none')).toBe(false);
  });
  it('free_flow + undefined (default center) -> continuous', () => {
    expect(isFlowSnapEnabled('free_flow', undefined)).toBe(false);
  });
  it('free_flow_grid + start -> snap', () => {
    expect(isFlowSnapEnabled('free_flow_grid', 'start')).toBe(true);
  });
  it('snapping mode is never a flow snap (has its own paging)', () => {
    expect(isFlowSnapEnabled('snapping', 'start')).toBe(false);
  });
});

// ─── Leading-edge snap offsets ─────────────────────────────────────────────────

describe('computeFlowSnapOffsets — leading-edge offsets (D2)', () => {
  it('cumulative extent + gap per slide', () => {
    expect(computeFlowSnapOffsets([387.2, 387.2, 387.2], 8)).toEqual([0, 395.2, 790.4]);
  });
  it('variable widths', () => {
    expect(computeFlowSnapOffsets([100, 200, 50], 10)).toEqual([0, 110, 320]);
  });
  it('empty', () => {
    expect(computeFlowSnapOffsets([], 8)).toEqual([]);
  });
});

// ─── effectiveItemsPerView & grid math ─────────────────────────────────────────

describe('effectiveItemsPerView = columns ?? itemsPerView', () => {
  it('columns overrides itemsPerView', () => {
    expect(effectiveItemsPerView({ itemsPerView: 2.5, columns: 3 } as GalleryConfig)).toBe(3);
  });
  it('falls back to itemsPerView when no columns', () => {
    expect(effectiveItemsPerView({ itemsPerView: 2.5 } as GalleryConfig)).toBe(2.5);
  });
  it('defaults to 1', () => {
    expect(effectiveItemsPerView(undefined)).toBe(1);
    expect(effectiveItemsPerView({} as GalleryConfig)).toBe(1);
  });
});

describe('gridItemMainSize — (content − spacing×(n−1)) / n', () => {
  it('2 per view', () => {
    // (1000 − 8) / 2 = 496
    expect(gridItemMainSize(1000, 8, 2)).toBeCloseTo(496);
  });
  it('2.5 per view (fractional -> peek)', () => {
    // (1000 − 8×1.5) / 2.5 = 395.2
    expect(gridItemMainSize(1000, 8, 2.5)).toBeCloseTo(395.2);
  });
  it('guards n <= 0', () => {
    expect(gridItemMainSize(1000, 8, 0)).toBe(1000);
  });
});

// ─── slideMainRef — per-slide % reference (SDK-6499 parity) ────────────────────

describe('slideMainRef — per-slide percent reference', () => {
  const W = 1000;
  const SP = 8;

  it('100% fills the full carousel extent (no spacing strip)', () => {
    expect(slideMainRef(pct(100), W, SP)).toBe(1000);
  });

  it('>100% also resolves against the full extent (stays oversized)', () => {
    expect(slideMainRef(pct(120), W, SP)).toBe(1000);
  });

  it('match_parent fills the full carousel extent', () => {
    expect(slideMainRef({ value: 0, unit: 'dp', special: 'match_parent' }, W, SP)).toBe(1000);
  });

  it('<100% resolves against the gap-reserved extent (two 50% slides + gap fit exactly)', () => {
    // Returns the REFERENCE extent (carousel − one gap = 992), NOT the final slide
    // size: the slide's own 50% is applied downstream by resolveBoxDimensionsPx.
    // 50% of 992 = 496, and 496 + 496 + 8 gap = 1000 → two 50% slides fit exactly.
    expect(slideMainRef(pct(50), W, SP)).toBe(992);
  });

  it('undeclared / fixed / wrap dims use the gap-reserved extent', () => {
    expect(slideMainRef(undefined, W, SP)).toBe(992);
    expect(slideMainRef(dp(300), W, SP)).toBe(992);
    expect(slideMainRef({ value: 0, unit: 'dp', special: 'wrap_content' }, W, SP)).toBe(992);
  });

  it('never returns negative when spacing exceeds the extent', () => {
    expect(slideMainRef(pct(50), 4, 8)).toBe(0);
  });
});
