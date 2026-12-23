import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_native_display/src/internal/viewed_slides_tracker.dart';
import 'package:clevertap_native_display/src/renderer/containers/gallery_renderer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widget tests for two cross-platform parity fixes on the Flutter gallery:
///
/// 1. SDK-6498 — the indicator dot strip lays out as a ROW unless its POSITION is
///    `left` / `right` (then a column), independent of the gallery's scroll axis.
///    A VERTICAL-orientation carousel with the default indicator position must
///    therefore render a horizontal bottom-centre row of dots (not a column over
///    the content). Parity with Android `RenderGalleryIndicators`'s
///    `asRow = position != LEFT && position != RIGHT`.
///
/// 2. SDK-6497 — a NEW unit composing at the same slot (different slide ids) must
///    reset scroll + per-slide impression state to the initial slide, while the
///    SAME unit recomposing (identical ids) preserves position. Parity with
///    Android's `rememberGalleryListState` keyed `rememberSaveable`.
void main() {
  const evaluator = VariableEvaluator({});

  setUp(ViewedSlidesTracker.resetForTesting);
  tearDown(ViewedSlidesTracker.resetForTesting);

  NativeDisplayElement slide(String id, {double? widthPct, double? heightPct}) {
    return NativeDisplayElement(
      id: id,
      elementType: ElementType.text,
      bindings: {'text': id},
      layout: Layout(
        width: widthPct == null
            ? null
            : Dimension(value: widthPct, unit: DimensionUnit.percent),
        height: heightPct == null
            ? null
            : Dimension(value: heightPct, unit: DimensionUnit.percent),
      ),
    );
  }

  NativeDisplayContainer gallery({
    required List<NativeDisplayNode> children,
    required Map<String, dynamic> config,
    String id = 'g',
  }) =>
      NativeDisplayContainer(
        id: id,
        containerType: ContainerType.gallery,
        children: children,
        galleryConfig: GalleryConfig.fromJson(config),
      );

  // Captured per-slide impression events.
  final impressions = <(String unitId, String elementId, int index)>[];
  setUp(impressions.clear);

  Widget host(
    Widget gallery, {
    String? unitId,
    double w = 300,
    double h = 200,
  }) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: NativeDisplayScope(
          rootHeight: h,
          styles: const {},
          unitId: unitId,
          onClicked: null,
          onSlideViewed:
              (u, e, i, x) => impressions.add((u, e, i)),
          child: Center(child: SizedBox(width: w, height: h, child: gallery)),
        ),
      );

  // The dot overlay's circle dots. The chrome overlay is a separate Stack branch
  // from the scroll content, so the dots' only flex ancestor is the row/column
  // that `_buildIndicators` chooses.
  Finder dotFinder() => find.byWidgetPredicate((w) =>
      w is Container &&
      w.decoration is BoxDecoration &&
      (w.decoration as BoxDecoration).shape == BoxShape.circle);

  group('indicator dots follow position, not scroll axis (SDK-6498)', () {
    testWidgets('vertical snapping gallery, default indicator position → Row of dots',
        (tester) async {
      final node = gallery(
        children: [slide('a'), slide('b'), slide('c')],
        config: const {
          'mode': 'snapping',
          'orientation': 'vertical',
          'showIndicators': true,
        },
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      expect(dotFinder(), findsNWidgets(3));
      // Dots must be laid out horizontally (Row), NOT vertically (Column),
      // even though the carousel scrolls vertically.
      expect(find.ancestor(of: dotFinder().first, matching: find.byType(Row)),
          findsOneWidget);
      expect(find.ancestor(of: dotFinder().first, matching: find.byType(Column)),
          findsNothing);
    });

    testWidgets('vertical free_flow gallery, default indicator position → Row of dots',
        (tester) async {
      final node = gallery(
        children: [
          slide('a', heightPct: 40),
          slide('b', heightPct: 40),
          slide('c', heightPct: 40),
        ],
        config: const {
          'mode': 'free_flow',
          'orientation': 'vertical',
          'showIndicators': true,
          'spacing': 0,
        },
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      expect(dotFinder(), findsNWidgets(3));
      expect(find.ancestor(of: dotFinder().first, matching: find.byType(Row)),
          findsOneWidget);
      // The vertical slide content line IS a Column, but it is a sibling of the
      // dot overlay — the dots themselves must not be inside a Column.
      expect(find.ancestor(of: dotFinder().first, matching: find.byType(Column)),
          findsNothing);
    });

    testWidgets('indicator position left → Column of dots', (tester) async {
      final node = gallery(
        children: [slide('a'), slide('b'), slide('c')],
        config: const {
          'mode': 'snapping',
          'orientation': 'horizontal',
          'showIndicators': true,
          'indicatorStyle': {'position': 'left'},
        },
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      expect(dotFinder(), findsNWidgets(3));
      expect(find.ancestor(of: dotFinder().first, matching: find.byType(Column)),
          findsOneWidget);
    });
  });

  group('reset scroll/impression on config change (SDK-6497)', () {
    // free_flow, 3 slides × 40% of 300 = 120 each; starts at 0, 120, 240.
    List<NativeDisplayNode> slidesABC() =>
        [slide('a', widthPct: 40), slide('b', widthPct: 40), slide('c', widthPct: 40)];
    List<NativeDisplayNode> slidesXYZ() =>
        [slide('x', widthPct: 40), slide('y', widthPct: 40), slide('z', widthPct: 40)];

    testWidgets('new unit (different slide ids) resets to slide 0 and re-impresses',
        (tester) async {
      final a = gallery(
        id: 'unitA',
        children: slidesABC(),
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(
        GalleryRenderer(node: a, style: Style.empty, evaluator: evaluator),
        unitId: 'unit-1',
      ));
      await tester.pump();

      // Initial impression for slide 0 of unit-1.
      expect(impressions, [('unit-1', 'a', 0)]);

      // Scroll to slide 2 (leading edge 240).
      final pos = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      pos.jumpTo(240);
      await tester.pump();
      expect(pos.pixels, closeTo(240, 1.0));

      // Swap in a DIFFERENT unit at the same slot (different id + different slide
      // ids + different unitId). The reused State must reset to the initial slide.
      final b = gallery(
        id: 'unitB',
        children: slidesXYZ(),
        config: const {'mode': 'free_flow', 'spacing': 0},
      );
      await tester.pumpWidget(host(
        GalleryRenderer(node: b, style: Style.empty, evaluator: evaluator),
        unitId: 'unit-2',
      ));
      await tester.pump(); // run the reset jump + re-impression post-frame callbacks
      await tester.pump();

      // New slides are shown…
      expect(find.byKey(const ValueKey('x')), findsOneWidget);
      // …scrolled back to the initial slide (offset 0)…
      final pos2 = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      expect(pos2.pixels, closeTo(0, 1.0));
      // …and the new unit's first slide is freshly impressed.
      expect(impressions.contains(('unit-2', 'x', 0)), isTrue);
    });

    testWidgets('same unit (identical slide ids) preserves scroll position',
        (tester) async {
      NativeDisplayContainer sameUnit() => gallery(
            id: 'unitA',
            children: slidesABC(),
            config: const {'mode': 'free_flow', 'spacing': 0},
          );

      await tester.pumpWidget(host(
        GalleryRenderer(node: sameUnit(), style: Style.empty, evaluator: evaluator),
        unitId: 'unit-1',
      ));
      await tester.pump();

      final pos = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      pos.jumpTo(240);
      await tester.pump();
      expect(pos.pixels, closeTo(240, 1.0));

      // Rebuild with a NEW widget instance carrying IDENTICAL ids/initialPage
      // (e.g. a rotation / same-unit recomposition). Position must be preserved.
      await tester.pumpWidget(host(
        GalleryRenderer(node: sameUnit(), style: Style.empty, evaluator: evaluator),
        unitId: 'unit-1',
      ));
      await tester.pump();
      await tester.pump();

      final pos2 = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      expect(pos2.pixels, closeTo(240, 1.0));
    });
  });
}
