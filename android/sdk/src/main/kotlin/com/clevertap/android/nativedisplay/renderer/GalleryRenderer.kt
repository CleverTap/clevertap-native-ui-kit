@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package com.clevertap.android.nativedisplay.renderer

import android.annotation.SuppressLint
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.clevertap.android.nativedisplay.bridge.ViewedSlidesTracker
import com.clevertap.android.nativedisplay.evaluator.VariableEvaluator
import com.clevertap.android.nativedisplay.handler.ActionHandler
import com.clevertap.android.nativedisplay.internal.NDLogger
import com.clevertap.android.nativedisplay.listener.NativeDisplayComponentListener
import com.clevertap.android.nativedisplay.models.ActionTriggers
import com.clevertap.android.nativedisplay.models.ArrowStyle
import com.clevertap.android.nativedisplay.models.Dimension
import com.clevertap.android.nativedisplay.models.DimensionUnit
import com.clevertap.android.nativedisplay.models.GalleryConfig
import com.clevertap.android.nativedisplay.models.GalleryMode
import com.clevertap.android.nativedisplay.models.IndicatorPosition
import com.clevertap.android.nativedisplay.models.IndicatorShape
import com.clevertap.android.nativedisplay.models.IndicatorStyle
import com.clevertap.android.nativedisplay.models.Layout
import com.clevertap.android.nativedisplay.models.NativeDisplayContainer
import com.clevertap.android.nativedisplay.models.NativeDisplayElement
import com.clevertap.android.nativedisplay.models.NativeDisplayNode
import com.clevertap.android.nativedisplay.models.Orientation
import com.clevertap.android.nativedisplay.models.SnapBehavior
import com.clevertap.android.nativedisplay.models.SpecialDimension
import com.clevertap.android.nativedisplay.models.Style
import kotlinx.collections.immutable.PersistentMap
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch

/**
 * Main gallery renderer that routes to the appropriate implementation based on mode.
 */
@Composable
internal fun RenderGallery(
    container: NativeDisplayContainer,
    resolvedStyles: PersistentMap<String, Style>,
    evaluator: VariableEvaluator,
    modifier: Modifier = Modifier,
    actionHandler: ActionHandler? = null,
    componentListener: NativeDisplayComponentListener? = null,
    rootHeightPx: Float = 0f,
) {
    val config = container.galleryConfig ?: GalleryConfig()

    when (config.mode) {
        GalleryMode.SNAPPING -> {
            RenderSnappingGallery(
                container = container,
                config = config,
                resolvedStyles = resolvedStyles,
                evaluator = evaluator,
                modifier = modifier,
                actionHandler = actionHandler,
                componentListener = componentListener,
                rootHeightPx = rootHeightPx,
            )
        }

        GalleryMode.FREE_FLOW -> {
            RenderFreeFlowGallery(
                container = container,
                config = config,
                resolvedStyles = resolvedStyles,
                evaluator = evaluator,
                modifier = modifier,
                actionHandler = actionHandler,
                componentListener = componentListener,
                rootHeightPx = rootHeightPx,
            )
        }

        GalleryMode.FREE_FLOW_GRID -> {
            RenderFreeFlowGridGallery(
                container = container,
                config = config,
                resolvedStyles = resolvedStyles,
                evaluator = evaluator,
                modifier = modifier,
                actionHandler = actionHandler,
                componentListener = componentListener,
                rootHeightPx = rootHeightPx,
            )
        }
    }
}

/**
 * Remember a gallery's [LazyListState] keyed to the identity of the unit it
 * belongs to (SDK-6497).
 *
 * `rememberLazyListState()` (which is just `rememberSaveable(saver = ...)` with no
 * input key) persists its state across recompositions AND across whatever config
 * is next composed at the same slot position. When a slot refreshes with a NEW
 * display unit (e.g. carousel-01 → carousel-02), Compose reuses the old scroll
 * position, so the new carousel opens already scrolled to the previous slide
 * instead of its `initialPage`. iOS resets per unit; this matches that.
 *
 * Fix: tie the remembered state to a value-based identity of the gallery —
 * the gallery node id plus the ordered slide keys (the child ids) plus the
 * initial page. A DIFFERENT unit changes those inputs, so a fresh state is
 * created and scroll resets to `initialPage`. The SAME unit recomposing (and a
 * config change such as rotation, since this is still `rememberSaveable`) keeps
 * identical inputs, so the scroll position is preserved. `slideKeys` is the same
 * value already fed to the list's item keys, so it tracks the children exactly.
 *
 * Uses only signature-stable APIs (`rememberSaveable`, `LazyListState.Saver`,
 * the `LazyListState(index, offset)` constructor) — ABI-safe across
 * compose-foundation 1.5+, consistent with the rest of this file.
 */
@Composable
private fun rememberGalleryListState(
    container: NativeDisplayContainer,
    slideKeys: List<String>,
    initialPage: Int,
): LazyListState =
    rememberSaveable(
        container.id,
        slideKeys,
        initialPage,
        saver = LazyListState.Saver,
    ) {
        LazyListState(
            firstVisibleItemIndex = initialPage,
            firstVisibleItemScrollOffset = 0,
        )
    }

/**
 * Fires a per-slide impression (`Notification Viewed` carrying `wzrk_index`) once per
 * `(unitId, slideIndex)` per unit impression (FR8). Gallery-only — additive to the
 * unit-level impression fired by `TrackNotificationViewed`.
 *
 * Trigger: a slide is impressed when it becomes the **settled** current slide. We observe
 * [LazyListState.isScrollInProgress] and, on each settle (scroll stops / fling decay
 * complete), read the mode's own [currentPage] (viewport-center for snapping, leading-edge
 * for flow) and fire for that index. `snapshotFlow` emits its initial value, so the first
 * slide on initial display (no scroll yet) is impressed too. Every mid-scroll index the
 * carousel merely passes through is NOT impressed.
 *
 * Dedup: gated by [ViewedSlidesTracker.markViewedIfNew] — swiping back to an already-seen
 * slide does not re-fire. On real unit exit (NOT an Activity configuration change) the unit's
 * slide keys are cleared, so a scrolled-out-and-back carousel re-fires as a fresh impression
 * — mirroring `TrackNotificationViewed` / [com.clevertap.android.nativedisplay.bridge.ViewedUnitsTracker].
 *
 * No-op when there is no [ActionHandler] or no `unitId` (preview / raw-JSON paths with no
 * attribution wired).
 */
