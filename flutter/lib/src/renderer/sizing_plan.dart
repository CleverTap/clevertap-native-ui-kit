import 'package:flutter/foundation.dart';

import '../models/enums.dart';
import '../models/layout.dart';

/// Decision record describing how a node should be sized, derived purely from
/// its [Layout]. Extracted as a plain value type so the sizing rule can be
/// unit-tested in isolation and shared by every renderer path (the element
/// wrapper in `NativeDisplayRenderer`, and the percent handling inside the
/// VERTICAL / HORIZONTAL / BOX containers).
///
/// Mirrors Android's `resolveSizingPlan` / `SizingPlan`
/// (`ModifierExtensions.kt`) so Flutter sizes a node identically.
///
/// * [aspectRatioActive] — aspectRatio is present, `> 0`, and width/height are
///   NOT both fixed (dp/sp/px). When active, the driving dimension is applied and
///   the other is derived from the ratio.
/// * [ratio] — the aspect ratio to apply (non-null iff [aspectRatioActive]).
/// * [heightDriven] — the rare height-only + aspectRatio case
///   (`width == null && height != null`): height is the driver and the ratio
///   derives the width. When false and [aspectRatioActive], width is the driver
///   and the ratio derives the height.
/// * [applyWidth] — whether the width dimension should be applied.
/// * [applyHeight] — whether the height dimension should be applied.
@immutable
class SizingPlan {
  final bool aspectRatioActive;
  final double? ratio;
  final bool heightDriven;
  final bool applyWidth;
  final bool applyHeight;

  const SizingPlan({
    required this.aspectRatioActive,
    required this.ratio,
    required this.heightDriven,
    required this.applyWidth,
    required this.applyHeight,
  });

  /// Legacy plan: both dimensions applied independently, no ratio.
  static const independent = SizingPlan(
    aspectRatioActive: false,
    ratio: null,
    heightDriven: false,
    applyWidth: true,
    applyHeight: true,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SizingPlan &&
          other.aspectRatioActive == aspectRatioActive &&
          other.ratio == ratio &&
          other.heightDriven == heightDriven &&
          other.applyWidth == applyWidth &&
          other.applyHeight == applyHeight;

  @override
  int get hashCode =>
      Object.hash(aspectRatioActive, ratio, heightDriven, applyWidth, applyHeight);

  @override
  String toString() => 'SizingPlan(aspectRatioActive: $aspectRatioActive, '
      'ratio: $ratio, heightDriven: $heightDriven, '
      'applyWidth: $applyWidth, applyHeight: $applyHeight)';
}

bool _isFixed(Dimension? dim) =>
    dim != null &&
    dim.special == null &&
    (dim.unit == DimensionUnit.dp ||
        dim.unit == DimensionUnit.sp ||
        dim.unit == DimensionUnit.px);

/// Resolve the [SizingPlan] for a [Layout], without touching any widget state.
///
/// Rule (mirrors the SDK root contract — root height already derives as
/// `width / aspectRatio`): when `aspectRatio` is set AND width/height are NOT
/// both fixed (dp/sp/px), the node resolves its **width** against the parent
/// (honoring `width` percent / `match_parent`) and **derives height from the
/// ratio** (`height = resolvedWidth / aspectRatio`), ignoring any explicit
/// `height` percent. The rare height-only + aspectRatio case inverts: the
/// height is resolved and the width is derived.
///
/// aspectRatio is skipped only when BOTH width AND height are fixed (dp/sp/px)
/// simultaneously — then both dimensions are honored as-is.
SizingPlan resolveSizingPlan(Layout? layout) {
  if (layout == null) return SizingPlan.independent;

  final ar = layout.aspectRatio;
  final bothFixed = _isFixed(layout.width) && _isFixed(layout.height);
  final aspectRatioActive = ar != null && ar > 0 && !bothFixed;

  if (!aspectRatioActive) return SizingPlan.independent;

  // The rare height-only + aspectRatio case drives width from the ratio.
  final heightDriven = layout.width == null && layout.height != null;
  return SizingPlan(
    aspectRatioActive: true,
    ratio: ar,
    heightDriven: heightDriven,
    // Width-driven: apply width, derive height (skip height).
    // Height-driven: apply height, derive width (skip width).
    applyWidth: !heightDriven,
    applyHeight: heightDriven,
  );
}
