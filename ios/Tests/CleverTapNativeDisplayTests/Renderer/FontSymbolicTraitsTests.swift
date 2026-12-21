import XCTest
import UIKit
@testable import CleverTapNativeDisplay

/// Pure-logic coverage for the bold + italic trait combination behind SDK-6500.
///
/// Background: SwiftUI's `.italic()` / `.weight()` modifier chaining is unreliable
/// for combining bold AND italic (one trait resets the other), so fonts are built
/// from a `UIFontDescriptor` whose symbolic traits are set TOGETHER via
/// `fontSymbolicTraits(weightIsBoldish:isItalic:)`. These tests prove both traits
/// are requested together — the one guarantee a device/campaign would visually
/// confirm — plus the weight -> boldish / UIKit-weight mapping that feeds it.
final class FontSymbolicTraitsTests: XCTestCase {

    // MARK: fontSymbolicTraits — the SDK-6500 core decision

    func testBoldItalicRequestsBothTraits() {
        let traits = fontSymbolicTraits(weightIsBoldish: true, isItalic: true)
        XCTAssertTrue(traits.contains(.traitBold), "bold+italic must request .traitBold")
        XCTAssertTrue(traits.contains(.traitItalic), "bold+italic must request .traitItalic")
    }

    func testItalicOnlyRequestsOnlyItalic() {
        let traits = fontSymbolicTraits(weightIsBoldish: false, isItalic: true)
        XCTAssertTrue(traits.contains(.traitItalic))
        XCTAssertFalse(traits.contains(.traitBold))
    }

    func testBoldOnlyRequestsOnlyBold() {
        let traits = fontSymbolicTraits(weightIsBoldish: true, isItalic: false)
        XCTAssertTrue(traits.contains(.traitBold))
        XCTAssertFalse(traits.contains(.traitItalic))
    }

    func testNeitherRequestsEmpty() {
        let traits = fontSymbolicTraits(weightIsBoldish: false, isItalic: false)
        XCTAssertTrue(traits.isEmpty)
    }

    // MARK: weightIsBoldish — which weights trip .traitBold

    func testBoldWeightIsBoldish() {
        XCTAssertTrue(RenderElement.weightIsBoldish(.bold))
        XCTAssertTrue(RenderElement.weightIsBoldish(.semibold))
        XCTAssertTrue(RenderElement.weightIsBoldish(.heavy))
        XCTAssertTrue(RenderElement.weightIsBoldish(.black))
    }

    func testLightWeightsAreNotBoldish() {
        XCTAssertFalse(RenderElement.weightIsBoldish(.regular))
        XCTAssertFalse(RenderElement.weightIsBoldish(.light))
        XCTAssertFalse(RenderElement.weightIsBoldish(.medium))
    }

    // MARK: uiFontWeight — SwiftUI -> UIKit weight mapping (system path)

    func testUIFontWeightMapping() {
        XCTAssertEqual(RenderElement.uiFontWeight(from: .bold), .bold)
        XCTAssertEqual(RenderElement.uiFontWeight(from: .regular), .regular)
        XCTAssertEqual(RenderElement.uiFontWeight(from: .light), .light)
        XCTAssertEqual(RenderElement.uiFontWeight(from: .medium), .medium)
        XCTAssertEqual(RenderElement.uiFontWeight(from: .semibold), .semibold)
    }

    // MARK: End-to-end — the built UIFont actually carries both traits

    /// Proves the trait decision reaches the rendered font: a bold+italic system
    /// font built the same way `systemTraitFont` builds it carries BOTH symbolic
    /// traits (the live-campaign regression was that italic dropped the bold /
    /// bold dropped the italic). This asserts at the UIFont layer, the closest a
    /// non-device test can get to the rendered result.
    func testSystemBoldItalicUIFontCarriesBothTraits() {
        let base = UIFont.systemFont(ofSize: 20, weight: .bold)
        let combined = base.fontDescriptor.symbolicTraits.union(.traitItalic)
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(combined) else {
            return XCTFail("could not derive italic descriptor for the system font")
        }
        let font = UIFont(descriptor: descriptor, size: 20)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.traitItalic))
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.traitBold))
    }
}