@Composable
private fun TrackSlideImpressions(
    actionHandler: ActionHandler?,
    children: List<NativeDisplayNode>,
    lazyListState: LazyListState,
    currentPage: () -> Int,
) {
    val unitId = actionHandler?.unitId ?: return
    val context = LocalContext.current
    val activity = remember(context) { context.findActivity() }

    LaunchedEffect(unitId, children) {
        snapshotFlow { lazyListState.isScrollInProgress }
            .filter { scrolling -> !scrolling }
            .collect {
                val index = currentPage()
                if (index in children.indices &&
                    ViewedSlidesTracker.markViewedIfNew(unitId, index)
                ) {
                    // Pass the settled slide's node action (not just id/index) so the bridge
                    // can build click-style attribution extras from its BE-injected metadata.
                    val node = children[index]
                    actionHandler.fireSlideViewed(
                        index = index,
                        elementId = node.id,
                        action = node.actions?.get(ActionTriggers.ON_CLICK)
                    )
                }
            }
    }

    DisposableEffect(unitId) {
        onDispose {
            if (activity?.isChangingConfigurations != true) {
                ViewedSlidesTracker.remove(unitId)
            }
        }
    }
}

/**
 * Mode 1: Snapping Gallery
 * - Full-size items with snap behavior
 * - Peek shows partial adjacent items via contentPadding
 * - Supports auto-scroll, indicators, arrows
 *
 * Implementation note: this used to be built on `HorizontalPager` / `VerticalPager`
 * + `rememberPagerState`. Those APIs had an ABI break between compose-foundation
 * 1.6 and 1.7 (`beyondBoundsPageCount` → `beyondViewportPageCount`) — different
 * Kotlin mangled symbols, so the SDK's compiled bytecode crashed with
 * `NoSuchMethodError` against any client running a different Compose minor
 * version. To keep the SDK Compose-version-agnostic we rebuild the snapping
 * behavior on top of `LazyRow` / `LazyColumn` + `rememberSnapFlingBehavior`,
 * all of which have been signature-stable across compose-foundation 1.5+.
 *
 * Close-enough parity with Pager: snap timing/inertia differ slightly because
 * the fling behavior is the foundation snap fling, not Pager's custom decay.
 */
