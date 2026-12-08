import React, { useState, useEffect } from 'react';
import { View, Text, ScrollView, SafeAreaView, StyleSheet } from 'react-native';
import { NativeDisplayBridge, NativeDisplayView } from '@clevertap/native-display-sdk';
import type {
  NativeDisplayBridgeListener,
  NativeDisplayUnit,
} from '@clevertap/native-display-sdk';

// Byte-identical canonical config, shared across Android / iOS / Flutter / RN
// so the free_flow (dashboard-style) carousel can be diffed for cross-platform
// parity. Do NOT edit configs/carousel_parity.json - it is the shared fixture.
const PARITY_CONFIG = require('../configs/carousel_parity.json') as Record<string, unknown>;

// The bridge keys units by `wzrk_id`, so we tag the config with a stable id and
// match on it when the processed unit comes back (same pattern as the Browser
// and Banner screens).
const PARITY_UNIT_ID = 'parity-carousel-demo';

// Dashboard-style free_flow carousel parity demo for SDK-6462 (W8).
// Loads the shared canonical config through the bridge and renders it with the
// SDK's NativeDisplayView, matching how the native/Flutter samples render it.
export function FreeFlowCarouselParityScreen(): React.ReactElement {
  const [unit, setUnit] = useState<NativeDisplayUnit | null>(null);

  // Push the canonical config into the bridge once on mount.
  useEffect(() => {
    setUnit(null);
    const json = JSON.stringify({ wzrk_id: PARITY_UNIT_ID, ...PARITY_CONFIG });
    NativeDisplayBridge.shared.processDisplayUnit(json);
  }, []);

  // Receive the processed unit back from the bridge.
  useEffect(() => {
    const listener: NativeDisplayBridgeListener = {
      onNativeDisplaysLoaded(units: NativeDisplayUnit[]) {
        const match = units.find((u) => u.unitId === PARITY_UNIT_ID);
        if (match) setUnit(match);
      },
    };
    NativeDisplayBridge.shared.addListener(listener);
    return () => NativeDisplayBridge.shared.removeListener(listener);
  }, []);

  return (
    <SafeAreaView style={styles.container}>
      <View style={styles.header}>
        <Text style={styles.title}>Free-flow Carousel Parity</Text>
        <Text style={styles.subtitle}>
          Dashboard-style free_flow carousel rendered from the shared canonical
          config (SDK-6462).
        </Text>
      </View>

      <View style={styles.contentArea}>
        <ScrollView contentContainerStyle={styles.scroll}>
          {unit && (
            // testID is on this wrapper (NativeDisplayView itself takes no
            // testID prop) so the screenshot automation can target the rendered
            // gallery.
            <View testID="parity-carousel-demo" style={styles.unitWrap}>
              <NativeDisplayView unit={unit} />
            </View>
          )}
        </ScrollView>
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#FFFFFF',
  },
  header: {
    paddingHorizontal: 16,
    paddingVertical: 12,
    borderBottomWidth: 1,
    borderBottomColor: '#E5E7EB',
  },
  title: {
    fontSize: 16,
    fontWeight: '700',
    color: '#111827',
  },
  subtitle: {
    fontSize: 12,
    color: '#6B7280',
    marginTop: 4,
  },
  contentArea: {
    flex: 1,
    backgroundColor: '#F5F5F5',
  },
  scroll: {
    // 16dp padding mirrors the native samples' padding around NativeDisplayView
    // so percentage widths resolve against the same parent width cross-platform.
    padding: 16,
    flexGrow: 1,
  },
  unitWrap: {
    width: '100%',
  },
});
