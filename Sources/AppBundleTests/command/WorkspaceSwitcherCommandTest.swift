@testable import AppBundle
import AppKit
import Common
import HotKey
import XCTest

@MainActor
final class WorkspaceSwitcherCommandTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        _prevFocusedWorkspaceName = nil
    }

    func testParse() {
        testParseSingleCommandSucc("workspace-switcher", WorkspaceSwitcherCmdArgs(rawArgs: []))
    }

    func testDefaultConfigBinding() {
        let binding = defaultConfig.modes[mainModeId]?.bindings["alt-tab"]
        assertTrue(binding?.commands.flatten().singleOrNil() is WorkspaceSwitcherCommand)
    }

    func testWorkspacesAreOrderedByRecency() async {
        for (id, name) in ["a", "b", "c", "d"].enumerated() {
            TestWindow.new(id: UInt32(id), parent: Workspace.get(byName: name).rootTilingContainer)
        }
        await visit("c", "a", "b", "a")

        // "d" has never been focused
        assertEquals(workspacesForSwitcher.map(\.name), ["a", "b", "c", "d"])
        await visit("c")
        assertEquals(workspacesForSwitcher.map(\.name), ["c", "a", "b", "d"])
    }

    func testEmptyWorkspacesAreSkippedUnlessPreviouslyFocused() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        config.persistentWorkspaces = ["x", "y", "z"]
        await visit("x", "y", "a")
        Workspace.garbageCollectUnusedWorkspaces()

        assertEquals(workspacesForSwitcher.map(\.name), ["a", "y"])
    }

    func testWorkspaceWithOnlyStashedWindowsIsListed() async throws {
        let workspace = Workspace.get(byName: "a")
        let window = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        try await StashedWindows.stash(window)
        await visit("a", "b")

        assertEquals(workspacesForSwitcher.map(\.name), ["b", "a"])
        let apps = WorkspaceSwitcherEntry(workspace).apps
        assertEquals(apps.map(\.info.name), ["bobko.AeroSpace.test-app"])
        assertEquals(apps.map(\.isHidden), [true])
    }

    func testAppHiddenByMacosIsListed() {
        let workspace = Workspace.get(byName: "a")
        let window = TestWindow.new(id: 1, parent: workspace.macOsNativeHiddenAppsWindowsContainer)
        window.isWindowOfMacosHiddenAppForTest = true

        assertEquals(WorkspaceSwitcherEntry(workspace).apps.map(\.isHidden), [true])
    }

    func testAppsAreListedOnceAndHiddenAppsGoLast() {
        let mail = FakeApp(pid: 1, name: "Mail")
        let safari = FakeApp(pid: 2, name: "Safari")
        let notes = FakeApp(pid: 3, name: "Notes")
        let entry = WorkspaceSwitcherEntry(workspaceName: "a", windows: [
            (mail, true), (safari, true), (notes, false), (safari, false), (notes, false),
        ])

        assertEquals(entry.apps.map(\.info.name), ["Notes", "Safari", "Mail"])
        assertEquals(entry.apps.map(\.isHidden), [false, false, true])
    }

    func testReleasedHotkeyFocusesPreviousWorkspace() async {
        await visit("a", "b")

        for expected in ["a", "b"] {
            let result = await parseCommand("workspace-switcher").cmdOrDie.run(.defaultEnv, .emptyStdin)
            await checkOnFocusChangedCallbacks_nonCancellable()
            assertEquals(result.exitCode.rawValue, 0)
            assertEquals(focus.workspace.name, expected)
        }
        assertFalse(WorkspaceSwitcherController.shared.isOpen)
    }

    func testReleasedHotkeyFailsWithoutOtherWorkspaces() async {
        let result = await parseCommand("workspace-switcher").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 2)
    }

    func testSelectionStartsAtPreviousWorkspaceAndWraps() {
        let model = WorkspaceSwitcherModel()
        model.reset(["a", "b", "c"].map { WorkspaceSwitcherEntry(workspaceName: $0, windows: []) })

        assertEquals(model.selectedWorkspaceName, "b")
        model.selectNext()
        assertEquals(model.selectedWorkspaceName, "c")
        model.selectNext()
        assertEquals(model.selectedWorkspaceName, "a")
        model.selectPrevious()
        assertEquals(model.selectedWorkspaceName, "c")
    }

    func testSelectionWithSingleWorkspace() {
        let model = WorkspaceSwitcherModel()
        model.reset([WorkspaceSwitcherEntry(workspaceName: "a", windows: [])])

        assertEquals(model.selectedWorkspaceName, "a")
        model.selectNext()
        assertEquals(model.selectedWorkspaceName, "a")
    }

    func testHotkeysFollowHeldModifiers() {
        let hotkeys = WorkspaceSwitcherHotkey.all(heldModifiers: [.option], config.keyMapping.resolve())
        func action(_ modifiers: NSEvent.ModifierFlags, _ key: Key) -> WorkspaceSwitcherAction? {
            hotkeys.first { $0.modifiers == modifiers && $0.key == key }?.action
        }

        assertEquals(action([.option], .tab), .selectNext)
        assertEquals(action([.option, .shift], .tab), .selectPrevious)
        assertEquals(action([.option], .j), .selectNext)
        assertEquals(action([.option], .k), .selectPrevious)
        assertEquals(action([.option], .return), .commit)
        assertEquals(action([.option], .escape), .cancel)
        assertNil(action([], .tab))
        assertNil(action([.command], .tab))
    }

    func testBindingsRunNormallyWhileSwitcherIsClosed() {
        let binding = HotkeyBinding([.option], .tab, .cmd(WorkspaceSwitcherCommand(args: WorkspaceSwitcherCmdArgs(rawArgs: []))))
        assertFalse(WorkspaceSwitcherController.shared.handleHotkey(binding))
    }

    func testAppsThatDoNotFitAreCounted() {
        let apps = (1 ... 20).map { FakeApp(pid: $0, name: "App \($0)") }
        let entries = [
            WorkspaceSwitcherEntry(workspaceName: "a", windows: apps.map { ($0, false) }),
            WorkspaceSwitcherEntry(workspaceName: "b", windows: [(apps[0], false)]),
        ]
        for visibleSize in [CGSize(width: 1920, height: 1055), CGSize(width: 600, height: 800)] {
            let layout = WorkspaceSwitcherLayout(entries, in: visibleSize)
            let (shown, overflowCount) = layout.split(entries[0].apps)

            XCTAssertLessThanOrEqual(layout.size.width, visibleSize.width)
            assertEquals(shown.count, layout.iconsInRow - 1)
            assertEquals(shown.count + overflowCount, 20)
            assertEquals(layout.split(entries[1].apps).overflowCount, 0)
        }
    }

    func testRowsShrinkToFitScreen() {
        func layout(workspaces: Int) -> WorkspaceSwitcherLayout {
            let entries = (1 ... workspaces).map { WorkspaceSwitcherEntry(workspaceName: "\($0)", windows: []) }
            return WorkspaceSwitcherLayout(entries, in: CGSize(width: 1280, height: 700))
        }

        assertEquals(layout(workspaces: 3).scale, 1)
        assertEquals(layout(workspaces: 3).nameFontSize, WorkspaceSwitchView.workspaceNameFontSize)
        XCTAssertLessThan(layout(workspaces: 9).scale, 1)
        for workspaces in [1, 3, 9, 50] {
            XCTAssertLessThan(layout(workspaces: workspaces).size.height, 700)
        }
        // Rows must stay readable. The list scrolls instead
        assertEquals(layout(workspaces: 50).scale, 0.5)
    }

    private func visit(_ workspaces: String...) async {
        for name in workspaces {
            assertTrue(Workspace.get(byName: name).focusWorkspace())
            await checkOnFocusChangedCallbacks_nonCancellable()
        }
    }
}

private final class FakeApp: AbstractApp {
    let pid: Int32
    let name: String?
    let rawAppBundleId: String? = nil
    let execPath: String? = nil
    let bundlePath: String? = nil

    init(pid: Int32, name: String) {
        self.pid = pid
        self.name = name
    }

    @MainActor func getFocusedWindow(_ cm: CancellationMode) -> Window? { nil }
}
