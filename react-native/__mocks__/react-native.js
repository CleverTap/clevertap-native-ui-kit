module.exports = {
  Platform: {
    OS: 'ios',
    select: (obj) => obj.ios ?? obj.default,
  },
  // Empty by default: NativeDisplayBridge probes NativeModules.CleverTapReact
  // for setLibrary() tagging and must no-op gracefully when it is absent.
  NativeModules: {},
  Dimensions: {
    get: () => ({ width: 375, height: 812 }),
  },
  Linking: {
    openURL: jest.fn(() => Promise.resolve()),
  },
  InteractionManager: {
    runAfterInteractions: (cb) => { cb(); return { cancel: () => {} }; },
  },
};
