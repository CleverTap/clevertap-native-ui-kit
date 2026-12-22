import 'dart:async';

import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_native_display/src/renderer/containers/gallery_renderer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Peer-review correctness fixes for the gallery navigation math:
///
/// * R1 — snapping + infiniteScroll: the raw pager page is unbounded, so the
///   next-arrow / autoscroll must keep ADVANCING it (a `% count` or
///   `min(count-1, page+1)` cap jumped the pager backward once the raw page
///   passed `count-1`).
/// * R2 — free_flow leading-edge offsets must use each slide's real extent;
///   dp/sp/px slides previously counted as 0 wide, so arrows barely moved.
/// * R3 — free_flow at the physical end holds position (last slide stays fully
///   visible) instead of snapping back.
/// * R4 — free_flow_grid offsets are 0-based; the centring peek is the scroll
///   view's own padding, so the start cursor must NOT also add it.
void main() {
  const evaluator = VariableEvaluator({});

  NativeDisplayElement slide(String id, {double? widthPct, double? dpWidth}) =>
      NativeDisplayElement(
        id: id,
        elementType: ElementType.text,
        bindings: {'text': id},
        layout: Layout(
          width: widthPct != null
              ? Dimension(value: widthPct, unit: DimensionUnit.percent)
              : (dpWidth != null
                  ? Dimension(value: dpWidth, unit: DimensionUnit.dp)
                  : null),
        ),
      );

  Widget host(Widget gallery, {double w = 300, double h = 200}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: NativeDisplayScope(
          rootHeight: h,
          styles: const {},
          unitId: null,
          onClicked: null,
          child: Center(child: SizedBox(width: w, height: h, child: gallery)),
        ),
      );

  NativeDisplayContainer gallery({
    required List<NativeDisplayNode> children,
    required Map<String, dynamic> config,
  }) =>
      NativeDisplayContainer(
        id: 'g',
        containerType: ContainerType.gallery,
        children: children,
        galleryConfig: GalleryConfig.fromJson(config),
      );

  GalleryRenderer renderer(NativeDisplayContainer node) =>
      GalleryRenderer(node: node, style: Style.empty, evaluator: evaluator);

  ScrollPosition flowPosition(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable)).position;

  // Arrows render as a prev/next GestureDetector pair (prev first, next second);
  // the slides here are plain TEXT, so these are the only GestureDetectors.
  Finder nextArrow() => find.byType(GestureDetector).at(1);

  group('R1: snapping infinite next-arrow advances forward', () {
    testWidgets('next keeps advancing the raw page (never wraps backward)',
        (tester) async {
      final node = gallery(
        children: [slide('a'), slide('b'), slide('c')],
        config: const {
          'mode': 'snapping',
          'showArrows': true,
          'infiniteScroll': true,
          'spacing': 0,
        },
      );

      await tester.pumpWidget(host(renderer(node)));
      await tester.pumpAndSettle();

      final controller =
          tester.widget<PageView>(find.byType(PageView)).controller
              as PageController;

      final seen = <double>[];
      for (var i = 0; i < 3; i++) {
        await tester.tap(nextArrow());
        await tester.pumpAndSettle();
        seen.add(controller.page ?? 0);
      }

      // Forward every tap: 1 → 2 → 3. The old cap wrapped the third tap back to 0.
      expect(seen[0], closeTo(1, 0.01));
      expect(seen[1], closeTo(2, 0.01));
      expect(seen[2], closeTo(3, 0.01),
          reason: 'raw page keeps advancing past count-1 (no backward wrap)');
    });
  });

  group('R2: free_flow offsets use the real slide extent', () {
    testWidgets('dp-width slides: next-arrow scrolls by the slide extent',
        (tester) async {
      // 5 slides × 100dp, spacing 0 ⇒ starts 0,100,200,300,400.
      final node = gallery(
        children: [for (final id in ['a', 'b', 'c', 'd', 'e']) slide(id, dpWidth: 100)],
        config: const {'mode': 'free_flow', 'showArrows': true, 'spacing': 0},
      );

      await tester.pumpWidget(host(renderer(node)));
      await tester.pumpAndSettle();

      final pos = flowPosition(tester);
      await tester.tap(nextArrow());
      await tester.pumpAndSettle();

      // Moves a full slide (100), not ~0 as when dp slides counted as 0 wide.
      expect(pos.pixels, closeTo(100, 1.0));
    });
  });

  group('R3: free_flow holds at the physical end', () {
    testWidgets('scrolling to the end stays there (last slide fully visible)',
        (tester) async {
      // 5 × 40% of 300 = 120; content 600, viewport 300 ⇒ maxScrollExtent 300.
      final node = gallery(
        children: [for (final id in ['a', 'b', 'c', 'd', 'e']) slide(id, widthPct: 40)],
        config: const {
          'mode': 'free_flow',
          'spacing': 0,
          'snapBehavior': 'start',
        },
      );

      await tester.pumpWidget(host(renderer(node)));
      await tester.pumpAndSettle();

      final pos = flowPosition(tester);
      final max = pos.maxScrollExtent;
      expect(max, closeTo(300, 1.0));

      unawaited(pos.animateTo(max,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();

      // Holds at the end instead of snapping back to the 2nd-last leading edge (240).
      expect(pos.pixels, closeTo(max, 1.0));
    });
  });

  group('R4: free_flow_grid offsets are 0-based (no leadingPad double-count)', () {
    testWidgets('snaps to i×(extent+spacing), not leadingPad + i×(…)',
        (tester) async {
      // itemsPerView 2.5, spacing 0, carousel 300 ⇒ extent 120; leadingPad 30.
      // 0-based starts: 0,120,240,360,480 (NOT 30,150,270,…).
      final node = gallery(
        children: [for (final id in ['a', 'b', 'c', 'd', 'e']) slide(id)],
        config: const {
          'mode': 'free_flow_grid',
          'itemsPerView': 2.5,
          'spacing': 0,
          'snapBehavior': 'start',
        },
      );

      await tester.pumpWidget(host(renderer(node)));
      await tester.pumpAndSettle();

      final pos = flowPosition(tester);
      unawaited(pos.animateTo(110,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();

      // Nearest 0-based start to 110 is 120, not the double-counted 150.
      expect(pos.pixels, closeTo(120, 1.0));
    });
  });
}
