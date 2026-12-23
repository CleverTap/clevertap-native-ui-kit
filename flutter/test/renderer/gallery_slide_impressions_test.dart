import 'dart:async';

import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_native_display/src/internal/viewed_slides_tracker.dart';
import 'package:clevertap_native_display/src/renderer/containers/gallery_renderer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widget tests for per-slide gallery impressions (FR8). A slide fires a
/// `Notification Viewed` carrying `wzrk_index` the first time it settles as the
/// current slide; dedup is per `(unitId, index)` per impression and resets on
/// re-entry. Parity with Android's `TrackSlideImpressions` + `ViewedSlidesTracker`.
void main() {
  const evaluator = VariableEvaluator({});

  setUp(ViewedSlidesTracker.resetForTesting);
  tearDown(ViewedSlidesTracker.resetForTesting);

  NativeDisplayElement slide(String id, {double? widthPct, Map<String, dynamic>? onClick}) {
    return NativeDisplayElement(
      id: id,
      elementType: ElementType.text,
      bindings: {'text': id},
      layout: Layout(
        width: widthPct == null
            ? null
            : Dimension(value: widthPct, unit: DimensionUnit.percent),
      ),
      actions: onClick == null
          ? null
          : {ActionTriggers.onClick: NDAction.fromJson(onClick)},
    );
  }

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

  // Captured per-slide impression event.
  final impressions = <(String unitId, String elementId, int index, Map<String, Object?> extras)>[];

  Widget host(
    Widget gallery, {
    String? unitId = 'unit-1',
    bool wireCallback = true,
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
          onSlideViewed: wireCallback
              ? (u, e, i, x) => impressions.add((u, e, i, x))
              : null,
          child: Center(child: SizedBox(width: w, height: h, child: gallery)),
        ),
      );

  setUp(impressions.clear);

  group('free_flow per-slide impressions', () {
    List<NativeDisplayNode> fiveSlides() =>
        [for (final id in ['a', 'b', 'c', 'd', 'e']) slide(id, widthPct: 40)];

    testWidgets('fires the first slide on initial display with id + index + stamp',
        (tester) async {
      final node = gallery(
        children: fiveSlides(),
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump(); // run the initial-impression post-frame callback

      expect(impressions.length, 1);
      final (unitId, elementId, index, extras) = impressions.single;
      expect(unitId, 'unit-1');
      expect(elementId, 'a');
      expect(index, 0);
      // slideViewedExtras basics + version stamp (sanitize).
      expect(extras['wzrk_element_id'], 'a');
      expect(extras['wzrk_index'], 0);
      expect(extras.containsKey('nd_lib_v_name'), isTrue);
      // No click mechanics on an impression.
      expect(extras.keys.any((k) => k.startsWith('action_')), isFalse);
    });

    testWidgets('settling on a new slide fires it; swiping back does NOT re-fire',
        (tester) async {
      final node = gallery(
        children: fiveSlides(),
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();
      expect(impressions.map((e) => e.$3).toList(), [0]);

      // Settle on slide 1 (leading edge at 120 for 40%×300 slides).
      final pos = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      unawaited(pos.animateTo(120,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();
      expect(impressions.map((e) => e.$3).toList(), [0, 1]);

      // Settle on slide 2.
      unawaited(pos.animateTo(240,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();
      expect(impressions.map((e) => e.$3).toList(), [0, 1, 2]);

      // Swipe back to slide 1, then slide 0 — already seen, no re-fire.
      unawaited(pos.animateTo(120,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();
      unawaited(pos.animateTo(0,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();
      expect(impressions.map((e) => e.$3).toList(), [0, 1, 2]);
    });

    testWidgets(
        'settling at the physical end impresses the whole tail group '
        '(2nd-last slide not skipped)', (tester) async {
      // 5 slides × 40%×300 = 120px each, spacing 0 → content 600, viewport 300,
      // maxScrollExtent 300. Slides 3 (start 360) and 4 (start 480) can never
      // reach the viewport start, so leading-edge detection alone would credit
      // only the last slide at the end and skip slide 3 — the reported FR8 gap.
      final node = gallery(
        children: fiveSlides(),
        config: const {'mode': 'free_flow', 'spacing': 0},
      );
      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();
      expect(impressions.map((e) => e.$3).toList(), [0]);

      final pos = tester.state<ScrollableState>(find.byType(Scrollable)).position;

      // Settle on the last slide that can still lead (slide 2 @ offset 240).
      unawaited(pos.animateTo(240,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();
      expect(impressions.map((e) => e.$3).toList(), [0, 2]);

      // Autoscroll's next step clamps to the physical end — slide 3 AND slide 4
      // are both on screen and must both fire (slide 2 is deduped).
      unawaited(pos.animateTo(pos.maxScrollExtent,
          duration: const Duration(milliseconds: 50), curve: Curves.linear));
      await tester.pumpAndSettle();
      expect(impressions.map((e) => e.$3).toList(), [0, 2, 3, 4]);
    });

    testWidgets('re-entry (unmount then remount) re-fires a fresh impression',
        (tester) async {
      Widget view() => host(GalleryRenderer(
            node: gallery(
              children: fiveSlides(),
              config: const {'mode': 'free_flow', 'spacing': 0},
            ),
            style: Style.empty,
            evaluator: evaluator,
          ));

      await tester.pumpWidget(view());
      await tester.pump();
      expect(impressions.map((e) => e.$3).toList(), [0]);

      // Unmount → the gallery's dispose clears the unit's slide keys.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // Remount → slide 0 counts as a fresh impression.
      await tester.pumpWidget(view());
      await tester.pump();
      expect(impressions.map((e) => e.$3).toList(), [0, 0]);
    });

    testWidgets(
        'a slide whose button has an onClick action still fires an identity-only '
        'view — no click metadata on a Notification Viewed (FL-2)', (tester) async {
      final node = gallery(
        children: [
          slide('a', widthPct: 40, onClick: const {
            'type': 'open_url',
            'url': 'https://example.com',
            'metadata': {'wzrk_c2a': 'Shop', 'wzrk_act': 'open'},
          }),
          slide('b', widthPct: 40),
        ],
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      final extras = impressions.single.$4;
      // The action's metadata (open_url + wzrk_act/wzrk_c2a) belongs on the
      // Notification Clicked event when the button is tapped — NEVER on a view.
      expect(extras.containsKey('wzrk_act'), isFalse);
      expect(extras.containsKey('wzrk_c2a'), isFalse);
      expect(extras.keys.any((k) => k.startsWith('action_')), isFalse);
      // View carries only the slide identity (+ version stamp added by sanitize).
      expect(extras['wzrk_element_id'], 'a');
      expect(extras['wzrk_index'], 0);
      expect(extras['wzrk_index'], isA<int>());
    });

    testWidgets('no unitId → no per-slide impression fires', (tester) async {
      final node = gallery(
        children: fiveSlides(),
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(
        GalleryRenderer(node: node, style: Style.empty, evaluator: evaluator),
        unitId: null,
      ));
      await tester.pump();

      expect(impressions, isEmpty);
    });

    testWidgets('no wired callback → nothing fires and tracker stays unmarked',
        (tester) async {
      final node = gallery(
        children: fiveSlides(),
        config: const {'mode': 'free_flow', 'spacing': 0},
      );

      await tester.pumpWidget(host(
        GalleryRenderer(node: node, style: Style.empty, evaluator: evaluator),
        wireCallback: false,
      ));
      await tester.pump();

      expect(impressions, isEmpty);
      // The slide was never marked, so a later wired render still fires it.
      expect(ViewedSlidesTracker.markViewedIfNew('unit-1', 0), isTrue);
    });
  });

  group('snapping per-slide impressions', () {
    testWidgets('fires the first page on initial display', (tester) async {
      final node = gallery(
        children: [slide('a'), slide('b'), slide('c')],
        config: const {'mode': 'snapping', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();

      expect(impressions.map((e) => e.$3).toList(), [0]);
      expect(impressions.single.$2, 'a');
    });

    testWidgets('settling on the next page fires it; back does not re-fire',
        (tester) async {
      final node = gallery(
        children: [slide('a'), slide('b'), slide('c')],
        config: const {'mode': 'snapping', 'spacing': 0},
      );

      await tester.pumpWidget(host(GalleryRenderer(
        node: node,
        style: Style.empty,
        evaluator: evaluator,
      )));
      await tester.pump();
      expect(impressions.map((e) => e.$3).toList(), [0]);

      // Drag to the next page and let it settle.
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(impressions.map((e) => e.$3).toList(), [0, 1]);

      // Drag back to the first page — already seen, no re-fire.
      await tester.drag(find.byType(PageView), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(impressions.map((e) => e.$3).toList(), [0, 1]);
    });
  });
}