@SuppressLint("UnusedBoxWithConstraintsScope")
@Composable
internal fun RenderSnappingGallery(
    container: NativeDisplayContainer,
    config: GalleryConfig,
    resolvedStyles: PersistentMap<String, Style>,
    evaluator: VariableEvaluator,
    modifier: Modifier = Modifier,
    actionHandler: ActionHandler? = null,
    componentListener: NativeDisplayComponentListener? = null,
    rootHeightPx: Float = 0f,
) {
    if (container.children.isEmpty()) return

    val pageCount = container.children.size
    val slideKeys = remember(container.children) { collisionSafeSlideKeys(container.children) }
    val initialPage = config.initialPage.coerceIn(0, maxOf(0, pageCount - 1))
    val lazyListState = rememberGalleryListState(container, slideKeys, initialPage)
    val scope = rememberCoroutineScope()

    // "Current page" is the item whose extent covers the viewport center. With
    // peek enabled, the first visible index lags behind by one — using the
    // viewport-center calculation keeps indicator/arrow state correct for both
    // peek and non-peek configurations.
    val currentPage by remember(lazyListState) {
        derivedStateOf { lazyListState.currentPageByViewportCenter() }
    }

    // FR8: per-slide impressions (additive to the unit-level Notification Viewed).
    TrackSlideImpressions(
        actionHandler = actionHandler,
        children = container.children,
        lazyListState = lazyListState,
        currentPage = { currentPage },
    )

    // Manual snap-to-nearest-item after fling settles. We DON'T use
    // `rememberSnapFlingBehavior` because its return type was widened from
    // `FlingBehavior` to `TargetedFlingBehavior` between compose-foundation
    // 1.6 → 1.7 — JVM treats return type as part of the method signature, so
    // a call compiled against 1.6 doesn't resolve at runtime against 1.7.
    //
    // Instead: observe `isScrollInProgress` via `snapshotFlow`, and when the
    // list settles (scroll stops, fling decay complete) animate to the
    // nearest item. `snapshotFlow` + `isScrollInProgress` + `animateScrollToItem`
    // have all been signature-stable since Compose 1.0. The cost is a small
    // post-fling correction jump instead of a smoothly-snapped fling, which
    // is acceptable for a gallery slideshow.
    LaunchedEffect(lazyListState) {
        snapshotFlow { lazyListState.isScrollInProgress }
            .filter { scrolling -> !scrolling }
            .collect {
                val target = lazyListState.currentPageByViewportCenter()
                val atTarget = lazyListState.firstVisibleItemIndex == target &&
                               lazyListState.firstVisibleItemScrollOffset == 0
                if (!atTarget) {
                    lazyListState.animateScrollToItem(target)
                }
            }
    }

    Box(modifier = modifier) {
        val peekBefore = config.peek.before.dp
        val peekAfter = config.peek.after.dp
        val hasPeek = pageCount > 1 && (peekBefore > 0.dp || peekAfter > 0.dp)

        // Auto-scroll
        if (config.autoScrollInterval > 0 && pageCount > 1) {
            LaunchedEffect(currentPage) {
                delay(config.autoScrollInterval)
                val nextPage = if (config.infiniteScroll) {
                    (currentPage + 1) % pageCount
                } else {
                    (currentPage + 1).coerceAtMost(pageCount - 1)
                }
                if (nextPage != currentPage) {
                    lazyListState.animateScrollToItem(nextPage)
                }
            }
        }

        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            // Each "page" is sized to the container's full extent minus the
            // peek padding — exactly what `HorizontalPager` did automatically.
            val pageWidth = (maxWidth - peekBefore - peekAfter).coerceAtLeast(0.dp)
            val pageHeight = (maxHeight - peekBefore - peekAfter).coerceAtLeast(0.dp)

            if (config.orientation == Orientation.HORIZONTAL) {
                LazyRow(
                    state = lazyListState,
                    modifier = Modifier.fillMaxWidth(),
                    contentPadding = if (hasPeek) PaddingValues(start = peekBefore, end = peekAfter)
                                     else PaddingValues(0.dp),
                    horizontalArrangement = Arrangement.spacedBy(config.spacing.dp),
                ) {
                    itemsIndexed(container.children, key = { index, _ -> slideKeys[index] }) { _, child ->
                        Box(modifier = Modifier.width(pageWidth)) {
                            RenderNode(
                                node = child,
                                resolvedStyles = resolvedStyles,
                                evaluator = evaluator,
                                modifier = Modifier.fillMaxWidth(),
                                actionHandler = actionHandler,
                                componentListener = componentListener,
                                rootHeightPx = rootHeightPx,
                            )
                        }
                    }
                }
            } else {
                LazyColumn(
                    state = lazyListState,
                    modifier = Modifier.fillMaxHeight(),
                    contentPadding = if (hasPeek) PaddingValues(top = peekBefore, bottom = peekAfter)
                                     else PaddingValues(0.dp),
                    verticalArrangement = Arrangement.spacedBy(config.spacing.dp),
                ) {
                    itemsIndexed(container.children, key = { index, _ -> slideKeys[index] }) { _, child ->
                        Box(modifier = Modifier.height(pageHeight)) {
                            RenderNode(
                                node = child,
                                resolvedStyles = resolvedStyles,
                                evaluator = evaluator,
                                modifier = Modifier.fillMaxHeight(),
                                actionHandler = actionHandler,
                                componentListener = componentListener,
                                rootHeightPx = rootHeightPx,
                            )
                        }
                    }
                }
            }

            // Navigation arrows
            if (config.showArrows && pageCount > 1) {
                RenderGalleryArrows(
                    currentPage = currentPage,
                    pageCount = pageCount,
                    config = config,
                    onPrevious = {
                        scope.launch {
                            val prevPage = if (config.infiniteScroll && currentPage == 0) {
                                pageCount - 1
                            } else {
                                (currentPage - 1).coerceAtLeast(0)
                            }
                            lazyListState.animateScrollToItem(prevPage)
                        }
                    },
                    onNext = {
                        scope.launch {
                            val nextPage = if (config.infiniteScroll && currentPage == pageCount - 1) {
                                0
                            } else {
                                (currentPage + 1).coerceAtMost(pageCount - 1)
                            }
                            lazyListState.animateScrollToItem(nextPage)
                        }
                    },
                    modifier = Modifier.align(Alignment.Center)
                )
            }

            // Page indicators
            if (config.showIndicators && pageCount > 1) {
                RenderGalleryIndicators(
                    currentPage = currentPage,
                    pageCount = pageCount,
                    config = config,
                    modifier = Modifier.align(
                        when (config.indicatorStyle?.position) {
                            IndicatorPosition.TOP -> Alignment.TopCenter
                            IndicatorPosition.LEFT -> Alignment.CenterStart
                            IndicatorPosition.RIGHT -> Alignment.CenterEnd
                            else -> Alignment.BottomCenter
                        }
                    )
                )
            }
        }
    }
}

/**
 * The item whose extent covers the viewport center. Replaces
 * `PagerState.currentPage`, which Pager exposed but LazyListState doesn't.
 *
 * Falls back to `firstVisibleItemIndex` if the viewport is empty (e.g. while
 * the list is still measuring). Works for both horizontal and vertical
 * orientations because `LazyListItemInfo.offset` is in the scroll direction.
 */
private fun LazyListState.currentPageByViewportCenter(): Int {
    val info = layoutInfo
    val visible = info.visibleItemsInfo
    if (visible.isEmpty()) return firstVisibleItemIndex
    val viewportCenter = (info.viewportStartOffset + info.viewportEndOffset) / 2
    return visible.firstOrNull { item ->
        item.offset <= viewportCenter && item.offset + item.size > viewportCenter
    }?.index ?: firstVisibleItemIndex
}

/**
 * Mode 2: Free Flow - per-slide sizing (the dashboard carousel mode).
 *
 * Each slide keeps **its own `width`** (horizontal) / `height` (vertical). A
 * percent value resolves against the *resolved* carousel content extent — the
 * gallery box is bounded up front (via `aspectRatio` on the root), so
 * `BoxWithConstraints` gives us a definite `maxWidth`/`maxHeight` and we compute
 * each slide's main-axis size **explicitly** as `carousel × percent / 100`.
 *
 * This is the W1 fix: previously the child's `width.percent` reached
 * `applySizing` as `fillMaxWidth(fraction)`, which measures against the LazyRow's
 * *unbounded* main axis and collapses the slide to ~0. We now size the slide
 * `Box` explicitly and neutralise the child's own main-axis dimension so the
 * fraction is never applied against the scroll axis.
 *
 * W2: flow-mode chrome (arrows / dots / autoscroll / loop), full-height default
 * for slides with no declared height, and optional snap-to-viewport.
 *
 * Use cases: dashboard carousels (per-slide % width + peek), tag lists, chips.
 */
