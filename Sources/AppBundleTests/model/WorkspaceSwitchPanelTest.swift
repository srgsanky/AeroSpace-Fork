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

    func testWorkspaceIdentifiersFitAtFourTimesTheLabelFontSize() {
        for workspace in ["1", "5", "8", "10", "A", "b"] {
            let controller = WorkspaceSwitchPanel.makeContentController(workspace: workspace, maxWidth: 760)
            let size = controller.sizeThatFits(in: CGSize(width: 760, height: CGFloat.greatestFiniteMagnitude))
            let text = NSMutableAttributedString(string: "Workspace ", attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .medium),
            ])
            text.append(NSAttributedString(string: workspace, attributes: [
                .font: NSFont.systemFont(ofSize: 56, weight: .semibold),
            ]))
            XCTAssertGreaterThanOrEqual(ceil(size.width), ceil(text.size().width + 36))
            XCTAssertLessThanOrEqual(ceil(size.width), ceil(text.size().width + 36) + 1)
            XCTAssertGreaterThanOrEqual(ceil(size.height), ceil(text.size().height + 24))
        }
    }

    func testReplacingNarrowerBannerKeepsNumericLabelsOnOneLine() {
        for workspace in (1 ... 10).map(String.init) {
            let controller = WorkspaceSwitchPanel.makeContentController(workspace: workspace, maxWidth: 760)
            let size = controller.sizeThatFits(in: CGSize(width: 120, height: CGFloat.greatestFiniteMagnitude))

            XCTAssertEqual(ceil(size.height), ceil(controller.preferredContentSize.height), "Workspace \(workspace) must not wrap at the previous banner's width")
            XCTAssertGreaterThanOrEqual(size.width, controller.preferredContentSize.width)
        }
    }

    func testLongNamesWrapInsteadOfTruncating() {
        let controller = WorkspaceSwitchPanel.makeContentController(workspace: "research-and-development-planning", maxWidth: 200)
        let size = controller.sizeThatFits(in: CGSize(width: 200, height: CGFloat.greatestFiniteMagnitude))

        let shortLabel = WorkspaceSwitchPanel.makeContentController(workspace: "A", maxWidth: 200)
        XCTAssertLessThanOrEqual(size.width, 200)
        XCTAssertGreaterThan(size.height, shortLabel.preferredContentSize.height)
    }

    func testPanelSizeRoundsUpToAvoidClippingText() {
        let visibleRect = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1000)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 113.25, height: 40.25))

        XCTAssertEqual(frame.size, CGSize(width: 114, height: 41))
    }

    func testLongWorkspaceNameFitsWithinScreenMargins() {
        let visibleRect = Rect(topLeftX: 1920, topLeftY: 25, width: 800, height: 600)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 1200, height: 40))

        XCTAssertEqual(frame, NSRect(x: 1940, y: 995, width: 760, height: 40))
    }
}
