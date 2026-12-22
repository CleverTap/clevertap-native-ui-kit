import 'package:flutter/widgets.dart';
import '../../evaluator/variable_evaluator.dart';
import '../../models/enums.dart';
import '../../models/native_display_node.dart';
import '../../models/style.dart';
import '../native_display_renderer.dart';
import '../sizing_plan.dart';

class HorizontalContainer extends StatelessWidget {
  final NativeDisplayContainer node;
  final Style style;
  final VariableEvaluator evaluator;
  final void Function(String, String, Map<String, dynamic>?)? actionListener;
  final bool Function(String, String, Map<String, dynamic>?)? componentListener;

  const HorizontalContainer({
    super.key,
    required this.node,
    required this.style,
    required this.evaluator,
    this.actionListener,
    this.componentListener,
  });

  @override
  Widget build(BuildContext context) {
    final children = node.children;

    // Width% is the main axis of a Row, which Flutter leaves UNBOUNDED for
    // non-flex children — so `FractionallySizedBox(widthFactor:)` can't resolve
    // it (unlike the cross-axis height%, which Row tightly constrains). To honour
    // a width-driven percent child (`{width:40%}`, or `{width:40%, aspectRatio}`),
    // we need the Row's content width, so wrap in a LayoutBuilder and size those
    // children explicitly against `maxWidth`. Parity with Android's
    // `fillMaxWidth(fraction)` in a Compose Row (which resolves against the row's
    // incoming width constraint). Only taken when a child actually needs it, so
    // the common case keeps the plain Row with no extra layout pass.
    final needsWidthPercent = children.any((c) {
      final plan = resolveSizingPlan(c.layout);
      final w = c.layout?.width;
      return plan.applyWidth &&
          w != null &&
          w.special == null &&
          w.unit == DimensionUnit.percent;
    });

    if (needsWidthPercent) {
      return LayoutBuilder(
        builder: (ctx, constraints) => _buildRow(
          maxWidthForPercent:
              constraints.maxWidth.isFinite ? constraints.maxWidth : null,
        ),
      );
    }
    return _buildRow(maxWidthForPercent: null);
  }

  Widget _buildRow({required double? maxWidthForPercent}) {
    final arrangement = node.layout?.arrangement;
    final strategy = arrangement?.strategy ?? ArrangementStrategy.spaced;
    final spacing = arrangement?.spacing ?? 0.0;
    final children = node.children;

    final hasMatchParent = children.any(
      (c) => c.layout?.width?.special == SpecialDimension.matchParent,
    );
    final needsMaxSize = hasMatchParent ||
        strategy == ArrangementStrategy.spaceBetween ||
        strategy == ArrangementStrategy.spaceEvenly ||
        strategy == ArrangementStrategy.spaceAround ||
        strategy == ArrangementStrategy.center ||
        strategy == ArrangementStrategy.end;

    final List<Widget> widgets = [];
    for (final child in children) {
      Widget renderer = NativeDisplayRenderer(
        key: ObjectKey(child),
        node: child,
        evaluator: evaluator,
        actionListener: actionListener,
        componentListener: componentListener,
      );

      final plan = resolveSizingPlan(child.layout);

      // Percent height relative to the row height — FractionallySizedBox works
      // here because Row provides tight height constraints to its children.
      // When aspectRatio is active and width-driven, height is DERIVED from the
      // ratio (AspectRatio in the renderer), so the explicit height% must be
      // ignored here — applying it too would conflict. The plan decides.
      final h = child.layout?.height;
      if (plan.applyHeight &&
          h != null &&
          h.special == null &&
          h.unit == DimensionUnit.percent) {
        renderer = FractionallySizedBox(
          heightFactor: h.value / 100.0,
          alignment: Alignment.topLeft,
          child: renderer,
        );
      }

      // Percent width relative to the row's content width (resolved via the
      // LayoutBuilder above). When width-driven aspectRatio is active the
      // AspectRatio in the renderer derives the height from this width. Skipped
      // when the row width is unbounded (no basis for the fraction) — matching
      // Android's `widthBounded` guard.
      final w = child.layout?.width;
      if (plan.applyWidth &&
          w != null &&
          w.special == null &&
          w.unit == DimensionUnit.percent &&
          maxWidthForPercent != null) {
        renderer = SizedBox(
          width: maxWidthForPercent * w.value / 100.0,
          child: renderer,
        );
      }

      // match_parent width fills remaining Row space via Expanded.
      if (w?.special == SpecialDimension.matchParent) {
        widgets.add(Expanded(child: renderer));
        continue;
      }

      widgets.add(renderer);
    }

    // 'spaced' strategy inserts a fixed gap between siblings.
    final List<Widget> spaced = [];
    if (strategy == ArrangementStrategy.spaced && spacing > 0) {
      for (int i = 0; i < widgets.length; i++) {
        spaced.add(widgets[i]);
        if (i < widgets.length - 1) spaced.add(SizedBox(width: spacing));
      }
    } else {
      spaced.addAll(widgets);
    }

    return Row(
      mainAxisSize: needsMaxSize ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: _mainAxis(strategy),
      children: spaced,
    );
  }

  MainAxisAlignment _mainAxis(ArrangementStrategy s) => switch (s) {
        ArrangementStrategy.spaced => MainAxisAlignment.start,
        ArrangementStrategy.spaceBetween => MainAxisAlignment.spaceBetween,
        ArrangementStrategy.spaceEvenly => MainAxisAlignment.spaceEvenly,
        ArrangementStrategy.spaceAround => MainAxisAlignment.spaceAround,
        ArrangementStrategy.start => MainAxisAlignment.start,
        ArrangementStrategy.center => MainAxisAlignment.center,
        ArrangementStrategy.end => MainAxisAlignment.end,
      };
}
