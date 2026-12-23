import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widget-level proof that the aspectRatio sizing fix derives the non-driving
/// dimension instead of forcing an explicit percent on it. Mirrors the Android
/// behaviour where a dashboard carousel slide
/// `{width:{69,%}, height:{38,%}, aspectRatio:…}` uses width% and derives height.
///
/// The renderer wraps an aspectRatio node in a single [AspectRatio] widget, so
/// its measured size is the resolved box the parent sizing produced.
void main() {
  Future<void> pump(WidgetTester tester, Map<String, dynamic> root) async {
    final config = NativeDisplayConfig.fromJson({'root': root});
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: NativeDisplayView(config: config),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // An empty BOX child — a definite-sized leaf whose box is governed entirely
  // by the parent's sizing of it (no intrinsic content to interfere).
  Map<String, dynamic> aspectChild({
    double? widthPct,
    double? heightPct,
    required double aspectRatio,
  }) {
    final layout = <String, dynamic>{'aspectRatio': aspectRatio};
    if (widthPct != null) layout['width'] = {'value': widthPct, 'unit': 'percent'};
    if (heightPct != null) layout['height'] = {'value': heightPct, 'unit': 'percent'};
    return <String, dynamic>{
      'type': 'container',
      'id': 'slide',
      'containerType': 'BOX',
      'layout': layout,
      'children': const <Map<String, dynamic>>[],
    };
  }

  Map<String, dynamic> boxRoot(List<Map<String, dynamic>> children) =>
      <String, dynamic>{
        'type': 'container',
        'id': 'root',
        'containerType': 'BOX',
        'layout': const <String, dynamic>{},
        'children': children,
      };

  group('aspectRatio box sizing', () {
    testWidgets(
        'width% + height% + aspectRatio derives height from width, ignores height%',
        (tester) async {
      // Parent BOX 400x300. Child width 50% => 200; aspectRatio 2 => height 100.
      // Explicit height 90% (=270) MUST be ignored.
      await pump(
        tester,
        boxRoot([aspectChild(widthPct: 50, heightPct: 90, aspectRatio: 2)]),
      );

      final size = tester.getSize(find.byType(AspectRatio));
      expect(size.width, closeTo(200, 0.5));
      expect(size.height, closeTo(100, 0.5),
          reason: 'height = width / aspectRatio = 200 / 2; 90% (270) ignored');
    });

    testWidgets('width% + aspectRatio with no height derives height',
        (tester) async {
      await pump(
        tester,
        boxRoot([aspectChild(widthPct: 75, aspectRatio: 1.5)]), // 300 wide
      );

      final size = tester.getSize(find.byType(AspectRatio));
      expect(size.width, closeTo(300, 0.5));
      expect(size.height, closeTo(200, 0.5), reason: 'height = 300 / 1.5');
    });

    // R9: a FIXED (dp) driving width + aspectRatio must apply that width here so
    // the ratio derives the other side — not fill the whole parent. Previously
    // the renderer emitted a bare AspectRatio with no width, so it filled 400.
    testWidgets('fixed dp width + aspectRatio renders width×(width/ratio)',
        (tester) async {
      await pump(tester, boxRoot([
        <String, dynamic>{
          'type': 'container',
          'id': 'slide',
          'containerType': 'BOX',
          'layout': {
            'width': {'value': 200, 'unit': 'dp'},
            'aspectRatio': 2,
          },
          'children': const <Map<String, dynamic>>[],
        }
      ]));

      final size = tester.getSize(find.byType(AspectRatio));
      expect(size.width, closeTo(200, 0.5),
          reason: 'fixed 200dp width is applied, not fill-parent (400)');
      expect(size.height, closeTo(100, 0.5), reason: 'height = 200 / 2');
    });

    // R8 + R9: both-sp + aspectRatio → aspectRatio skipped (both sp are fixed),
    // both sizes honored. Previously both sizes were dropped.
    testWidgets('both sp dimensions + aspectRatio honor both (no size dropped)',
        (tester) async {
      await pump(tester, boxRoot([
        <String, dynamic>{
          'type': 'container',
          'id': 'slide',
          'containerType': 'BOX',
          'layout': {
            'width': {'value': 100, 'unit': 'sp'},
            'height': {'value': 50, 'unit': 'sp'},
            'aspectRatio': 2,
          },
          'children': const <Map<String, dynamic>>[],
        }
      ]));

      // aspectRatio skipped ⇒ no AspectRatio widget; the fixed SizedBox applies
      // BOTH dimensions (neither dropped).
      expect(find.byType(AspectRatio), findsNothing);
      expect(
        find.byWidgetPredicate(
            (w) => w is SizedBox && w.width == 100 && w.height == 50),
        findsOneWidget,
        reason: 'both sp sizes applied as a fixed SizedBox(100×50)',
      );
    });
  });
}
