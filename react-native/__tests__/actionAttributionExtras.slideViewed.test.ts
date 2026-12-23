import { slideViewedExtras, sanitizeExtras } from '../src/handler/ActionAttributionExtras';
import {
  KEY_ND_LIB_VERSION_NAME,
  KEY_ND_LIB_VERSION_CODE,
  NAME as ND_LIB_VERSION_NAME,
  CODE as ND_LIB_VERSION_CODE,
} from '../src/NativeDisplaySdkVersion';

// FR8 per-slide impression extras are IDENTITY-ONLY (FL-2): they say which slide
// was seen and nothing about any action/click. Parity with Flutter's
// ActionAttributionExtras.slideViewedExtras.
describe('slideViewedExtras — identity-only per-slide impression extras', () => {
  it('contains exactly wzrk_element_id and a NUMERIC wzrk_index', () => {
    const extras = slideViewedExtras('slide-2', 2);
    expect(extras).toEqual({ wzrk_element_id: 'slide-2', wzrk_index: 2 });
    expect(typeof extras.wzrk_index).toBe('number');
  });

  it('carries NO action/click attribution keys', () => {
    const extras = slideViewedExtras('slide-0', 0);
    const keys = Object.keys(extras);
    expect(keys).toEqual(['wzrk_element_id', 'wzrk_index']);
    expect(keys.some((k) => k.startsWith('action_'))).toBe(false);
  });

  it('keeps wzrk_index numeric even for index 0 (not dropped as falsy)', () => {
    const extras = slideViewedExtras('first', 0);
    expect(extras.wzrk_index).toBe(0);
    expect(typeof extras.wzrk_index).toBe('number');
  });

  it('is stamped with the ND SDK version via sanitizeExtras at the bridge boundary', () => {
    const out = sanitizeExtras(slideViewedExtras('slide-3', 3));
    expect(out.wzrk_element_id).toBe('slide-3');
    expect(out.wzrk_index).toBe(3);
    expect(typeof out.wzrk_index).toBe('number');
    expect(out[KEY_ND_LIB_VERSION_NAME]).toBe(ND_LIB_VERSION_NAME);
    expect(out[KEY_ND_LIB_VERSION_CODE]).toBe(ND_LIB_VERSION_CODE);
    // Still no action metadata after sanitizing.
    expect(Object.keys(out).some((k) => k.startsWith('action_'))).toBe(false);
  });

  it('version stamp matches the bumped 1.1.0 / 10100 constants', () => {
    expect(ND_LIB_VERSION_NAME).toBe('1.1.0');
    expect(ND_LIB_VERSION_CODE).toBe(10100);
  });
});
