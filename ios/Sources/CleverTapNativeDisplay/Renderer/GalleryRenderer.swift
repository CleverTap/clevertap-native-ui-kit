// MARK: - Gallery Renderer
// Gallery rendering implementation for SwiftUI

import SwiftUI

/// Main gallery renderer that routes to the appropriate implementation based on mode.
struct RenderGallery: View {
    let container: NativeDisplayContainer
    let resolvedStyles: [String: Style]
    let evaluator: VariableEvaluator
    let resolvedStyle: Style
    let rootHeight: CGFloat
    let actionHandler: ActionHandler?
    let componentListener: NativeDisplayComponentListener?

    var body: some View {
        let config = container.galleryConfig ?? GalleryConfig()

        switch config.mode {
        case .snapping:
            SnappingGalleryView(
                container: container,
                config: config,
                resolvedStyles: resolvedStyles,
                evaluator: evaluator,
                resolvedStyle: resolvedStyle,
                rootHeight: rootHeight,
                actionHandler: actionHandler,
                componentListener: componentListener
            )

        case .freeFlow:
            FreeFlowGalleryView(
                container: container,
                config: config,
                resolvedStyles: resolvedStyles,
                evaluator: evaluator,
                resolvedStyle: resolvedStyle,
                rootHeight: rootHeight,
                actionHandler: actionHandler,
                componentListener: componentListener
            )

        case .freeFlowGrid:
            FreeFlowGridGalleryView(
                container: container,
                config: config,
                resolvedStyles: resolvedStyles,
                evaluator: evaluator,
                resolvedStyle: resolvedStyle,
                rootHeight: rootHeight,
                actionHandler: actionHandler,
                componentListener: componentListener
            )
        }
    }
}

// MARK: - Mode 1: Snapping Gallery

/// Mode 1: Snapping Gallery
/// - Full-size items with snap behavior
/// - Peek shows partial adjacent items via contentPadding
/// - Supports auto-scroll, indicators, arrows
struct SnappingGalleryView: View {
    let container: NativeDisplayContainer
    let config: GalleryConfig
    let resolvedStyles: [String: Style]
    let evaluator: VariableEvaluator
    let resolvedStyle: Style
    let rootHeight: CGFloat
    let actionHandler: ActionHandler?
    let componentListener: NativeDisplayComponentListener?
    
    @State private var currentPage: Int = 0
    @State private var timer: Timer?
    
