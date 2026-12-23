import 'dart:async';

import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_native_display/src/renderer/containers/gallery_renderer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widget tests for the three distinct gallery engines (SDK-6458 / W4):
/// per-mode slide sizing, the full-height default, and the flow snap-to-viewport
/// trigger. The carousel box here is a plain bounded `SizedBox` (300×200), so
/// `LayoutBuilder` inside the gallery sees `maxWidth = 300` / `maxHeight = 200`
/// — exactly the resolved content box that per-slide percent resolves against.
void main() {
  const evaluator = VariableEvaluator({});

  NativeDisplayElement slide(
    String id, {
    double? widthPct,
    double? heightPct,
    double? aspectRatio,
  }) {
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
        aspectRatio: aspectRatio,
      ),
    );
  }

  Widget host(Widget gallery, {double w = 300, double h = 200}) => Directionality(
        textDirection: TextDirection.ltr,
        child: NativeDisplayScope(
          rootHeight: h,
          styles: const {},
          unitId: null,
          onClicked: null,
          child: Center(
            child: SizedBox(width: w, height: h, child: gallery),
          ),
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

  Size slideSize(WidgetTester tester, String id) =>
      tester.getSize(find.byKey(ValueKey(id)));

  group('free_flow sizing', () {
    testWidgets('per-slide percent width resolves against carousel width (no collapse)',
        (tester) async {
      final node = gallery(
        children: [
          slide('a', widthPct: 40),
          slide('b', widthPct: 40),
          slide('c', widthPct: 40),
        ],
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      // 40% of 300 = 120. The slide must NOT collapse to ~0.
      expect(slideSize(tester, 'a').width, closeTo(120, 0.5));
      expect(slideSize(tester, 'b').width, closeTo(120, 0.5));
      // 40%+40%+40% ⇒ ~2.5 slides visible, so the list overflows (scrollable).
      expect(find.byType(Scrollable), findsOneWidget);
    });

    testWidgets('slide with no height fills full carousel height (full-height default)',
        (tester) async {
      final node = gallery(
        children: [slide('a', widthPct: 40), slide('b', widthPct: 40)],
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      final size = slideSize(tester, 'a');
      expect(size.width, closeTo(120, 0.5));
      expect(size.height, closeTo(200, 0.5)); // fills the bounded carousel height
    });

    testWidgets('slide with own aspectRatio derives height, is NOT forced full-height',
        (tester) async {
      // width 50% of 300 = 150; aspectRatio 2 ⇒ height 75 (not 200).
      final node = gallery(
        children: [slide('a', widthPct: 50, aspectRatio: 2), slide('b', widthPct: 50)],
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      final size = slideSize(tester, 'a');
      expect(size.width, closeTo(150, 0.5));
      expect(size.height, closeTo(75, 0.5));
    });
  });

  group('free_flow_grid sizing', () {
    testWidgets('item width = (carousel − spacing×(n−1)) / n', (tester) async {
      // n = columns = 2, spacing 10, carousel 300 ⇒ (300 − 10) / 2 = 145.
      final node = gallery(
        children: [slide('a'), slide('b'), slide('c'), slide('d')],
        config: const {'mode': 'free_flow_grid', 'columns': 2, 'spacing': 10},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      final size = slideSize(tester, 'a');
      expect(size.width, closeTo(145, 0.5)); // slide's own width ignored
      expect(size.height, closeTo(200, 0.5)); // full-height default
    });

    testWidgets('fractional itemsPerView computes a fractional item width',
        (tester) async {
      // n = 2.5, spacing 0, carousel 300 ⇒ 300 / 2.5 = 120.
      final node = gallery(
        children: [slide('a'), slide('b'), slide('c')],
        config: const {'mode': 'free_flow_grid', 'itemsPerView': 2.5, 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      expect(slideSize(tester, 'a').width, closeTo(120, 0.5));
    });
  });

  group('snapping sizing', () {
    testWidgets('full-page pager: slide fills viewport width, own width ignored',
        (tester) async {
      // Child declares 40% width, but snapping forces full page width (~300).
      final node = gallery(
        children: [slide('a', widthPct: 40), slide('b', widthPct: 40)],
        config: const {'mode': 'snapping', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      expect(find.byType(PageView), findsOneWidget);
      // PageView's sliver delegate consumes the slide's explicit key, so measure
      // the page content directly: the TEXT fills the full page (own 40% ignored).
      expect(tester.getSize(find.text('a')).width, closeTo(300, 0.5));
    });
  });

  group('flow snap-to-viewport trigger', () {
    // 5 slides × 120 (40% of 300), spacing 0 ⇒ starts at 0,120,240,360,480;
    // content 600, viewport 300 ⇒ maxScrollExtent 300.
    List<NativeDisplayNode> fiveSlides() =>
        [for (final id in ['a', 'b', 'c', 'd', 'e']) slide(id, widthPct: 40)];

    testWidgets('snapBehavior=start snaps to nearest leading edge on scroll end',
        (tester) async {
      final node = gallery(
        children: fiveSlides(),
        config: const {'mode': 'free_flow', 'spacing': 0, 'snapBehavior': 'start'},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      final pos = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      // Settle at 70 (between start 0 and start 120). animateTo fires a
      // ScrollEndNotification whose settle snaps to the nearest start = 120.
      unawaited(pos.animateTo(70,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();

      expect(pos.pixels, closeTo(120, 1.0));
    });

    testWidgets('snapBehavior=center (default) is continuous — no snap',
        (tester) async {
      final node = gallery(
        children: fiveSlides(),
        config: const {'mode': 'free_flow', 'spacing': 0, 'snapBehavior': 'center'},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      final pos = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      unawaited(pos.animateTo(70,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();

      // Continuous: rests where scrolling left it, not snapped to a slide start.
      expect(pos.pixels, closeTo(70, 1.0));
    });
  });
}
