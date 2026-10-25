@testable import AppBundle
import AppKit
import XCTest

final class StickyLayoutTest: XCTestCase {
    func testNoReservationsLeaveAreaUnchanged() {
        let area = Rect(topLeftX: -1920, topLeftY: 40, width: 1920, height: 1040)
        let plan = StickyLayout.make(in: area, frames: [], gap: CGSize(width: 8, height: 8))
        XCTAssertEqual(plan.tilingRect, area)
        XCTAssertTrue(plan.frames.isEmpty)
    }

    func testReservationUsesHorizontalAndVerticalGaps() {
        let area = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
        let top = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 200)
        let left = Rect(topLeftX: 0, topLeftY: 300, width: 400, height: 780)
        let free = StickyLayout.availableRect(in: area, excluding: [top, left], gap: CGSize(width: 10, height: 20))
        XCTAssertEqual(free, Rect(topLeftX: 410, topLeftY: 220, width: 1510, height: 860))
    }

    func testDraggingDoesNotSnapOrResizeAnOversizedPin() {
        let area = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
        let plan = StickyLayout.make(in: area, frames: [area], gap: CGSize(width: 1, height: 1), allowRepositioning: false)
        XCTAssertEqual(plan.frames, [area])
        XCTAssertEqual(plan.tilingRect.width, 0)
    }

    func testPanelFittingUsesWholePointsOnOddWidthDisplay() {
        let area = Rect(topLeftX: 0, topLeftY: 31, width: 2493, height: 1409)
        let plan = StickyLayout.make(in: area, frames: [area], gap: CGSize(width: 1, height: 1))
        XCTAssertEqual(plan.frames[0].minX, 1247)
        XCTAssertEqual(plan.frames[0].width, 1246)
        XCTAssertEqual(plan.tilingRect.maxX, 1246)
    }

    func testPackedPinsAndTilesDoNotOverlapOnSmallDisplays() {
        let area = Rect(topLeftX: -800, topLeftY: -100, width: 800, height: 600)
        for count in 1 ... 5 {
            let plan = StickyLayout.make(in: area, frames: Array(repeating: area, count: count), gap: CGSize(width: 10, height: 8))
            for (index, pin) in plan.frames.enumerated() {
                XCTAssertFalse(overlap(pin, plan.tilingRect))
                XCTAssertGreaterThanOrEqual(pin.minX, area.minX)
                XCTAssertGreaterThanOrEqual(pin.minY, area.minY)
                XCTAssertLessThanOrEqual(pin.maxX, area.maxX)
                XCTAssertLessThanOrEqual(pin.maxY, area.maxY + 0.001)
                for other in plan.frames.dropFirst(index + 1) { XCTAssertFalse(overlap(pin, other)) }
            }
        }
    }

    func testLargestFreeRectangleMatchesBruteForceForSeededFixtures() {
        let area = Rect(topLeftX: 0, topLeftY: 0, width: 12, height: 10)
        var seed: UInt64 = 0x1234_5678
        func random(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Int((seed >> 32) % UInt64(bound))
        }
        for fixture in 0 ..< 40 {
            let frames = (0 ..< 1 + random(4)).map { _ -> Rect in
                let x = random(12)
                let y = random(10)
                return Rect(topLeftX: CGFloat(x), topLeftY: CGFloat(y), width: CGFloat(1 + random(12 - x)), height: CGFloat(1 + random(10 - y)))
            }
            let actual = StickyLayout.availableRect(in: area, excluding: frames, gap: .zero)
            var bestArea: CGFloat = 0
            for x in 0 ..< 12 {
                for right in x + 1 ... 12 {
                    for y in 0 ..< 10 {
                        for bottom in y + 1 ... 10 {
                            let candidate = Rect(topLeftX: CGFloat(x), topLeftY: CGFloat(y), width: CGFloat(right - x), height: CGFloat(bottom - y))
                            if frames.allSatisfy({ !overlap(candidate, $0) }) {
                                bestArea = max(bestArea, candidate.width * candidate.height)
                            }
                        }
                    }
                }
            }
            XCTAssertEqual(actual.map { $0.width * $0.height } ?? 0, bestArea, "Fixture \(fixture): \(frames)")
            if let actual { XCTAssertTrue(frames.allSatisfy { !overlap(actual, $0) }) }
        }
    }

    private func overlap(_ a: Rect, _ b: Rect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }
}