    var body: some View {
        GeometryReader { geometry in
            let containerSize = geometry.size
            let peekBefore = container.children.count > 1 ? config.peek.before : 0
            let peekAfter  = container.children.count > 1 ? config.peek.after  : 0
            let effectiveWidth  = max(0, containerSize.width - peekBefore - peekAfter)
            let effectiveHeight = max(0, containerSize.height - peekBefore - peekAfter)

            ZStack {
                // Main Pager
                if config.orientation == .horizontal {
                    TabView(selection: $currentPage) {
                        // Identity is position-stable (`\.offset`) so duplicate
                        // sibling ids can't collide into one TabView page (§1/§9).
                        ForEach(Array(container.children.enumerated()), id: \.offset) { index, child in
                            RenderNode(
                                node: child,
                                resolvedStyles: resolvedStyles,
                                evaluator: evaluator,
                                parentSize: CGSize(width: effectiveWidth, height: containerSize.height),
                                rootHeight: rootHeight,
                                actionHandler: actionHandler,
                                componentListener: componentListener
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .padding(EdgeInsets(top: 0, leading: peekBefore, bottom: 0, trailing: peekAfter))
                } else {
                    // Vertical scrolling with snapping
                    // Use TabView with rotation for vertical paging (iOS 15 compatible)
                    TabView(selection: $currentPage) {
                        // Identity is position-stable (`\.offset`) so duplicate
                        // sibling ids can't collide into one TabView page (§1/§9).
                        ForEach(Array(container.children.enumerated()), id: \.offset) { index, child in
                            RenderNode(
                                node: child,
                                resolvedStyles: resolvedStyles,
                                evaluator: evaluator,
                                parentSize: CGSize(width: containerSize.width, height: effectiveHeight),
                                rootHeight: rootHeight,
                                actionHandler: actionHandler,
                                componentListener: componentListener
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .tag(index)
                            .rotationEffect(.degrees(-90))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .rotationEffect(.degrees(90))
                    .padding(EdgeInsets(top: peekBefore, leading: 0, bottom: peekAfter, trailing: 0))
                }
                
                // Navigation arrows
                if config.showArrows && container.children.count > 1 {
                    GalleryArrows(
                        currentPage: $currentPage,
                        pageCount: container.children.count,
                        config: config
                    )
                }
                
                // Page indicators
                if config.showIndicators && container.children.count > 1 {
                    GalleryIndicators(
                        currentPage: currentPage,
                        pageCount: container.children.count,
                        config: config
                    )
                }
            }
        }
        .onAppear {
            warnOnDuplicateSlideIDs()
            currentPage = min(config.initialPage, max(0, container.children.count - 1))
            NDLogger.d(Self.self, "Snapping gallery '\(container.id)' appeared — initialPage=\(currentPage)")
            // FR8: impression for the first slide on display.
            fireSlideViewedIfNeeded(currentPage)
            startAutoScrollIfNeeded()
        }
        .onDisappear {
            NDLogger.d(Self.self, "Snapping gallery '\(container.id)' disappeared — invalidating timer")
            timer?.invalidate()
            // FR8: unit left the hierarchy — drop its per-slide dedupe state so a
            // re-entry re-fires every slide impression.
            actionHandler?.clearViewedSlides()
        }
        .onChange(of: currentPage) { page in
            NDLogger.d(Self.self, "Gallery '\(container.id)' page changed to \(page)")
            // FR8: each subsequent slide as it settles (swipe / arrow / autoscroll).
            fireSlideViewedIfNeeded(page)
        }
    }

    /// FR8: fire a per-slide `Notification Viewed` for the settled slide `index`,
    /// gated by `ViewedSlidesTracker` inside the ActionHandler. Uses the gallery
    /// child's own id as the slide attribution id.
    private func fireSlideViewedIfNeeded(_ index: Int) {
        guard index >= 0, index < container.children.count else { return }
        let child = container.children[index]
        // Pass the slide's own onClick action down so its BE-injected wzrk_*
        // metadata rides the per-slide view event (mirrors the click path).
        let action = child.actions?[ActionTriggers.onClick]
        actionHandler?.fireSlideViewed(action: action, elementId: child.id, index: index)
    }

    /// Surfaces duplicate sibling ids (a data issue) once when the gallery
    /// appears. The pager renders with position-stable identity (`\.offset` +
    /// `.tag(index)`) so duplicates can't collide; this only warns the integrator.
    private func warnOnDuplicateSlideIDs() {
        var seen = Set<String>()
        var duplicates = Set<String>()
        for child in container.children where !seen.insert(child.id).inserted {
            duplicates.insert(child.id)
        }
        if !duplicates.isEmpty {
            NDLogger.w(Self.self, "Gallery '\(container.id)' has duplicate child ids \(duplicates.sorted()); rendering with position-stable identity to avoid state corruption.")
        }
    }

    private func startAutoScrollIfNeeded() {
        guard config.autoScrollInterval > 0, container.children.count > 1 else { return }
        NDLogger.d(Self.self, "Gallery '\(container.id)' auto-scroll started: interval=\(config.autoScrollInterval)ms infinite=\(config.infiniteScroll)")

        timer = Timer.scheduledTimer(withTimeInterval: Double(config.autoScrollInterval) / 1000.0, repeats: true) { _ in
            withAnimation {
                if config.infiniteScroll {
                    currentPage = (currentPage + 1) % container.children.count
                } else {
                    currentPage = min(currentPage + 1, container.children.count - 1)
                }
            }
        }
    }
}

// MARK: - Mode 2: Free Flow Gallery

/// Mode 2: Free Flow - per-slide sizing (the dashboard carousel mode).
///
/// Each slide keeps **its own `width`** (horizontal) / `height` (vertical). A
/// percent value resolves against the resolved carousel content extent — iOS
/// already does this correctly by passing the resolved `containerSize` as the
/// child's `parentSize`, so the child's own `LayoutModifier` turns
/// `{value: 40, unit: percent}` into `containerSize.width * 40/100`. W3 keeps
/// that resolution untouched and adds the flow-mode chrome (arrows / dots /
/// autoscroll / loop), the full-height default (D1) and optional
/// snap-to-viewport (D2) — all delegated to `FlowGalleryView`.
///
/// Use cases: dashboard carousels (per-slide % width + peek), tag lists, chips.
struct FreeFlowGalleryView: View {
    let container: NativeDisplayContainer
    let config: GalleryConfig
    let resolvedStyles: [String: Style]
    let evaluator: VariableEvaluator
    let resolvedStyle: Style
    let rootHeight: CGFloat
    let actionHandler: ActionHandler?
    let componentListener: NativeDisplayComponentListener?

    var body: some View {
        FlowGalleryView(
            kind: .freeFlow,
            container: container,
            config: config,
            resolvedStyles: resolvedStyles,
            evaluator: evaluator,
            resolvedStyle: resolvedStyle,
            rootHeight: rootHeight,
            actionHandler: actionHandler,
            componentListener: componentListener
        )
    }
}

// MARK: - Mode 3: Free Flow Grid Gallery

/// Mode 3: Free Flow - Grid with Peek
/// - Fixed number of items per view (e.g., 2.5 items)
/// - Equal-sized items, natural scrolling
/// - Peek via itemsPerView (2.5 = 2 full + 0.5 peek on each side)
/// - Use case: Product grids, movie posters
///
/// Grid forces every slide to the computed item extent (own `width` ignored),
/// then shares the same flow-mode chrome / full-height / snap behaviours as
/// `free_flow` via `FlowGalleryView`.
struct FreeFlowGridGalleryView: View {
    let container: NativeDisplayContainer
    let config: GalleryConfig
    let resolvedStyles: [String: Style]
    let evaluator: VariableEvaluator
    let resolvedStyle: Style
    let rootHeight: CGFloat
    let actionHandler: ActionHandler?
    let componentListener: NativeDisplayComponentListener?

    var body: some View {
        FlowGalleryView(
            kind: .grid,
            container: container,
            config: config,
            resolvedStyles: resolvedStyles,
            evaluator: evaluator,
            resolvedStyle: resolvedStyle,
            rootHeight: rootHeight,
            actionHandler: actionHandler,
            componentListener: componentListener
        )
    }
}

// MARK: - Shared Flow Gallery (free_flow + free_flow_grid)

/// Which flow engine a `FlowGalleryView` is rendering.
/// - `freeFlow`: each slide keeps its own `width`/`height` (percent resolved by
///   the child's `LayoutModifier` against the carousel extent — unchanged).
/// - `grid`: every slide is forced to `(carousel − spacing)/itemsPerView`.
enum FlowGalleryKind: Equatable {
    case freeFlow
    case grid
}

/// Shared renderer for the two flow modes. Builds a free horizontal/vertical
/// `ScrollView`, then layers the carousel chrome (arrows, dots), auto-scroll,
/// loop (wrap-around on arrows/autoscroll only — NOT duplicated content), the
/// full-height default (D1) and the optional snap-to-viewport behaviour (D2).
///
/// Matches the Android `RenderFreeFlowGallery` / `RenderFreeFlowGridGallery`
/// semantics (SDK-6455/6456). Snapping mode is intentionally left untouched.
struct FlowGalleryView: View {
    let kind: FlowGalleryKind
    let container: NativeDisplayContainer
    let config: GalleryConfig
    let resolvedStyles: [String: Style]
    let evaluator: VariableEvaluator
    let resolvedStyle: Style
    let rootHeight: CGFloat
    let actionHandler: ActionHandler?
    let componentListener: NativeDisplayComponentListener?

    @State private var currentPage: Int = 0
    /// Per-slide leading-edge position (index → minX for horizontal / minY for
    /// vertical) in the scroll view's coordinate space. Mirrors reading Android's
    /// `LazyListState.layoutInfo` — it drives current-page tracking and snap.
    @State private var slideOffsets: [Int: CGFloat] = [:]
    /// Per-slide trailing-edge position (index → maxX for horizontal / maxY for
    /// vertical). Needed for end-detection: a per-slide-width free_flow slide has
    /// no fixed `itemMain`, so only its actual trailing edge reveals when the LAST
    /// slide is right/bottom-aligned at the physical end (SDK-6496).
    @State private var slideTrailings: [Int: CGFloat] = [:]
    @State private var autoScrollTimer: Timer?
    @State private var snapWorkItem: DispatchWorkItem?

    private var children: [NativeDisplayNode] { container.children }
    private var pageCount: Int { children.count }
    private var isHorizontal: Bool { config.orientation == .horizontal }
    /// Unique per gallery so multiple carousels don't collide on the name.
    private var coordSpace: String { "ndFlowGallery-\(container.id)" }

    var body: some View {
        if children.isEmpty {
            EmptyView()
        } else {
            GeometryReader { geometry in
                let containerSize = geometry.size
                let crossBounded = isCrossAxisBounded()
                let mainExtent = isHorizontal ? containerSize.width : containerSize.height
                let itemMain = gridItemMain(mainExtent)
                let leadingInset = gridPeekOffset(itemMain)

                ScrollViewReader { proxy in
                    ZStack {
                        scrollContent(
                            containerSize: containerSize,
                            crossBounded: crossBounded,
                            itemMain: itemMain,
                            leadingInset: leadingInset
                        )
                        .coordinateSpace(name: coordSpace)

                        if config.showArrows && pageCount > 1 {
                            FlowGalleryArrows(
                                currentPage: currentPage,
                                pageCount: pageCount,
                                config: config,
                                onPrevious: { scrollToPage(previousPage(), proxy: proxy) },
                                onNext: { scrollToPage(nextPage(), proxy: proxy) }
                            )
                        }

                        if config.showIndicators && pageCount > 1 {
                            GalleryIndicators(
                                currentPage: currentPage,
                                pageCount: pageCount,
                                config: config
                            )
                            // Flow modes host the indicator over a horizontal
                            // ScrollView, which — unlike the snapping TabView
                            // (which fills via maxWidth/maxHeight: .infinity) —
                            // does not force this ZStack to full width. Without
                            // this frame the indicator VStack collapses to its
                            // content width and anchors leading, left-clustering
                            // the dots. Filling the overlay makes the inner VStack
                            // span the carousel so its dot row is evenly spaced
                            // and horizontally centered (bottom-center per
                            // IndicatorStyle.position), matching snapping + Android.
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .onAppear {
                        warnOnDuplicateSlideIDs()
                        currentPage = min(max(0, config.initialPage), max(0, pageCount - 1))
                        if currentPage > 0 {
                            // Defer so the ScrollViewReader has laid out its content.
                            DispatchQueue.main.async {
                                proxy.scrollTo(slideScrollID(currentPage), anchor: scrollAnchor)
                            }
                        }
                        startAutoScrollIfNeeded(proxy: proxy)
                    }
                    .onDisappear {
                        autoScrollTimer?.invalidate()
                        autoScrollTimer = nil
                        snapWorkItem?.cancel()
                        // FR8: unit left the hierarchy — drop its per-slide dedupe
                        // state so a re-entry re-fires every slide impression.
                        actionHandler?.clearViewedSlides()
                    }
                    .onPreferenceChange(FlowSlideOffsetKey.self) { offsets in
                        slideOffsets = offsets
                        recomputeEndState(
                            leading: offsets,
                            trailing: slideTrailings,
                            proxy: proxy,
                            leadingInset: leadingInset,
                            mainExtent: mainExtent
                        )
                    }
                    .onPreferenceChange(FlowSlideTrailingKey.self) { trailings in
                        slideTrailings = trailings
                        recomputeEndState(
                            leading: slideOffsets,
                            trailing: trailings,
                            proxy: proxy,
                            leadingInset: leadingInset,
                            mainExtent: mainExtent
                        )
                    }
                }
            }
        }
    }

    // MARK: Scroll content

    @ViewBuilder
    private func scrollContent(
        containerSize: CGSize,
        crossBounded: Bool,
        itemMain: CGFloat,
        leadingInset: CGFloat
    ) -> some View {
        if isHorizontal {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .center, spacing: config.spacing) {
                    slides(containerSize: containerSize, crossBounded: crossBounded, itemMain: itemMain)
                }
                .frame(height: crossBounded ? containerSize.height : nil)
                .padding(.horizontal, leadingInset)
            }
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .center, spacing: config.spacing) {
                    slides(containerSize: containerSize, crossBounded: crossBounded, itemMain: itemMain)
                }
                .frame(width: crossBounded ? containerSize.width : nil)
                .padding(.vertical, leadingInset)
            }
        }
    }

    @ViewBuilder
    private func slides(containerSize: CGSize, crossBounded: Bool, itemMain: CGFloat) -> some View {
        // Identity + scroll anchor are position-stable so duplicate sibling ids
        // can't collide into one slide and `scrollTo` stays deterministic (§1/§9).
        ForEach(Array(children.enumerated()), id: \.offset) { index, child in
            slideView(index: index, child: child, containerSize: containerSize, crossBounded: crossBounded, itemMain: itemMain)
                .id(slideScrollID(index))
                .background(offsetReader(index: index))
        }
    }

    @ViewBuilder
    private func slideView(
        index: Int,
        child: NativeDisplayNode,
        containerSize: CGSize,
        crossBounded: Bool,
        itemMain: CGFloat
    ) -> some View {
        // Full-height default (D1): fill the carousel cross-axis unless the slide
        // declares its own cross-axis size (or an aspectRatio, which derives it),
        // and only when the carousel cross-axis is actually bounded (§4.1).
        let fillCross = crossBounded && child.shouldFillCrossAxis(horizontal: isHorizontal)
        let slideNode = child.withSlideCrossAxis(forceFillCross: fillCross, horizontal: isHorizontal)

        switch kind {
        case .freeFlow:
            // Per-slide % width resolution is KEPT. A slide narrower than 100%
            // resolves against the carousel content box LESS one inter-item gap,
            // so e.g. two 50% slides plus the gap between them fit exactly instead
            // of overflowing by `spacing` (the LazyHStack/LazyVStack adds the gap
            // back). BUT a slide declaring a main-axis percent >= 100 must render
            // edge-to-edge, so it resolves against the FULL extent — otherwise a
            // ~`spacing`-wide strip shows at the edge (SDK-6499). free_flow only;
            // grid forces its own extent below.
            let slideMainDimension = isHorizontal ? child.layout?.width : child.layout?.height
            let resolvedMainExtent = freeFlowSlideMainExtent(
                slideMainDimension: slideMainDimension,
                extent: isHorizontal ? containerSize.width : containerSize.height,
                spacing: config.spacing
            )
            RenderNode(
                node: slideNode,
                resolvedStyles: resolvedStyles,
                evaluator: evaluator,
                parentSize: CGSize(
                    width: isHorizontal ? resolvedMainExtent : containerSize.width,
                    height: isHorizontal ? containerSize.height : resolvedMainExtent
                ),
                rootHeight: rootHeight,
                actionHandler: actionHandler,
                componentListener: componentListener
            )
        case .grid:
            // Grid forces the main-axis extent; own width/height is ignored.
            RenderNode(
                node: slideNode,
                resolvedStyles: resolvedStyles,
                evaluator: evaluator,
                parentSize: CGSize(
                    width: isHorizontal ? itemMain : containerSize.width,
                    height: isHorizontal ? containerSize.height : itemMain
                ),
                rootHeight: rootHeight,
                actionHandler: actionHandler,
                componentListener: componentListener
            )
            .frame(
                width: isHorizontal ? itemMain : nil,
                height: isHorizontal ? nil : itemMain
            )
        }
    }

    /// Non-greedy reader that reports each slide's leading- AND trailing-edge
    /// position in the scroll view's coordinate space (changes as the content
    /// scrolls). Leading drives current-page tracking / snap; trailing drives
    /// physical-end detection for per-slide-width free_flow (SDK-6496).
    private func offsetReader(index: Int) -> some View {
        GeometryReader { g in
            let frame = g.frame(in: .named(coordSpace))
            Color.clear
                .preference(
                    key: FlowSlideOffsetKey.self,
                    value: [index: isHorizontal ? frame.minX : frame.minY]
                )
                .preference(
                    key: FlowSlideTrailingKey.self,
                    value: [index: isHorizontal ? frame.maxX : frame.maxY]
                )
        }
    }

    // MARK: Current page + snap

    private var scrollAnchor: UnitPoint { isHorizontal ? .leading : .top }

    /// Recomputes the physical-end state from the latest leading + trailing edges
    /// and drives current-page clamping + snap (SDK-6496).
    ///
    /// The last slide is treated as "at end" only when the carousel is scrolled
    /// AND the last slide's **trailing** edge sits at/within the viewport main
    /// extent (i.e. it is right/bottom-aligned at the physical end). The trailing
    /// edge — not the leading edge — is what represents the end for per-slide-width
    /// free_flow, where a slide has no fixed `itemMain`: the last slide's leading
    /// edge can enter the viewport while slides still extend past the right/bottom,
    /// so a leading-based check trips one slide early (slide 4 of 5). The trailing
    /// edge only reaches the viewport end once the last slide is fully visible.
    ///
    /// Grid mode is unaffected: there every slide is forced to `itemMain`, so the
    /// trailing edge equals `leading + itemMain` — identical to the prior check.
    private func recomputeEndState(
        leading: [Int: CGFloat],
        trailing: [Int: CGFloat],
        proxy: ScrollViewProxy,
        leadingInset: CGFloat,
        mainExtent: CGFloat
    ) {
        let atEnd = flowGalleryAtEnd(
            leading: leading,
            trailing: trailing,
            leadingInset: leadingInset,
            mainExtent: mainExtent,
            pageCount: pageCount
        )
        updateCurrentPage(leadingInset: leadingInset, atEnd: atEnd)
        scheduleSnapIfNeeded(proxy: proxy, leadingInset: leadingInset, atEnd: atEnd)
    }

    /// The slide whose leading edge is nearest the carousel content start
    /// (leading-edge / start alignment, D2). `leadingInset` accounts for the
    /// grid peek padding so the resting slide is identified correctly.
    private func nearestLeadingIndex(leadingInset: CGFloat) -> Int {
        guard !slideOffsets.isEmpty else { return currentPage }
        return slideOffsets.min { abs($0.value - leadingInset) < abs($1.value - leadingInset) }?.key ?? currentPage
    }

    private func updateCurrentPage(leadingInset: CGFloat, atEnd: Bool = false) {
        // When scrolled to the physical end, the last slide is the "current" one even
        // though it can't be the leading slide in a peek carousel — this makes the
        // final indicator selectable and lets the autoscroll wrap reach slide 0.
        let nearest = atEnd ? (pageCount - 1) : nearestLeadingIndex(leadingInset: leadingInset)
        if nearest != currentPage {
            currentPage = nearest
        }
        // FR8: fire a per-slide impression whenever a slide becomes the settled
        // current slide — including the initial slide (the first preference pass
        // after layout resolves `nearest` to the leading/initial slide). The
        // tracker dedupes per (unitId, index), so repeated settles on the same
        // slide (and swiping back to a seen slide) fire only once per impression.
        fireSlideViewedIfNeeded(nearest)
    }

    /// FR8: fire a per-slide `Notification Viewed` for the settled slide `index`,
    /// gated by `ViewedSlidesTracker` inside the ActionHandler. Uses the gallery
    /// child's own id as the slide attribution id.
    private func fireSlideViewedIfNeeded(_ index: Int) {
        guard index >= 0, index < children.count else { return }
        let child = children[index]
        // Pass the slide's own onClick action down so its BE-injected wzrk_*
        // metadata rides the per-slide view event (mirrors the click path).
        let action = child.actions?[ActionTriggers.onClick]
        actionHandler?.fireSlideViewed(action: action, elementId: child.id, index: index)
    }

    /// Snap-to-viewport settle (opt-in via `snapBehavior` ∈ {start, end}, D2).
    /// SwiftUI (iOS 15) has no scroll-end callback, so we debounce the slide
    /// offset preferences: once they stop changing (~0.12 s), animate the nearest
    /// leading edge to the content start. Mirrors Android's `snapshotFlow`
    /// settle; the trade-off is a small post-settle correction instead of a
    /// natively-snapped fling.
    private func scheduleSnapIfNeeded(proxy: ScrollViewProxy, leadingInset: CGFloat, atEnd: Bool = false) {
        guard config.isFlowSnapEnabled, pageCount > 1 else { return }
        // At the physical end the last slide is already fully visible (trailing-
        // aligned), but its leading edge can't reach the viewport start — so
        // nearestLeadingIndex would resolve to the 2nd-last slide and snap back,
        // clipping the last one. Hold at the end instead of snapping to leading.
        guard !atEnd else { snapWorkItem?.cancel(); return }
        snapWorkItem?.cancel()
        let work = DispatchWorkItem {
            let target = nearestLeadingIndex(leadingInset: leadingInset)
            withAnimation {
                proxy.scrollTo(slideScrollID(target), anchor: scrollAnchor)
            }
        }
        snapWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    // MARK: Navigation (arrows + autoscroll, loop = wrap-around only)

    private func nextPage() -> Int {
        if config.infiniteScroll && currentPage == pageCount - 1 { return 0 }
        return min(currentPage + 1, pageCount - 1)
    }

    private func previousPage() -> Int {
        if config.infiniteScroll && currentPage == 0 { return pageCount - 1 }
        return max(currentPage - 1, 0)
    }

    private func scrollToPage(_ page: Int, proxy: ScrollViewProxy) {
        guard page >= 0, page < pageCount else { return }
        withAnimation {
            proxy.scrollTo(slideScrollID(page), anchor: scrollAnchor)
        }
    }

    /// Position-stable scroll identity for slide `index`. Composing the child id
    /// with its index keeps `scrollTo` targeting the correct slide even when two
    /// siblings share an id (§1/§9) — matches the `ForEach` `\.offset` identity.
    private func slideScrollID(_ index: Int) -> String {
        "\(children[index].id)#\(index)"
    }

    /// Surfaces duplicate sibling ids (a data issue) once when the gallery
    /// appears. Rendering itself is collision-safe via position-stable identity;
    /// this only warns the integrator so the source JSON can be corrected.
    private func warnOnDuplicateSlideIDs() {
        var seen = Set<String>()
        var duplicates = Set<String>()
        for child in children where !seen.insert(child.id).inserted {
            duplicates.insert(child.id)
        }
        if !duplicates.isEmpty {
            NDLogger.w(Self.self, "Gallery '\(container.id)' has duplicate child ids \(duplicates.sorted()); rendering with position-stable identity to avoid state corruption.")
        }
    }

    private func startAutoScrollIfNeeded(proxy: ScrollViewProxy) {
        guard config.autoScrollInterval > 0, pageCount > 1 else { return }
        autoScrollTimer = Timer.scheduledTimer(
            withTimeInterval: Double(config.autoScrollInterval) / 1000.0,
            repeats: true
        ) { _ in
            let next = config.infiniteScroll
                ? (currentPage + 1) % pageCount
                : min(currentPage + 1, pageCount - 1)
            if next != currentPage {
                scrollToPage(next, proxy: proxy)
            }
        }
    }

    // MARK: Layout helpers

    /// Whether the carousel's cross-axis is bounded (§4.1). Derived from the
    /// gallery container's own layout: an `aspectRatio` or a concrete cross-axis
    /// dimension (or `match_parent`) bounds it; `wrap_content`/undeclared does
    /// not — those keep wrapping, matching Android's `constraints.hasBounded*`.
    private func isCrossAxisBounded() -> Bool {
        let layout = container.layout
        if let ar = layout?.aspectRatio, ar > 0 { return true }
        let dim = isHorizontal ? layout?.height : layout?.width
        guard let dim = dim else { return false }
        if let special = dim.special { return special == .matchParent }
        return true
    }

    /// Grid item main-axis extent: `(carousel − spacing×(n−1)) / n`. 0 for free_flow.
    private func gridItemMain(_ mainExtent: CGFloat) -> CGFloat {
        guard kind == .grid else { return 0 }
        let n = max(0.1, config.effectiveItemsPerView)
        let totalSpacing = config.spacing * (n - 1)
        return (mainExtent - totalSpacing) / n
    }

    /// Centring peek padding for a fractional `itemsPerView` (grid only).
    private func gridPeekOffset(_ itemMain: CGFloat) -> CGFloat {
        guard kind == .grid else { return 0 }
        let n = max(0.1, config.effectiveItemsPerView)
        let partial = n - floor(n)
        return partial > 0 ? itemMain * partial / 2 : 0
    }
}

/// Pure helper (SDK-6499): the main-axis parent extent that a `free_flow`
/// slide's own `% width` (horizontal) / `% height` (vertical) resolves against.
///
/// Normally one inter-item gap is subtracted so two 50% slides plus the gap
/// between them fit exactly across the viewport (the `LazyHStack`/`LazyVStack`
/// adds the gap back). BUT a slide declaring a main-axis percent **>= 100** must
/// render edge-to-edge, so it resolves against the FULL extent — subtracting the
/// gap there leaves a ~`spacing`-wide strip at the edge (the SDK-6499 bug).
///
/// Non-percent main-axis dimensions (aspectRatio / dp / sp / px / special) keep
/// the subtraction — we only change the subtract-vs-full decision for percents.
/// Mirrors Android exactly: `value >= 100 => full`; `value < 100 => (extent - spacing) * value/100`
/// (the `* value/100` is applied downstream by the child's `LayoutModifier`).
func freeFlowSlideMainExtent(
    slideMainDimension: Dimension?,
    extent: CGFloat,
    spacing: CGFloat
) -> CGFloat {
    if let dim = slideMainDimension,
       dim.special == nil,
       dim.unit == .percent,
       dim.value >= 100 {
        return extent
    }
    return max(0, extent - spacing)
}

/// Pure physical-end detection for flow galleries (free_flow / grid), extracted
/// for unit testing (SDK-6496). `leading` / `trailing` are the *rendered* slides'
/// leading / trailing edge positions in the scroll viewport's coordinate space
/// (index → position); `mainExtent` is the viewport main-axis size.
///
/// The carousel is "at the physical end" iff:
///  - it is scrolled: the MINIMUM of the rendered leading edges is past the inset.
///    We use the min of all rendered slides, never `leading[0]`, because at the end
///    of a peek carousel the LazyHStack/LazyVStack has recycled the early slides, so
///    slide 0's offset is no longer reported — keying off it would default to "not
///    scrolled" and the end would never be detected (the SDK-6496 regression: last
///    dot never lights, autoscroll snaps back to the 2nd-last slide); AND
///  - the last slide is fully visible: its TRAILING edge sits at/within the viewport
///    main extent. Trailing (not leading) is required for per-slide-width free_flow,
///    where the last slide's leading edge enters the viewport a full slide early.
func flowGalleryAtEnd(
    leading: [Int: CGFloat],
    trailing: [Int: CGFloat],
    leadingInset: CGFloat,
    mainExtent: CGFloat,
    pageCount: Int
) -> Bool {
    guard pageCount > 0 else { return false }
    let minLeading = leading.values.min() ?? leadingInset
    let scrolled = minLeading < leadingInset - 1
    let lastVisible = trailing[pageCount - 1].map { $0 <= mainExtent + 1 } ?? false
    return scrolled && lastVisible
}

/// Preference key carrying each slide's leading-edge offset (index → position).
struct FlowSlideOffsetKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Preference key carrying each slide's trailing-edge position (index → maxX/maxY).
/// Used for physical-end detection in per-slide-width free_flow (SDK-6496).
struct FlowSlideTrailingKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

// MARK: - Flow-mode gallery config semantics

extension GalleryConfig {
    /// Flow-mode snap-to-viewport is enabled **iff** `snapBehavior ∈ {start, end}`
    /// (§4.1 / D2). `none` and `center` — including the model default `center` —
    /// mean continuous / no snap, so existing `free_flow` configs do not regress.
    /// Flow snap always uses leading-edge (start) alignment regardless of which
    /// non-continuous value is set. The model default is NOT changed.
    var isFlowSnapEnabled: Bool {
        // Indicators imply paged scroll: a fling snaps to items so each dot maps to a
        // slide. Indicator-less free_flow uses natural fling (unless start/end is set).
        // BE sends snapBehavior only with indicators, `none` otherwise.
        showIndicators || snapBehavior == .start || snapBehavior == .end
    }
}

// MARK: - Flow-mode slide layout helpers

extension NativeDisplayNode {
    /// Full-height default (D1): a slide fills the carousel cross-axis unless it
    /// declares its own cross-axis size, or an `aspectRatio` (which derives it).
    /// Horizontal galleries fill height; vertical galleries fill width.
    func shouldFillCrossAxis(horizontal: Bool) -> Bool {
        if let ar = layout?.aspectRatio, ar > 0 { return false }
        return horizontal ? (layout?.height == nil) : (layout?.width == nil)
    }

    /// Returns a copy of this node with its `layout` replaced. Used to force the
    /// slide's cross-axis to `match_parent` so it fills the carousel box.
    func withLayout(_ newLayout: Layout) -> NativeDisplayNode {
        switch self {
        case .container(let c):
            return .container(NativeDisplayContainer(
                id: c.id,
                containerType: c.containerType,
                children: c.children,
                layout: newLayout,
                style: c.style,
                styleClass: c.styleClass,
                visible: c.visible,
                actions: c.actions,
                animation: c.animation,
                galleryConfig: c.galleryConfig,
                dividerConfig: c.dividerConfig
            ))
        case .element(let e):
            return .element(NativeDisplayElement(
                id: e.id,
                elementType: e.elementType,
                bindings: e.bindings,
                layout: newLayout,
                style: e.style,
                styleClass: e.styleClass,
                visible: e.visible,
                actions: e.actions,
                animation: e.animation,
                dividerConfig: e.dividerConfig,
                imageConfig: e.imageConfig,
                htmlConfig: e.htmlConfig
            ))
        }
    }

    /// Build the slide's effective node for a flow mode. Only the **cross-axis**
    /// is mutated (to `match_parent`) so the slide fills the carousel box; the
    /// main-axis dimension is left untouched so per-slide `% width` resolution is
    /// unchanged. Mirrors Android's `withSlideLayout` (cross-axis portion).
    func withSlideCrossAxis(forceFillCross: Bool, horizontal: Bool) -> NativeDisplayNode {
        guard forceFillCross else { return self }
        let base = layout ?? Layout()
        let newLayout: Layout
        if horizontal {
            newLayout = Layout(
                width: base.width,
                height: .matchParent,
                aspectRatio: base.aspectRatio,
                offset: base.offset,
                padding: base.padding,
                arrangement: base.arrangement
            )
        } else {
            newLayout = Layout(
                width: .matchParent,
                height: base.height,
                aspectRatio: base.aspectRatio,
                offset: base.offset,
                padding: base.padding,
                arrangement: base.arrangement
            )
        }
        return withLayout(newLayout)
    }
}

// MARK: - Flow Gallery Navigation Arrows

/// Navigation arrows for the flow modes. Visually identical to `GalleryArrows`
/// but driven by explicit `onPrevious`/`onNext` closures (which scroll a
/// `ScrollViewProxy`) instead of a page binding, since flow modes use a free
/// `ScrollView` rather than a `TabView`. Wrap-around on the edges follows
/// `infiniteScroll` (loop = arrows/autoscroll only, §4.1).
struct FlowGalleryArrows: View {
    let currentPage: Int
    let pageCount: Int
    let config: GalleryConfig
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        let arrowStyle = config.arrowStyle ?? ArrowStyle()
        let arrowColor = ColorParser.parse(arrowStyle.color) ?? .white
        let arrowBgColor = arrowStyle.backgroundColor.flatMap { ColorParser.parse($0) }

        if config.orientation == .horizontal {
            HStack {
                Button(action: onPrevious) {
                    arrowIcon(systemName: "chevron.left", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == 0)

                Spacer()

                Button(action: onNext) {
                    arrowIcon(systemName: "chevron.right", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == pageCount - 1)
            }
            .padding(.horizontal, 16)
        } else {
            VStack {
                Button(action: onPrevious) {
                    arrowIcon(systemName: "chevron.up", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == 0)

                Spacer()

                Button(action: onNext) {
                    arrowIcon(systemName: "chevron.down", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == pageCount - 1)
            }
            .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private func arrowIcon(systemName: String, style: ArrowStyle, color: Color, bgColor: Color?) -> some View {
        Image(systemName: systemName)
            .font(.system(size: style.size))
            .foregroundColor(color)
            .padding(style.padding)
            .background(bgColor.map { AnyView($0.clipShape(Circle())) } ?? AnyView(EmptyView()))
    }
}

// MARK: - Gallery Navigation Arrows

struct GalleryArrows: View {
    @Binding var currentPage: Int
    let pageCount: Int
    let config: GalleryConfig
    
    var body: some View {
        let arrowStyle = config.arrowStyle ?? ArrowStyle()
        let arrowColor = ColorParser.parse(arrowStyle.color) ?? .white
        let arrowBgColor = arrowStyle.backgroundColor.flatMap { ColorParser.parse($0) }
        
        if config.orientation == .horizontal {
            HStack {
                // Previous arrow
                Button(action: {
                    withAnimation {
                        if config.infiniteScroll && currentPage == 0 {
                            NDLogger.d(Self.self, "Gallery arrow: wrap-around to last page \(pageCount - 1)")
                            currentPage = pageCount - 1
                        } else {
                            NDLogger.d(Self.self, "Gallery arrow: previous page \(currentPage - 1)")
                            currentPage = max(0, currentPage - 1)
                        }
                    }
                }) {
                    arrowIcon(systemName: "chevron.left", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == 0)

                Spacer()

                // Next arrow
                Button(action: {
                    withAnimation {
                        if config.infiniteScroll && currentPage == pageCount - 1 {
                            NDLogger.d(Self.self, "Gallery arrow: wrap-around to page 0")
                            currentPage = 0
                        } else {
                            NDLogger.d(Self.self, "Gallery arrow: next page \(currentPage + 1)")
                            currentPage = min(pageCount - 1, currentPage + 1)
                        }
                    }
                }) {
                    arrowIcon(systemName: "chevron.right", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == pageCount - 1)
            }
            .padding(.horizontal, 16)
        } else {
            VStack {
                // Previous arrow
                Button(action: {
                    withAnimation {
                        if config.infiniteScroll && currentPage == 0 {
                            NDLogger.d(Self.self, "Gallery arrow (vertical): wrap-around to last page \(pageCount - 1)")
                            currentPage = pageCount - 1
                        } else {
                            NDLogger.d(Self.self, "Gallery arrow (vertical): previous page \(currentPage - 1)")
                            currentPage = max(0, currentPage - 1)
                        }
                    }
                }) {
                    arrowIcon(systemName: "chevron.up", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == 0)

                Spacer()

                // Next arrow
                Button(action: {
                    withAnimation {
                        if config.infiniteScroll && currentPage == pageCount - 1 {
                            NDLogger.d(Self.self, "Gallery arrow (vertical): wrap-around to page 0")
                            currentPage = 0
                        } else {
                            NDLogger.d(Self.self, "Gallery arrow (vertical): next page \(currentPage + 1)")
                            currentPage = min(pageCount - 1, currentPage + 1)
                        }
                    }
                }) {
                    arrowIcon(systemName: "chevron.down", style: arrowStyle, color: arrowColor, bgColor: arrowBgColor)
                }
                .disabled(!config.infiniteScroll && currentPage == pageCount - 1)
            }
            .padding(.vertical, 16)
        }
    }
    
    @ViewBuilder
    private func arrowIcon(systemName: String, style: ArrowStyle, color: Color, bgColor: Color?) -> some View {
        Image(systemName: systemName)
            .font(.system(size: style.size))
            .foregroundColor(color)
            .padding(style.padding)
            .background(bgColor.map { AnyView($0.clipShape(Circle())) } ?? AnyView(EmptyView()))
    }
}

// MARK: - Gallery Page Indicators

struct GalleryIndicators: View {
    let currentPage: Int
    let pageCount: Int
    let config: GalleryConfig
    
    var body: some View {
        let indicatorStyle = config.indicatorStyle ?? IndicatorStyle()
        let activeColor = ColorParser.parse(indicatorStyle.activeColor) ?? .blue
        let inactiveColor = ColorParser.parse(indicatorStyle.inactiveColor) ?? .gray.opacity(0.5)
        
        VStack {
            if indicatorStyle.position == "top" {
                indicatorRow(style: indicatorStyle, activeColor: activeColor, inactiveColor: inactiveColor)
                    .padding(.top, 16)
                Spacer()
            } else {
                Spacer()
                indicatorRow(style: indicatorStyle, activeColor: activeColor, inactiveColor: inactiveColor)
                    .padding(.bottom, 16)
            }
        }
    }
    
    @ViewBuilder
    private func indicatorRow(style: IndicatorStyle, activeColor: Color, inactiveColor: Color) -> some View {
        if config.orientation == .horizontal {
            HStack(spacing: style.spacing) {
                ForEach(0..<pageCount, id: \.self) { index in
                    indicatorDot(
                        isActive: index == currentPage,
                        style: style,
                        activeColor: activeColor,
                        inactiveColor: inactiveColor
                    )
                }
            }
        } else {
            VStack(spacing: style.spacing) {
                ForEach(0..<pageCount, id: \.self) { index in
                    indicatorDot(
                        isActive: index == currentPage,
                        style: style,
                        activeColor: activeColor,
                        inactiveColor: inactiveColor
                    )
                }
            }
        }
    }
    
    @ViewBuilder
    private func indicatorDot(isActive: Bool, style: IndicatorStyle, activeColor: Color, inactiveColor: Color) -> some View {
        if style.shape == "circle" {
            Circle()
                .fill(isActive ? activeColor : inactiveColor)
                .frame(width: style.size, height: style.size)
        } else {
            RoundedRectangle(cornerRadius: 2)
                .fill(isActive ? activeColor : inactiveColor)
                .frame(width: style.size, height: style.size)
        }
    }
}
