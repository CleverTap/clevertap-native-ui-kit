import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression for the live "again" carousel bug (SDK-6458 follow-up).
///
/// A root `free_flow` GALLERY whose slides declare `width: 40%` must render
/// ~40%-wide slides (≈2.5 visible with peek), matching native Android/iOS.
///
/// The failure mode: when the gallery's carousel content box reaches the inner
/// `LayoutBuilder` with an UNBOUNDED (or zero) main-axis width, `_FlowGallery`'s
/// `mainBounded` guard turns off per-slide percent resolution and each slide
/// self-sizes to its content — rendering FULL WIDTH (one slide fills the
/// carousel). This happened in the Android sample hosting
/// (`NativeDisplayView(parentSize: null)` in a vertical list) because the root
/// width could resolve to 0 (`_resolveRootWidth` had no screen fallback, unlike
/// height) and, for an `aspectRatio` root, width was bounded only by the
/// `AspectRatio` widget — which cannot bound width when its incoming width is
/// unbounded (unlike Android's `fillMaxWidth(f).aspectRatio(r)`, which pins width
/// first). The fix pins the resolved root width (screen-fallback when the parent
/// width is unknown), so the carousel always resolves percent slides.
void main() {
  // A "rich" slide: a BOX with wide content and width: 40%. A rich slide makes
  // the bug visible as "full width" (it self-sizes to its content); a bare TEXT
  // slide would instead collapse — both are the same missing-constraint failure.
  NativeDisplayContainer slide(String id) => NativeDisplayContainer(
        id: id,
        containerType: ContainerType.box,
        layout: const Layout(
          width: Dimension(value: 40, unit: DimensionUnit.percent),
        ),
        children: [
          NativeDisplayElement(
            id: '$id-t',
            elementType: ElementType.text,
            bindings: {'text': 'A fairly wide slide content line for $id'},
          ),
        ],
      );

  NativeDisplayContainer rootGallery({double? aspectRatio, Dimension? height}) =>
      NativeDisplayContainer(
        id: 'g',
        containerType: ContainerType.gallery,
        layout: Layout(
          width: const Dimension(value: 100, unit: DimensionUnit.percent),
          height: height,
          aspectRatio: aspectRatio,
        ),
        children: [slide('a'), slide('b'), slide('c'), slide('d')],
        galleryConfig: GalleryConfig.fromJson(const {
          'mode': 'free_flow',
          'spacing': 0,
        }),
      );

  const double kScreen = 400;

  Widget wrap(Widget child) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(kScreen, 800)),
          child: child,
        ),
      );

  // The real-device path: parentSize: null and the carousel content box reaching
  // the gallery with an UNBOUNDED main-axis width. `OverflowBox(maxWidth: ∞)`
  // reproduces that unbounded-width proposal (bounded height) deterministically.
  Widget unboundedWidthHost(NativeDisplayContainer root) => wrap(
        Center(
          child: SizedBox(
            height: 320,
            child: OverflowBox(
              maxWidth: double.infinity,
              alignment: Alignment.topLeft,
              child: NativeDisplayView(
                config: NativeDisplayConfig(root: root),
                parentSize: null,
              ),
            ),
          ),
        ),
      );

  // The documented Android sample hosting: a vertical list (bounded width,
  // unbounded height) + parentSize: null. Regression guard — must stay ~40%.
  Widget listViewHost(NativeDisplayContainer root) => wrap(
        Center(
          child: SizedBox(
            width: kScreen,
            height: 800,
            child: ListView(
              children: [
                NativeDisplayView(
                  config: NativeDisplayConfig(root: root),
                  parentSize: null,
                ),
              ],
            ),
          ),
        ),
      );

  double slideWidth(WidgetTester tester, String id) =>
      tester.getSize(find.byKey(ValueKey(id))).width;

  testWidgets('free_flow 40% slides resolve to ~40% (parentSize null, unbounded width)',
      (tester) async {
    await tester.pumpWidget(unboundedWidthHost(rootGallery()));
    await tester.pump();

    // Screen-fallback width = 400; 40% ≈ 160. Must NOT be full-width (~400) and
    // must NOT collapse (~0).
    expect(slideWidth(tester, 'a'), closeTo(kScreen * 0.4, 2.0),
        reason: 'slide did not resolve to ~40% of the carousel width');
    expect(slideWidth(tester, 'b'), closeTo(kScreen * 0.4, 2.0));
  });

  testWidgets('free_flow 40% slides resolve to ~40% with root aspectRatio (unbounded width)',
      (tester) async {
    await tester.pumpWidget(unboundedWidthHost(rootGallery(aspectRatio: 1.6)));
    await tester.pump();

    expect(slideWidth(tester, 'a'), closeTo(kScreen * 0.4, 2.0),
        reason: 'aspectRatio root did not resolve 40% slides against width');
  });

  testWidgets('regression: bounded vertical-list hosting still renders ~40%',
      (tester) async {
    await tester.pumpWidget(listViewHost(rootGallery(aspectRatio: 1.6)));
    await tester.pump();

    expect(slideWidth(tester, 'a'), closeTo(kScreen * 0.4, 2.0));
  });
}
