import { slidesToImpress, activeIndexFor } from '../src/renderer/containers/galleryImpressions';

// FR8 settle logic: which slides to impress + which dot to highlight for a given
// set of viewable indices. Parity with native/Flutter _impressSettled + tail-group.
describe('slidesToImpress — FR8 settle + tail-group selection', () => {
  it('returns nothing when nothing is viewable', () => {
    expect(slidesToImpress([], 5)).toEqual([]);
  });

  it('full-page pager (one slide visible): impress that slide only', () => {
    expect(slidesToImpress([0], 5)).toEqual([0]);
    expect(slidesToImpress([2], 5)).toEqual([2]);
  });

  it('peek carousel mid-scroll: impress the focused (leading) slide only', () => {
    // slides 1,2 visible, not at the end -> only the leading (1) is impressed;
    // slide 2 is impressed later when it becomes leading.
    expect(slidesToImpress([1, 2], 5)).toEqual([1]);
  });

  it('at the physical end: impress the whole visible tail group', () => {
    // last slide (4) visible -> impress every trailing visible index, because
    // 3 and 4 can never become leading in a peek carousel.
    expect(slidesToImpress([3, 4], 5)).toEqual([3, 4]);
    expect(slidesToImpress([2, 3, 4], 5)).toEqual([2, 3, 4]);
  });

  it('single-slide gallery: slide 0 is both leading and the end', () => {
    expect(slidesToImpress([0], 1)).toEqual([0]);
  });
});

describe('activeIndexFor — dot/arrow highlight selection', () => {
  it('returns null when nothing is viewable', () => {
    expect(activeIndexFor([], 5)).toBeNull();
  });

  it('highlights the leading slide when not at the end', () => {
    expect(activeIndexFor([0], 5)).toBe(0);
    expect(activeIndexFor([1, 2], 5)).toBe(1);
  });

  it('pins to the last slide at the physical end so the final dot activates', () => {
    // leading is 3 but last (4) is visible -> pin to 4 (count-1).
    expect(activeIndexFor([3, 4], 5)).toBe(4);
  });

  it('does not pin when the leading item IS already the first/only visible at end', () => {
    // leading 0, last visible 0 == count-1 for a single-slide gallery: leading > 0
    // is false, so it stays 0 (no spurious pin).
    expect(activeIndexFor([0], 1)).toBe(0);
  });
});
