@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class StickyCommandTest: XCTestCase {
    private let left = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
    private let right = Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080)
    private let frame = Rect(topLeftX: 100, topLeftY: 120, width: 500, height: 400)

    override func setUp() async throws {
        setUpWorkspacesForTests()
        resetClosedWindowsCache()
    }

    func testParse() {
        testParseSingleCommandSucc("sticky", StickyCmdArgs(rawArgs: []))
        testParseSingleCommandSucc("sticky on", StickyCmdArgs(rawArgs: []).copy(\.toggle, .on))
        testParseSingleCommandSucc("sticky off --window-id 2", StickyCmdArgs(rawArgs: []).copy(\.toggle, .off).copy(\.windowId, 2))
        testParseSingleCommandSucc("sticky toggle", StickyCmdArgs(rawArgs: []))
        XCTAssertNotNil(parseCommand("sticky invalid").errorOrNil)
    }

    func testToggleFloatsThenLeavesOrdinaryFloatingWithSameFrame() async throws {
        let workspace = focus.workspace
        let window = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: frame)
        check(window.focusWindow())
        await run("sticky")
        XCTAssertTrue(window.isSticky)
        XCTAssertTrue(window.isFloating)
        XCTAssertEqual(window.windowState, .sticky)
        XCTAssertTrue(workspace.rootTilingContainer.children.isEmpty)
        try await workspace.layoutWorkspace()
        let actual = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(actual, frame)
        await run("sticky")
        XCTAssertFalse(window.isSticky)
        XCTAssertTrue(window.isFloating)
        XCTAssertEqual(window.windowState, .floating)
    }

    func testOnAndOffAreIdempotent() async {
        let window = makeWindow()
        await run("sticky on")
        await run("sticky on")
        XCTAssertTrue(window.isSticky)
        await run("sticky off")
        await run("sticky off")
        XCTAssertFalse(window.isSticky)
        XCTAssertTrue(window.isFloating)
    }

    func testSwitchingWorkspaceTransfersStickyWithoutStealingFocusOrChangingFrame() async throws {
        let source = focus.workspace
        let window = makeWindow()
        await run("sticky")
        let destination = Workspace.get(byName: "destination")
        let previous = TestWindow.new(id: 2, parent: destination.rootTilingContainer)
        TestWindow.new(id: 3, parent: destination.rootTilingContainer)
        previous.markAsMostRecentChild()
        await run("workspace destination")
        XCTAssertTrue(window.nodeWorkspace === destination)
        XCTAssertTrue(source.floatingWindows.isEmpty)
        XCTAssertTrue(focus.windowOrNil === previous)
        XCTAssertTrue(destination.mostRecentVisibleWindowRecursive === previous)
        try await destination.layoutWorkspace()
        let actual = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(actual, frame)
        await run("workspace back")
        XCTAssertTrue(window.nodeWorkspace === focus.workspace)
        XCTAssertTrue(window.isSticky)
    }

    func testOrdinaryFloatingWindowDoesNotFollowWorkspaceSwitch() async {
        let source = focus.workspace
        let window = makeWindow()
        window.bindAsFloatingWindow(to: source)
        await run("workspace destination")
        XCTAssertTrue(window.nodeWorkspace === source)
    }

    func testMultipleStickyWindowsPreserveDestinationFloatingMru() async {
        let first = makeWindow()
        let second = TestWindow.new(id: 2, parent: focus.workspace.rootTilingContainer, rect: frame)
        await run("sticky on --window-id 1")
        await run("sticky on --window-id 2")
        let destination = Workspace.get(byName: "destination")
        let oldFloat = TestWindow.new(id: 3, parent: destination.floatingWindowsContainer, rect: frame)
        let recentFloat = TestWindow.new(id: 4, parent: destination.floatingWindowsContainer, rect: frame)
        await run("workspace destination")
        XCTAssertTrue(first.nodeWorkspace === destination)
        XCTAssertTrue(second.nodeWorkspace === destination)
        XCTAssertTrue(focus.windowOrNil === recentFloat)
        XCTAssertEqual(Array(destination.floatingWindowsContainer.mruChildren).prefix(2).map { ($0 as! Window).windowId }, [recentFloat.windowId, oldFloat.windowId])
    }

    func testEmptyDestinationPreservesThePreviouslyFocusedStickyWindow() async {
        let first = makeWindow()
        let second = TestWindow.new(id: 2, parent: focus.workspace.rootTilingContainer, rect: frame)
        await run("sticky on --window-id 1")
        await run("sticky on --window-id 2")
        check(second.focusWindow())
        await run("workspace empty")
        XCTAssertTrue(focus.windowOrNil === second)
        XCTAssertTrue(first.nodeWorkspace === focus.workspace)
        XCTAssertTrue(second.nodeWorkspace === focus.workspace)
    }

    func testReconcileWithoutStickyDoesNotCreateContainersOrChangeMru() {
        let window = makeWindow()
        let workspace = focus.workspace
        let children = workspace.children
        StickyWindows.reconcile()
        XCTAssertEqual(workspace.children, children)
        XCTAssertTrue(workspace.mostRecentVisibleWindowRecursive === window)
    }

    func testFocusAndWorkspaceChangesOnOtherMonitorDoNotMoveStickyWindow() async throws {
        let (a, b) = twoMonitors()
        let window = makeWindow()
        await run("sticky")
        let other = TestWindow.new(id: 2, parent: b.rootTilingContainer)
        await run("focus-monitor right")
        XCTAssertTrue(focus.windowOrNil === other)
        XCTAssertTrue(window.nodeWorkspace === a)
        config.workspaceToMonitorForceAssignment["C"] = [.sequenceNumber(2)]
        await run("workspace C")
        XCTAssertTrue(window.nodeWorkspace === a)
        let actual = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(actual, frame)
    }

    func testWorkspaceSwapKeepsStickyWindowsOnTheirPhysicalMonitors() async {
        let (a, b) = twoMonitors()
        let leftWindow = makeWindow()
        let rightWindow = TestWindow.new(id: 2, parent: b.rootTilingContainer, rect: frame.copy(\.topLeftX, 2100))
        await run("sticky on --window-id 1")
        await run("sticky on --window-id 2")
        await run("move-workspace-to-monitor --swap right")
        XCTAssertTrue(sortedMonitors[0].activeWorkspace === b)
        XCTAssertTrue(sortedMonitors[1].activeWorkspace === a)
        XCTAssertTrue(leftWindow.nodeWorkspace === b)
        XCTAssertTrue(rightWindow.nodeWorkspace === a)
        XCTAssertEqual(leftWindow.nodeMonitor?.displayId, 10)
        XCTAssertEqual(rightWindow.nodeMonitor?.displayId, 20)
    }

    func testMovingWorkspaceKeepsStickyWindowOnReplacementWorkspace() async {
        let (a, _) = twoMonitors()
        let window = makeWindow()
        await run("sticky")
        await run("move-workspace-to-monitor right")
        XCTAssertTrue(sortedMonitors[1].activeWorkspace === a)
        XCTAssertTrue(window.nodeWorkspace === sortedMonitors[0].activeWorkspace)
        XCTAssertEqual(window.nodeMonitor?.displayId, 10)
    }

    func testExplicitMoveToMonitorReanchorsAndPreservesSticky() async throws {
        let (_, b) = twoMonitors()
        let window = makeWindow()
        await run("sticky")
        await run("move-node-to-monitor right")
        XCTAssertTrue(window.isSticky)
        XCTAssertTrue(window.nodeWorkspace === b)
        XCTAssertEqual(window.stickyAnchor?.displayId, 20)
        let actual = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(actual?.minX, 2020)
        XCTAssertEqual(actual?.size, frame.size)
        await run("workspace another")
        XCTAssertTrue(window.nodeWorkspace === b)
    }

    func testExplicitMoveToWorkspaceClearsSticky() async {
        let window = makeWindow()
        await run("sticky")
        await run("move-node-to-workspace destination")
        XCTAssertFalse(window.isSticky)
        XCTAssertTrue(window.isFloating)
        XCTAssertEqual(window.nodeWorkspace?.name, "destination")
    }

    func testDraggingReanchorsInsteadOfFollowingSubsequentFocus() async {
        let (_, b) = twoMonitors()
        let window = makeWindow()
        await run("sticky")
        let moved = frame.copy(\.topLeftX, 2200)
        window.setAxFrame(moved.topLeftCorner, moved.size)
        window.bindAsFloatingWindow(to: b)
        StickyWindows.didMoveWithMouse(window, frame: moved, monitor: sortedMonitors[1])
        await run("workspace elsewhere")
        XCTAssertTrue(window.nodeWorkspace === b)
        XCTAssertEqual(window.stickyAnchor?.displayId, 20)
    }

    func testMonitorDisconnectionFitsFrameOnRemainingDisplayAndDoesNotSnapBack() async throws {
        let (_, b) = twoMonitors()
        let window = TestWindow.new(id: 1, parent: b.rootTilingContainer, rect: Rect(topLeftX: 2700, topLeftY: 800, width: 1100, height: 700))
        check(window.focusWindow())
        await run("sticky")
        let smaller = Rect(topLeftX: 0, topLeftY: 0, width: 800, height: 600)
        setTestMonitorRects([smaller], displayIds: [10])
        await refreshModel_nonCancellable()
        XCTAssertTrue(window.isSticky)
        XCTAssertEqual(window.stickyAnchor?.displayId, 10)
        let actual = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(actual, smaller)
        setTestMonitorRects([left, right], displayIds: [10, 20])
        await refreshModel_nonCancellable()
        XCTAssertEqual(window.stickyAnchor?.displayId, 10)
    }

    func testMonitorRearrangementUsesDisplayIdentityNotCoordinates() async throws {
        let (_, b) = twoMonitors()
        let window = makeWindow()
        await run("sticky")
        setTestMonitorRects([left, right], displayIds: [20, 10])
        await refreshModel_nonCancellable()
        XCTAssertEqual(window.stickyAnchor?.displayId, 10)
        XCTAssertTrue(window.nodeWorkspace === b)
        let actual = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(actual?.minX, 2020)
    }

    func testTransientZeroMonitorsKeepsAnchorAndFrame() async throws {
        _ = twoMonitors()
        let window = makeWindow()
        await run("sticky")
        setTestMonitorRects([])
        await refreshModel_nonCancellable()
        XCTAssertEqual(window.stickyAnchor?.displayId, 10)
        let actual = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(actual, frame)
        setTestMonitorRects([left, right], displayIds: [10, 20])
        await refreshModel_nonCancellable()
        XCTAssertEqual(window.stickyAnchor?.displayId, 10)
    }

    func testTilingAccentFullscreenAndStashClearSticky() async {
        let window = makeWindow()
        for command in ["layout tiling", "accent", "fullscreen", "stash"] {
            await run("sticky on")
            await run(command)
            XCTAssertFalse(window.isSticky, command)
            if window.isStashed { await run("unstash --window-id 1") }
        }
    }

    func testNativeFullscreenSuspendsThenRestoresOnAnchoredMonitorsCurrentWorkspace() async throws {
        let source = focus.workspace
        let window = makeWindow()
        await run("sticky")
        window.isMacosFullscreenForTest = true
        window.layoutReason = .macos(prevParentKind: .floatingWindowsContainer)
        window.bind(to: source.macOsNativeFullscreenWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
        await run("workspace destination")
        XCTAssertTrue(window.nodeWorkspace === source)
        XCTAssertTrue(window.isSticky)
        window.isMacosFullscreenForTest = false
        try await exitMacOsNativeUnconventionalState(window: window, prevParentKind: .floatingWindowsContainer, workspace: source, .nonCancellable)
        await refreshModel_nonCancellable()
        XCTAssertTrue(window.nodeWorkspace === focus.workspace)
        XCTAssertTrue(window.isSticky)
    }

    func testNativeMinimizeSuspendsThenRestoresSticky() async throws {
        let window = makeWindow()
        await run("sticky")
        window.isMacosMinimizedForTest = true
        window.layoutReason = .macos(prevParentKind: .floatingWindowsContainer)
        window.bind(to: macosMinimizedWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
        await run("workspace destination")
        window.isMacosMinimizedForTest = false
        try await exitMacOsNativeUnconventionalState(window: window, prevParentKind: .floatingWindowsContainer, workspace: focus.workspace, .nonCancellable)
        await refreshModel_nonCancellable()
        XCTAssertTrue(window.isSticky)
        XCTAssertTrue(window.nodeWorkspace === focus.workspace)
    }

    func testWindowIdDoesNotChangeFocusedWindow() async {
        let focused = makeWindow()
        let other = TestWindow.new(id: 2, parent: focus.workspace.rootTilingContainer, rect: frame)
        await run("sticky on --window-id 2")
        XCTAssertTrue(other.isSticky)
        XCTAssertTrue(focus.windowOrNil === focused)
    }

    func testEmptyInaccessibleAndUnconventionalWindowsFailWithoutMutation() async {
        let empty = await parseCommand("sticky").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertNotEqual(empty.exitCode.rawValue, 0)
        let window = TestWindow.new(id: 1, parent: focus.workspace.rootTilingContainer)
        check(window.focusWindow())
        let inaccessible = await parseCommand("sticky").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertNotEqual(inaccessible.exitCode.rawValue, 0)
        XCTAssertFalse(window.isSticky)
        window.isMacosFullscreenForTest = true
        let fullscreen = await parseCommand("sticky").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertNotEqual(fullscreen.exitCode.rawValue, 0)
        XCTAssertFalse(window.isSticky)
        window.isMacosFullscreenForTest = false
        await run("stash")
        let stashed = await parseCommand("sticky").cmdOrDie.run(.defaultEnv.withWindowId(1), .emptyStdin)
        XCTAssertNotEqual(stashed.exitCode.rawValue, 0)
        XCTAssertFalse(window.isSticky)
    }

    func testClosedWindowCacheRestoresStickyMetadata() async throws {
        let workspace = focus.workspace
        let old = makeWindow()
        await run("sticky")
        cacheClosedWindowIfNeeded()
        old.unbindFromParent()
        let restored = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, rect: frame)
        let didRestore = try await restoreClosedWindowsCacheIfNeeded(newlyDetectedWindow: restored)
        XCTAssertTrue(didRestore)
        XCTAssertTrue(restored.isSticky)
        XCTAssertTrue(restored.isFloating)
        await run("workspace destination")
        XCTAssertTrue(restored.nodeWorkspace === focus.workspace)
    }

    func testListWindowsAndTestExposeStickyState() async {
        _ = makeWindow()
        await run("sticky")
        let listed = await parseCommand("list-windows --all --format '%{window-state}'").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(listed.stdout, ["sticky"])
        await run("test %{window-state} = sticky")
    }

    @discardableResult
    private func makeWindow() -> TestWindow {
        let window = TestWindow.new(id: 1, parent: focus.workspace.rootTilingContainer, rect: frame)
        check(window.focusWindow())
        return window
    }

    private func twoMonitors() -> (Workspace, Workspace) {
        setTestMonitorRects([left, right], displayIds: [10, 20])
        gcMonitors()
        let a = Workspace.get(byName: "A")
        let b = Workspace.get(byName: "B")
        check(sortedMonitors[0].setActiveWorkspace(a))
        check(sortedMonitors[1].setActiveWorkspace(b))
        check(a.focusWorkspace())
        return (a, b)
    }

    private func run(_ command: String, file: StaticString = #filePath, line: UInt = #line) async {
        let result = await parseCommand(command).cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(result.exitCode.rawValue, 0, "\(command): \(result.stderr)", file: file, line: line)
    }
}
