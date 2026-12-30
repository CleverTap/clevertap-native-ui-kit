import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// R10: a HORIZONTAL (Row) child declaring a `width` percent must be sized against
/// the row's content width. Flutter leaves a Row's main axis UNBOUNDED for
/// non-flex children, so a `FractionallySizedBox(widthFactor:)` can't resolve it
/// (unlike cross-axis height%, which the Row constrains). The container resolves
/// width% explicitly via a LayoutBuilder — parity with Android's
/// `fillMaxWidth(fraction)` in a Compose Row.
void main() {
  Future<void> pump(WidgetTester tester, Map<String, dynamic> root,
      {double w = 400, double h = 300}) async {
    final config = NativeDisplayConfig.fromJson({'root': root});
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: w,
            height: h,
            child: NativeDisplayView(config: config),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> hRoot(List<Map<String, dynamic>> children) =>
      <String, dynamic>{
        'type': 'container',
        'id': 'root',
        'containerType': 'HORIZONTAL',
        'layout': {
          'width': {'special': 'match_parent'},
          'height': {'special': 'match_parent'},
        },
        'children': children,
      };

  Map<String, dynamic> boxChild(String id, Map<String, dynamic> layout) =>
      <String, dynamic>{
        'type': 'container',
        'id': id,
        'containerType': 'BOX',
        'layout': layout,
        'children': const <Map<String, dynamic>>[],
      };

  testWidgets('plain width% child is sized to fraction of the row width',
      (tester) async {
    // Row content width 400. Child width 40% + fixed height 50 → 160 wide.
    await pump(
      tester,
      hRoot([
        boxChild('a', {
          'width': {'value': 40, 'unit': 'percent'},
          'height': {'value': 50, 'unit': 'dp'},
        }),
      ]),
    );

    // The container's percent-width wrapper is a SizedBox(width: 160).
    expect(
      find.byWidgetPredicate((w) => w is SizedBox && w.width == 160),
      findsOneWidget,
      reason: '40% of 400 = 160',
    );
  });

  testWidgets('width% + aspectRatio child derives height from the resolved width',
      (tester) async {
    // Child width 50% of 400 = 200; aspectRatio 2 → height 100. height% ignored.
    await pump(
      tester,
      hRoot([
        boxChild('a', {
          'width': {'value': 50, 'unit': 'percent'},
          'height': {'value': 90, 'unit': 'percent'},
          'aspectRatio': 2,
        }),
      ]),
    );

    final size = tester.getSize(find.byType(AspectRatio));
    expect(size.width, closeTo(200, 0.5), reason: '50% of 400');
    expect(size.height, closeTo(100, 0.5), reason: 'height = 200 / 2, height% ignored');
  });
}