@SuppressLint("UnusedBoxWithConstraintsScope")
@Composable
internal fun RenderFreeFlowGallery(
    container: NativeDisplayContainer,
    config: GalleryConfig,
    resolvedStyles: PersistentMap<String, Style>,
    evaluator: VariableEvaluator,
    modifier: Modifier = Modifier,
    actionHandler: ActionHandler? = null,
    componentListener: NativeDisplayComponentListener? = null,
    rootHeightPx: Float = 0f,
) {
    if (container.children.isEmpty()) return

    val pageCount = container.children.size
    val slideKeys = remember(container.children) { collisionSafeSlideKeys(container.children) }
    val initialPage = config.initialPage.coerceIn(0, maxOf(0, pageCount - 1))
    val lazyListState = rememberGalleryListState(container, slideKeys, initialPage)
    val snapToViewport = config.isFlowSnapEnabled()

    // W7 parity: in a peek carousel ~2.5 slides are visible, so the viewport
    // center lands on the 2nd slide (index 1) at rest. The "current" slide for
    // dots / arrows must instead be the LEADING (first-visible) slide — index 0
    // at rest — matching snap targeting. Snapping keeps viewport-center.
    val currentPage by remember(lazyListState, container.children.size) {
        derivedStateOf {
            // At the physical end of a peek carousel the last slide can never become
            // the leading slide, so nearestLeadingEdgeIndex() saturates below the last
            // index — leaving the final dot unselectable. Clamp to the last index when
            // scrolled to the end so the last indicator activates.
            val count = container.children.size
            if (count > 0 && !lazyListState.canScrollForward && lazyListState.canScrollBackward) {
                count - 1
            } else {
                lazyListState.nearestLeadingEdgeIndex()
            }
        }
    }

    // FR8: per-slide impressions (additive to the unit-level Notification Viewed).
    TrackSlideImpressions(
        actionHandler = actionHandler,
        children = container.children,
        lazyListState = lazyListState,
        currentPage = { currentPage },
    )

    BoxWithConstraints(modifier = modifier) {
        val carouselWidth = this.maxWidth
        val carouselHeight = this.maxHeight
        // A gallery box with no aspectRatio / fixed cross-axis (e.g. a tag-list
        // free_flow with wrap-content height) has an unbounded cross axis. Only
        // stretch slides to it when it is actually bounded; otherwise keep the
        // pre-existing wrap behaviour so those galleries don't collapse/overflow.
        val widthBounded = this.constraints.hasBoundedWidth
        val heightBounded = this.constraints.hasBoundedHeight

        if (config.orientation == Orientation.HORIZONTAL) {
            LazyRow(
                state = lazyListState,
                modifier = if (heightBounded) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(config.spacing.dp),
            ) {
                itemsIndexed(container.children, key = { index, _ -> slideKeys[index] }) { _, child ->
                    val slideWidth = if (widthBounded) {
                        slideMainAxisDp(child.layout?.width, carouselWidth, config.spacing.dp)
                    } else null
                    val fillCross = heightBounded && child.shouldFillCrossAxis(horizontal = true)
                    val slideChild = child.withSlideLayout(
                        forceFillMain = slideWidth != null,
                        forceFillCross = fillCross,
                        horizontal = true,
                    )
                    var boxMod: Modifier = Modifier
                    if (slideWidth != null) boxMod = boxMod.width(slideWidth)
                    if (fillCross) boxMod = boxMod.fillMaxHeight()
                    Box(modifier = boxMod) {
                        RenderNode(
                            node = slideChild,
                            resolvedStyles = resolvedStyles,
                            evaluator = evaluator,
                            modifier = Modifier,
                            actionHandler = actionHandler,
                            componentListener = componentListener,
                            rootHeightPx = rootHeightPx,
                        )
                    }
                }
            }
        } else {
            LazyColumn(
                state = lazyListState,
                modifier = if (widthBounded) Modifier.fillMaxSize() else Modifier.fillMaxHeight(),
                verticalArrangement = Arrangement.spacedBy(config.spacing.dp),
            ) {
                itemsIndexed(container.children, key = { index, _ -> slideKeys[index] }) { _, child ->
                    val slideHeight = if (heightBounded) {
                        slideMainAxisDp(child.layout?.height, carouselHeight, config.spacing.dp)
                    } else null
                    val fillCross = widthBounded && child.shouldFillCrossAxis(horizontal = false)
                    val slideChild = child.withSlideLayout(
                        forceFillMain = slideHeight != null,
                        forceFillCross = fillCross,
                        horizontal = false,
                    )
                    var boxMod: Modifier = Modifier
                    if (slideHeight != null) boxMod = boxMod.height(slideHeight)
                    if (fillCross) boxMod = boxMod.fillMaxWidth()
                    Box(modifier = boxMod) {
                        RenderNode(
                            node = slideChild,
                            resolvedStyles = resolvedStyles,
                            evaluator = evaluator,
                            modifier = Modifier,
                            actionHandler = actionHandler,
                            componentListener = componentListener,
                            rootHeightPx = rootHeightPx,
                        )
                    }
                }
            }
        }

        FlowGalleryBehaviors(
            lazyListState = lazyListState,
            config = config,
            pageCount = pageCount,
            snapToViewport = snapToViewport,
        )

        FlowGalleryChrome(
            lazyListState = lazyListState,
            config = config,
            pageCount = pageCount,
            currentPage = currentPage,
        )
    }
}

/**
 * Mode 3: Free Flow - Grid with Peek
 * - Fixed number of items per view (e.g., 2.5 items)
 * - Equal-sized items, natural scrolling
 * - Peek via itemsPerView (2.5 = 2 full + 0.5 peek on each side)
 * - Use case: Product grids, movie posters
 */
