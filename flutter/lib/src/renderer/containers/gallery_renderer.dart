import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/widgets.dart' hide Orientation;

import '../../evaluator/variable_evaluator.dart';
import '../../handler/action_attribution_extras.dart';
import '../../internal/viewed_slides_tracker.dart';
import '../../models/enums.dart';
import '../../models/gallery_config.dart';
import '../../models/layout.dart';
import '../../models/native_display_node.dart';
import '../../models/style.dart';
import '../../utils/color_parser.dart';
import '../native_display_renderer.dart';
import '../native_display_scope.dart';

/// GALLERY container entry point. Dispatches to one of three distinct layout
/// engines based on [GalleryConfig.mode] (parity with Android's
/// `RenderGallery` → `RenderSnappingGallery` / `RenderFreeFlowGallery` /
/// `RenderFreeFlowGridGallery`):
///
/// - [GalleryMode.snapping]   → [_SnappingGallery]: full-page pager. Each slide
///   is pinned to the viewport extent (minus peek); the slide's own `width` is
///   ignored. One slide = one snap stop.
/// - [GalleryMode.freeFlow]   → [_FlowGallery]: horizontal/vertical free scroll.
///   Each slide keeps its **own `width`**; `width.percent` resolves against the
///   resolved carousel content extent so it never collapses.
/// - [GalleryMode.freeFlowGrid] → [_FlowGallery] in grid mode: every slide is
///   forced to `(carousel − spacing×(n−1)) / n`, `n = columns ?? itemsPerView`.
///
/// The flow modes additionally honour carousel chrome (arrows, dots,
/// autoscroll, loop) and an optional leading-edge snap-to-viewport, per the
/// Gallery guide §4.1. Style / background / padding / aspectRatio for the
/// gallery box itself are applied by [NativeDisplayRenderer] (exactly like every
/// other container), so this widget renders only the scroll surface + chrome.
/// LayoutBuilder here therefore sees the carousel *content* box (inside padding,
/// sized by the root `aspectRatio`), which is what per-slide percent resolves
/// against.
class GalleryRenderer extends StatelessWidget {
  final NativeDisplayContainer node;
  final Style style;
  final VariableEvaluator evaluator;
  final void Function(String, String, Map<String, dynamic>?)? actionListener;
  final bool Function(String, String, Map<String, dynamic>?)? componentListener;

  const GalleryRenderer({
    super.key,
    required this.node,
    required this.style,
    required this.evaluator,
    this.actionListener,
    this.componentListener,
  });

