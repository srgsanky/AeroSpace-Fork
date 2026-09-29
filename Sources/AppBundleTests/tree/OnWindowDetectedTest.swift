@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class OnWindowDetectedTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testMatcherCommandReceivesDetectedWindowId() async {
        let workspace = Workspace.get(byName: name)
        let focused = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let detected = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        assertEquals(focused.focusWindow(), true)
        assertEquals(focus.windowOrNil?.windowId, 1)

        let callback = WindowDetectedCallback(
            matcher: .command(parseCommand("test %{window-id} = 2").cmdOrDie),
            rawRun: .empty,
        )

        assertEquals(await callback.matches(detected), true)
        assertEquals(await callback.matches(focused), false)
    }

    func testRunCommandReceivesDetectedWindowIdInEnv() async {
        let workspaceA = Workspace.get(byName: "a")
        let focused = TestWindow.new(id: 1, parent: workspaceA.rootTilingContainer)
        let detected = TestWindow.new(id: 2, parent: workspaceA.rootTilingContainer)
        assertEquals(focused.focusWindow(), true)
        assertEquals(focus.windowOrNil?.windowId, 1)

        config.onWindowDetected = [
            WindowDetectedCallback(
                matcher: .command(.empty), // true
                rawRun: parseCommand("move-node-to-workspace b").cmdOrDie,
            ),
        ]

        await runOnWindowDetected(ifConventional: detected) // todo: tryOnWindowDetected must not be called manually in tests

        assertEquals((Workspace.get(byName: "b").rootTilingContainer.children.singleOrNil() as? Window)?.windowId, 2)
        assertEquals((workspaceA.rootTilingContainer.children.singleOrNil() as? Window)?.windowId, 1)
    }

    func testCentersNewFloatingWindowOnceWhenDestinationWorkspaceBecomesVisible() async throws {
        config.centerNewFloatingWindows = true
        config.onWindowDetected = [
            WindowDetectedCallback(
                matcher: .command(.empty),
                rawRun: parseCommand("layout floating; move-node-to-workspace b").cmdOrDie,
            ),
        ]
        let original = Rect(topLeftX: 50, topLeftY: 60, width: 400, height: 300)
        let window = TestWindow.new(id: 1, parent: focus.workspace.rootTilingContainer, rect: original)
        await runOnWindowDetected(ifConventional: window)
        let destination = Workspace.get(byName: "b")
        assertTrue(window.parent === destination.floatingWindowsContainer)
        assertFalse(destination.isVisible)
        try await destination.layoutWorkspace()
        assertTrue(window.needsInitialFloatingPlacement)

        assertTrue(destination.focusWorkspace())
        try await destination.layoutWorkspace()
        let center = destination.workspaceMonitor.visibleRect.center
        let centered = Rect(topLeftX: center.x - 200, topLeftY: center.y - 150, width: 400, height: 300)
        assertEquals(try await window.getAxRect(.nonCancellable), centered)

        window.setAxFrame(original.topLeftCorner, nil)
        try await destination.layoutWorkspace()
        assertEquals(try await window.getAxRect(.nonCancellable), original)
    }

    func testDoesNotCenterNewFloatingWindowByDefault() async throws {
        let workspace = focus.workspace
        let original = Rect(topLeftX: 50, topLeftY: 60, width: 400, height: 300)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer, rect: original)

        await runOnWindowDetected(ifConventional: window)
        try await workspace.layoutWorkspace()

        assertEquals(try await window.getAxRect(.nonCancellable), original)
    }

    func testSavedFloatingPositionSurvivesNativeAppHideDuringWorkspaceRestore() async throws {
        let workspace = focus.workspace
        let monitor = workspace.workspaceMonitor.rect
        let original = Rect(topLeftX: monitor.minX + monitor.width / 4, topLeftY: monitor.minY + monitor.height / 4, width: 400, height: 300)
        let parked = Rect(topLeftX: 1919, topLeftY: 1079, width: 400, height: 300)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer, rect: original)
        assertTrue(try await window.savePositionBeforeHiding(.nonCancellable))
        window.setAxFrame(parked.topLeftCorner, nil)

        window.isWindowOfMacosHiddenAppForTest = true
        window.unhideFromCorner()
        assertTrue(window.isHiddenInCorner)
        assertEquals(try await window.getAxRect(.nonCancellable), parked)

        try await normalizeLayoutReason()
        assertTrue(window.parent === workspace.macOsNativeHiddenAppsWindowsContainer)
        window.unhideFromCorner()
        assertTrue(window.isHiddenInCorner)
        assertEquals(try await window.getAxRect(.nonCancellable), parked)

        window.isWindowOfMacosHiddenAppForTest = false
        try await normalizeLayoutReason()
        assertTrue(window.parent === workspace.floatingWindowsContainer)
        window.unhideFromCorner()
        assertFalse(window.isHiddenInCorner)
        assertEquals(try await window.getAxRect(.nonCancellable), original)
    }

    func testNativeAppHideSavesPositionOnVisibleWorkspace() async throws {
        let workspace = focus.workspace
        let original = Rect(topLeftX: 300, topLeftY: 450, width: 400, height: 300)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer, rect: original)

        window.isWindowOfMacosHiddenAppForTest = true
        try await normalizeLayoutReason()
        window.setAxFrame(CGPoint(x: 800, y: 600), nil)

        window.isWindowOfMacosHiddenAppForTest = false
        try await normalizeLayoutReason()
        window.unhideFromCorner()

        assertEquals(try await window.getAxRect(.nonCancellable), original)
    }
}
