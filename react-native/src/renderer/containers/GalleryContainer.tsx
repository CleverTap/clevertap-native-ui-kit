import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { View, FlatList, Pressable, Text } from 'react-native';
import type { ViewStyle } from 'react-native';
import type { NativeDisplayContainer } from '../../models/NativeDisplayNode';
import type { Style } from '../../models/Style';
import type { ResolvedStyles } from '../../models/NativeDisplayConfig';
import type { ActionHandler } from '../../handler/ActionHandler';
import type { RenderNodeProps } from '../types';
import type { ArrowStyle } from '../../models/GalleryConfig';
import { resolveLayoutStyle, resolveNodeStyle, resolveSpacingStyle } from '../layoutModifier';
import { parseColor } from '../../utils/color';
import { useRootSize } from '../../context/RootSizeContext';
import { ParentSizeProvider } from '../../context/ParentSizeContext';
import { resolveBoxDimensionsPx } from './boxDimensions';
import {
  resolveCarouselContent,
  isFlowSnapEnabled,
  computeFlowSnapOffsets,
  effectiveItemsPerView,
  gridItemMainSize,
  slideMainRef,
} from './galleryLayout';
import { BackgroundRenderer } from '../BackgroundRenderer';
import { TappableContainer } from '../TappableContainer';
import { makeSlideKeyExtractor } from './galleryKeys';
import { slidesToImpress, activeIndexFor } from './galleryImpressions';

interface GalleryContainerProps {
  node: NativeDisplayContainer;
  resolvedStyle: Partial<Style>;
  resolvedStyles: ResolvedStyles;
  actionHandler: ActionHandler;
  RenderNode: React.ComponentType<RenderNodeProps>;
}

// One shared, frozen object for the whole module. FlatList keeps the
// viewabilityConfig it gets on the first render. It throws if a later render
// passes a different object. An inline object literal is a new object every
// render, so it must not be used here.
const VIEWABILITY_CONFIG = { itemVisiblePercentThreshold: 50 };

// Indicator dots

interface IndicatorProps {
  count: number;
  activeIndex: number;
  activeColor?: string;
  inactiveColor?: string;
  size?: number;
  spacing?: number;
  shape?: 'circle' | 'rectangle';
  vertical?: boolean;
}

function Indicator({
  count,
  activeIndex,
  activeColor = '#FFFFFF',
  inactiveColor = 'rgba(255,255,255,0.4)',
  size = 8,
  spacing = 4,
  shape = 'circle',
  vertical = false,
}: IndicatorProps): React.ReactElement {
  const dots = Array.from({ length: count }, (_, i) => i);
  const borderRadius = shape === 'circle' ? size / 2 : 2;
  return (
    <View
      style={{
        flexDirection: vertical ? 'column' : 'row',
        justifyContent: 'center',
        alignItems: 'center',
        paddingVertical: vertical ? 0 : 6,
        paddingHorizontal: vertical ? 6 : 0,
      }}
    >
      {dots.map((i) => (
        <View
          key={i}
          style={{
            width: size,
            height: size,
            borderRadius,
            backgroundColor:
              i === activeIndex
                ? (parseColor(activeColor) ?? activeColor)
                : (parseColor(inactiveColor) ?? inactiveColor),
            margin: spacing / 2,
          }}
        />
      ))}
    </View>
  );
}

// Arrow navigation buttons

interface ArrowButtonProps {
  direction: 'prev' | 'next';
  isVertical: boolean;
  arrowStyle?: ArrowStyle;
  onPress: () => void;
}

