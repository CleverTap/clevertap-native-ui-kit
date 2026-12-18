import XCTest
@testable import CleverTapNativeDisplay

/// FR8 (SDK-6457) — per-slide gallery impressions.
///
/// Covers the pure, platform-independent pieces of the feature:
///  - `ViewedSlidesTracker` dedupe + per-unit re-entry (leave/re-enter re-fires;
///    swiping back to a seen slide does not).
///  - `ActionAttributionExtras.slideViewed(action:elementId:index:)` — the per-slide
///    view attribution, built the SAME way element clicks are: spread the settled
///    slide's action metadata (BE-injected `wzrk_*`), else fall back to
///    `wzrk_element_id` (slide id) + `wzrk_index` (0-based index). The ND version
///    stamp is added later by `sanitize(_:)` at the bridge, not by this builder.
///  - `NativeDisplayBridge.pushSlideViewedEvent` routing the slide attribution
///    through the dedicated element-VIEW Core selector
///    `recordDisplayUnitElementViewedEventForID:additionalProperties:` (iOS Core
///    7.9.0+), stamping the ND version via `sanitize`, and no-op null-safety /
///    legacy-Core-SDK safety (no double-counting fallback).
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

    // MARK: - Extras building: FALLBACK (slide has no action)

    func testSlideViewedExtras_fallbackCarriesElementIdAndIndex() {
        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_a", index: 3)

        XCTAssertEqual(extras[ActionAttributionExtras.keyWzrkElementId] as? String, "slide_a")
        XCTAssertEqual(extras[ActionAttributionExtras.keyWzrkIndex] as? Int, 3)
    }

    func testSlideViewedExtras_fallbackUsesExactWzrkKeyNames() {
        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_a", index: 0)

        XCTAssertEqual(ActionAttributionExtras.keyWzrkElementId, "wzrk_element_id")
        XCTAssertEqual(ActionAttributionExtras.keyWzrkIndex, "wzrk_index")
        XCTAssertNotNil(extras["wzrk_element_id"])
        XCTAssertNotNil(extras["wzrk_index"])
    }

    func testSlideViewedExtras_fallbackIndexZeroIsPresentAndAnInt() {
        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_zero", index: 0)
        // 0 must be an explicit Int (not dropped, not stringified).
        XCTAssertEqual(extras[ActionAttributionExtras.keyWzrkIndex] as? Int, 0)
        XCTAssertNil(extras[ActionAttributionExtras.keyWzrkIndex] as? String)
    }

    func testSlideViewedExtras_builderDoesNotStampVersion() {
        // The version stamp is layered on at the bridge by `sanitize(_:)` (mirrors
        // the clicked-event path where `from(action:)` carries no stamp).
        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_a", index: 1)
        XCTAssertNil(extras[ActionAttributionExtras.keyNDLibVersionName])
        XCTAssertNil(extras[ActionAttributionExtras.keyNDLibVersionCode])
    }

    func testSlideViewedExtras_fallbackHasExactlyElementIdAndIndex() {
        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_a", index: 2)
        XCTAssertEqual(Set(extras.keys), ["wzrk_element_id", "wzrk_index"])
    }

    // MARK: - Extras building: METADATA-PRESENT (slide has a BE-attributed action)

    func testSlideViewedExtras_spreadsOnlyActionMetadata() {
        // The BE injects wzrk_* attribution into the action's metadata — an IMPRESSION
        // carries ONLY that metadata verbatim, NOT the click-specific `action_*` keys.
        let action = Action.openUrl(.init(
            url: "https://example.com/promo",
            metadata: [
                "wzrk_element_id": "be_slide_id",
                "wzrk_act": "promo",
                "wzrk_data": "payload",
                "wzrk_c2a": "buy_now"
            ]
        ))
        let extras = ActionAttributionExtras.slideViewed(action: action, elementId: "node_slide_id", index: 5)

        // BE-injected wzrk_element_id WINS over the slide node id (server attribution).
        XCTAssertEqual(extras["wzrk_element_id"] as? String, "be_slide_id")
        XCTAssertEqual(extras["wzrk_act"] as? String, "promo")
        XCTAssertEqual(extras["wzrk_data"] as? String, "payload")
        XCTAssertEqual(extras["wzrk_c2a"] as? String, "buy_now")
        // wzrk_index is gap-filled from the settled index (action metadata carries none).
        XCTAssertEqual(extras["wzrk_index"] as? Int, 5)

        // CLICK-specific keys must NEVER appear on an impression payload.
        assertNoActionStarKeys(extras)
        XCTAssertNil(extras["action_type"])
        XCTAssertNil(extras["action_url"])
        XCTAssertNil(extras["action_open_in_browser"])
        XCTAssertNil(extras["action_key"])
        XCTAssertNil(extras["action_value"])
    }

    func testSlideViewedExtras_customActionSpreadsOnlyMetadataNoActionKeys() {
        // A custom action's `action_key` / spread value entries must NOT ride the
        // impression — only its BE `wzrk_*` metadata does.
        let action = Action.custom(.init(
            key: "kv",
            value: AnyCodable(["cta": "shop"]),
            metadata: ["wzrk_element_id": "be_custom", "wzrk_index": "2"]
        ))
        let extras = ActionAttributionExtras.slideViewed(action: action, elementId: "node_slide", index: 7)

        // Metadata spread verbatim; BE wzrk_index wins over the settled index.
        XCTAssertEqual(extras["wzrk_element_id"] as? String, "be_custom")
        XCTAssertEqual(extras["wzrk_index"] as? String, "2")
        // No action_* keys, no spread value entry ("cta"), no action_key discriminator.
        assertNoActionStarKeys(extras)
        XCTAssertNil(extras["action_key"])
        XCTAssertNil(extras["cta"])
        XCTAssertEqual(Set(extras.keys), ["wzrk_element_id", "wzrk_index"])
    }

    func testSlideViewedExtras_actionWithoutAttributionFallsBackAndDropsActionKeys() {
        // An action that carries no metadata: fall back to exactly the slide id +
        // settled index, with NO click-specific `action_*` keys.
        let action = Action.openUrl(.init(url: "https://example.com", metadata: nil))
        let extras = ActionAttributionExtras.slideViewed(action: action, elementId: "node_slide", index: 1)

        XCTAssertEqual(extras["wzrk_element_id"] as? String, "node_slide")
        XCTAssertEqual(extras["wzrk_index"] as? Int, 1)
        assertNoActionStarKeys(extras)
        XCTAssertEqual(Set(extras.keys), ["wzrk_element_id", "wzrk_index"])
    }

    /// Asserts the impression payload carries no CLICK-specific `action_*` key.
    private func assertNoActionStarKeys(_ extras: [String: Any],
                                        file: StaticString = #filePath,
                                        line: UInt = #line) {
        let offenders = extras.keys.filter { $0.hasPrefix("action_") }
        XCTAssertTrue(offenders.isEmpty,
                      "impression payload must not contain action_* keys, found: \(offenders)",
                      file: file, line: line)
    }

    // MARK: - Bridge routing through the element-VIEW selector

    func testPushSlideViewedEvent_routesSlideAttributionThroughElementViewed() {
        let bridge = NativeDisplayBridge.shared
        let mockCt = MockSlideCleverTap()
        bridge.cleverTapInstance = mockCt
        defer { bridge.cleverTapInstance = nil }

        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_a", index: 2)
        let sent = bridge.pushSlideViewedEvent(unitId: "unit_slide_1", extras: extras)

        XCTAssertTrue(sent)
        XCTAssertEqual(mockCt.elementViewed.count, 1)
        // The unit-level viewed selector must NOT be used for a per-slide event.
        XCTAssertTrue(mockCt.unitViewedWithExtras.isEmpty)
        let (unitId, props) = mockCt.elementViewed[0]
        XCTAssertEqual(unitId, "unit_slide_1")
        XCTAssertEqual(props["wzrk_element_id"] as? String, "slide_a")
        XCTAssertEqual(props["wzrk_index"] as? Int, 2)
        // The ND version stamp is layered on by `sanitize` at the bridge.
        XCTAssertEqual(props["nd_lib_v_name"] as? String, NativeDisplaySDKVersion.name)
        XCTAssertEqual(props["nd_lib_v_code"] as? Int, NativeDisplaySDKVersion.code)
    }

    func testPushSlideViewedEvent_carriesBEMetadataThroughBridge() {
        let bridge = NativeDisplayBridge.shared
        let mockCt = MockSlideCleverTap()
        bridge.cleverTapInstance = mockCt
        defer { bridge.cleverTapInstance = nil }

        let action = Action.openUrl(.init(
            url: "https://example.com",
            metadata: ["wzrk_element_id": "be_slide", "wzrk_c2a": "cta"]
        ))
        let extras = ActionAttributionExtras.slideViewed(action: action, elementId: "node_slide", index: 4)
        let sent = bridge.pushSlideViewedEvent(unitId: "unit_meta", extras: extras)

        XCTAssertTrue(sent)
        XCTAssertEqual(mockCt.elementViewed.count, 1)
        let (_, props) = mockCt.elementViewed[0]
        XCTAssertEqual(props["wzrk_element_id"] as? String, "be_slide")
        XCTAssertEqual(props["wzrk_c2a"] as? String, "cta")
        XCTAssertEqual(props["wzrk_index"] as? Int, 4)
    }

    func testPushSlideViewedEvent_noInstanceIsNoOp() {
        let bridge = NativeDisplayBridge.shared
        bridge.cleverTapInstance = nil
        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_a", index: 0)
        XCTAssertFalse(bridge.pushSlideViewedEvent(unitId: "unit_x", extras: extras))
    }

    func testPushSlideViewedEvent_legacyCoreSdkIsNoOp() {
        // A Core SDK that does NOT expose the element-viewed selector (< 7.9.0) must
        // NOT be invoked for a per-slide event (firing the unit-level viewed would
        // double-count the unit impression and carry no slide attribution).
        let bridge = NativeDisplayBridge.shared
        let legacyCt = LegacySlideCleverTap()
        bridge.cleverTapInstance = legacyCt
        defer { bridge.cleverTapInstance = nil }

        let extras = ActionAttributionExtras.slideViewed(action: nil, elementId: "slide_a", index: 1)
        let sent = bridge.pushSlideViewedEvent(unitId: "unit_legacy", extras: extras)

        XCTAssertFalse(sent)
        XCTAssertTrue(legacyCt.legacyViewedUnitIds.isEmpty)
    }
}

