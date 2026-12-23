import XCTest
@testable import CleverTapNativeDisplay

/// Verifies that invalid/unknown animation enum values coming from the backend
/// (e.g. `animation.type: "instant"`) decode leniently to the safe default
/// instead of throwing and failing the whole config decode.
///
/// Parity with Android: an unknown animation value must never break the payload.
final class AnimationLenientDecodingTests: XCTestCase {

    private func decodeAnimation(_ json: String) throws -> Animation {
        let data = Data(json.utf8)
        return try JSONDecoder().decode(Animation.self, from: data)
    }

    // MARK: - AnimationType

    func testUnknownAnimationTypeFallsBackToNone() throws {
        // "instant" is the exact bad value the backend is sending.
        let animation = try decodeAnimation(#"{ "type": "instant" }"#)
        XCTAssertEqual(animation.type, .none)
    }

    func testKnownAnimationTypeStillDecodes() throws {
        let animation = try decodeAnimation(#"{ "type": "fade_in" }"#)
        XCTAssertEqual(animation.type, .fadeIn)
    }

    // MARK: - Easing

    /// Invalid easing VALUE falls back to `.linear` (parity with Android/Flutter).
    func testUnknownEasingValueFallsBackToLinear() throws {
        let animation = try decodeAnimation(#"{ "type": "fade_in", "easing": "bananas" }"#)
        XCTAssertEqual(animation.easing, .linear)
        XCTAssertEqual(animation.type, .fadeIn)
    }

    /// ABSENT easing key keeps the `.easeOut` default (distinct from invalid value).
    func testAbsentEasingKeyDefaultsToEaseOut() throws {
        let animation = try decodeAnimation(#"{ "type": "fade_in" }"#)
        XCTAssertEqual(animation.easing, .easeOut)
    }

    func testKnownEasingStillDecodes() throws {
        let animation = try decodeAnimation(#"{ "type": "fade_in", "easing": "ease_in_out" }"#)
        XCTAssertEqual(animation.easing, .easeInOut)
    }

    // MARK: - Full config decode is intact

    /// The key scenario: a node carries `animation.type: "instant"` and an
    /// invalid easing. The ENTIRE config must still decode, the animation falls
    /// back to `.none` / `.easeOut`, and the rest of the model is untouched.
    func testFullConfigWithInvalidAnimationDecodesSuccessfully() throws {
        let json = """
        {
            "theme": {
                "id": "default",
                "defaultStyle": {},
                "colors": {}
            },
            "styleClasses": [],
            "variables": {},
            "root": {
                "type": "element",
                "id": "title",
                "elementType": "text",
                "bindings": {
                    "text": "Hello World"
                },
                "animation": {
                    "type": "instant",
                    "duration": 500,
                    "easing": "warp_speed"
                }
            }
        }
        """

        // Must not throw.
        let config = try ResolvedConfig.from(jsonString: json)

        guard case .element(let element) = config.root else {
            return XCTFail("Expected element node")
        }

        // Rest of the model is intact.
        XCTAssertEqual(element.id, "title")
        XCTAssertEqual(element.elementType, .text)
        XCTAssertEqual(element.bindings["text"], "Hello World")

        // Animation present, with safe fallbacks for the bad enums but real
        // numeric fields preserved.
        let animation = try XCTUnwrap(element.animation)
        XCTAssertEqual(animation.type, .none)
        // Invalid easing VALUE ("warp_speed") → linear (not the absent-key default).
        XCTAssertEqual(animation.easing, .linear)
        XCTAssertEqual(animation.duration, 500)
    }

    // MARK: - Encodable output unchanged

    func testEncodableRoundTripUsesRawValues() throws {
        let animation = Animation(type: .fadeIn, duration: 200, delay: 10, easing: .linear)
        let data = try JSONEncoder().encode(animation)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(object?["type"] as? String, "fade_in")
        XCTAssertEqual(object?["easing"] as? String, "linear")
    }
}
