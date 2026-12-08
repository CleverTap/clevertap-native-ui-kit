import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_native_display/src/renderer/containers/gallery_renderer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Duplicate-slide-id safety (SDK-6460 / W6, guide §1 & §9).
///
/// Slides are supposed to have unique ids, and the gallery engines key each
/// slide by `id`. Duplicate sibling ids would otherwise produce duplicate
/// [Key]s, which makes Flutter assert/throw or mis-associate element state.
/// These tests prove the gallery builds without throwing when two children
/// share an id, across all three mode engines.
void main() {
  const evaluator = VariableEvaluator({});

  NativeDisplayElement slide(String id) => NativeDisplayElement(
        id: id,
        elementType: ElementType.text,
        bindings: {'text': id},
        layout: const Layout(
          width: Dimension(value: 40, unit: DimensionUnit.percent),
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
        id: 'dup-gallery',
        containerType: ContainerType.gallery,
        children: children,
        galleryConfig: GalleryConfig.fromJson(config),
      );

  // Two slides share the id 'dup' — a third is unique.
  List<NativeDisplayNode> duplicateChildren() =>
      [slide('dup'), slide('dup'), slide('unique')];

  for (final mode in const ['free_flow', 'free_flow_grid', 'snapping']) {
    testWidgets('$mode gallery with duplicate sibling ids builds without throwing',
        (tester) async {
      final node = gallery(
        children: duplicateChildren(),
        config: {'mode': mode, 'spacing': 0, 'itemsPerView': 2},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pumpAndSettle();

      // The safety property: duplicate ids produce no duplicate-key assertion
      // during build/layout, across every mode engine.
      expect(tester.takeException(), isNull);

      // The flow engines build all slides eagerly (SingleChildScrollView), so
      // both duplicate-id slides coexist without their state collapsing. The
      // snapping engine lazily builds only visible pages (PageView.builder), so
      // not all slides are mounted at once — the no-throw check above is what
      // matters there.
      if (mode != 'snapping') {
        expect(find.text('dup'), findsNWidgets(2));
        expect(find.text('unique'), findsOneWidget);
      }
    });
  }

  testWidgets('unique sibling ids still keyed by plain id (no regression)',
      (tester) async {
    final node = gallery(
      children: [slide('a'), slide('b'), slide('c')],
      config: const {'mode': 'free_flow', 'spacing': 0},
    );

    await tester.pumpWidget(host(GalleryRenderer(
      node: node,
      style: Style.empty,
      evaluator: evaluator,
    )));
    await tester.pump();

    expect(tester.takeException(), isNull);
    // When ids are unique, slides keep the plain ValueKey(id).
    expect(find.byKey(const ValueKey<String>('a')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('b')), findsOneWidget);
  });
}
