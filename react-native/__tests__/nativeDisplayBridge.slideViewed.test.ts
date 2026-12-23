import { NativeDisplayBridge } from '../src/bridge/NativeDisplayBridge';

// FR8 bridge contract: per-slide dedup keyed `${unitId}#${index}`, reset paths,
// and graceful degradation when the host SDK lacks the element-viewed method.
function makeFakeCt(withElementViewed = true): Record<string, jest.Mock> {
  const ct: Record<string, jest.Mock> = {
    addListener: jest.fn(),
    pushDisplayUnitViewedEventForID: jest.fn(),
    pushDisplayUnitClickedEventForID: jest.fn(),
  };
  if (withElementViewed) {
    ct.pushDisplayUnitElementViewedEventForID = jest.fn();
  }
  return ct;
}

describe('NativeDisplayBridge.pushElementViewedEvent — per-slide FR8 dedup', () => {
  const bridge = NativeDisplayBridge.shared;

  beforeEach(() => {
    bridge.resetViewedTracker(); // clears both unit + slide dedup sets
  });

  it('forwards the element-viewed event with sanitized identity extras', () => {
    const ct = makeFakeCt();
    bridge.bind(ct);

    const fired = bridge.pushElementViewedEvent('unit-1', 'slide-1', 1);

    expect(fired).toBe(true);
    expect(ct.pushDisplayUnitElementViewedEventForID).toHaveBeenCalledTimes(1);
    const [unitId, props] = ct.pushDisplayUnitElementViewedEventForID.mock.calls[0]!;
    expect(unitId).toBe('unit-1');
    expect(props.wzrk_element_id).toBe('slide-1');
    expect(props.wzrk_index).toBe(1);
    expect(typeof props.wzrk_index).toBe('number');
    expect(props.nd_lib_v_name).toBe('1.1.0');
    expect(props.nd_lib_v_code).toBe(10100);
    // identity-only: no action attribution leaks into a slide impression.
    expect(Object.keys(props).some((k) => k.startsWith('action_'))).toBe(false);
  });

  it('dedups a repeat impression of the same (unit, index)', () => {
    const ct = makeFakeCt();
    bridge.bind(ct);

    expect(bridge.pushElementViewedEvent('unit-1', 'slide-0', 0)).toBe(true);
    expect(bridge.pushElementViewedEvent('unit-1', 'slide-0', 0)).toBe(false);
    expect(bridge.pushElementViewedEvent('unit-1', 'slide-0', 0)).toBe(false);

    expect(ct.pushDisplayUnitElementViewedEventForID).toHaveBeenCalledTimes(1);
  });

  it('tracks each slide index independently within a unit', () => {
    const ct = makeFakeCt();
    bridge.bind(ct);

    expect(bridge.pushElementViewedEvent('unit-1', 'a', 0)).toBe(true);
    expect(bridge.pushElementViewedEvent('unit-1', 'b', 1)).toBe(true);
    expect(bridge.pushElementViewedEvent('unit-1', 'c', 2)).toBe(true);
    // repeats are suppressed
    expect(bridge.pushElementViewedEvent('unit-1', 'b', 1)).toBe(false);

    expect(ct.pushDisplayUnitElementViewedEventForID).toHaveBeenCalledTimes(3);
  });

  it('the same index in a different unit is a separate impression', () => {
    const ct = makeFakeCt();
    bridge.bind(ct);

    expect(bridge.pushElementViewedEvent('unit-1', 'x', 0)).toBe(true);
    expect(bridge.pushElementViewedEvent('unit-2', 'x', 0)).toBe(true);

    expect(ct.pushDisplayUnitElementViewedEventForID).toHaveBeenCalledTimes(2);
  });

  it('resetSlideViewed(unitId) lets that unit re-impress, without touching others', () => {
    const ct = makeFakeCt();
    bridge.bind(ct);

    bridge.pushElementViewedEvent('unit-1', 'a', 0);
    bridge.pushElementViewedEvent('unit-2', 'a', 0);

    bridge.resetSlideViewed('unit-1');

    // unit-1 can fire again; unit-2 is still deduped.
    expect(bridge.pushElementViewedEvent('unit-1', 'a', 0)).toBe(true);
    expect(bridge.pushElementViewedEvent('unit-2', 'a', 0)).toBe(false);
  });

  it('releaseViewedUnit(unitId) also clears that unit’s slide impressions', () => {
    const ct = makeFakeCt();
    bridge.bind(ct);

    bridge.pushElementViewedEvent('unit-1', 'a', 0);
    bridge.releaseViewedUnit('unit-1');

    expect(bridge.pushElementViewedEvent('unit-1', 'a', 0)).toBe(true);
  });

  it('resetViewedTracker() clears all slide impressions', () => {
    const ct = makeFakeCt();
    bridge.bind(ct);

    bridge.pushElementViewedEvent('unit-1', 'a', 0);
    bridge.pushElementViewedEvent('unit-2', 'b', 1);

    bridge.resetViewedTracker();

    expect(bridge.pushElementViewedEvent('unit-1', 'a', 0)).toBe(true);
    expect(bridge.pushElementViewedEvent('unit-2', 'b', 1)).toBe(true);
  });

  it('degrades gracefully when the host lacks pushDisplayUnitElementViewedEventForID', () => {
    const ct = makeFakeCt(false); // older clevertap-react-native (< 4.5.0)
    bridge.bind(ct);

    // Still records the impression (returns true, dedups) so the host callback
    // fires once — only the Core SDK event is skipped.
    expect(bridge.pushElementViewedEvent('unit-9', 'a', 0)).toBe(true);
    expect(bridge.pushElementViewedEvent('unit-9', 'a', 0)).toBe(false);
  });
});