  @override
  Widget build(BuildContext context) {
    // Empty gallery: nothing to render. Guards the engines against zero-child
    // math (`index % 0`, division by page count).
    if (node.children.isEmpty) return const SizedBox.shrink();

    final config = node.galleryConfig ?? const GalleryConfig();

    switch (config.mode) {
      case GalleryMode.snapping:
        return _SnappingGallery(
          node: node,
          config: config,
          evaluator: evaluator,
          actionListener: actionListener,
          componentListener: componentListener,
        );
      case GalleryMode.freeFlow:
        return _FlowGallery(
          node: node,
          config: config,
          grid: false,
          evaluator: evaluator,
          actionListener: actionListener,
          componentListener: componentListener,
        );
      case GalleryMode.freeFlowGrid:
        return _FlowGallery(
          node: node,
          config: config,
          grid: true,
          evaluator: evaluator,
          actionListener: actionListener,
          componentListener: componentListener,
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

const Duration _kScrollAnim = Duration(milliseconds: 300);
const Curve _kScrollCurve = Curves.easeInOut;

/// Collision-safe per-slide keys (guide §1 / §9).
///
/// Slides are supposed to have unique ids, and the list/pager primitives key
/// each slide by `id`. Duplicate sibling ids therefore produce duplicate
/// [Key]s, which makes Flutter assert/throw or mis-associate element state.
/// When any id repeats among the children we fall back to **index-qualified**
/// composite keys (`'<id>#<index>'`), which are always unique; when ids are
/// already unique we keep the plain id key so element state still follows a
/// slide across reorders.
///
/// Returns the keys and whether a duplicate was detected (so the caller can
/// warn once).
(List<Key>, bool) _slideKeys(List<NativeDisplayNode> children) {
  final seen = <String>{};
  var hasDuplicate = false;
  for (final child in children) {
    if (!seen.add(child.id)) {
      hasDuplicate = true;
      break;
    }
  }
  if (!hasDuplicate) {
    return ([for (final c in children) ValueKey<String>(c.id)], false);
  }
  return (
    [
      for (var i = 0; i < children.length; i++)
        ValueKey<String>('${children[i].id}#$i'),
    ],
    true,
  );
}

/// True when two gallery widgets represent a DIFFERENT unit / slide set — the
/// signal to reset scroll + impression state to the initial slide (SDK-6497
/// parity). Android keys a `rememberSaveable` `LazyListState` on
/// `container.id` + the ordered slide keys (child ids) + `initialPage`
/// (`rememberGalleryListState`): a NEW unit composing at the same slot changes
/// those inputs, so a fresh state is created and scroll resets to `initialPage`;
/// the SAME unit recomposing (e.g. rotation) keeps identical inputs and PRESERVES
/// position. Flutter reuses a gallery's [State] across such a swap via
/// `didUpdateWidget`, so the engines call this to decide whether to reset. A
/// change to any of the three inputs returns true; identical inputs return false
/// (position preserved, so SDK-6497's keep-position-on-same-unit is not regressed).
bool _galleryIdentityChanged(
  NativeDisplayContainer oldNode,
  GalleryConfig oldConfig,
  NativeDisplayContainer newNode,
  GalleryConfig newConfig,
) {
  if (oldNode.id != newNode.id) return true;
  if (oldConfig.initialPage != newConfig.initialPage) return true;
  final a = oldNode.children;
  final b = newNode.children;
  if (a.length != b.length) return true;
  for (var i = 0; i < a.length; i++) {
    if (a[i].id != b[i].id) return true;
  }
  return false;
}

/// One-line warning when a gallery has duplicate sibling slide ids. Logged at
/// most once per gallery instance (callers guard with a bool field).
void _logDuplicateSlideIds(String galleryId) {
  developer.log(
    'Gallery "$galleryId" has duplicate sibling slide ids; using '
    'index-qualified keys to stay crash-safe. Slide ids should be unique '
    '(see Gallery guide §9).',
    name: 'NativeDisplay.Gallery',
    level: 900, // WARNING
  );
}

/// Shared per-slide impression (FR8) wiring for the gallery engines.
///
/// Reads the active `unitId` + per-slide callback from [NativeDisplayScope] and
/// fires a `Notification Viewed` carrying `wzrk_index` for a slide the first time
/// it settles as the current slide (deduped via [ViewedSlidesTracker]). Clears the
/// unit's slide keys on dispose so a scrolled-out-and-back carousel re-fires as a
/// fresh impression — mirroring the unit-level [ViewedUnitsTracker] lifecycle and
/// Android's `TrackSlideImpressions`.
///
/// Additive to the unit-level "Notification Viewed" (the overall carousel
/// impression still fires once via `_TrackNotificationViewed`). Gallery-only — no
/// other container mixes this in. No-op without a `unitId` or a wired callback
/// (preview / raw-JSON paths with no attribution), matching native gating.
mixin _SlideImpressions<T extends StatefulWidget> on State<T> {
  String? _impressUnitId;
  NativeDisplayNotificationSlideViewed? _impressCallback;

  /// The gallery's slide nodes (each engine supplies `widget.node.children`).
  List<NativeDisplayNode> get impressChildren;

  /// Refresh the unitId + callback from the scope. Called once per build so the
  /// out-of-build settle callbacks (scroll end, autoscroll, arrows) see current
  /// values. The scope is stable per view, so this is effectively free.
  void syncImpressionContext(BuildContext context) {
    _impressUnitId = NativeDisplayScope.unitIdOf(context);
    _impressCallback = NativeDisplayScope.onSlideViewedOf(context);
  }

  /// Fire a per-slide impression for the settled [index], gated by
  /// [ViewedSlidesTracker] so it fires at most once per `(unitId, index)` per unit
  /// impression (swiping back to an already-seen slide does NOT re-fire). No-op
  /// without a unitId or callback, or for an out-of-range index. The [index] is
  /// the child index (0-based), already mapped out of any unbounded pager page.
  void impressSlide(int index) {
    final unitId = _impressUnitId;
    final cb = _impressCallback;
    if (unitId == null || unitId.isEmpty || cb == null) return;
    final children = impressChildren;
    if (index < 0 || index >= children.length) return;
    if (!ViewedSlidesTracker.markViewedIfNew(unitId, index)) return;
    final node = children[index];
    // A per-slide VIEW carries only the slide identity (wzrk_element_id + int
    // wzrk_index), stamped with the ND SDK version by sanitize. It must NOT carry
    // the slide's onClick action metadata — an action (e.g. open_url on a button
    // in the slide) rides the element-level Notification Clicked event, not a
    // view (FL-2). See slideViewedExtras.
    final extras = ActionAttributionExtras.sanitize(
      ActionAttributionExtras.slideViewedExtras(node.id, index),
    );
    cb(unitId, node.id, index, extras);
  }

  /// Clear this unit's slide keys when the gallery leaves the tree so a genuine
  /// re-entry re-fires. Called from each engine's [State.dispose].
  void disposeImpressions() {
    final unitId = _impressUnitId;
    if (unitId != null && unitId.isNotEmpty) {
      ViewedSlidesTracker.remove(unitId);
    }
  }
}

/// Resolve a slide's **main-axis** extent for a flow mode against the resolved
/// carousel main extent. Percent resolves explicitly (`carousel × value / 100`)
/// so it never collapses against the scroll view's unbounded main axis.
///
/// Returns `null` when the slide should size itself from its own layout
/// (`dp`/`sp`/`px`/`wrap_content`/undeclared) — in that case the child's own
/// [NativeDisplayRenderer] sizing applies.
double? _slideMainExtent(Dimension? dim, double carouselMain, [double spacing = 0]) {
  if (dim == null) return null;
  switch (dim.special) {
    case SpecialDimension.matchParent:
      return carouselMain;
    case SpecialDimension.wrapContent:
      return null;
    case null:
      break;
  }
  if (dim.unit == DimensionUnit.percent) {
    // 100% (and above) must be true edge-to-edge: a hero slide fills the full
    // carousel extent at rest, with no spacing-sized strip (SDK-6499). Only a
    // narrower (<100%) slide resolves against the content box LESS one inter-item
    // gap, so e.g. two 50% slides plus the gap between them fit exactly instead of
    // overflowing by `spacing` (the list adds the gap back). >100% stays oversized
    // on purpose. free_flow only; grid forces its own. Parity with Android's
    // `slideMainAxisDp`.
    if (dim.value >= 100.0) {
      return carouselMain * (dim.value / 100.0);
    }
    final ref = (carouselMain - spacing).clamp(0.0, double.infinity);
    return ref * (dim.value / 100.0);
  }
  return null; // dp/sp/px are definite — leave to the child's own sizing.
}

/// Definite main-axis extent for the leading-edge **offset** prefix sum.
///
/// Unlike [_slideMainExtent] (which returns null for dp/sp/px so the child
/// self-sizes via its own renderer), this returns the KNOWN extent for the offset
/// math so the prefix sum is correct: `percent` / `match_parent` resolve against
/// [carouselMain], and dp/sp/px contribute their definite value. Previously the
/// offsets reused [_slideMainExtent] and counted every dp/sp/px/wrap_content slide
/// as 0 wide, so every later start offset was wrong (e.g. a dp chip list's arrows
/// moved only one `spacing`).
///
/// Returns null only when the extent is genuinely unknown at build time
/// (`wrap_content`, or an aspectRatio-derived main axis). Those slides are refined
/// to their real measured size post-frame (see `_FlowGalleryState._remeasureStarts`).
double? _slideOffsetExtent(Dimension? dim, double carouselMain, [double spacing = 0]) {
  if (dim == null) return null;
  switch (dim.special) {
    case SpecialDimension.matchParent:
      return carouselMain;
    case SpecialDimension.wrapContent:
      return null;
    case null:
      break;
  }
  if (dim.unit == DimensionUnit.percent) {
    if (dim.value >= 100.0) {
      return carouselMain * (dim.value / 100.0);
    }
    final ref = (carouselMain - spacing).clamp(0.0, double.infinity);
    return ref * (dim.value / 100.0);
  }
  return dim.value; // dp/sp/px are definite values.
}

/// Full-height default (guide §4.1 / D1): a slide fills the full carousel
/// cross-axis unless it declares its own cross-axis size or an `aspectRatio`
/// (which derives the cross extent from the main extent). Horizontal galleries
/// fill height; vertical galleries fill width.
bool _shouldFillCross(NativeDisplayNode child, {required bool horizontal}) {
  final ar = child.layout?.aspectRatio;
  if (ar != null && ar > 0) return false;
  return horizontal ? child.layout?.height == null : child.layout?.width == null;
}

Alignment _indicatorAlignment(String position) =>
    switch (position.toLowerCase()) {
      'top' => Alignment.topCenter,
      'left' => Alignment.centerLeft,
      'right' => Alignment.centerRight,
      _ => Alignment.bottomCenter,
    };

/// Whether the dot strip lays out as a vertical COLUMN. The dot strip follows the
/// indicator POSITION, not the gallery's scroll axis (SDK-6498): a strip pinned to
/// a side (`left` / `right`) stacks as a column; the default / `top` / `bottom`
/// positions lay out as a horizontal row. Parity with Android's
/// `RenderGalleryIndicators`:
///   `val asRow = position != LEFT && position != RIGHT`
/// A VERTICAL-orientation carousel with the default indicator position therefore
/// renders a bottom-centre horizontal ROW of dots, not a column over the content.
bool _indicatorIsColumn(String position) {
  final p = position.toLowerCase();
  return p == 'left' || p == 'right';
}

/// Page-dots overlay. Only the active index differs between builds, so callers
/// drive it from a [ValueListenableBuilder] on the current page.
///
/// [evenlyCentered] makes the dot row span the full overlay extent and centre
/// its dots as a single even group ([MainAxisAlignment.center] +
/// [MainAxisSize.max]) — matching Android's bottom-centre indicator. The
/// snapping engine leaves it `false` (shrink-wrapped row, behaviour unchanged);
/// the flow engines pass `true` so the indicator row no longer anchors to the
/// scroll content's leading edge (W7 parity fix).
Widget _buildIndicators(
  IndicatorStyle style,
  int count,
  int currentPage, {
  required bool asColumn,
  bool evenlyCentered = false,
}) {
  final activeColor =
      ColorParser.parse(style.activeColor) ?? const Color(0xFF2196F3);
  final inactiveColor =
      ColorParser.parse(style.inactiveColor) ?? const Color(0xFFBDBDBD);
  final active = count == 0 ? 0 : currentPage % count;

  final dots = List.generate(count, (i) {
    final isActive = i == active;
    return Container(
      width: style.size,
      height: style.size,
      margin: EdgeInsets.all(style.spacing / 2),
      decoration: BoxDecoration(
        color: isActive ? activeColor : inactiveColor,
        shape: style.shape == 'circle' ? BoxShape.circle : BoxShape.rectangle,
      ),
    );
  });

  final mainAxisSize =
      evenlyCentered ? MainAxisSize.max : MainAxisSize.min;
  final mainAxisAlignment =
      evenlyCentered ? MainAxisAlignment.center : MainAxisAlignment.start;

  return Padding(
    padding: const EdgeInsets.all(8),
    child: asColumn
        ? Column(
            mainAxisSize: mainAxisSize,
            mainAxisAlignment: mainAxisAlignment,
            children: dots,
          )
        : Row(
            mainAxisSize: mainAxisSize,
            mainAxisAlignment: mainAxisAlignment,
            children: dots,
          ),
  );
}

enum _ArrowDir { left, right, up, down }

/// Chevron glyph drawn with [CustomPaint] so the gallery stays dependency-free
/// (the SDK deliberately imports only `package:flutter/widgets.dart`, not
/// Material — so `Icons.*` is unavailable here).
class _ChevronPainter extends CustomPainter {
  final _ArrowDir dir;
  final Color color;

  const _ChevronPainter(this.dir, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, size.shortestSide * 0.12)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width;
    final h = size.height;
    final path = Path();
    switch (dir) {
      case _ArrowDir.left:
        path.moveTo(w * 0.62, h * 0.22);
        path.lineTo(w * 0.38, h * 0.5);
        path.lineTo(w * 0.62, h * 0.78);
      case _ArrowDir.right:
        path.moveTo(w * 0.38, h * 0.22);
        path.lineTo(w * 0.62, h * 0.5);
        path.lineTo(w * 0.38, h * 0.78);
      case _ArrowDir.up:
        path.moveTo(w * 0.22, h * 0.62);
        path.lineTo(w * 0.5, h * 0.38);
        path.lineTo(w * 0.78, h * 0.62);
      case _ArrowDir.down:
        path.moveTo(w * 0.22, h * 0.38);
        path.lineTo(w * 0.5, h * 0.62);
        path.lineTo(w * 0.78, h * 0.38);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter old) =>
      old.dir != dir || old.color != color;
}

Widget _arrowButton({
  required _ArrowDir dir,
  required ArrowStyle style,
  required bool enabled,
  required VoidCallback onTap,
}) {
  final color = ColorParser.parse(style.color) ?? const Color(0xFFFFFFFF);
  final bg = style.backgroundColor != null
      ? ColorParser.parse(style.backgroundColor!)
      : null;
  final box = style.size + style.padding * 2;
  final chevron = SizedBox(
    width: style.size,
    height: style.size,
    child: CustomPaint(
      painter:
          _ChevronPainter(dir, ColorParser.applyOpacity(color, enabled ? 1.0 : 0.4)),
    ),
  );
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: enabled ? onTap : null,
    child: Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration:
          bg != null ? BoxDecoration(color: bg, shape: BoxShape.circle) : null,
      child: chevron,
    ),
  );
}

/// Prev/next arrow pair aligned to the gallery edges. Shared by both engines.
Widget _buildArrows({
  required ArrowStyle style,
  required bool isVertical,
  required bool prevEnabled,
  required bool nextEnabled,
  required VoidCallback onPrev,
  required VoidCallback onNext,
}) {
  final prev = _arrowButton(
    dir: isVertical ? _ArrowDir.up : _ArrowDir.left,
    style: style,
    enabled: prevEnabled,
    onTap: onPrev,
  );
  final next = _arrowButton(
    dir: isVertical ? _ArrowDir.down : _ArrowDir.right,
    style: style,
    enabled: nextEnabled,
    onTap: onNext,
  );
  return Padding(
    padding: const EdgeInsets.all(8),
    child: isVertical
        ? Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [prev, next],
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [prev, next],
          ),
  );
}

// ---------------------------------------------------------------------------
// Mode 1: Snapping — full-page pager (guide §2.1, behaviour unchanged)
// ---------------------------------------------------------------------------

/// Full-page pager. Each slide is pinned to the viewport extent minus peek; the
/// slide's own declared `width` is ignored (the pager imposes tight page-sized
/// constraints). One slide = one snap stop. Peek reveals neighbours.
class _SnappingGallery extends StatefulWidget {
  final NativeDisplayContainer node;
  final GalleryConfig config;
  final VariableEvaluator evaluator;
  final void Function(String, String, Map<String, dynamic>?)? actionListener;
  final bool Function(String, String, Map<String, dynamic>?)? componentListener;