function ArrowButton({ direction, isVertical, arrowStyle: cfg, onPress }: ArrowButtonProps): React.ReactElement {
  const color = cfg?.color ?? '#FFFFFF';
  const bg = cfg?.backgroundColor ?? 'rgba(0,0,0,0.4)';
  const size = cfg?.size ?? 20;
  const pad = cfg?.padding ?? 8;

  // Arrow symbol: ‹ › for horizontal, ∧ ∨ for vertical
  let symbol: string;
  if (isVertical) {
    symbol = direction === 'prev' ? '∧' : '∨';
  } else {
    symbol = direction === 'prev' ? '‹' : '›';
  }

  // Position: prev button is left/top, next button is right/bottom
  const positionStyle: ViewStyle = { position: 'absolute' };
  if (isVertical) {
    positionStyle[direction === 'prev' ? 'top' : 'bottom'] = 4;
    positionStyle.left = 0;
    positionStyle.right = 0;
    positionStyle.alignItems = 'center';
  } else {
    positionStyle[direction === 'prev' ? 'left' : 'right'] = 4;
    positionStyle.top = 0;
    positionStyle.bottom = 0;
    positionStyle.justifyContent = 'center';
  }

  return (
    <View style={positionStyle} pointerEvents="box-none">
      <Pressable
        onPress={onPress}
        style={{
          backgroundColor: parseColor(bg) ?? bg,
          borderRadius: (size + pad * 2) / 2,
          padding: pad,
          justifyContent: 'center',
          alignItems: 'center',
        }}
      >
        <Text style={{ color: parseColor(color) ?? color, fontSize: size, lineHeight: size * 1.2 }}>
          {symbol}
        </Text>
      </Pressable>
    </View>
  );
}

// GalleryContainer

