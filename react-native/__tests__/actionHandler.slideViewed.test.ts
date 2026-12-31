import { ActionHandler } from '../src/handler/ActionHandler';
import type { NativeDisplayActionListener } from '../src/listener/NativeDisplayActionListener';

// fireSlideViewedEvent must fire the host callback exactly once per slide — gated
// on the bridge's dedup result — and pass identity-only, SDK-stamped extras.
describe('ActionHandler.fireSlideViewedEvent', () => {
  function setup(bridgeFired: boolean[] | boolean = true) {
    const results = Array.isArray(bridgeFired) ? [...bridgeFired] : null;
    const pushElementViewedEvent = jest.fn(() =>
      results ? (results.shift() ?? false) : (bridgeFired as boolean),
    );
    const resetSlideViewed = jest.fn();
    const bridge = { pushClickedEvent: jest.fn(), pushElementViewedEvent, resetSlideViewed };

    const slideViewed = jest.fn();
    const listener: NativeDisplayActionListener = {
      onOpenUrl: () => false,
      onCustomAction: jest.fn(),
      onNavigate: jest.fn(),
      onTrackEvent: jest.fn(),
      onNotificationSlideViewed: slideViewed,
    };

    const handler = new ActionHandler(listener, null, bridge, 'unit-1');
    return { handler, bridge, pushElementViewedEvent, resetSlideViewed, slideViewed };
  }

  it('calls the bridge and fires the host callback once with stamped identity extras', () => {
    const { handler, pushElementViewedEvent, slideViewed } = setup(true);

    handler.fireSlideViewedEvent('slide-2', 2);

    expect(pushElementViewedEvent).toHaveBeenCalledWith('unit-1', 'slide-2', 2);
    expect(slideViewed).toHaveBeenCalledTimes(1);
    const [unitId, elementId, index, extras] = slideViewed.mock.calls[0]!;
    expect(unitId).toBe('unit-1');
    expect(elementId).toBe('slide-2');
    expect(index).toBe(2);
    expect(extras.wzrk_element_id).toBe('slide-2');
    expect(extras.wzrk_index).toBe(2);
    expect(extras.nd_lib_v_name).toBe('1.1.0');
    expect(extras.nd_lib_v_code).toBe(10100);
  });

  it('does NOT fire the host callback when the bridge deduped (returned false)', () => {
    const { handler, slideViewed } = setup([true, false, false]);

    handler.fireSlideViewedEvent('slide-0', 0); // fired
    handler.fireSlideViewedEvent('slide-0', 0); // deduped
    handler.fireSlideViewedEvent('slide-0', 0); // deduped

    expect(slideViewed).toHaveBeenCalledTimes(1);
  });

  it('is a no-op when there is no bridge (e.g. no unitId)', () => {
    const listener: NativeDisplayActionListener = {
      onOpenUrl: () => false,
      onCustomAction: jest.fn(),
      onNavigate: jest.fn(),
      onTrackEvent: jest.fn(),
      onNotificationSlideViewed: jest.fn(),
    };
    const handler = new ActionHandler(listener, null, null, '');

    expect(() => handler.fireSlideViewedEvent('slide-0', 0)).not.toThrow();
    expect(listener.onNotificationSlideViewed).not.toHaveBeenCalled();
  });

  it('resetSlideImpressions delegates to the bridge for this unit', () => {
    const { handler, resetSlideViewed } = setup();

    handler.resetSlideImpressions();

    expect(resetSlideViewed).toHaveBeenCalledWith('unit-1');
  });
});