  const _SnappingGallery({
    required this.node,
    required this.config,
    required this.evaluator,
    this.actionListener,
    this.componentListener,
  });

  @override
  State<_SnappingGallery> createState() => _SnappingGalleryState();
}

class _SnappingGalleryState extends State<_SnappingGallery>
    with _SlideImpressions<_SnappingGallery> {
  late PageController _pageController;
  Timer? _autoScrollTimer;
  late final ValueNotifier<int> _currentPage;
  late int _childCount;
  double _fraction = 1.0;
  bool _warnedDuplicateIds = false;
  bool _impressedInitial = false;

  GalleryConfig get _config => widget.config;
  bool get _isVertical => _config.orientation == Orientation.vertical;

  @override
  List<NativeDisplayNode> get impressChildren => widget.node.children;

  /// Settled child index for an impression. In infinite mode the pager page grows
  /// unbounded, so map it back into `0..count-1` (the same child recurs at many
  /// page positions, but dedup is keyed by child index).
  int _settledChildIndex() {
    final count = widget.node.children.length;
    if (count == 0) return 0;
    final raw = (_pageController.hasClients && _pageController.page != null)
        ? _pageController.page!.round()
        : _currentPage.value;
    return raw % count;
  }

  @override
  void initState() {
    super.initState();
    _childCount = widget.node.children.length;
    final initialPage =
        _config.initialPage.clamp(0, _childCount == 0 ? 0 : _childCount - 1);
    _currentPage = ValueNotifier<int>(initialPage);
    _pageController =
        PageController(initialPage: initialPage, viewportFraction: _fraction);
    _startAutoScroll();
  }

  void _startAutoScroll() {
    final interval = _config.autoScrollInterval;
    if (interval <= 0 || _childCount <= 1) return;
    _autoScrollTimer = Timer.periodic(Duration(milliseconds: interval), (_) {
      if (!mounted) return;
      final current = _currentPage.value;
      // In infinite mode the pager has an unbounded itemCount and `_currentPage`
      // is the RAW (unbounded) page, so just advance it by one — a modulo wrap
      // (`(current+1) % count`) would jump the pager BACKWARD (e.g. page 5 → 0)
      // instead of scrolling forward. The displayed child is `rawPage % count`.
      final next = _config.infiniteScroll
          ? current + 1
          : (current + 1 < _childCount ? current + 1 : current);
      if (next != current) {
        _pageController.animateToPage(next,
            duration: _kScrollAnim, curve: _kScrollCurve);
      }
    });
  }

  /// Recreate the controller when the peek-derived viewport fraction changes
  /// (the fraction depends on the measured viewport, only known at layout time).
  ///
  /// LIMITATION (D1): [PageView] centres each page within `viewportFraction`, so
  /// it can only express a SYMMETRIC peek. Android's snapping gallery uses a
  /// `LazyRow` with `PaddingValues(start = peekBefore, end = peekAfter)` and can
  /// honour an asymmetric peek; Flutter's `PageView` has no asymmetric content
  /// padding, so we fold `peek.before + peek.after` into one symmetric fraction.
  /// Result: `{before:0, after:60}` and `{before:30, after:30}` render alike here.
  /// A faithful asymmetric peek would require rebuilding snapping on a
  /// scroll+snap surface (like the flow engine) — tracked as a follow-up; the
  /// snapping engine is otherwise intentionally left unchanged.
  void _ensureFraction(double viewport) {
    final peek = _config.peek.before + _config.peek.after;
    final target = (viewport <= 0 || peek <= 0)
        ? 1.0
        : ((viewport - peek) / viewport).clamp(0.2, 1.0);
    if ((target - _fraction).abs() < 0.001) return;
    final page = _currentPage.value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _fraction = target;
        _pageController.dispose();
        _pageController =
            PageController(initialPage: page, viewportFraction: target);
      });
    });
  }

  @override
  void didUpdateWidget(_SnappingGallery old) {
    super.didUpdateWidget(old);
    final newChildCount = widget.node.children.length;
    // SDK-6497: a NEW unit at the same slot (different node id / slide ids /
    // initialPage) must reset scroll to the initial slide and re-impress. A
    // same-unit rebuild (identical ids) keeps the pager position. Count-only
    // changes already triggered a reset, but same-count-different-ids did not —
    // identityChanged closes that gap.
    final identityChanged =
        _galleryIdentityChanged(old.node, old.config, widget.node, _config);
    final structural = identityChanged ||
        newChildCount != _childCount ||
        old.config.autoScrollInterval != _config.autoScrollInterval ||
        old.config.infiniteScroll != _config.infiniteScroll ||
        old.config.initialPage != _config.initialPage;
    if (!structural) return;

    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _pageController.dispose();
    _childCount = newChildCount;
    final maxPage = _childCount == 0 ? 0 : _childCount - 1;
    final initialPage = _config.initialPage.clamp(0, maxPage);
    _currentPage.value = initialPage;
    _pageController =
        PageController(initialPage: initialPage, viewportFraction: _fraction);
    // Fresh unit: re-arm the initial per-slide impression (build re-schedules it).
    if (identityChanged) _impressedInitial = false;
    _startAutoScroll();
  }

  @override
  void dispose() {
    disposeImpressions();
    _autoScrollTimer?.cancel();
    _pageController.dispose();
    _currentPage.dispose();
    super.dispose();
  }

  void _animateToPage(int page) {
    if (!_pageController.hasClients) return;
    _pageController.animateToPage(page,
        duration: _kScrollAnim, curve: _kScrollCurve);
  }

  @override
  Widget build(BuildContext context) {
    final children = widget.node.children;
    final config = _config;
    final count = children.length;
    final isVertical = _isVertical;

    // Per-slide impressions (FR8): refresh unitId + callback each build, and
    // impress the first on-display slide once after the first frame (the pager
    // does not call onPageChanged for its initial page).
    syncImpressionContext(context);
    if (!_impressedInitial) {
      _impressedInitial = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        impressSlide(_settledChildIndex());
      });
    }

    // Collision-safe slide keys: duplicate sibling ids must not crash the pager.
    final (slideKeys, hasDuplicateIds) = _slideKeys(children);
    if (hasDuplicateIds && !_warnedDuplicateIds) {
      _warnedDuplicateIds = true;
      _logDuplicateSlideIds(widget.node.id);
    }

    final pager = LayoutBuilder(
      builder: (ctx, constraints) {
        final main = isVertical ? constraints.maxHeight : constraints.maxWidth;
        _ensureFraction(main.isFinite ? main : 0);
        // PageView needs a bounded main axis. Fall back to 200 when unbounded.
        final boxMain = main.isFinite && main > 0 ? main : 200.0;

        final view = PageView.builder(
          controller: _pageController,
          scrollDirection: isVertical ? Axis.vertical : Axis.horizontal,
          onPageChanged: (p) => _currentPage.value = p,
          itemCount: config.infiniteScroll ? null : count,
          itemBuilder: (context, index) {
            final child = children[index % count];
            Widget item = NativeDisplayRenderer(
              node: child,
              evaluator: widget.evaluator,
              actionListener: widget.actionListener,
              componentListener: widget.componentListener,
            );
            if (config.spacing > 0) {
              item = Padding(
                padding: isVertical
                    ? EdgeInsets.symmetric(vertical: config.spacing / 2)
                    : EdgeInsets.symmetric(horizontal: config.spacing / 2),
                child: item,
              );
            }
            return RepaintBoundary(
              // Infinite scroll grows `index` unbounded, so it is already a
              // unique key; finite mode uses the collision-safe per-slide keys.
              key: config.infiniteScroll
                  ? ValueKey<int>(index)
                  : slideKeys[index % count],
              child: item,
            );
          },
        );

        return isVertical
            ? SizedBox(height: boxMain, child: view)
            : SizedBox(height: constraints.maxHeight.isFinite ? null : 200.0, child: view);
      },
    );

    // Impress each slide as the pager settles (drag/fling decay, autoscroll
    // animateToPage). Reading the settled page (not onPageChanged's per-page
    // emissions) avoids impressing pages a multi-page fling merely passes through.
    final pagerWithImpressions = NotificationListener<ScrollEndNotification>(
      onNotification: (n) {
        // Ignore settles from scrollables nested inside a slide (depth > 0); only
        // the pager's own settle (depth 0) counts as a slide impression.
        if (n.depth != 0) return false;
        impressSlide(_settledChildIndex());
        return false;
      },
      child: pager,
    );

    return _wrapChrome(pagerWithImpressions, count);
  }

  Widget _wrapChrome(Widget pager, int count) {
    final config = _config;
    final showArrows = config.showArrows && count > 1;
    final showDots = config.showIndicators && count > 1;
    if (!showArrows && !showDots) return pager;

    final overlays = <Widget>[pager];

    if (showArrows) {
      overlays.add(
        Positioned.fill(
          child: ValueListenableBuilder<int>(
            valueListenable: _currentPage,
            builder: (_, page, __) => _buildArrows(
              style: config.arrowStyle ?? const ArrowStyle(),
              isVertical: _isVertical,
              prevEnabled: config.infiniteScroll || page > 0,
              nextEnabled: config.infiniteScroll || page < count - 1,
              // `page` is the RAW pager page (unbounded in infinite mode).
              // Infinite + on the first slide: wrap to the last (parity with
              // Android); otherwise step back. Only wraps at page 0, so it never
              // reintroduces the R1 backward-jump (which was a modulo on a large
              // raw page).
              onPrev: () => _animateToPage(
                config.infiniteScroll && page == 0
                    ? count - 1
                    : math.max(0, page - 1),
              ),
              onNext: () => _animateToPage(
                // Infinite: keep advancing the raw page. A `min(count-1, page+1)`
                // cap would jump BACKWARD once the raw page passed count-1.
                config.infiniteScroll ? page + 1 : math.min(count - 1, page + 1),
              ),
            ),
          ),
        ),
      );
    }

    if (showDots) {
      final style = config.indicatorStyle ?? const IndicatorStyle();
      overlays.add(
        Positioned.fill(
          child: Align(
            alignment: _indicatorAlignment(style.position),
            child: ValueListenableBuilder<int>(
              valueListenable: _currentPage,
              builder: (_, page, __) => _buildIndicators(style, count, page,
                  asColumn: _indicatorIsColumn(style.position)),
            ),
          ),
        ),
      );
    }

    return Stack(children: overlays);
  }
}