@SuppressLint("UnusedBoxWithConstraintsScope")
@Composable
internal fun RenderFreeFlowGridGallery(
    container: NativeDisplayContainer,
    config: GalleryConfig,
    resolvedStyles: PersistentMap<String, Style>,
    evaluator: VariableEvaluator,
    modifier: Modifier = Modifier,
    actionHandler: ActionHandler? = null,
    componentListener: NativeDisplayComponentListener? = null,
    rootHeightPx: Float = 0f,
) {
    if (container.children.isEmpty()) return

    val pageCount = container.children.size
    val slideKeys = remember(container.children) { collisionSafeSlideKeys(container.children) }
    val initialPage = config.initialPage.coerceIn(0, maxOf(0, pageCount - 1))
    val lazyListState = rememberGalleryListState(container, slideKeys, initialPage)
    val snapToViewport = config.isFlowSnapEnabled()

    // W7 parity: drive the dots / arrows from the LEADING (first-visible) slide
    // rather than the viewport center, so index 0 is active at initial rest in
    // a peek grid. See RenderFreeFlowGallery for the rationale.
    val currentPage by remember(lazyListState, container.children.size) {
        derivedStateOf {
            // At the physical end of a peek carousel the last slide can never become
            // the leading slide, so nearestLeadingEdgeIndex() saturates below the last
            // index — leaving the final dot unselectable. Clamp to the last index when
            // scrolled to the end so the last indicator activates.
            val count = container.children.size
            if (count > 0 && !lazyListState.canScrollForward && lazyListState.canScrollBackward) {
                count - 1
            } else {
                lazyListState.nearestLeadingEdgeIndex()
            }
        }
    }

    // FR8: per-slide impressions (additive to the unit-level Notification Viewed).
    TrackSlideImpressions(
        actionHandler = actionHandler,
        children = container.children,
        lazyListState = lazyListState,
        currentPage = { currentPage },
    )

    BoxWithConstraints(modifier = modifier) {
        val containerWidth = this.maxWidth
        val containerHeight = this.maxHeight
        val widthBounded = this.constraints.hasBoundedWidth
        val heightBounded = this.constraints.hasBoundedHeight

        if (config.orientation == Orientation.HORIZONTAL) {
            // Calculate item width based on itemsPerView
            val itemsPerView = config.effectiveItemsPerView.coerceAtLeast(0.1f)
            val totalSpacing = config.spacing.dp * (itemsPerView - 1)
            val itemWidth = (containerWidth - totalSpacing) / itemsPerView

            // Calculate peek offset for centering
            val fullItems = itemsPerView.toInt()
            val partialItem = itemsPerView - fullItems
            val peekOffset = if (partialItem > 0) {
                itemWidth * partialItem / 2f
            } else {
                0.dp
            }

            LazyRow(
                state = lazyListState,
                modifier = if (heightBounded) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
                contentPadding = PaddingValues(horizontal = peekOffset),
                horizontalArrangement = Arrangement.spacedBy(config.spacing.dp)
            ) {
                itemsIndexed(container.children, key = { index, _ -> slideKeys[index] }) { _, child ->
                    // Grid forces every slide to the computed item width (own
                    // width ignored). Full-height default (D1): fill the carousel
                    // height unless the slide declares its own height/aspectRatio.
                    val fillCross = heightBounded && child.shouldFillCrossAxis(horizontal = true)
                    val slideChild = child.withSlideLayout(
                        forceFillMain = true,
                        forceFillCross = fillCross,
                        horizontal = true,
                    )
                    var boxMod: Modifier = Modifier.width(itemWidth)
                    if (fillCross) boxMod = boxMod.fillMaxHeight()
                    Box(modifier = boxMod) {
                        RenderNode(
                            node = slideChild,
                            resolvedStyles = resolvedStyles,
                            evaluator = evaluator,
                            modifier = Modifier,
                            actionHandler = actionHandler,
                            componentListener = componentListener,
                            rootHeightPx = rootHeightPx,
                        )
                    }
                }
            }
        } else {
            // Calculate item height based on itemsPerView
            val itemsPerView = config.effectiveItemsPerView.coerceAtLeast(0.1f)
            val totalSpacing = config.spacing.dp * (itemsPerView - 1)
            val itemHeight = (containerHeight - totalSpacing) / itemsPerView

            // Calculate peek offset for centering
            val fullItems = itemsPerView.toInt()
            val partialItem = itemsPerView - fullItems
            val peekOffset = if (partialItem > 0) {
                itemHeight * partialItem / 2f
            } else {
                0.dp
            }

            LazyColumn(
                state = lazyListState,
                modifier = if (widthBounded) Modifier.fillMaxSize() else Modifier.fillMaxHeight(),
                contentPadding = PaddingValues(vertical = peekOffset),
                verticalArrangement = Arrangement.spacedBy(config.spacing.dp)
            ) {
                itemsIndexed(container.children, key = { index, _ -> slideKeys[index] }) { _, child ->
                    val fillCross = widthBounded && child.shouldFillCrossAxis(horizontal = false)
                    val slideChild = child.withSlideLayout(
                        forceFillMain = true,
                        forceFillCross = fillCross,
                        horizontal = false,
                    )
                    var boxMod: Modifier = Modifier.height(itemHeight)
                    if (fillCross) boxMod = boxMod.fillMaxWidth()
                    Box(modifier = boxMod) {
                        RenderNode(
                            node = slideChild,
                            resolvedStyles = resolvedStyles,
                            evaluator = evaluator,
                            modifier = Modifier,
                            actionHandler = actionHandler,
                            componentListener = componentListener,
                            rootHeightPx = rootHeightPx,
                        )
                    }
                }
            }
        }

        FlowGalleryBehaviors(
            lazyListState = lazyListState,
            config = config,
            pageCount = pageCount,
            snapToViewport = snapToViewport,
        )

        FlowGalleryChrome(
            lazyListState = lazyListState,
            config = config,
            pageCount = pageCount,
            currentPage = currentPage,
        )
    }
}

