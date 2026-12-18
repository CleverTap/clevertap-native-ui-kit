import XCTest
@testable import CleverTapNativeDisplay

/// FR8 (SDK-6457) — per-slide gallery impressions.
///
/// Covers the pure, platform-independent pieces of the feature:
///  - `ViewedSlidesTracker` dedupe + per-unit re-entry (leave/re-enter re-fires;
///    swiping back to a seen slide does not).
///  - `ActionAttributionExtras.slideViewed` — the exact keys/values carried on the
///    per-slide `Notification Viewed` (`wzrk_element_id`, `wzrk_index` + version stamp).
///  - `NativeDisplayBridge.pushSlideViewedEvent` routing the slide attribution
///    through the viewed-with-extras Core selector, and no-op null-safety.
final class SlidePerImpressionTests: XCTestCase {

    override func setUp() {
        super.setUp()
        ViewedSlidesTracker.clear()
    }

    override func tearDown() {
        ViewedSlidesTracker.clear()
        super.tearDown()
    }

    // MARK: - ViewedSlidesTracker: dedupe

    func testMarkViewedIfNew_firstTimePerSlideReturnsTrue() {
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 1))
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 2))
    }

    func testMarkViewedIfNew_repeatSameSlideReturnsFalse() {
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        // Swiping back to an already-seen slide must NOT re-fire.
        XCTAssertFalse(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        XCTAssertFalse(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
    }

    func testMarkViewedIfNew_isScopedPerUnit() {
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        // Same index, different unit — independent dedupe key.
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u2", index: 0))
    }

    // MARK: - ViewedSlidesTracker: per-unit re-entry

    func testRemove_allowsReentryToRefire() {
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 1))
        XCTAssertFalse(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))

        // Unit leaves the hierarchy.
        ViewedSlidesTracker.remove(unitId: "u1")

        // Re-entry re-fires every slide impression.
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 1))
    }

    func testRemove_onlyAffectsTargetUnit() {
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u2", index: 0))

        ViewedSlidesTracker.remove(unitId: "u1")

        // u1 cleared -> re-fires; u2 untouched -> still deduped.
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        XCTAssertFalse(ViewedSlidesTracker.markViewedIfNew(unitId: "u2", index: 0))
    }

    func testRemove_prefixMatchDoesNotLeakAcrossSimilarUnitIds() {
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u1", index: 0))
        XCTAssertTrue(ViewedSlidesTracker.markViewedIfNew(unitId: "u10", index: 0))

        // Removing "u1" must not also clear "u10" (the "#" delimiter anchors it).
        ViewedSlidesTracker.remove(unitId: "u1")

        XCTAssertTrue(ViewedSlidesTracker.contains(unitId: "u10", index: 0))
        XCTAssertFalse(ViewedSlidesTracker.contains(unitId: "u1", index: 0))
    }

    // MARK: - Extras dictionary keys/values

    func testSlideViewedExtras_carriesElementIdAndIndex() {
        let extras = ActionAttributionExtras.slideViewed(elementId: "slide_a", index: 3)

        XCTAssertEqual(extras[ActionAttributionExtras.keyWzrkElementId] as? String, "slide_a")
        XCTAssertEqual(extras[ActionAttributionExtras.keyWzrkIndex] as? Int, 3)
    }

    func testSlideViewedExtras_usesExactWzrkKeyNames() {
        let extras = ActionAttributionExtras.slideViewed(elementId: "slide_a", index: 0)

        XCTAssertEqual(ActionAttributionExtras.keyWzrkElementId, "wzrk_element_id")
        XCTAssertEqual(ActionAttributionExtras.keyWzrkIndex, "wzrk_index")
        XCTAssertNotNil(extras["wzrk_element_id"])
        XCTAssertNotNil(extras["wzrk_index"])
    }

    func testSlideViewedExtras_indexZeroIsPresentAndAnInt() {
        let extras = ActionAttributionExtras.slideViewed(elementId: "slide_zero", index: 0)
        // 0 must be an explicit Int (not dropped, not stringified).
        XCTAssertEqual(extras[ActionAttributionExtras.keyWzrkIndex] as? Int, 0)
        XCTAssertNil(extras[ActionAttributionExtras.keyWzrkIndex] as? String)
    }

    func testSlideViewedExtras_includesNDVersionStamp() {
        let extras = ActionAttributionExtras.slideViewed(elementId: "slide_a", index: 1)

        XCTAssertEqual(extras[ActionAttributionExtras.keyNDLibVersionName] as? String, NativeDisplaySDKVersion.name)
        XCTAssertEqual(extras[ActionAttributionExtras.keyNDLibVersionCode] as? Int, NativeDisplaySDKVersion.code)
    }

    func testSlideViewedExtras_hasExactlyTheFourExpectedKeys() {
        let extras = ActionAttributionExtras.slideViewed(elementId: "slide_a", index: 2)
        XCTAssertEqual(
            Set(extras.keys),
            ["wzrk_element_id", "wzrk_index", "nd_lib_v_name", "nd_lib_v_code"]
        )
    }

    // MARK: - Bridge routing through the viewed-with-extras selector

    func testPushSlideViewedEvent_routesSlideAttributionThroughViewedWithExtras() {
        let bridge = NativeDisplayBridge.shared
        let mockCt = MockSlideCleverTap()
        bridge.cleverTapInstance = mockCt
        defer { bridge.cleverTapInstance = nil }

        let sent = bridge.pushSlideViewedEvent(unitId: "unit_slide_1", elementId: "slide_a", index: 2)

        XCTAssertTrue(sent)
        XCTAssertEqual(mockCt.viewedWithExtras.count, 1)
        let (unitId, props) = mockCt.viewedWithExtras[0]
        XCTAssertEqual(unitId, "unit_slide_1")
        XCTAssertEqual(props["wzrk_element_id"] as? String, "slide_a")
        XCTAssertEqual(props["wzrk_index"] as? Int, 2)
        XCTAssertEqual(props["nd_lib_v_name"] as? String, NativeDisplaySDKVersion.name)
    }

    func testPushSlideViewedEvent_noInstanceIsNoOp() {
        let bridge = NativeDisplayBridge.shared
        bridge.cleverTapInstance = nil
        XCTAssertFalse(bridge.pushSlideViewedEvent(unitId: "unit_x", elementId: "slide_a", index: 0))
    }

    func testPushSlideViewedEvent_legacyCoreSdkIsNoOp() {
        // A Core SDK that only exposes the legacy unit-level viewed selector must
        // NOT be invoked for a per-slide event (it would double-count the unit
        // impression and carry no slide attribution).
        let bridge = NativeDisplayBridge.shared
        let legacyCt = LegacySlideCleverTap()
        bridge.cleverTapInstance = legacyCt
        defer { bridge.cleverTapInstance = nil }

        let sent = bridge.pushSlideViewedEvent(unitId: "unit_legacy", elementId: "slide_a", index: 1)

        XCTAssertFalse(sent)
        XCTAssertTrue(legacyCt.legacyViewedUnitIds.isEmpty)
    }
}

// MARK: - Test doubles

/// Mock Core SDK exposing the viewed-with-extras selector (new Core SDK).
@objc private final class MockSlideCleverTap: NSObject {
    var viewedWithExtras: [(String, [String: Any])] = []

    @objc(recordDisplayUnitViewedEventForID:additionalProperties:)
    func recordDisplayUnitViewedEventForID(_ unitId: String, additionalProperties props: NSDictionary) {
        viewedWithExtras.append((unitId, props as? [String: Any] ?? [:]))
    }
}

/// Mock Core SDK exposing ONLY the legacy unit-level viewed selector (old Core SDK).
@objc private final class LegacySlideCleverTap: NSObject {
    var legacyViewedUnitIds: [String] = []

    @objc func recordDisplayUnitViewedEventForID(_ unitId: String) {
        legacyViewedUnitIds.append(unitId)
    }
}
