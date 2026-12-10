import XCTest
import CoreGraphics
@testable import CleverTapNativeDisplay

/// Pure-logic coverage for `resolveLayoutSizing(layout:parentSize:)`, the iOS
/// mirror of Android's `resolveSizingPlan` (`ApplySizingPlanTest.kt`).
///
/// Rule under test (parity with Android, and with the iOS root contract
/// `NativeDisplayRenderer.resolveRootHeightPx`): when `aspectRatio` is set, `> 0`,
/// and width/height are NOT both fixed (dp/px/sp), the node resolves its DRIVING
/// dimension against the parent — honoring `width` percent / `match_parent` — and
/// DERIVES the other dimension from the ratio, ignoring any explicit value on the
/// derived dimension. aspectRatio is skipped only when BOTH width AND height are
/// fixed simultaneously.
final class AspectRatioSizingTests: XCTestCase {

    private let parent = CGSize(width: 1000, height: 2000)
    private let eps: CGFloat = 0.01

    // 1. width% + height% + aspectRatio => width honored, height derived, height% IGNORED.
    func testDashboardPayloadHonorsWidthAndDerivesHeightIgnoringExplicitHeightPercent() {
        // {width:{69,%}, height:{38,%}, aspectRatio:1.3333}
        let layout = Layout(
            width: .percent(69),
            height: .percent(38),
            aspectRatio: 1.3333
        )
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        // width = parentWidth × 69% = 690 (NOT full parent width).
        XCTAssertEqual(r.width ?? -1, 690, accuracy: eps)
        // height = width / ratio = 690 / 1.3333 ≈ 517.51 — the 38% (760) is ignored.
        XCTAssertEqual(r.height ?? -1, 690 / 1.3333, accuracy: eps)
        XCTAssertNotEqual(r.height ?? -1, 760, accuracy: eps, "explicit height% must be ignored")
    }

    // 2. height-only + aspectRatio => height-driven, width derived.
    func testHeightOnlyWithAspectRatioIsHeightDrivenAndDerivesWidth() {
        let layout = Layout(
            width: nil,
            height: .percent(38),
            aspectRatio: 1.5
        )
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        // height = parentHeight × 38% = 760.
        XCTAssertEqual(r.height ?? -1, 760, accuracy: eps)
        // width = height × ratio = 760 × 1.5 = 1140.
        XCTAssertEqual(r.width ?? -1, 1140, accuracy: eps)
    }

    // 3. both-fixed dp width+height + aspectRatio => aspectRatio skipped, both honored.
    func testBothFixedDpDimensionsWithAspectRatioSkipsRatioAndHonorsBoth() {
        let layout = Layout(
            width: .dp(200),
            height: .dp(100),
            aspectRatio: 1.7778
        )
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        XCTAssertEqual(r.width ?? -1, 200, accuracy: eps)
        XCTAssertEqual(r.height ?? -1, 100, accuracy: eps, "both fixed dims honored; ratio skipped")
    }

    // 4. width% + aspectRatio with no explicit height => width honored, height derived.
    func testWidthPercentWithAspectRatioAndNoHeightHonorsWidthAndDerivesHeight() {
        let layout = Layout(
            width: .percent(69),
            height: nil,
            aspectRatio: 1.3333
        )
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        XCTAssertEqual(r.width ?? -1, 690, accuracy: eps)
        XCTAssertEqual(r.height ?? -1, 690 / 1.3333, accuracy: eps)
    }

    // --- Regression / edge guards (mirror Android) ---

    func testNoAspectRatioAppliesWidthAndHeightIndependently() {
        let layout = Layout(width: .percent(69), height: .percent(38))
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        XCTAssertEqual(r.width ?? -1, 690, accuracy: eps)
        XCTAssertEqual(r.height ?? -1, 760, accuracy: eps, "no ratio => height% honored")
    }

    func testNonPositiveAspectRatioIsInactive() {
        let layout = Layout(width: .percent(50), height: .percent(38), aspectRatio: 0)
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        XCTAssertEqual(r.width ?? -1, 500, accuracy: eps)
        XCTAssertEqual(r.height ?? -1, 760, accuracy: eps)
    }

    // Only ONE dimension fixed => aspectRatio stays active and width-driven.
    func testFixedWidthButPercentHeightWithAspectRatioStaysActiveAndWidthDriven() {
        let layout = Layout(
            width: .dp(200),
            height: .percent(38),
            aspectRatio: 1.3333
        )
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        // width honored (fixed 200), height derived from ratio, height% ignored.
        XCTAssertEqual(r.width ?? -1, 200, accuracy: eps)
        XCTAssertEqual(r.height ?? -1, 200 / 1.3333, accuracy: eps)
    }

    // match_parent width + aspectRatio => width drives from full parent width.
    func testMatchParentWidthWithAspectRatioDrivesFromParentWidth() {
        let layout = Layout(
            width: .matchParent,
            height: .percent(38),
            aspectRatio: 2.0
        )
        let r = resolveLayoutSizing(layout: layout, parentSize: parent)

        XCTAssertFalse(r.useAspectRatioModifier)
        // width = full parent width = 1000, height = 1000 / 2 = 500, height% ignored.
        XCTAssertEqual(r.width ?? -1, 1000, accuracy: eps)
        XCTAssertEqual(r.height ?? -1, 500, accuracy: eps)
    }
}