/**
 * Shared behaviours for the flow modes (`free_flow`, `free_flow_grid`):
 * snap-to-viewport settle, auto-scroll, and loop. Kept separate from
 * [RenderSnappingGallery], which is intentionally left unchanged.
 */
@Composable
private fun FlowGalleryBehaviors(
    lazyListState: LazyListState,
    config: GalleryConfig,
    pageCount: Int,
    snapToViewport: Boolean,
) {
    // Snap-to-viewport (leading-edge / start, per D2). Implemented with the same
    // snapshotFlow settle approach as the snapping gallery — ABI-safe, avoids
    // `rememberSnapFlingBehavior` whose return type changed between
    // compose-foundation 1.6 and 1.7.
    if (snapToViewport && pageCount > 1) {
        LaunchedEffect(lazyListState) {
            snapshotFlow { lazyListState.isScrollInProgress }
                .filter { scrolling -> !scrolling }
                .collect {
                    // At the physical end the last slide is already fully visible
                    // (trailing-aligned), but its leading edge can't reach the viewport
                    // start — so nearestLeadingEdgeIndex() would resolve to the 2nd-last
                    // slide and snap back, clipping the last one. Hold at the end instead;
                    // only snap-to-leading while there is still content to scroll forward.
                    if (lazyListState.canScrollForward) {
                        val target = lazyListState.nearestLeadingEdgeIndex()
                        val atTarget = lazyListState.firstVisibleItemIndex == target &&
                            lazyListState.firstVisibleItemScrollOffset == 0
                        if (!atTarget) {
                            lazyListState.animateScrollToItem(target)
                        }
                    }
                }
        }
    }

    // Auto-scroll: advance one slide per interval; at the physical end loop back to
    // the first slide when infiniteScroll, otherwise stop. Driven by a self-
    // rescheduling loop keyed on canScrollForward (NOT currentPage): in a peek
    // carousel the leading index saturates below the last slide, so a modulo wrap
    // on currentPage could never reach 0 and the loop stalled at the end.
    if (config.autoScrollInterval > 0 && pageCount > 1) {
        LaunchedEffect(lazyListState, config.autoScrollInterval, config.infiniteScroll) {
            while (true) {
                delay(config.autoScrollInterval)
                if (lazyListState.isScrollInProgress) continue
                when {
                    lazyListState.canScrollForward ->
                        lazyListState.animateScrollToItem(lazyListState.firstVisibleItemIndex + 1)
                    config.infiniteScroll ->
                        lazyListState.animateScrollToItem(0)
                    else -> break
                }
            }
        }
    }
}

/**
 * Shared overlay chrome (navigation arrows + page indicators) for the flow modes.
 * Reuses [RenderGalleryArrows] / [RenderGalleryIndicators] and drives a
 * `LazyListState` directly — arrow taps scroll to the target slide's leading
 * edge (start alignment), with wrap-around when [GalleryConfig.infiniteScroll].
 */
@Composable
private fun BoxScope.FlowGalleryChrome(
    lazyListState: LazyListState,
    config: GalleryConfig,
    pageCount: Int,
    currentPage: Int,
) {
    val scope = rememberCoroutineScope()

    if (config.showArrows && pageCount > 1) {
        RenderGalleryArrows(
            currentPage = currentPage,
            pageCount = pageCount,
            config = config,
            onPrevious = {
                scope.launch {
                    val prevPage = if (config.infiniteScroll && currentPage == 0) {
                        pageCount - 1
                    } else {
                        (currentPage - 1).coerceAtLeast(0)
                    }
                    lazyListState.animateScrollToItem(prevPage)
                }
            },
            onNext = {
                scope.launch {
                    val nextPage = if (config.infiniteScroll && currentPage == pageCount - 1) {
                        0
                    } else {
                        (currentPage + 1).coerceAtMost(pageCount - 1)
                    }
                    lazyListState.animateScrollToItem(nextPage)
                }
            },
            modifier = Modifier.align(Alignment.Center),
        )
    }

    if (config.showIndicators && pageCount > 1) {
        RenderGalleryIndicators(
            currentPage = currentPage,
            pageCount = pageCount,
            config = config,
            modifier = Modifier.align(
                when (config.indicatorStyle?.position) {
                    IndicatorPosition.TOP -> Alignment.TopCenter
                    IndicatorPosition.LEFT -> Alignment.CenterStart
                    IndicatorPosition.RIGHT -> Alignment.CenterEnd
                    else -> Alignment.BottomCenter
                }
            ),
        )
    }
}

/**
 * Whether snap-to-viewport is enabled for the flow modes.
 *
 * D2 (decided): flow-mode snap aligns each slide's leading edge to the carousel
 * content start, and it is **opt-in** — continuous free scroll is the default.
 * `snapBehavior == none` is continuous. The model default is `center`; we also
 * treat `center` as continuous so existing `free_flow` configs (which never
 * snapped) do not regress and continuous remains the default. Authors opt into
 * snap with `snapBehavior: "start"` (or `"end"`); flow snap always uses
 * leading-edge (start) alignment regardless.
 */
internal fun GalleryConfig.isFlowSnapEnabled(): Boolean =
    // Indicators imply paged scroll: a fling snaps to items so each dot maps to a
    // slide. Without indicators the carousel uses natural platform fling (unless an
    // explicit start/end snapBehavior is set). BE contract: snapBehavior is sent
    // only with indicators; `none` is sent for indicator-less free_flow.
    showIndicators || snapBehavior == SnapBehavior.START || snapBehavior == SnapBehavior.END

/**
 * Resolve a slide's main-axis size for the flow modes against the *resolved*
 * carousel extent. Percent resolves explicitly (`carousel × value / 100`) so it
 * never collapses against the scrollable list's unbounded main axis (W1).
 *
 * Returns `null` when the slide should size itself via its own layout
 * (`dp`/`px`/`wrap_content`/undeclared), in which case `applySizing` handles it.
 */
