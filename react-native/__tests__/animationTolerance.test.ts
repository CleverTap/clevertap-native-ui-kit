import { parseNativeDisplayConfig } from '../src/bridge/configDeserializer';
import { NDLogger } from '../src/internal/NDLogger';
import type { Animation } from '../src/models/Animation';

// Cross-platform parity: the backend may send an unknown/invalid animation enum
// value (e.g. "instant"). The renderer must degrade gracefully with a warning
// instead of throwing or mis-handling it, matching Android/iOS/Flutter:
//   - invalid type   -> 'none'   + warn
//   - invalid easing -> 'linear' + warn
//   - absent easing  -> default 'ease_out' is applied by the renderer (left
//                       undefined here, no warn)
//   - valid values pass through unchanged, no warn.

function parseNodeAnimation(animation: Record<string, unknown>): Animation | undefined {
  const config = parseNativeDisplayConfig({
    root: {
      type: 'container',
      id: 'root',
      containerType: 'vertical',
      children: [],
      animation,
    },
  });
  return config.root?.animation;
}

describe('animation enum tolerance (React Native parity)', () => {
  let warnSpy: jest.SpyInstance;

  beforeEach(() => {
    warnSpy = jest.spyOn(NDLogger, 'w').mockImplementation(() => {});
  });

  afterEach(() => {
    warnSpy.mockRestore();
  });

  test('invalid animation type "instant" falls back to none + warns', () => {
    const anim = parseNodeAnimation({ type: 'instant' });
    expect(anim?.type).toBe('none');
    expect(warnSpy).toHaveBeenCalledTimes(1);
    expect(String(warnSpy.mock.calls[0][1])).toContain('instant');
  });

  test('invalid easing value "whoosh" falls back to linear + warns', () => {
    const anim = parseNodeAnimation({ type: 'fade_in', easing: 'whoosh' });
    expect(anim?.type).toBe('fade_in');
    expect(anim?.easing).toBe('linear');
    expect(warnSpy).toHaveBeenCalledTimes(1);
    expect(String(warnSpy.mock.calls[0][1])).toContain('whoosh');
  });

  test('absent easing is left undefined so the renderer applies its ease_out default (no warn)', () => {
    const anim = parseNodeAnimation({ type: 'fade_in' });
    expect(anim?.type).toBe('fade_in');
    expect(anim?.easing).toBeUndefined();
    expect(warnSpy).not.toHaveBeenCalled();
  });

  test('valid type and easing pass through unchanged (no warn)', () => {
    const anim = parseNodeAnimation({
      type: 'slide_in_bottom',
      easing: 'ease_in_out',
      duration: 400,
      delay: 50,
    });
    expect(anim?.type).toBe('slide_in_bottom');
    expect(anim?.easing).toBe('ease_in_out');
    expect(anim?.duration).toBe(400);
    expect(anim?.delay).toBe(50);
    expect(warnSpy).not.toHaveBeenCalled();
  });

  test('all declared animation types and easings round-trip without warning', () => {
    const types = [
      'none', 'fade_in', 'slide_in_left', 'slide_in_right', 'slide_in_top',
      'slide_in_bottom', 'scale_in', 'fade_scale_in', 'fade_slide_in',
    ];
    const easings = [
      'linear', 'ease_in', 'ease_out', 'ease_in_out', 'ease_in_back', 'ease_out_back',
    ];
    for (const type of types) {
      for (const easing of easings) {
        const anim = parseNodeAnimation({ type, easing });
        expect(anim?.type).toBe(type);
        expect(anim?.easing).toBe(easing);
      }
    }
    expect(warnSpy).not.toHaveBeenCalled();
  });

  test('both invalid type and invalid easing warn independently', () => {
    const anim = parseNodeAnimation({ type: 'instant', easing: 'whoosh' });
    expect(anim?.type).toBe('none');
    expect(anim?.easing).toBe('linear');
    expect(warnSpy).toHaveBeenCalledTimes(2);
  });

  test('absent type defaults to none without warning', () => {
    const anim = parseNodeAnimation({ easing: 'linear' });
    expect(anim?.type).toBe('none');
    expect(anim?.easing).toBe('linear');
    expect(warnSpy).not.toHaveBeenCalled();
  });
});
