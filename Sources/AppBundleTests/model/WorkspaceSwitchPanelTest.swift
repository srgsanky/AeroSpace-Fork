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

    func testAnchorsOnOffsetMonitor() {
        let visibleRect = Rect(topLeftX: -1600, topLeftY: 100, width: 1600, height: 900)
        func frame(_ anchor: SwitchTileAnchor) -> NSRect {
            WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 240, height: 40), anchor: anchor)
        }

        // The main monitor height is 1080. AppKit's y-axis goes up
        XCTAssertEqual(frame(.topCenter), NSRect(x: -920, y: 920, width: 240, height: 40))
        XCTAssertEqual(frame(.topLeft), NSRect(x: -1580, y: 920, width: 240, height: 40))
        XCTAssertEqual(frame(.center), NSRect(x: -920, y: 510, width: 240, height: 40))
        XCTAssertEqual(frame(.bottomCenter), NSRect(x: -920, y: 100, width: 240, height: 40))
    }

    func testCenteredOnWindow() {
        let visibleRect = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1000)
        let window = Rect(topLeftX: 960, topLeftY: 25, width: 960, height: 1000)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 240, height: 40), anchor: .centerOf(window))

        XCTAssertEqual(frame, NSRect(x: 1320, y: 535, width: 240, height: 40))
    }

    func testStaysOnScreenWhenWindowIsPartiallyOffScreen() {
        let visibleRect = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1000)
        let window = Rect(topLeftX: 1900, topLeftY: 1000, width: 800, height: 600)
        let frame = WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: CGSize(width: 240, height: 40), anchor: .centerOf(window))

        XCTAssertEqual(frame, NSRect(x: 1660, y: 75, width: 240, height: 40))
    }

    func testWindowPlacementsFallBackToScreenCenterWithoutWindow() {
        XCTAssertEqual(SwitchTilePlacement.focusedWindow.anchors(windowRect: nil)?.workspace, .center)
        XCTAssertEqual(SwitchTilePlacement.workspaceTopAppOnWindow.anchors(windowRect: nil)?.workspace, .topCenter)
    }

    func testOnlyNoneTurnsTilesOff() {
        for placement in SwitchTilePlacement.allCases {
            XCTAssertEqual(placement.anchors(windowRect: nil) == nil, placement == .noTiles, placement.rawValue)
        }
    }

    func testOnlyWindowPlacementsDependOnWindow() {
        let window = Rect(topLeftX: 0, topLeftY: 25, width: 960, height: 1000)
        for placement in SwitchTilePlacement.allCases {
            let anchors = placement.anchors(windowRect: window)
            XCTAssertEqual(
                placement.dependsOnFocusedWindow,
                anchors?.workspace == .centerOf(window) || anchors?.focusedApp == .centerOf(window),
                placement.rawValue,
            )
        }
    }

    func testTilesInRow() {
        let app = FocusedAppInfo(name: "ChatGPT", icon: nil)
        let workspaceTile = WorkspaceSwitchPanel.makeContentController(workspace: "1", focusedApp: nil, maxWidth: 760).preferredContentSize
        let appTile = WorkspaceSwitchPanel.makeContentController(workspace: nil, focusedApp: app, maxWidth: 760).preferredContentSize
        let combinedWidth = workspaceTile.width + 8 + appTile.width
        let row = WorkspaceSwitchPanel.makeContentController(
            workspace: "1",
            focusedApp: app,
            arrangement: .row,
            maxWidth: ceil(combinedWidth),
        ).preferredContentSize

        XCTAssertEqual(row.width, combinedWidth, accuracy: 1)
        XCTAssertEqual(row.height, workspaceTile.height, accuracy: 1)
    }

    func testWorkspaceIdentifiersFitAtFourTimesTheLabelFontSize() {
        for workspace in ["1", "5", "8", "10", "A", "b"] {
            let controller = WorkspaceSwitchPanel.makeContentController(workspace: workspace, focusedApp: nil, maxWidth: 760)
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
            let controller = WorkspaceSwitchPanel.makeContentController(workspace: workspace, focusedApp: nil, maxWidth: 760)
            let size = controller.sizeThatFits(in: CGSize(width: 120, height: CGFloat.greatestFiniteMagnitude))

            XCTAssertEqual(ceil(size.height), ceil(controller.preferredContentSize.height), "Workspace \(workspace) must not wrap at the previous banner's width")
            XCTAssertGreaterThanOrEqual(size.width, controller.preferredContentSize.width)
        }
    }

    func testLongNamesWrapInsteadOfTruncating() {
        let controller = WorkspaceSwitchPanel.makeContentController(workspace: "research-and-development-planning", focusedApp: nil, maxWidth: 200)
        let size = controller.sizeThatFits(in: CGSize(width: 200, height: CGFloat.greatestFiniteMagnitude))

        let shortLabel = WorkspaceSwitchPanel.makeContentController(workspace: "A", focusedApp: nil, maxWidth: 200)
        XCTAssertLessThanOrEqual(size.width, 200)
        XCTAssertGreaterThan(size.height, shortLabel.preferredContentSize.height)
    }

    func testFocusedAppTileIsStackedBelowWorkspaceTile() {
        let workspaceOnly = WorkspaceSwitchPanel.makeContentController(workspace: "1", focusedApp: nil, maxWidth: 760)
        let shortName = WorkspaceSwitchPanel.makeContentController(
            workspace: "1",
            focusedApp: FocusedAppInfo(name: "A", icon: nil),
            maxWidth: 760,
        )
        let longName = WorkspaceSwitchPanel.makeContentController(
            workspace: "1",
            focusedApp: FocusedAppInfo(name: "An application with a long name", icon: nil),
            maxWidth: 760,
        )

        // 8 spacing + 40 icon + 24 vertical padding
        XCTAssertEqual(shortName.preferredContentSize.height, workspaceOnly.preferredContentSize.height + 72, accuracy: 1)
        XCTAssertEqual(shortName.preferredContentSize.width, workspaceOnly.preferredContentSize.width, accuracy: 1)
        XCTAssertEqual(longName.preferredContentSize.height, shortName.preferredContentSize.height, accuracy: 1)
        XCTAssertGreaterThan(longName.preferredContentSize.width, workspaceOnly.preferredContentSize.width)
    }

    func testFocusedAppTileWithoutWorkspaceTile() {
        let app = FocusedAppInfo(name: "Finder", icon: nil)
        let controller = WorkspaceSwitchPanel.makeContentController(workspace: nil, focusedApp: app, maxWidth: 760)

        // 40 icon + 24 vertical padding
        XCTAssertEqual(controller.preferredContentSize.height, 64, accuracy: 1)
    }

    func testFocusedAppTileStaysOnOneLineAtNarrowWidth() {
        let app = FocusedAppInfo(name: "ChatGPT", icon: nil)
        let ideal = WorkspaceSwitchPanel.makeContentController(workspace: nil, focusedApp: app, maxWidth: 760).preferredContentSize
        let maxWidth = floor(ideal.width) - 8
        let narrow = WorkspaceSwitchPanel.makeContentController(workspace: nil, focusedApp: app, maxWidth: maxWidth).preferredContentSize

        XCTAssertEqual(narrow.width, maxWidth, accuracy: 1)
        XCTAssertEqual(narrow.height, ideal.height, accuracy: 1)
    }

    func testFocusedAppTileKeepsItsSizeWhenReplacingNarrowerBanner() {
        let app = FocusedAppInfo(name: "Visual Studio Code", icon: nil)
        let controller = WorkspaceSwitchPanel.makeContentController(workspace: "1", focusedApp: app, maxWidth: 760)
        let size = controller.sizeThatFits(in: CGSize(width: 120, height: CGFloat.greatestFiniteMagnitude))

        XCTAssertEqual(ceil(size.height), ceil(controller.preferredContentSize.height))
        XCTAssertGreaterThanOrEqual(size.width, controller.preferredContentSize.width)
    }

    func testFocusedAppInfoFromApp() {
        XCTAssertEqual(FocusedAppInfo(TestApp.shared).name, "bobko.AeroSpace.test-app")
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