internal fun slideMainAxisDp(dim: Dimension?, carouselMainAxis: Dp, spacing: Dp = 0.dp): Dp? = when {
    dim == null -> null
    dim.special == SpecialDimension.MATCH_PARENT -> carouselMainAxis
    dim.special == SpecialDimension.WRAP_CONTENT -> null
    // Percent < 100% resolves against the carousel content box LESS one inter-item
    // gap, so e.g. two 50% slides plus the gap between them fit the carousel exactly
    // instead of overflowing by `spacing`. (Container padding is already excluded
    // upstream by applyPadding before BoxWithConstraints.) The spacing itself is added
    // back by the LazyRow/LazyColumn `spacedBy(spacing)` arrangement.
    //
    // 100% (and above) must be true edge-to-edge: a hero slide fills the full carousel
    // extent at rest with no spacing-sized strip (SDK-6499). Subtracting the gap only
    // for narrower slides preserves the 2×50% exact fit. >100% stays oversized on
    // purpose. The `spacedBy(spacing)` gap still sits between slides during scroll; at
    // rest a 100% slide fills the viewport exactly.
    dim.unit == DimensionUnit.PERCENT ->
        if (dim.value >= 100f) {
            carouselMainAxis * (dim.value / 100f)
        } else {
            (carouselMainAxis - spacing).coerceAtLeast(0.dp) * (dim.value / 100f)
        }
    else -> null // dp/px are definite in a scrollable list — leave to applySizing
}

/**
 * Full-height default (D1): a slide fills the full carousel cross-axis extent
 * unless it declares its own cross-axis size (or an `aspectRatio`, which derives
 * it). `horizontal` galleries fill height; `vertical` galleries fill width.
 */
internal fun NativeDisplayNode.shouldFillCrossAxis(horizontal: Boolean): Boolean {
    val ar = layout?.aspectRatio
    if (ar != null && ar > 0f) return false
    return if (horizontal) layout?.height == null else layout?.width == null
}

/**
 * Build the slide's effective layout for a flow mode. The slide `Box` owns the
 * forced extents, so we neutralise the child's own dimension to `match_parent`
 * (→ `fillMax*` fills the box) instead of letting `applySizing` re-apply a
 * percent fraction against the scroll axis. Undeclared/unforced dimensions are
 * left untouched so `dp`/`px`/`wrap_content`/`aspectRatio` still resolve normally.
 */
internal fun NativeDisplayNode.withSlideLayout(
    forceFillMain: Boolean,
    forceFillCross: Boolean,
    horizontal: Boolean,
): NativeDisplayNode {
    val base = layout ?: Layout()
    val fillMain = if (forceFillMain) Dimension.MATCH_PARENT else null
    val fillCross = if (forceFillCross) Dimension.MATCH_PARENT else null
    val newLayout = if (horizontal) {
        base.copy(
            width = fillMain ?: base.width,
            height = fillCross ?: base.height,
        )
    } else {
        base.copy(
            height = fillMain ?: base.height,
            width = fillCross ?: base.width,
        )
    }
    return when (this) {
        is NativeDisplayContainer -> copy(layout = newLayout)
        is NativeDisplayElement -> copy(layout = newLayout)
    }
}

private const val GALLERY_LOG_TAG = "NDGallery"

/**
 * Collision-safe list keys for gallery slides.
 *
 * `LazyRow` / `LazyColumn` require every item key to be unique — two sibling
 * slides sharing an `id` make `key = { child.id }` throw
 * `IllegalArgumentException: Key "..." was already used`, which hard-crashes the
 * entire gallery (all modes). Dashboard payloads are server-driven, so a
 * duplicate sibling id is a data error we must tolerate, not crash on.
 *
 * This keeps the plain `id` as the key while ids are unique (so scroll/snap
 * state is preserved for well-formed configs), and only when a duplicate is
 * seen falls back to a composite `"$id#$index"` key for that occurrence (the
 * index makes it unique). No slide is ever dropped. A single warning is logged
 * per build when any duplicate is detected.
 */
internal fun collisionSafeSlideKeys(children: List<NativeDisplayNode>): List<String> {
    val seen = HashSet<String>(children.size)
    val keys = ArrayList<String>(children.size)
    var duplicateFound = false
    children.forEachIndexed { index, child ->
        val key = if (seen.add(child.id)) {
            child.id
        } else {
            duplicateFound = true
            // Guarantee uniqueness even against a (pathological) pre-existing
            // literal "$id#$index" key by extending the candidate until it is new.
            var candidate = "${child.id}#$index"
            while (!seen.add(candidate)) candidate += "#"
            candidate
        }
        keys.add(key)
    }
    if (duplicateFound) {
        NDLogger.w(
            GALLERY_LOG_TAG,
            "Duplicate sibling slide id(s) detected in gallery; falling back to " +
                "index-composite keys so the carousel renders without crashing. " +
                "Give each slide a unique id to silence this warning.",
        )
    }
    return keys
}

/**
 * The visible item whose leading edge is closest to the viewport start. Drives
 * the flow-mode snap-to-viewport settle (leading-edge / start alignment, D2) and
 * the flow-mode `currentPage` that feeds the dots / arrows (W7 parity): at
 * initial rest the leading edge is index 0, whereas the viewport center would
 * resolve to the 2nd slide in a peek carousel.
 */
private fun LazyListState.nearestLeadingEdgeIndex(): Int {
    val info = layoutInfo
    return leadingEdgeIndex(
        visibleIndexOffsets = info.visibleItemsInfo.map { it.index to it.offset },
        viewportStartOffset = info.viewportStartOffset,
        fallbackIndex = firstVisibleItemIndex,
    )
}

/**
 * Pure selection logic behind [nearestLeadingEdgeIndex], split out so it can be
 * unit-tested without a composed `LazyListState`. Given the visible items as
 * `(index, offset)` pairs (offset in the scroll direction), returns the index of
 * the one whose leading edge sits closest to the viewport start, falling back to
 * [fallbackIndex] when nothing is visible.
 */
