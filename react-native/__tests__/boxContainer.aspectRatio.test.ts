import { resolveBoxDimensionsPx } from '../src/renderer/containers/boxDimensions';
import type { Dimension, Layout } from '../src/models/Layout';

const dp = (value: number): Dimension => ({ value, unit: 'dp' });
const pct = (value: number): Dimension => ({ value, unit: 'percent' });
const matchParent = (): Dimension => ({ value: 0, unit: 'dp', special: 'match_parent' });

const ROOT_W = 1000;
const ROOT_H = 800;

// The BOX computes its pixel size itself (to lay out absolute children). It must
// honor the same rule as the other SDKs (Android reference applySizing): when
// aspectRatio is set and NOT both width/height are fixed, the box resolves its
// WIDTH against the parent (honoring width.percent / match_parent) and derives
// height = resolvedWidth / aspectRatio, ignoring height.percent. The height-only
// case inverts. Skipped only when BOTH width and height are fixed (dp/sp/px).
describe('resolveBoxDimensionsPx — aspectRatio honors width% and derives height (parity)', () => {
  it('AR + percent width/height: width% honored, height = width/AR (percent height ignored)', () => {
    const layout: Layout = { width: pct(80), height: pct(60), aspectRatio: 2 };
    const r = resolveBoxDimensionsPx(layout, ROOT_W, ROOT_H);
    expect(r.width).toBeCloseTo(800); // 80% of 1000 — NOT full width
    expect(r.height).toBeCloseTo(800 / 2); // derived from resolved width
  });

  it('AR + match_parent width: full parent width, height derived', () => {
    const layout: Layout = { width: matchParent(), height: pct(50), aspectRatio: 2 };
    const r = resolveBoxDimensionsPx(layout, ROOT_W, ROOT_H);
    expect(r.width).toBe(ROOT_W);
    expect(r.height).toBeCloseTo(ROOT_W / 2);
  });

  it('AR + width absent: fills full parent width, height derived', () => {
    const layout: Layout = { height: pct(50), aspectRatio: 2 } as Layout;
    // width absent but height present => height-only inverse (honor height).
    const r = resolveBoxDimensionsPx(layout, ROOT_W, ROOT_H);
    expect(r.height).toBeCloseTo(400); // 50% of 800
    expect(r.width).toBeCloseTo(400 * 2); // derived from height
  });

  it('AR with only width fixed (dp, not both fixed): fixed width honored, height derived', () => {
    const layout: Layout = { width: dp(300), height: pct(50), aspectRatio: 2 };
    const r = resolveBoxDimensionsPx(layout, ROOT_W, ROOT_H);
    expect(r.width).toBe(300);
    expect(r.height).toBeCloseTo(150);
  });

  it('BOTH width & height fixed: AR skipped, fixed box wins', () => {
    const layout: Layout = { width: dp(300), height: dp(120), aspectRatio: 2 };
    const r = resolveBoxDimensionsPx(layout, ROOT_W, ROOT_H);
    expect(r.width).toBe(300);
    expect(r.height).toBe(120);
  });

  it('no aspectRatio: percent width/height resolve against the root', () => {
    const layout: Layout = { width: pct(80), height: pct(60) };
    const r = resolveBoxDimensionsPx(layout, ROOT_W, ROOT_H);
    expect(r.width).toBeCloseTo(800); // 80% of 1000
    expect(r.height).toBeCloseTo(480); // 60% of 800
  });

  // R9 (pixel path): fixed driving width + aspectRatio -> concrete 200x100,
  // independent of the root size. The plan's named example.
  it('R9 — {width:200dp, aspectRatio:2}: 200 x 100 regardless of root', () => {
    const r = resolveBoxDimensionsPx({ width: dp(200), aspectRatio: 2 }, ROOT_W, ROOT_H);
    expect(r.width).toBe(200);
    expect(r.height).toBeCloseTo(100);
  });

  // R10 (pixel path): percent driving width resolves against the parent, height
  // derived from the ratio.
  it('R10 — {width:40%, aspectRatio:1.5}: 40% of parent width, height derived', () => {
    const r = resolveBoxDimensionsPx({ width: pct(40), aspectRatio: 1.5 }, ROOT_W, ROOT_H);
    expect(r.width).toBeCloseTo(400); // 40% of 1000
    expect(r.height).toBeCloseTo(400 / 1.5);
  });
});
