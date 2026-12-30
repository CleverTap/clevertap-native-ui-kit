import 'package:clevertap_native_display/src/models/enums.dart';
import 'package:clevertap_native_display/src/models/layout.dart';
import 'package:clevertap_native_display/src/renderer/sizing_plan.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pure-logic coverage for [resolveSizingPlan] — the decision that drives how a
/// node maps to AspectRatio / FractionallySizedBox / SizedBox across the
/// renderer and container sizing paths.
///
/// Mirrors Android's `ApplySizingPlanTest` (parity): when `aspectRatio` is set
/// AND width/height are NOT both fixed (dp/px), the node resolves its **width**
/// against the parent and **derives height from the ratio**, ignoring any
/// explicit `height` percent. aspectRatio is skipped only when BOTH width AND
/// height are fixed dp/px simultaneously.
void main() {
  Dimension pct(double v) => Dimension(value: v, unit: DimensionUnit.percent);
  Dimension dp(double v) => Dimension(value: v, unit: DimensionUnit.dp);
  Dimension sp(double v) => Dimension(value: v, unit: DimensionUnit.sp);

  group('resolveSizingPlan', () {
    // 1. width% + height% + aspectRatio => width honored, height derived, height% ignored.
    test('dashboard payload honors width and derives height, ignoring height%',
        () {
      // {width:{69,%}, height:{38,%}, aspectRatio:1.3333}
      final plan = resolveSizingPlan(
        Layout(width: pct(69), height: pct(38), aspectRatio: 1.3333),
      );

      expect(plan.aspectRatioActive, isTrue, reason: 'aspectRatio must be active');
      expect(plan.heightDriven, isFalse, reason: 'width-driven');
      expect(plan.ratio, 1.3333);
      expect(plan.applyWidth, isTrue, reason: 'width applied');
      expect(plan.applyHeight, isFalse, reason: 'explicit height% ignored');
    });

    // 2. height-only + aspectRatio => height-driven, width derived.
    test('height only with aspectRatio is height-driven and derives width', () {
      final plan = resolveSizingPlan(
        Layout(width: null, height: pct(38), aspectRatio: 1.5),
      );

      expect(plan.aspectRatioActive, isTrue);
      expect(plan.heightDriven, isTrue);
      expect(plan.ratio, 1.5);
      expect(plan.applyHeight, isTrue, reason: 'height applied');
      expect(plan.applyWidth, isFalse, reason: 'width derived from ratio');
    });

    // 3. both-fixed dp width+height + aspectRatio => aspectRatio skipped, both honored.
    test('both fixed dp dimensions with aspectRatio skips ratio, honors both',
        () {
      final plan = resolveSizingPlan(
        Layout(width: dp(200), height: dp(100), aspectRatio: 1.7778),
      );

      expect(plan.aspectRatioActive, isFalse,
          reason: 'aspectRatio skipped when both dims fixed');
      expect(plan.ratio, isNull);
      expect(plan.heightDriven, isFalse);
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isTrue);
    });

    // 4. width% + aspectRatio with no explicit height => width honored, height derived.
    test('width% + aspectRatio with no height honors width and derives height',
        () {
      final plan = resolveSizingPlan(
        Layout(width: pct(69), height: null, aspectRatio: 1.3333),
      );

      expect(plan.aspectRatioActive, isTrue);
      expect(plan.heightDriven, isFalse, reason: 'width-driven');
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isFalse, reason: 'height derived, not applied');
    });

    // R8: sp must count as a fixed unit (like dp/px). Previously `_isFixed`
    // skipped sp while the renderer's fixed-size path treated sp as fixed, so a
    // both-sp + aspectRatio node fell into the aspectRatio branch AND then the
    // driving sp size was never applied — dropping both sizes.
    test('both fixed sp dimensions with aspectRatio skips ratio, honors both', () {
      final plan = resolveSizingPlan(
        Layout(width: sp(100), height: sp(50), aspectRatio: 2),
      );

      expect(plan.aspectRatioActive, isFalse,
          reason: 'sp counts as fixed → both fixed → aspectRatio skipped');
      expect(plan.ratio, isNull);
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isTrue);
    });

    test('single sp dim + aspectRatio stays active (width-driven)', () {
      final plan = resolveSizingPlan(Layout(width: sp(100), aspectRatio: 2));
      expect(plan.aspectRatioActive, isTrue,
          reason: 'one fixed dim does not disable aspectRatio');
      expect(plan.heightDriven, isFalse);
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isFalse);
    });

    // --- Regression / edge guards ---

    test('no aspectRatio applies width and height independently', () {
      final plan = resolveSizingPlan(Layout(width: pct(69), height: pct(38)));
      expect(plan.aspectRatioActive, isFalse);
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isTrue);
    });

    test('non-positive aspectRatio is inactive', () {
      final plan = resolveSizingPlan(Layout(width: pct(50), aspectRatio: 0));
      expect(plan.aspectRatioActive, isFalse);
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isTrue);
    });

    test('one fixed dim + percent dim with aspectRatio stays active, width-driven',
        () {
      // Only ONE dimension is fixed, so aspectRatio is NOT skipped.
      final plan = resolveSizingPlan(
        Layout(width: dp(200), height: pct(38), aspectRatio: 1.3333),
      );

      expect(plan.aspectRatioActive, isTrue,
          reason: 'one fixed dim does not disable aspectRatio');
      expect(plan.heightDriven, isFalse, reason: 'width present => width-driven');
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isFalse);
    });

    test('null layout is independent (both applied)', () {
      final plan = resolveSizingPlan(null);
      expect(plan.aspectRatioActive, isFalse);
      expect(plan.applyWidth, isTrue);
      expect(plan.applyHeight, isTrue);
    });
  });
}