internal fun leadingEdgeIndex(
    visibleIndexOffsets: List<Pair<Int, Int>>,
    viewportStartOffset: Int,
    fallbackIndex: Int,
): Int {
    if (visibleIndexOffsets.isEmpty()) return fallbackIndex
    return visibleIndexOffsets.minByOrNull { (_, offset) ->
        kotlin.math.abs(offset - viewportStartOffset)
    }?.first ?: fallbackIndex
}

/**
 * Render gallery navigation arrows.
 *
 * Takes `currentPage` + `pageCount` as plain Ints instead of a `PagerState` so
 * the snapping gallery can drive arrows from a `LazyListState`-derived index —
 * keeps this surface independent of which scroll-state primitive the parent
 * is using.
 */
@Composable
internal fun RenderGalleryArrows(
    currentPage: Int,
    pageCount: Int,
    config: GalleryConfig,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
    modifier: Modifier = Modifier
) {
    val arrowStyle = config.arrowStyle ?: ArrowStyle()
    val arrowColor = parseColor(arrowStyle.color) ?: Color.Black
    val arrowBgColor = arrowStyle.backgroundColor?.let { parseColor(it) }

    val arrowModifier = Modifier
        .size((arrowStyle.size + arrowStyle.padding * 2).dp)
        .then(
            if (arrowBgColor != null) {
                Modifier
                    .background(arrowBgColor, CircleShape)
                    .padding(arrowStyle.padding.dp)
            } else {
                Modifier
            }
        )

    if (config.orientation == Orientation.HORIZONTAL) {
        Row(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            // Previous arrow
            IconButton(
                onClick = onPrevious,
                modifier = arrowModifier,
                enabled = config.infiniteScroll || currentPage > 0
            ) {
                Icon(
                    imageVector = Icons.Default.KeyboardArrowLeft,
                    contentDescription = "Previous",
                    tint = arrowColor,
                    modifier = Modifier.size(arrowStyle.size.dp)
                )
            }

            // Next arrow
            IconButton(
                onClick = onNext,
                modifier = arrowModifier,
                enabled = config.infiniteScroll || currentPage < pageCount - 1
            ) {
                Icon(
                    imageVector = Icons.Default.KeyboardArrowRight,
                    contentDescription = "Next",
                    tint = arrowColor,
                    modifier = Modifier.size(arrowStyle.size.dp)
                )
            }
        }
    } else {
        Column(
            modifier = modifier
                .fillMaxHeight()
                .padding(vertical = 16.dp),
            verticalArrangement = Arrangement.SpaceBetween
        ) {
            // Previous arrow
            IconButton(
                onClick = onPrevious,
                modifier = arrowModifier,
                enabled = config.infiniteScroll || currentPage > 0
            ) {
                Icon(
                    imageVector = Icons.Default.KeyboardArrowUp,
                    contentDescription = "Previous",
                    tint = arrowColor,
                    modifier = Modifier.size(arrowStyle.size.dp)
                )
            }

            // Next arrow
            IconButton(
                onClick = onNext,
                modifier = arrowModifier,
                enabled = config.infiniteScroll || currentPage < pageCount - 1
            ) {
                Icon(
                    imageVector = Icons.Default.KeyboardArrowDown,
                    contentDescription = "Next",
                    tint = arrowColor,
                    modifier = Modifier.size(arrowStyle.size.dp)
                )
            }
        }
    }
}

/**
 * Render gallery page indicators.
 *
 * Takes `currentPage` + `pageCount` as plain Ints — see companion comment on
 * `RenderGalleryArrows` for why.
 */
@Composable
internal fun RenderGalleryIndicators(
    currentPage: Int,
    pageCount: Int,
    config: GalleryConfig,
    modifier: Modifier = Modifier
) {
    val indicatorStyle = config.indicatorStyle ?: IndicatorStyle()
    val activeColor = parseColor(indicatorStyle.activeColor) ?: Color.Blue
    val inactiveColor = parseColor(indicatorStyle.inactiveColor) ?: Color.LightGray

    val arrangement = Arrangement.spacedBy(indicatorStyle.spacing.dp)

    // SDK-6498: the dot-strip layout follows the indicator POSITION, not the
    // gallery's scroll axis. A strip pinned to a side (LEFT/RIGHT) stacks as a
    // vertical column; otherwise (TOP/BOTTOM — the default) it is a horizontal
    // row. Previously this was tied to `config.orientation`, so a VERTICAL
    // carousel rendered a vertical column of dots centered over the slide content.
    // Horizontal carousels already defaulted to a bottom-center row (matching iOS)
    // and are unaffected: their default/TOP/BOTTOM positions still resolve to a row.
    val position = indicatorStyle.position
    val asRow = position != IndicatorPosition.LEFT && position != IndicatorPosition.RIGHT

    if (asRow) {
        Row(
            modifier = modifier.padding(16.dp),
            horizontalArrangement = arrangement
        ) {
            repeat(pageCount) { index ->
                Box(
                    modifier = Modifier
                        .size(indicatorStyle.size.dp)
                        .background(
                            color = if (currentPage == index) activeColor else inactiveColor,
                            shape = if (indicatorStyle.shape == IndicatorShape.CIRCLE) CircleShape else RoundedCornerShape(
                                2.dp
                            )
                        )
                )
            }
        }
    } else {
        Column(
            modifier = modifier.padding(16.dp),
            verticalArrangement = arrangement
        ) {
            repeat(pageCount) { index ->
                Box(
                    modifier = Modifier
                        .size(indicatorStyle.size.dp)
                        .background(
                            color = if (currentPage == index) activeColor else inactiveColor,
                            shape = if (indicatorStyle.shape == IndicatorShape.CIRCLE) CircleShape else RoundedCornerShape(
                                2.dp
                            )
                        )
                )
            }
        }
    }
}