export const GalleryContainer = React.memo(function GalleryContainer({
  node,
  resolvedStyle,
  resolvedStyles,
  actionHandler,
  RenderNode,
}: GalleryContainerProps): React.ReactElement {
  const { width: rootWidth, height: rootHeight } = useRootSize();
  const layout = node.layout ?? {};
  const layoutStyle = resolveLayoutStyle(layout, rootHeight);
  const nodeStyle = resolveNodeStyle(resolvedStyle, rootHeight);
  const galleryConfig = node.galleryConfig;

  // Config values
  const mode = galleryConfig?.mode ?? 'snapping';
  const orientation = galleryConfig?.orientation ?? 'horizontal';
  const isVertical = orientation === 'vertical';
  // Default gap is 8dp to match native (iOS and Android both use 8).
  const spacing = galleryConfig?.spacing ?? 8;
  const itemsPerView = galleryConfig?.itemsPerView ?? 1;
  const columns = galleryConfig?.columns ?? 1;
  const showIndicators = galleryConfig?.showIndicators ?? false;
  const indicatorStyle = galleryConfig?.indicatorStyle;
  const showArrows = galleryConfig?.showArrows ?? false;
  const arrowStyleCfg = galleryConfig?.arrowStyle;
  // Whether the on-screen chrome (dots / arrows) needs the active-index STATE.
  // Per-slide impressions fire regardless (they only need viewability), so this
  // gates the setState, not the callback. Read inside the stable callback via a
  // ref so the callback keeps a constant identity, which FlatList requires.
  const tracksViewability = showIndicators || showArrows;
  const tracksViewabilityRef = useRef(tracksViewability);
  tracksViewabilityRef.current = tracksViewability;
  const peek = galleryConfig?.peek;
  // Default to 'center' to match native, which always centers the focused item.
  // Only matters for peek carousels - without peek there's no snapToInterval so
  // snapToAlignment does nothing.
  const snapBehaviorRaw = galleryConfig?.snapBehavior ?? 'center';
  const snapAlignment = snapBehaviorRaw === 'none' ? undefined : snapBehaviorRaw;
  const autoScrollInterval = galleryConfig?.autoScrollInterval;
  const infiniteScroll = galleryConfig?.infiniteScroll ?? false;
  const initialPage = galleryConfig?.initialPage ?? 0;

  // State
  const [activeIndex, setActiveIndex] = useState(initialPage);
  const activeIndexRef = useRef(initialPage);
  const flatListRef = useRef<FlatList>(null);
  // Stable child count for the viewability callback, which must keep a constant
  // identity (FlatList rejects a changing onViewableItemsChanged). Updated each render.
  const countRef = useRef(node.children.length);
  countRef.current = node.children.length;
  // Latest children / actionHandler / chrome flag, read from inside the stable
  // viewability callback via refs so the callback keeps a constant identity
  // (FlatList requires it) while still seeing up-to-date values.
  const childrenRef = useRef(node.children);
  childrenRef.current = node.children;
  const actionHandlerRef = useRef(actionHandler);
  actionHandlerRef.current = actionHandler;
  const isVerticalRef = useRef(isVertical);
  isVerticalRef.current = isVertical;
  // Whether the carousel is scrolled to its trailing (physical) end, derived
  // from the real scroll position in onScroll — NOT from "the last slide is
  // visible". A wide viewport (landscape) can show the last slide without being
  // scrolled to the end; using visibility there wrongly impressed the whole tail
  // group at once on rotation.
  const atPhysicalEndRef = useRef(false);
  // The viewable indices from the last viewability pass, so a scroll settle
  // (onMomentumScrollEnd) can re-run the impression rule even when the viewable
  // set itself didn't change on reaching the end (e.g. a fling straight to the
  // physical end — viewability settled before onScroll flipped the end flag).
  const lastViewableRef = useRef<number[]>([]);

  // Resolved border width (px). A border insets the content box exactly like
  // padding in RN (children lay out inside the border), and with borderRadius the
  // gallery clips to that box (overflow:hidden). So the slide-sizing math must
  // subtract the border on both axes, or a bordered carousel sizes its slides to
  // the full box and the slide bottoms get clipped by the border.
  const borderW = typeof nodeStyle.borderWidth === 'number' ? nodeStyle.borderWidth : 0;

  // Container dimensions (content box = box − border on each axis).
  const containerWidth =
    (typeof layoutStyle.width === 'number' ? layoutStyle.width : rootWidth) - borderW * 2;
  const containerHeight =
    (typeof layoutStyle.height === 'number' ? layoutStyle.height : rootHeight) - borderW * 2;

  // Carousel content box (inside the gallery's own padding), resolved in pixels.
  // This is the reference every per-slide percent width resolves against in
  // free_flow — honouring aspectRatio on the root (guide §6). It is handed to
  // slides through ParentSizeContext so a % width never collapses.
  const pad = layout.padding ? resolveSpacingStyle(layout.padding) : null;
  // Border insets the content box like padding, so include it on both axes
  // — otherwise slides size to the full box and clip at the border.
  const padH = (pad ? pad.paddingLeft + pad.paddingRight : 0) + borderW * 2;
  const padV = (pad ? pad.paddingTop + pad.paddingBottom : 0) + borderW * 2;
  const carousel = resolveCarouselContent(layout, rootWidth, rootHeight, padH, padV);
  // free_flow per-slide % resolves against the carousel content box LESS one
  // inter-item gap, so e.g. two 50% slides + the gap between them fit exactly
  // instead of overflowing by `spacing` (the FlatList adds the gap back via the
  // ItemSeparator). Applied to the main axis only.
  const flowRefWidth = Math.max(0, carousel.width - (isVertical ? 0 : spacing));
  const flowRefHeight = Math.max(0, carousel.height - (isVertical ? spacing : 0));

  // effectiveItemsPerView = columns ?? itemsPerView (guide §3).
  const effItemsPerView = effectiveItemsPerView(galleryConfig);

  // Item size
  const peekBefore = peek?.before ?? 0;
  const peekAfter = peek?.after ?? 0;

  let itemWidth: number;
  let itemHeight: number | undefined;

  if (isVertical) {
    // Vertical gallery: items fill the width; itemsPerView is how many show
    // along the scroll axis.
    if (mode === 'free_flow_grid' && columns > 1) {
      // Grid: fit `columns` items per row across the carousel CONTENT width
      // (inside the gallery's own padding + border), consistent with the
      // horizontal grid path — using the full container width would ignore the
      // gallery padding and overflow the row.
      itemWidth = gridItemMainSize(carousel.width, spacing, columns);
    } else {
      itemWidth = containerWidth;
    }
    if (mode === 'snapping') {
      itemHeight = containerHeight - peekBefore - peekAfter;
    } else if (mode === 'free_flow_grid') {
      itemHeight = (containerHeight - spacing * (itemsPerView - 1)) / itemsPerView;
    }
    // free_flow vertical: items use their own natural height
  } else {
    // Horizontal gallery
    if (mode === 'free_flow_grid') {
      // Grid width from effectiveItemsPerView against the carousel content width
      // (guide §2.3): (w − spacing×(n−1)) / n. Fractional n (e.g. 2.5) peeks.
      itemWidth = gridItemMainSize(carousel.width, spacing, effItemsPerView);
    } else if (mode === 'snapping') {
      itemWidth = containerWidth - peekBefore - peekAfter;
    } else {
      // free_flow: items use their own natural width
      itemWidth = containerWidth;
    }
  }

  // Scroll helpers
  const scrollToIndex = useCallback((index: number, animated: boolean) => {
    flatListRef.current?.scrollToIndex({ index, animated });
  }, []);

  // free_flow has no getItemLayout, so scrollToIndex to an unmeasured (off-screen)
  // slide throws "scrollToIndex should be used in conjunction with getItemLayout".
  // Catch it: jump to an estimated offset, then retry the index once layout has
  // caught up. Non-animated so there is no visible double-scroll.
  const onScrollToIndexFailed = useCallback(
    (info: { index: number; averageItemLength: number }) => {
      const offset = info.averageItemLength * info.index;
      flatListRef.current?.scrollToOffset({ offset, animated: false });
      setTimeout(() => {
        flatListRef.current?.scrollToIndex({ index: info.index, animated: false });
      }, 50);
    },
    [],
  );

  const scrollToPrev = useCallback(() => {
    const count = node.children.length;
    const current = activeIndexRef.current;
    let next = current - 1;
    // Wrapping from the first slide back to the last would otherwise animate a
    // long forward rewind; jump instantly so the wrap reads as seamless (R1).
    let animated = true;
    if (next < 0) {
      if (!infiniteScroll) {
        next = 0;
      } else {
        next = count - 1;
        animated = false;
      }
    }
    if (next !== current) {
      activeIndexRef.current = next;
      setActiveIndex(next);
      scrollToIndex(next, animated);
    }
  }, [infiniteScroll, node.children.length, scrollToIndex]);

  const scrollToNext = useCallback(() => {
    const count = node.children.length;
    const current = activeIndexRef.current;
    let next = current + 1;
    // Wrapping from the last slide to the first would otherwise animate a long
    // backward rewind; jump instantly so the wrap reads as seamless (R1).
    let animated = true;
    if (next >= count) {
      if (!infiniteScroll) {
        next = count - 1;
      } else {
        next = 0;
        animated = false;
      }
    }
    if (next !== current) {
      activeIndexRef.current = next;
      setActiveIndex(next);
      scrollToIndex(next, animated);
    }
  }, [infiniteScroll, node.children.length, scrollToIndex]);

  // Auto-scroll
  useEffect(() => {
    if (!autoScrollInterval || autoScrollInterval <= 0 || node.children.length <= 1) return;

    const count = node.children.length;
    const timer = setInterval(() => {
      const current = activeIndexRef.current;
      let next = current + 1;
      let animated = true;

      if (next >= count) {
        if (infiniteScroll) {
          // Jump back to start with no animation so the loop looks seamless
          next = 0;
          animated = false;
        } else {
          return; // stop at last item
        }
      }

      activeIndexRef.current = next;
      setActiveIndex(next);
      scrollToIndex(next, animated);
    }, autoScrollInterval);

    return () => clearInterval(timer);
  }, [autoScrollInterval, infiniteScroll, node.children.length, scrollToIndex]);

  // FlatList callbacks
  // Slides are keyed by id, but a malformed config can carry duplicate sibling
  // ids. Build a collision-safe extractor once per children set: unique ids are
  // used as-is; duplicates fall back to `${id}#${index}` (and warn once) so the
  // gallery never emits React duplicate-key warnings or mis-associates state.
  const keyExtractor = useMemo(() => makeSlideKeyExtractor(node.children), [node.children]);

  // Fire FR8 per-slide impressions for a set of viewable indices. Impresses ONLY
  // the focused (leading / settled) slide — the one the user is actually on —
  // plus the whole visible tail group ONLY when the carousel is scrolled to its
  // physical end (those trailing slides can never become leading). The end signal
  // is scroll-position based (atPhysicalEndRef), NEVER "how many slides are
  // visible": a wide viewport (e.g. landscape) can show slides the user has not
  // settled on, and impressing those would fire Viewed for unseen slides on a
  // mere rotation (SDK-6545). The bridge dedups by (unitId, index).
  const fireImpressions = useCallback((indices: number[]) => {
    if (indices.length === 0) return;
    const count = countRef.current;
    const atEnd = atPhysicalEndRef.current;
    const handler = actionHandlerRef.current;
    const children = childrenRef.current;
    for (const i of slidesToImpress(indices, count, atEnd)) {
      const child = children[i];
      if (child) handler.fireSlideViewedEvent(child.id, i);
    }
  }, []);

  const onViewableItemsChanged = useCallback(
    ({ viewableItems }: { viewableItems: Array<{ index: number | null }> }) => {
      const indices = viewableItems
        .map((v) => v.index)
        .filter((i): i is number => i != null);
      if (indices.length === 0) return;
      const count = countRef.current;

      lastViewableRef.current = indices;
      fireImpressions(indices);

      const idx = activeIndexFor(indices, count, atPhysicalEndRef.current);
      if (idx == null) return;
      activeIndexRef.current = idx;
      // Only drive the dot/arrow STATE when chrome is shown; a chromeless gallery
      // still fires impressions above but avoids a re-render on every scroll frame.
      if (tracksViewabilityRef.current) setActiveIndex(idx);
    },
    [],
  );

  // Track whether the carousel is scrolled to its physical (trailing) end from
  // the real scroll geometry. This gates the tail-group impression + final-dot
  // activation: a rotation that merely makes the last slide visible
  // does not scroll, so this stays false and the whole tail isn't impressed at
  // once. Requires scrollable content — when everything fits there is no end to
  // settle at. Stable identity (deps []); reads orientation via the ref.
  const onScroll = useCallback(
    (e: {
      nativeEvent: {
        contentOffset: { x: number; y: number };
        layoutMeasurement: { width: number; height: number };
        contentSize: { width: number; height: number };
      };
    }) => {
      const { contentOffset, layoutMeasurement, contentSize } = e.nativeEvent;
      const vert = isVerticalRef.current;
      const offset = vert ? contentOffset.y : contentOffset.x;
      const viewport = vert ? layoutMeasurement.height : layoutMeasurement.width;
      const content = vert ? contentSize.height : contentSize.width;
      const scrollable = content > viewport + 1;
      atPhysicalEndRef.current = scrollable && offset + viewport >= content - 1;
    },
    [],
  );

  // Re-run impressions when scrolling settles. A fling straight to the physical
  // end can settle with the same viewable set it had mid-fling, so
  // onViewableItemsChanged never re-fires there; without this the last slide's
  // tail-group impression would be lost (it's impressed here once atPhysicalEnd
  // has flipped true on settle). Dedup makes the repeat harmless.
  const onMomentumScrollEnd = useCallback(() => {
    fireImpressions(lastViewableRef.current);
  }, [fireImpressions]);

  // Reset per-slide impression dedup + active index when the gallery node
  // identity changes (native parity), so a swapped-in gallery re-impresses its
  // slides and restarts at its initial page. Guarded so it does not run on the
  // first mount (nothing to reset yet).
  const prevNodeIdRef = useRef(node.id);
  useEffect(() => {
    if (prevNodeIdRef.current === node.id) return;
    prevNodeIdRef.current = node.id;
    actionHandlerRef.current.resetSlideImpressions();
    activeIndexRef.current = initialPage;
    setActiveIndex(initialPage);
    // A swapped-in gallery starts not-at-end; clear the stale physical-end flag
    // so the new config's first viewability pass can't impress its tail before
    // onScroll recomputes it for the new content.
    atPhysicalEndRef.current = false;
  }, [node.id, initialPage]);

  // On unmount, drop this unit's per-slide impressions so a later remount
  // (scrolled back in / navigated back to) re-impresses the slides.
  useEffect(() => {
    const handler = actionHandlerRef;
    return () => {
      handler.current.resetSlideImpressions();
    };
  }, []);

  // Item renderer
  const renderItem = useCallback(
    ({ item }: { item: typeof node.children[0] }) => {
      const wrapStyle: ViewStyle = {};
      if (!isVertical) {
        if (mode !== 'free_flow') wrapStyle.width = itemWidth;
        if (mode === 'free_flow_grid' && itemHeight !== undefined) wrapStyle.height = itemHeight;
      } else {
        wrapStyle.width = itemWidth;
        if (mode !== 'free_flow' && itemHeight !== undefined) wrapStyle.height = itemHeight;
      }
      const content = (
        <View style={Object.keys(wrapStyle).length > 0 ? wrapStyle : undefined}>
          <RenderNode
            node={item}
            resolvedStyles={resolvedStyles}
            actionHandler={actionHandler}
          />
        </View>
      );
      // free_flow: each slide resolves its OWN percent / match_parent size against
      // a per-slide reference so a 100% (or match_parent) slide fills the carousel
      // edge-to-edge with no spacing strip, while a <100% slide still
      // reserves one inter-item gap. Main axis = width (horizontal) / height
      // (vertical); the cross axis keeps the gap-reserved carousel extent.
      if (mode === 'free_flow') {
        return (
          <ParentSizeProvider
            value={{
              width: isVertical
                ? flowRefWidth
                : slideMainRef(item.layout?.width, carousel.width, spacing),
              height: isVertical
                ? slideMainRef(item.layout?.height, carousel.height, spacing)
                : flowRefHeight,
              heightBounded: carousel.heightBounded,
            }}
          >
            {content}
          </ParentSizeProvider>
        );
      }
      return content;
    },
    [
      isVertical,
      mode,
      itemWidth,
      itemHeight,
      resolvedStyles,
      actionHandler,
      RenderNode,
      flowRefWidth,
      flowRefHeight,
      carousel.width,
      carousel.height,
      carousel.heightBounded,
      spacing,
    ],
  );

  // Separator between items
  const ItemSeparator = useCallback(
    () =>
      spacing > 0 ? (
        <View style={isVertical ? { height: spacing } : { width: spacing }} />
      ) : null,
    [spacing, isVertical],
  );

  // Flow-mode snap-to-viewport: enabled iff snapBehavior ∈ {start, end}; none /
  // center (incl. the model default) mean continuous / no snap. Flow snap always
  // aligns leading-edge (start) regardless of which non-continuous value is set
  // (guide §4.1, D2).
  const flowSnap = isFlowSnapEnabled(mode, snapBehaviorRaw, showIndicators);

  // Per-slide main-axis extents, only needed for free_flow leading-edge snap
  // (slides have individual % widths, so there is no single interval).
  const slideMainExtents = useMemo(() => {
    if (!flowSnap || mode !== 'free_flow') return undefined;
    return node.children.map((c) => {
      const box = resolveBoxDimensionsPx(c.layout ?? {}, flowRefWidth, flowRefHeight);
      return isVertical ? box.height : box.width;
    });
  }, [flowSnap, mode, node.children, flowRefWidth, flowRefHeight, isVertical]);

  const flowSnapOffsets = useMemo(() => {
    if (!slideMainExtents) return undefined;
    const offsets = computeFlowSnapOffsets(slideMainExtents, spacing);
    // Snap-end guard (parity: Android c6d5008 / iOS 91db77d). At the physical end
    // the last slide is already fully visible (trailing-aligned), but its leading
    // edge can't reach the viewport start — there isn't enough content trailing it.
    // Native snapToOffsets would then settle on the nearest *reachable* leading
    // edge (the 2nd-last slide) and snap BACK, clipping the last slide so it's
    // never fully visible. Clamp any offset that sits past the physical end
    // (offset > maxScroll, the layout-time form of
    // contentOffset + layoutMeasurement >= contentSize) to the trailing-aligned
    // end, so a fling to the end holds there with the last slide fully visible
    // instead of snapping to the 2nd-last leading edge. free_flow only;
    // snapping/grid don't use these offsets and are untouched.
    const contentMain =
      slideMainExtents.reduce((sum, ext) => sum + ext, 0) +
      spacing * Math.max(0, slideMainExtents.length - 1);
    const viewportMain = isVertical ? carousel.height : carousel.width;
    const maxScroll = Math.max(0, contentMain - viewportMain);
    return offsets.map((o) => (o > maxScroll ? maxScroll : o));
  }, [slideMainExtents, spacing, isVertical, carousel.height, carousel.width]);

  // Paging and snap settings.
  // - snapping: unchanged (full-page pager; peek uses snapToInterval + center).
  // - free_flow + snap: snapToOffsets at each slide's leading edge.
  // - free_flow_grid + snap: uniform snapToInterval at the leading edge.
  // - flow + no snap: nothing set -> continuous free scroll.
  const pagingEnabled = mode === 'snapping' && !peek;
  let snapToInterval: number | undefined;
  let snapToOffsets: number[] | undefined;
  let snapToAlignmentFinal = snapAlignment;

  if (mode === 'snapping') {
    snapToInterval = peek
      ? (isVertical ? (itemHeight ?? 0) : itemWidth) + spacing
      : undefined;
  } else if (flowSnap) {
    snapToAlignmentFinal = 'start';
    if (mode === 'free_flow') {
      snapToOffsets = flowSnapOffsets;
    } else {
      // free_flow_grid: uniform item size -> a single interval snaps per item.
      snapToInterval = (isVertical ? (itemHeight ?? 0) : itemWidth) + spacing;
    }
  }

  // Continuous free scroll should decelerate naturally; any snap decelerates
  // fast so it settles on a stop. snapping stays 'fast' as before.
  const snapActive = pagingEnabled || snapToInterval != null || snapToOffsets != null;

  const contentPaddingStart = peekBefore > 0 ? peekBefore : undefined;
  const contentPaddingEnd = peekAfter > 0 ? peekAfter : undefined;

  // getItemLayout needs a known item size, which free_flow doesn't have
  const knownItemSize = isVertical ? itemHeight : itemWidth;
  const getItemLayout =
    mode !== 'free_flow' && knownItemSize !== undefined
      ? (_: unknown, index: number) => ({
          length: knownItemSize + spacing,
          offset: (knownItemSize + spacing) * index,
          index,
        })
      : undefined;

  const flatList = (
    <FlatList
      // FlatList can't change numColumns after mount, so key on the values
      // that affect it to force a remount when they change.
      key={`${mode}-${orientation}-${columns}`}
      ref={flatListRef}
      data={node.children}
      horizontal={!isVertical}
      keyExtractor={keyExtractor}
      renderItem={renderItem}
      ItemSeparatorComponent={ItemSeparator}
      pagingEnabled={pagingEnabled}
      snapToInterval={snapToInterval}
      snapToOffsets={snapToOffsets}
      snapToAlignment={snapToAlignmentFinal}
      // Flow snap settles one slide per swipe (leading-edge). snapping keeps its
      // original momentum, so this is scoped to the flow modes only.
      disableIntervalMomentum={flowSnap}
      decelerationRate={snapActive ? 'fast' : 'normal'}
      showsHorizontalScrollIndicator={false}
      showsVerticalScrollIndicator={false}
      contentContainerStyle={
        contentPaddingStart != null || contentPaddingEnd != null
          ? isVertical
            ? { paddingTop: contentPaddingStart, paddingBottom: contentPaddingEnd }
            : { paddingStart: contentPaddingStart, paddingEnd: contentPaddingEnd }
          : undefined
      }
      // Always attached: per-slide impressions (FR8) need viewability even when
      // no dots/arrows are shown. The callback keeps a stable identity (see above).
      onViewableItemsChanged={onViewableItemsChanged}
      viewabilityConfig={VIEWABILITY_CONFIG}
      onScroll={onScroll}
      scrollEventThrottle={16}
      onMomentumScrollEnd={onMomentumScrollEnd}
      initialScrollIndex={initialPage > 0 ? initialPage : undefined}
      getItemLayout={getItemLayout}
      // free_flow has no getItemLayout (slides have individual widths), so a
      // programmatic scrollToIndex to an unmeasured slide can fail. Estimate an
      // offset, then retry once layout has caught up, so arrows / autoscroll /
      // initialPage never throw or no-op on free_flow.
      onScrollToIndexFailed={onScrollToIndexFailed}
      // Multi-column grid, vertical only (FlatList numColumns needs vertical scroll)
      numColumns={!isVertical || mode !== 'free_flow_grid' ? undefined : columns > 1 ? columns : undefined}
    />
  );

  // free_flow slides size themselves against the carousel content box. That box
  // is provided per-slide in renderItem (so a 100% / match_parent slide fills the
  // carousel edge-to-edge while a <100% slide reserves one gap), so
  // there is no list-level ParentSizeProvider here. The other modes force the
  // slide size via the item wrapper, keeping snapping unchanged.
  const carouselList = flatList;

  return (
    <TappableContainer
      node={node}
      actionHandler={actionHandler}
      style={[layoutStyle, nodeStyle, { position: 'relative' }]}
    >
      {resolvedStyle.background && (
        <BackgroundRenderer
          background={resolvedStyle.background}
          // Fill the FULL gallery box, including its padding. `width/height: 100%`
          // only covers the content box, so with container padding the background
          // stopped short on the right/bottom (QA). absoluteFill (top/left/right/
          // bottom: 0) reaches the padding edges. The gallery always has a bounded
          // box here (the FlatList is in-flow), so the iOS wrap_content zero-height
          // case that affects the generic BackgroundRenderer does not apply.
          style={{ position: 'absolute', top: 0, left: 0, right: 0, bottom: 0 }}
        >
          {null}
        </BackgroundRenderer>
      )}
      {carouselList}

      {showIndicators && (
        // Overlay the dots (absolute) instead of stacking them in-flow below the
        // carousel. In-flow dots stole vertical space from a bounded gallery, so
        // slide bottoms — and the buttons in them — were clipped when indicators
        // were on (QA blocker). This matches Flutter, which overlays indicators in
        // a Stack (bottomCenter for horizontal, centerRight for vertical).
        <View
          pointerEvents="box-none"
          style={
            isVertical
              ? { position: 'absolute', top: 0, bottom: 0, right: 4, justifyContent: 'center' }
              : { position: 'absolute', left: 0, right: 0, bottom: 4, alignItems: 'center' }
          }
        >
          <Indicator
            count={node.children.length}
            activeIndex={activeIndex}
            activeColor={indicatorStyle?.activeColor}
            inactiveColor={indicatorStyle?.inactiveColor}
            size={indicatorStyle?.size}
            spacing={indicatorStyle?.spacing}
            shape={indicatorStyle?.shape}
            vertical={isVertical}
          />
        </View>
      )}

      {showArrows && node.children.length > 1 && (
        <>
          <ArrowButton
            direction="prev"
            isVertical={isVertical}
            arrowStyle={arrowStyleCfg}
            onPress={scrollToPrev}
          />
          <ArrowButton
            direction="next"
            isVertical={isVertical}
            arrowStyle={arrowStyleCfg}
            onPress={scrollToNext}
          />
        </>
      )}
    </TappableContainer>
  );
});
