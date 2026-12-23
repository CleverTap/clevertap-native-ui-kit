import XCTest
import CoreGraphics
@testable import CleverTapNativeDisplay

/// Pure-logic coverage for `flowGalleryAtEnd(...)`, the free_flow / grid
/// physical-end detector behind SDK-6496 (last slide reachable, last indicator
/// dot lights, autoscroll wraps).
///
/// Values model slide edge positions in the scroll viewport coordinate space:
/// leading/trailing = each rendered slide's min/max edge; `mainExtent` = viewport
/// main-axis size. A 5-slide, 62%-width carousel in a 400pt viewport is the
/// reference. The critical case is the LazyHStack recycling slide 0 at the end:
/// `leading[0]` is then absent, which the old slide-0-keyed check mishandled.
final class FlowEndDetectionTests: XCTestCase {

    private let mainExtent: CGFloat = 400     // viewport width
    private let inset: CGFloat = 0            // free_flow leadingInset
    private let n = 5                         // pageCount

    // At rest on slide 0: nothing scrolled off, last slide far past the viewport.
    func testStartIsNotEnd() {
        let leading: [Int: CGFloat]  = [0: 0, 1: 250]       // slide 0 at origin
        let trailing: [Int: CGFloat] = [0: 248, 1: 498]     // last (idx 4) not reported
        XCTAssertFalse(flowGalleryAtEnd(leading: leading, trailing: trailing,
                                        leadingInset: inset, mainExtent: mainExtent, pageCount: n))
    }

    // Mid-scroll: last slide's leading edge has entered the viewport (peeking) but
    // its trailing edge is still well past the right edge — NOT the end.
    func testPeekingLastSlideIsNotEnd() {
        let leading: [Int: CGFloat]  = [2: -140, 3: 100, 4: 350]
        let trailing: [Int: CGFloat] = [2: 108, 3: 348, 4: 598]   // trailing[4] = 598 > 400
        XCTAssertFalse(flowGalleryAtEnd(leading: leading, trailing: trailing,
                                        leadingInset: inset, mainExtent: mainExtent, pageCount: n))
    }

    // THE REGRESSION CASE (SDK-6496): physical end reached AND slide 0 recycled by
    // the LazyHStack (no key 0). Must still detect the end via the min rendered
    // leading edge + the last slide's trailing edge at the viewport extent.
    func testEndWithRecycledSlideZeroIsEnd() {
        let leading: [Int: CGFloat]  = [3: -98, 4: 152]     // NO key 0 — recycled
        let trailing: [Int: CGFloat] = [3: 150, 4: 400]     // last trailing == mainExtent
        XCTAssertTrue(flowGalleryAtEnd(leading: leading, trailing: trailing,
                                       leadingInset: inset, mainExtent: mainExtent, pageCount: n))
    }

    // Exact physical end with the last slide right-aligned (trailing == extent).
    func testTrailingEdgeAtExtentIsEnd() {
        let leading: [Int: CGFloat]  = [2: -260, 3: -98, 4: 152]
        let trailing: [Int: CGFloat] = [4: 400]
        XCTAssertTrue(flowGalleryAtEnd(leading: leading, trailing: trailing,
                                       leadingInset: inset, mainExtent: mainExtent, pageCount: n))
    }

    // Guard: if the last slide's trailing edge is unknown (not rendered), not end.
    func testLastSlideNotReportedIsNotEnd() {
        let leading: [Int: CGFloat]  = [2: -260, 3: -98]
        let trailing: [Int: CGFloat] = [2: -12, 3: 150]
        XCTAssertFalse(flowGalleryAtEnd(leading: leading, trailing: trailing,
                                        leadingInset: inset, mainExtent: mainExtent, pageCount: n))
    }

    // Empty carousel: never "at end".
    func testEmptyIsNotEnd() {
        XCTAssertFalse(flowGalleryAtEnd(leading: [:], trailing: [:],
                                        leadingInset: inset, mainExtent: mainExtent, pageCount: 0))
    }

    // Grid parity: grid forces trailing == leading + itemMain, so the trailing
    // check matches the legacy itemMain-based check. With a peek inset, the end is
    // detected the same way.
    func testGridStyleEndWithInset() {
        let gridInset: CGFloat = 20
        let leading: [Int: CGFloat]  = [3: -120, 4: 140]
        let trailing: [Int: CGFloat] = [3: 260, 4: 400]
        XCTAssertTrue(flowGalleryAtEnd(leading: leading, trailing: trailing,
                                       leadingInset: gridInset, mainExtent: mainExtent, pageCount: n))
    }
}