// MARK: - Test doubles

/// Mock Core SDK exposing the dedicated element-VIEW selector (iOS Core 7.9.0+).
/// Also exposes the unit-level viewed-with-extras selector so a test can assert
/// the per-slide path routes through element-viewed, NOT the unit-level one.
@objc private final class MockSlideCleverTap: NSObject {
    var elementViewed: [(String, [String: Any])] = []
    var unitViewedWithExtras: [(String, [String: Any])] = []

    @objc(recordDisplayUnitElementViewedEventForID:additionalProperties:)
    func recordDisplayUnitElementViewedEventForID(_ unitId: String, additionalProperties props: NSDictionary) {
        elementViewed.append((unitId, props as? [String: Any] ?? [:]))
    }

    @objc(recordDisplayUnitViewedEventForID:additionalProperties:)
    func recordDisplayUnitViewedEventForID(_ unitId: String, additionalProperties props: NSDictionary) {
        unitViewedWithExtras.append((unitId, props as? [String: Any] ?? [:]))
    }
}

/// Mock Core SDK exposing ONLY the legacy unit-level viewed selector (< 7.9.0).
/// It does NOT respond to the element-viewed selector, so per-slide views no-op.
@objc private final class LegacySlideCleverTap: NSObject {
    var legacyViewedUnitIds: [String] = []

    @objc func recordDisplayUnitViewedEventForID(_ unitId: String) {
        legacyViewedUnitIds.append(unitId)
    }
}