// ---------------------------------------------------------------------------
// Modes 2 & 3: free_flow (per-slide width) and free_flow_grid (uniform width)
// ---------------------------------------------------------------------------

/// Free-scroll engine shared by `free_flow` and `free_flow_grid`.
///
/// - `free_flow`: each slide keeps its own main-axis extent; `percent` resolves
///   against the resolved carousel extent (never collapses).
/// - `free_flow_grid`: every slide is forced to
///   `(carousel − spacing×(n−1)) / n`, `n = columns ?? itemsPerView`; a
///   fractional `itemsPerView` produces a centring peek via leading/trailing
///   padding.
///
/// Both honour the full-height default (a no-`height` slide fills the carousel
/// cross-axis when bounded), carousel chrome (arrows / dots / autoscroll /
/// loop), and an optional leading-edge snap-to-viewport
/// (`snapBehavior ∈ {start, end}`).
class _FlowGallery extends StatefulWidget {
  final NativeDisplayContainer node;
  final GalleryConfig config;
  final bool grid;
  final VariableEvaluator evaluator;
  final void Function(String, String, Map<String, dynamic>?)? actionListener;
  final bool Function(String, String, Map<String, dynamic>?)? componentListener;

  const _FlowGallery({
    required this.node,
    required this.config,
    required this.grid,
    required this.evaluator,
    this.actionListener,
    this.componentListener,
  });

