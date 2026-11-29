@testable import AppBundle
import AppKit
import XCTest

@MainActor
final class WorkspaceSwitchPanelTest: XCTestCase {
    override func setUp() async throws { setTestMonitorRects(nil) }

    func testCenteredBelowMenuBar() {
        let visibleRect = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1000)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 240, height: 40))

        XCTAssertEqual(frame, NSRect(x: 840, y: 995, width: 240, height: 40))
    }

    func testMonitorToLeftOfMainScreen() {
        let visibleRect = Rect(topLeftX: -1600, topLeftY: 100, width: 1600, height: 900)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 240, height: 40))

        XCTAssertEqual(frame, NSRect(x: -920, y: 920, width: 240, height: 40))
    }

    func testMonitorAboveMainScreen() {
        let visibleRect = Rect(topLeftX: 100, topLeftY: -875, width: 1600, height: 875)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 240, height: 40))

        XCTAssertEqual(frame, NSRect(x: 780, y: 1895, width: 240, height: 40))
    }

    func testLongWorkspaceNameFitsWithinScreenMargins() {
        let visibleRect = Rect(topLeftX: 1920, topLeftY: 25, width: 800, height: 600)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 1200, height: 40))

        XCTAssertEqual(frame, NSRect(x: 1940, y: 995, width: 760, height: 40))
    }
}
