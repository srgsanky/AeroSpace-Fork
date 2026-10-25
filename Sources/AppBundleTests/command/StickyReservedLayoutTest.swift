@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class StickyReservedLayoutTest: XCTestCase {
    private let screen = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
    private let leftPanel = Rect(topLeftX: 0, topLeftY: 0, width: 400, height: 1080)

    override func setUp() async throws {
        setUpWorkspacesForTests()
        resetClosedWindowsCache()
    }

    func testTilesReservePinnedFrameAndRecoverFullAreaWhenUnpinned() async throws {
        let workspace = focus.workspace
        let pin = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: leftPanel)
        let tile = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        check(pin.focusWindow())
        await run("sticky on --window-id 1")
        try await workspace.layoutWorkspace()
        try await assertFrame(pin, leftPanel)
        let reserved = try await rect(tile)
        XCTAssertGreaterThanOrEqual(reserved.minX, leftPanel.maxX + 1)
        XCTAssertEqual(reserved.maxX, screen.maxX)
        XCTAssertTrue(focus.windowOrNil === pin)
        assertSeparate(reserved, leftPanel)

        await run("sticky off --window-id 1")
        try await workspace.layoutWorkspace()
        try await assertFrame(tile, screen.copy(\.height, 1079))
    }

    func testFullscreenSizedPinBecomesRightPanelInsteadOfCoveringTiles() async throws {
        let workspace = focus.workspace
        let pin = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: screen)
        let tile = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        try await workspace.layoutWorkspace()
        let pinned = try await rect(pin)
        let tiled = try await rect(tile)
        XCTAssertEqual(pinned, Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 1080))
        XCTAssertEqual(tiled, Rect(topLeftX: 0, topLeftY: 0, width: 959, height: 1079))
        assertSeparate(pinned, tiled)
        // A second refresh must not move the panel or progressively shrink the workspace.
        try await workspace.layoutWorkspace()
        try await assertFrame(pin, pinned)
        try await assertFrame(tile, tiled)
    }

    func testReservationMovesBetweenWorkspacesWithoutStealingDestinationFocus() async throws {
        let source = focus.workspace
        let pin = TestWindow.new(id: 1, parent: source.rootTilingContainer, rect: leftPanel)
        let oldTile = TestWindow.new(id: 2, parent: source.rootTilingContainer)
        let destination = Workspace.get(byName: "destination")
        let newTile = TestWindow.new(id: 3, parent: destination.rootTilingContainer)
        await run("sticky on --window-id 1")
        await run("workspace destination")
        try await destination.layoutWorkspace()
        try await source.layoutWorkspace()
        assertSeparate(try await rect(pin), try await rect(newTile))
        try await assertFrame(oldTile, screen.copy(\.height, 1079))
        XCTAssertTrue(focus.windowOrNil === newTile)
    }

    func testOtherMonitorRetainsItsFullTilingArea() async throws {
        let right = screen.copy(\.topLeftX, 1920)
        setTestMonitorRects([screen, right], displayIds: [10, 20])
        gcMonitors()
        let a = Workspace.get(byName: "A")
        let b = Workspace.get(byName: "B")
        check(sortedMonitors[0].setActiveWorkspace(a))
        check(sortedMonitors[1].setActiveWorkspace(b))
        let pin = TestWindow.new(id: 1, parent: a.rootTilingContainer, rect: leftPanel)
        let leftTile = TestWindow.new(id: 2, parent: a.rootTilingContainer)
        let rightTile = TestWindow.new(id: 3, parent: b.rootTilingContainer)
        await run("sticky on --window-id 1")
        try await a.layoutWorkspace()
        try await b.layoutWorkspace()
        assertSeparate(try await rect(pin), try await rect(leftTile))
        try await assertFrame(rightTile, right.copy(\.height, 1079))
        await run("focus-monitor 2")
        XCTAssertEqual(pin.stickyAnchor?.displayId, 10)
    }

    func testResizingPinnedWindowRecomputesReservationBeforeLayingOutTiles() async throws {
        let workspace = focus.workspace
        let pin = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: leftPanel)
        let tile = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        try await workspace.layoutWorkspace()
        pin.setAxFrame(nil, CGSize(width: 640, height: 1080))
        try await workspace.layoutWorkspace()
        let tiled = try await rect(tile)
        XCTAssertEqual(tiled.minX, 641)
        XCTAssertEqual(tiled.width, 1279)
        assertSeparate(try await rect(pin), tiled)
    }

    func testOverlappingPinsArePackedIntoNonOverlappingRightPanelSlots() async throws {
        let workspace = focus.workspace
        let first = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: screen)
        let second = TestWindow.new(id: 2, parent: workspace.rootTilingContainer, rect: screen)
        let tile = TestWindow.new(id: 3, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        await run("sticky on --window-id 2")
        try await workspace.layoutWorkspace()
        let frames = try await [rect(first), rect(second), rect(tile)]
        assertSeparate(frames[0], frames[1])
        assertSeparate(frames[0], frames[2])
        assertSeparate(frames[1], frames[2])
        XCTAssertEqual(frames[0].minX, 960)
        XCTAssertEqual(frames[1].minX, 960)
        try await workspace.layoutWorkspace()
        try await assertFrame(first, frames[0])
        try await assertFrame(second, frames[1])
    }

    func testCenteredPinKeepsFrameWhileTilesUseRemainingRectangle() async throws {
        let workspace = focus.workspace
        let centered = Rect(topLeftX: 760, topLeftY: 300, width: 400, height: 400)
        let pin = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: centered)
        let tile = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        try await workspace.layoutWorkspace()
        try await assertFrame(pin, centered)
        let tiled = try await rect(tile)
        XCTAssertEqual(tiled.width, 759)
        assertSeparate(tiled, centered)
    }

    func testTiledFullscreenStillHonorsPinnedReservationEvenWithoutOuterGaps() async throws {
        let workspace = focus.workspace
        let pin = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: leftPanel)
        let tile = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        for command in ["fullscreen on --window-id 2", "fullscreen off --window-id 2", "fullscreen on --no-outer-gaps --window-id 2"] {
            await run(command)
            try await workspace.layoutWorkspace()
            assertSeparate(try await rect(pin), try await rect(tile))
        }
    }

    func testNativeMinimizedPinDoesNotReserveSpace() async throws {
        let workspace = focus.workspace
        let pin = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: leftPanel)
        let tile = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        pin.isMacosMinimizedForTest = true
        pin.layoutReason = .macos(prevParentKind: .floatingWindowsContainer)
        pin.bind(to: macosMinimizedWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
        try await workspace.layoutWorkspace()
        try await assertFrame(tile, screen.copy(\.height, 1079))
        pin.isMacosMinimizedForTest = false
        try await exitMacOsNativeUnconventionalState(window: pin, prevParentKind: .floatingWindowsContainer, workspace: workspace, .nonCancellable)
        try await workspace.layoutWorkspace()
        assertSeparate(try await rect(pin), try await rect(tile))
    }

    func testInnerAndOuterGapsRemainRespectedByFullscreenReservation() async throws {
        config.gaps.inner = .init(vertical: 10, horizontal: 12)
        config.gaps.outer = .init(left: 20, bottom: 18, top: 16, right: 24)
        let workspace = focus.workspace
        let panel = Rect(topLeftX: 20, topLeftY: 16, width: 400, height: 1046)
        let pin = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: panel)
        let tile = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        try await workspace.layoutWorkspace()
        var tiled = try await rect(tile)
        XCTAssertEqual(tiled.minX, 432)
        XCTAssertEqual(tiled.maxX, 1896)
        XCTAssertEqual(tiled.minY, 16)
        await run("fullscreen on --no-outer-gaps --window-id 2")
        try await workspace.layoutWorkspace()
        tiled = try await rect(tile)
        XCTAssertEqual(tiled.minX, 432)
        XCTAssertEqual(tiled.maxX, 1920)
        XCTAssertEqual(tiled.minY, 0)
        assertSeparate(try await rect(pin), tiled)
    }

    func testAccordionTilesAlsoAvoidReservedArea() async throws {
        let workspace = focus.workspace
        workspace.rootTilingContainer.layout = .accordion
        let pin = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer, rect: leftPanel)
        let first = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        let second = TestWindow.new(id: 3, parent: workspace.rootTilingContainer)
        await run("sticky on --window-id 1")
        try await workspace.layoutWorkspace()
        assertSeparate(try await rect(pin), try await rect(first))
        assertSeparate(try await rect(pin), try await rect(second))
    }

    func testWorkspaceSwapKeepsReservationOnAnchoredMonitor() async throws {
        let right = screen.copy(\.topLeftX, 1920)
        setTestMonitorRects([screen, right], displayIds: [10, 20])
        gcMonitors()
        let a = Workspace.get(byName: "A")
        let b = Workspace.get(byName: "B")
        check(sortedMonitors[0].setActiveWorkspace(a))
        check(sortedMonitors[1].setActiveWorkspace(b))
        check(a.focusWorkspace())
        let pin = TestWindow.new(id: 1, parent: a.floatingWindowsContainer, rect: leftPanel)
        let first = TestWindow.new(id: 2, parent: a.rootTilingContainer)
        let second = TestWindow.new(id: 3, parent: b.rootTilingContainer)
        await run("sticky on --window-id 1")
        await run("move-workspace-to-monitor --swap right")
        try await a.layoutWorkspace()
        try await b.layoutWorkspace()
        try await assertFrame(first, right.copy(\.height, 1079))
        assertSeparate(try await rect(pin), try await rect(second))
        XCTAssertEqual(pin.stickyAnchor?.displayId, 10)
    }

    private func rect(_ window: Window) async throws -> Rect {
        try await window.getAxRect(.nonCancellable).orDie()
    }

    private func assertFrame(_ window: Window, _ expected: Rect, file: StaticString = #filePath, line: UInt = #line) async throws {
        let actual = try await rect(window)
        XCTAssertEqual(actual, expected, file: file, line: line)
    }

    private func assertSeparate(_ a: Rect, _ b: Rect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(a.maxX <= b.minX || b.maxX <= a.minX || a.maxY <= b.minY || b.maxY <= a.minY,
                      "Overlapping frames: \(a), \(b)", file: file, line: line)
    }

    private func run(_ command: String, file: StaticString = #filePath, line: UInt = #line) async {
        let result = await parseCommand(command).cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(result.exitCode.rawValue, 0, "\(command): \(result.stderr)", file: file, line: line)
    }
}