  @override
  State<_FlowGallery> createState() => _FlowGalleryState();
}

class _FlowGalleryState extends State<_FlowGallery>
    with _SlideImpressions<_FlowGallery> {
  late final ScrollController _controller;
  Timer? _autoScrollTimer;
  late final ValueNotifier<int> _currentPage;

  /// Leading-edge scroll offset of each slide. Seeded each build from the known
  /// slide extents and then refined to the real measured sizes post-frame
  /// (`_remeasureStarts`); read by scroll/snap/arrow/autoscroll callbacks.
  List<double> _slideStarts = const [];

  /// Per-slide measurement keys so the real rendered extent of each slide (incl.
  /// `wrap_content` / aspectRatio-derived slides, unknown at build time) can be
  /// read back after layout to build exact leading-edge offsets.
  List<GlobalKey> _measureKeys = const [];
  bool _appliedInitial = false;
  bool _impressedInitial = false;
  bool _isSettling = false;
  bool _warnedDuplicateIds = false;

  GalleryConfig get _config => widget.config;
  bool get _isVertical => _config.orientation == Orientation.vertical;
  int get _count => widget.node.children.length;

  @override
  List<NativeDisplayNode> get impressChildren => widget.node.children;

  /// Snap-to-viewport is opt-in: enabled iff `snapBehavior ∈ {start, end}`.
  /// `none` and the model default `center` mean continuous (no snap), so
  /// existing free_flow configs don't regress. Alignment is always leading-edge.
  // Indicators imply paged scroll: a fling snaps to items so each dot maps to a
  // slide. Indicator-less free_flow uses natural fling (unless start/end is set).
  // BE sends snapBehavior only with indicators, `none` otherwise.
  bool get _snapEnabled =>
      _config.showIndicators ||
      _config.snapBehavior == SnapBehavior.start ||
      _config.snapBehavior == SnapBehavior.end;

  @override
  void initState() {
    super.initState();
    _currentPage = ValueNotifier<int>(
        _config.initialPage.clamp(0, _count == 0 ? 0 : _count - 1));
    _controller = ScrollController();
    _controller.addListener(_onScroll);
    _startAutoScroll();
  }

  @override
  void didUpdateWidget(_FlowGallery old) {
    super.didUpdateWidget(old);
    // SDK-6497: a NEW unit at the same slot (different node id / slide ids /
    // initialPage) must reset scroll to the initial slide and re-impress, so a
    // reused widget never carries the previous slide/scroll/indicator forward.
    // A same-unit rebuild (identical ids) preserves position. Android gets this
    // for free from `rememberGalleryListState`'s keyed `rememberSaveable`; here
    // the [State] is reused via `didUpdateWidget`, so we reset explicitly.
    final identityChanged =
        _galleryIdentityChanged(old.node, old.config, widget.node, _config);
    if (identityChanged) _resetToInitial();
    if (identityChanged ||
        old.config.autoScrollInterval != _config.autoScrollInterval ||
        old.config.infiniteScroll != _config.infiniteScroll ||
        old.node.children.length != _count) {
      _autoScrollTimer?.cancel();
      _autoScrollTimer = null;
      _startAutoScroll();
    }
  }

  /// Reset to the initial slide after a unit swap: re-point the dots notifier,
  /// re-arm the initial per-slide impression (the upcoming build re-schedules it),
  /// and jump the scroller back to the initial slide's leading edge once the fresh
  /// slide offsets are known. `_slideStarts` is recomputed in the synchronous
  /// build that follows this call, so the post-frame jump reads the new offsets.
  void _resetToInitial() {
    // Own the jump here (so initialPage == 0 also returns to offset 0); keep the
    // build's own initial-jump path from firing a second, redundant jump.
    _appliedInitial = true;
    _impressedInitial = false;
    final initial =
        _config.initialPage.clamp(0, math.max(0, _count - 1)).toInt();
    _currentPage.value = initial;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final target = (initial >= 0 && initial < _slideStarts.length)
          ? _clampTarget(_slideStarts[initial])
          : 0.0;
      _controller.jumpTo(target);
    });
  }

  @override
  void dispose() {
    disposeImpressions();
    _autoScrollTimer?.cancel();
    _controller.removeListener(_onScroll);
    _controller.dispose();
    _currentPage.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_slideStarts.isEmpty) return;
    _currentPage.value = _currentIndex();
  }

  /// Current slide for dots / arrows. At the physical end the last slide can't
  /// become the leading slide in a peek carousel, so [_nearestIndex] saturates
  /// below the last index — leaving the final dot unselectable. Clamp to the last
  /// slide when scrolled to the end so the final dot activates (and autoscroll can
  /// wrap to the first slide).
  int _currentIndex() {
    if (_atEnd()) return _count == 0 ? 0 : _count - 1;
    return _nearestIndex();
  }

  bool _atEnd() {
    if (!_controller.hasClients) return false;
    final max = _controller.position.maxScrollExtent;
    return max > 0 && _controller.offset >= max - 1.0;
  }

  int _nearestIndex() {
    if (_slideStarts.isEmpty) return 0;
    final offset = _controller.hasClients ? _controller.offset : 0.0;
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < _slideStarts.length; i++) {
      final d = (_slideStarts[i] - offset).abs();
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  /// Per-slide impression target(s) on settle. In a peek carousel the final
  /// viewport shows a *tail group* of slides whose leading edge can never reach
  /// the viewport start (not enough content follows them), so leading-edge settle
  /// detection alone never credits them — e.g. autoscroll stepping from the
  /// 2nd-last slide clamps its offset to the end and reports the last slide,
  /// silently skipping the one in between (the reported FR8 gap). At the physical
  /// end we therefore impress every slide from the last one that CAN lead through
  /// the last index: all of them are on screen and none will ever settle alone.
  /// Deduped by [ViewedSlidesTracker]. Off the end we impress the single settled
  /// leading slide (mid-scroll passed-through slides are not impressed — parity
  /// with native).
  void _impressSettled() {
    if (_slideStarts.isEmpty) return;
    if (_atEnd()) {
      for (var i = _lastLeadingIndexAtEnd(); i < _count; i++) {
        impressSlide(i);
      }
    } else {
      impressSlide(_nearestIndex());
    }
  }

  /// Largest slide index whose leading edge is still reachable at the viewport
  /// start (`start <= maxScrollExtent`). Slides after it form the tail group that
  /// can only ever be seen together at the physical end.
  int _lastLeadingIndexAtEnd() {
    if (!_controller.hasClients || _slideStarts.isEmpty) return 0;
    final max = _controller.position.maxScrollExtent;
    var last = 0;
    for (var i = 0; i < _slideStarts.length; i++) {
      if (_slideStarts[i] <= max + 1.0) last = i;
    }
    return last;
  }

  double _clampTarget(double target) {
    if (!_controller.hasClients) return math.max(0.0, target);
    final max = _controller.position.maxScrollExtent;
    return target.clamp(0.0, max < 0 ? 0.0 : max);
  }

  /// Rebuild [_slideStarts] from each slide's REAL measured main-axis extent
  /// (read via [_measureKeys]) so offsets are exact even for slides whose extent
  /// is unknown at build time (`wrap_content`, aspectRatio-derived). Offsets are
  /// Row-relative (leading cursor starts at 0; any grid centring peek is the
  /// scroll view's own padding, not an offset). Scheduled post-frame each build;
  /// a no-op when nothing changed (so percent/dp slides, already exact at build
  /// time, don't thrash). Updates the dots notifier when offsets shift.
  void _remeasureStarts() {
    if (!mounted || _measureKeys.isEmpty) return;
    final starts = <double>[];
    var cursor = 0.0;
    var changed = _measureKeys.length != _slideStarts.length;
    for (var i = 0; i < _measureKeys.length; i++) {
      starts.add(cursor);
      if (!changed && (cursor - _slideStarts[i]).abs() > 0.5) changed = true;
      final ro = _measureKeys[i].currentContext?.findRenderObject();
      final extent = (ro is RenderBox && ro.hasSize)
          ? (_isVertical ? ro.size.height : ro.size.width)
          : 0.0;
      cursor += extent + _config.spacing;
    }
    if (changed) {
      _slideStarts = starts;
      if (_controller.hasClients) _currentPage.value = _currentIndex();
    }
  }

  void _animateToIndex(int index) {
    if (!_controller.hasClients || _slideStarts.isEmpty) return;
    final i = index.clamp(0, _slideStarts.length - 1);
    _controller.animateTo(_clampTarget(_slideStarts[i]),
        duration: _kScrollAnim, curve: _kScrollCurve);
  }

  void _startAutoScroll() {
    final interval = _config.autoScrollInterval;
    if (interval <= 0 || _count <= 1) return;
    _autoScrollTimer = Timer.periodic(Duration(milliseconds: interval), (_) {
      if (!mounted || !_controller.hasClients) return;
      // Advance one slide; at the physical end loop to the first slide when
      // infiniteScroll, otherwise stop. Keyed on _atEnd (not a modulo on the
      // capped leading index) so the loop reliably wraps in a peek carousel.
      if (_atEnd()) {
        if (_config.infiniteScroll) _animateToIndex(0);
        return;
      }
      _animateToIndex(_nearestIndex() + 1);
    });
  }

  bool _onScrollEnd(ScrollEndNotification n) {
    // Only react to THIS gallery's own scroll view (depth 0). A scrollable nested
    // INSIDE a slide bubbles its own ScrollEndNotification up with depth > 0 —
    // acting on it would impress/snap the carousel on an inner scroll settle.
    if (n.depth != 0) return false;

    // Per-slide impression (FR8): the scroll has settled — impress the current
    // settled slide. Fires on EVERY settle regardless of snap (continuous
    // free_flow carousels still report slide impressions); deduped per slide.
    // When snap is enabled, the snap animateTo below produces a second settle at
    // the snapped offset — same nearest index, so no double count. At the physical
    // end this also credits the whole tail group (see [_impressSettled]).
    _impressSettled();

    if (!_snapEnabled || _count <= 1 || _isSettling) return false;
    _isSettling = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isSettling = false;
      if (!mounted || !_controller.hasClients || _slideStarts.isEmpty) return;
      // At the physical end the last slide's leading edge can't reach the
      // viewport start (not enough content after it), so snapping to the nearest
      // leading edge resolves to the 2nd-last slide and clips the last slide.
      // Hold position so the last slide stays fully visible (trailing-aligned).
      // Parity with Android (guard snap behind canScrollForward) and iOS
      // (guard !atEnd else return).
      if (_atEnd()) return;
      final target = _nearestIndex();
      final atTarget =
          (_controller.offset - _clampTarget(_slideStarts[target])).abs() < 0.5;
      if (!atTarget) _animateToIndex(target);
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final children = widget.node.children;
    final config = _config;
    final isVertical = _isVertical;

    // Per-slide impressions (FR8): refresh unitId + callback each build (the
    // initial impression is scheduled below, once slide offsets are known).
    syncImpressionContext(context);

    // Collision-safe slide keys: duplicate sibling ids must not crash the list.
    final (slideKeys, hasDuplicateIds) = _slideKeys(children);
    if (hasDuplicateIds && !_warnedDuplicateIds) {
      _warnedDuplicateIds = true;
      _logDuplicateSlideIds(widget.node.id);
    }

    // Stable measurement keys (one per slide), regenerated only when the child
    // count changes so the keys stay attached across ordinary rebuilds.
    if (_measureKeys.length != children.length) {
      _measureKeys = [for (var i = 0; i < children.length; i++) GlobalKey()];
    }

    final content = LayoutBuilder(
      builder: (ctx, constraints) {
        final mainBounded = isVertical
            ? constraints.maxHeight.isFinite && constraints.maxHeight > 0
            : constraints.maxWidth.isFinite && constraints.maxWidth > 0;
        final crossBounded = isVertical
            ? constraints.maxWidth.isFinite && constraints.maxWidth > 0
            : constraints.maxHeight.isFinite && constraints.maxHeight > 0;
        final carouselMain = isVertical
            ? (mainBounded ? constraints.maxHeight : 0.0)
            : (mainBounded ? constraints.maxWidth : 0.0);
        final carouselCross = isVertical
            ? (crossBounded ? constraints.maxWidth : null)
            : (crossBounded ? constraints.maxHeight : null);

        // Grid: uniform forced extent + centring peek padding.
        double? gridExtent;
        double leadingPad = 0;
        if (widget.grid && mainBounded) {
          final n = config.effectiveItemsPerView.clamp(0.1, double.infinity);
          final totalSpacing = config.spacing * (n - 1);
          gridExtent = (carouselMain - totalSpacing) / n;
          if (gridExtent < 0) gridExtent = 0;
          final partial = n - n.floorToDouble();
          if (partial > 0) leadingPad = gridExtent * partial / 2.0;
        }

        // Build slides + compute leading-edge offsets (prefix sums).
        //
        // The cursor starts at 0 (Row-relative offsets): the grid centring peek
        // is applied as the scroll view's own leading PADDING, so adding it to the
        // cursor too would double-count it and shift snap/arrow targets off-centre.
        final slides = <Widget>[];
        final starts = <double>[];
        var cursor = 0.0;
        for (var i = 0; i < children.length; i++) {
          final child = children[i];
          final dimMain =
              isVertical ? child.layout?.height : child.layout?.width;
          // Box-sizing extent: null for dp/sp/px/wrap so the child self-sizes.
          final double? mainExtent = widget.grid
              ? gridExtent
              : (mainBounded
                  ? _slideMainExtent(dimMain, carouselMain, config.spacing)
                  : null);
          // Offset extent: definite value for the prefix sum (dp/sp/px included);
          // null only when genuinely unknown (wrap/aspectRatio) → measured later.
          final double? offsetExtent = widget.grid
              ? gridExtent
              : (mainBounded
                  ? _slideOffsetExtent(dimMain, carouselMain, config.spacing)
                  : null);
          final fillCross =
              crossBounded && _shouldFillCross(child, horizontal: !isVertical);

          Widget slide = NativeDisplayRenderer(
            node: child,
            evaluator: widget.evaluator,
            actionListener: widget.actionListener,
            componentListener: widget.componentListener,
          );

          // Size the slide box explicitly. A tight SizedBox forces the child to
          // the resolved extent, so a `percent` width never collapses against
          // the scroll view's unbounded main axis.
          final double? boxW =
              isVertical ? (fillCross ? carouselCross : null) : mainExtent;
          final double? boxH =
              isVertical ? mainExtent : (fillCross ? carouselCross : null);
          if (boxW != null || boxH != null) {
            slide = SizedBox(width: boxW, height: boxH, child: slide);
          }

          starts.add(cursor);
          cursor += (offsetExtent ?? 0.0) + config.spacing;

          // KeyedSubtree carries the GlobalKey used to read this slide's real
          // rendered extent post-frame (no extra render object of its own).
          slides.add(RepaintBoundary(
            key: slideKeys[i],
            child: KeyedSubtree(key: _measureKeys[i], child: slide),
          ));
          if (config.spacing > 0 && i < children.length - 1) {
            slides.add(SizedBox(
              width: isVertical ? null : config.spacing,
              height: isVertical ? config.spacing : null,
            ));
          }
        }
        _slideStarts = starts;

        // Refine offsets to the slides' real measured extents (scheduled first so
        // the initial-jump / impression callbacks below read the corrected field).
        WidgetsBinding.instance.addPostFrameCallback((_) => _remeasureStarts());

        // Jump to the initial page once, after offsets are known.
        if (!_appliedInitial) {
          _appliedInitial = true;
          final initial =
              config.initialPage.clamp(0, math.max(0, _count - 1)).toInt();
          if (initial > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_controller.hasClients) return;
              final target = initial < _slideStarts.length
                  ? _slideStarts[initial]
                  : starts[initial];
              _controller.jumpTo(_clampTarget(target));
            });
          }
        }

        // Per-slide impression (FR8) for the first on-display slide, once offsets
        // are known. Scheduled after the initial-jump callback above, so the
        // settled index reflects the jump when initialPage > 0.
        if (!_impressedInitial) {
          _impressedInitial = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _impressSettled();
          });
        }

        final line = isVertical
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: slides)
            : Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: slides);

        Widget scroller = SingleChildScrollView(
          controller: _controller,
          scrollDirection: isVertical ? Axis.vertical : Axis.horizontal,
          padding: widget.grid && leadingPad > 0
              ? (isVertical
                  ? EdgeInsets.symmetric(vertical: leadingPad)
                  : EdgeInsets.symmetric(horizontal: leadingPad))
              : null,
          child: line,
        );

        scroller = NotificationListener<ScrollEndNotification>(
          onNotification: _onScrollEnd,
          child: scroller,
        );

        // Give the scroll view a bounded cross-axis so slides can fill it.
        if (crossBounded && carouselCross != null) {
          scroller = SizedBox(
            width: isVertical ? carouselCross : null,
            height: isVertical ? null : carouselCross,
            child: scroller,
          );
        }
        return scroller;
      },
    );

    return _wrapChrome(content);
  }

  Widget _wrapChrome(Widget content) {
    final config = _config;
    final count = _count;
    final showArrows = config.showArrows && count > 1;
    final showDots = config.showIndicators && count > 1;
    if (!showArrows && !showDots) return content;

    final overlays = <Widget>[content];

    if (showArrows) {
      overlays.add(
        Positioned.fill(
          child: ValueListenableBuilder<int>(
            valueListenable: _currentPage,
            builder: (_, page, __) => _buildArrows(
              style: config.arrowStyle ?? const ArrowStyle(),
              isVertical: _isVertical,
              prevEnabled: config.infiniteScroll || page > 0,
              nextEnabled: config.infiniteScroll || page < count - 1,
              onPrev: () => _animateToIndex(
                config.infiniteScroll && page == 0 ? count - 1 : page - 1,
              ),
              onNext: () => _animateToIndex(
                config.infiniteScroll && page == count - 1 ? 0 : page + 1,
              ),
            ),
          ),
        ),
      );
    }

    if (showDots) {
      final style = config.indicatorStyle ?? const IndicatorStyle();
      overlays.add(
        Positioned.fill(
          child: Align(
            alignment: _indicatorAlignment(style.position),
            child: ValueListenableBuilder<int>(
              valueListenable: _currentPage,
              builder: (_, page, __) => _buildIndicators(
                style,
                count,
                page,
                // Row/column follows the indicator POSITION, not the scroll axis
                // (SDK-6498): left/right → column, else → row.
                asColumn: _indicatorIsColumn(style.position),
                // Flow modes: centre the dot group on the carousel (bottom-
                // centre, evenly spaced) instead of anchoring to the scroll
                // content's leading edge (W7 cross-platform parity with Android).
                evenlyCentered: true,
              ),
            ),
          ),
        ),
      );
    }

    return Stack(children: overlays);
  }
}
