import { resolveLayoutStyle } from '../src/renderer/layoutModifier';
import type { Dimension, Layout } from '../src/models/Layout';

// Helpers to build dimensions concisely.
const px = (value: number): Dimension => ({ value, unit: 'dp' });
const pct = (value: number): Dimension => ({ value, unit: 'percent' });
const matchParent = (): Dimension => ({ value: 0, unit: 'dp', special: 'match_parent' });

// Cross-platform rule (Android reference applySizing / resolveSizingPlan, iOS,
// Flutter): when a node has aspectRatio (> 0) AND width/height are NOT both fixed,
// the node resolves its WIDTH against the parent (honoring width percent /
// match_parent) and derives height = resolvedWidth / aspectRatio — any explicit
// height.percent is IGNORED (the height style is omitted so Yoga derives it).
// The height-only case inverts (honor height, derive width). aspectRatio is
// skipped ONLY when BOTH width AND height are fixed (dp/sp/px) simultaneously.
describe('resolveLayoutStyle — aspectRatio honors width% and derives height (parity)', () => {
  it('AR + percent width/height: width% honored, height omitted (derived), percent height ignored', () => {
    const layout: Layout = { width: pct(69), height: pct(38), aspectRatio: 1.3333 };
    const s = resolveLayoutStyle(layout, 800);
    // Dashboard contract: width = parentWidth × 69%, height = that / 1.3333.
    expect(s.width).toBe('69%');
    expect(s.aspectRatio).toBe(1.3333);
    // height is left to Yoga (= width / aspectRatio); must NOT be the percent value.
    expect(s.height).toBeUndefined();
  });

  it('AR + match_parent width: width 100% honored, height derived', () => {
    const layout: Layout = { width: matchParent(), height: pct(38), aspectRatio: 1.5 };
    const s = resolveLayoutStyle(layout, 800);
    expect(s.width).toBe('100%');
    expect(s.aspectRatio).toBe(1.5);
    expect(s.height).toBeUndefined();
  });

  it('AR with only width fixed (dp, not both fixed): fixed width honored, height derived', () => {
    const layout: Layout = { width: px(200), height: pct(50), aspectRatio: 1.5 };
    const s = resolveLayoutStyle(layout, 800);
    expect(s.width).toBe(200);
    expect(s.aspectRatio).toBe(1.5);
    expect(s.height).toBeUndefined();
  });

  it('AR height-only inverse (width absent, height present): height honored, width derived', () => {
    const layout: Layout = { height: pct(40), aspectRatio: 2 };
    const s = resolveLayoutStyle(layout, 800);
    expect(s.height).toBe('40%');
    expect(s.aspectRatio).toBe(2);
    // width is left to Yoga (= height * aspectRatio).
    expect(s.width).toBeUndefined();
  });

  it('BOTH width & height fixed: AR is skipped, the fixed box wins', () => {
    const layout: Layout = { width: px(200), height: px(120), aspectRatio: 1.7778 };
    const s = resolveLayoutStyle(layout, 800);
    expect(s.width).toBe(200);
    expect(s.height).toBe(120);
    expect(s.aspectRatio).toBeUndefined();
  });

  it('AR <= 0 is treated as inactive: width/height pass through', () => {
    const layout: Layout = { width: pct(50), height: pct(30), aspectRatio: 0 };
    const s = resolveLayoutStyle(layout, 800);
    expect(s.width).toBe('50%');
    expect(s.height).toBe('30%');
    expect(s.aspectRatio).toBeUndefined();
  });

  it('no aspectRatio: percent width/height pass through unchanged', () => {
    const layout: Layout = { width: pct(50), height: pct(30) };
    const s = resolveLayoutStyle(layout, 800);
    expect(s.width).toBe('50%');
    expect(s.height).toBe('30%');
    expect(s.aspectRatio).toBeUndefined();
  });

  // R9: a fixed driving width with aspectRatio emits the CONCRETE value (not
  // '100%'), so Yoga derives height = 200 / 2 = 100 -> a 200x100 box.
  it('R9 — {width:200dp, aspectRatio:2}: concrete width 200, aspectRatio 2 (height derived 100)', () => {
    const s = resolveLayoutStyle({ width: px(200), aspectRatio: 2 }, 800);
    expect(s.width).toBe(200);
    expect(s.aspectRatio).toBe(2);
    expect(s.height).toBeUndefined(); // Yoga derives 200/2 = 100
    // Explicit width must not be squeezed by siblings in a row.
    expect(s.flexShrink).toBe(0);
  });

  // R10: a percent driving width in a HorizontalContainer child emits `${value}%`
  // (not a hard-coded '100%'), so a 40% slide stays 40% of its row.
  it('R10 — {width:40%, aspectRatio:1.5}: emits "40%" (not "100%")', () => {
    const s = resolveLayoutStyle({ width: pct(40), aspectRatio: 1.5 }, 800);
    expect(s.width).toBe('40%');
    expect(s.aspectRatio).toBe(1.5);
    expect(s.height).toBeUndefined();
  });
});
