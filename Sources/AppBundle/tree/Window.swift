import AppKit
import Common

open class Window: TreeNode, Hashable {
    let windowId: UInt32
    let app: any AbstractApp
    var lastFloatingSize: CGSize?
    var needsInitialFloatingPlacement = false
    private var prevUnhiddenProportionalPositionInsideWorkspaceRect: CGPoint?
    var isAccent: Bool = false
    var stickyAnchor: StickyWindowAnchor?
    var isSticky: Bool { stickyAnchor != nil }
    /// Monotonic session-local ordering assigned by `StashedWindows` while this window is stashed.
    var stashOrder: UInt64? = nil
    var isFullscreen: Bool = false
    var noOuterGapsInFullscreen: Bool = false
    var layoutReason: LayoutReason = .standard

    @MainActor
    init(id: UInt32, _ app: any AbstractApp, lastFloatingSize: CGSize?, parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) {
        self.windowId = id
        self.app = app
        self.lastFloatingSize = lastFloatingSize
        super.init(parent: parent, adaptiveWeight: adaptiveWeight, index: index)
    }

    @MainActor static func get(byId windowId: UInt32) -> Window? { // todo make non optional
        isUnitTest
            ? Workspace.all.flatMap { $0.allLeafWindowsRecursive }.first(where: { $0.windowId == windowId })
            : MacWindow.allWindowsMap[windowId]
    }

    @MainActor
    func closeAxWindow() { die("Not implemented") }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(windowId)
    }

    func getAxSize(_ cm: CancellationMode) async throws -> CGSize? { die("Not implemented") }
    func getTitle(_ cm: CancellationMode) async throws -> String { die("Not implemented") }
    func isMacosFullscreen(_ cm: CancellationMode) async throws -> Bool { false }
    func isMacosMinimized(_ cm: CancellationMode) async throws -> Bool { false } // todo replace with enum MacOsWindowNativeState { normal, fullscreen, invisible }
    @MainActor func isWindowOfMacosHiddenApp() -> Bool { false }
    @MainActor func parkForStash(in corner: OptimalHideCorner) async throws {}
    @MainActor func clearCornerParkingForRestore() { unhideFromCorner() }
    var isHiddenInCorner: Bool { prevUnhiddenProportionalPositionInsideWorkspaceRect != nil }
    @MainActor func nativeFocus() { die("Not implemented") }
    func getAxRect(_ cm: CancellationMode) async throws -> Rect? { die("Not implemented") }
    func getCenter(_ cm: CancellationMode) async throws -> CGPoint? { try await getAxRect(cm)?.center }

    func setAxFrame(_ topLeft: CGPoint?, _ size: CGSize?) { die("Not implemented") }
}

enum LayoutReason: Equatable {
    case standard
    /// Reason for the cur temp layout is macOS native fullscreen, minimize, or hide
    case macos(prevParentKind: NonLeafTreeNodeKind)
}

extension Window {
    @discardableResult
    @MainActor
    func savePositionBeforeHiding(_ cm: CancellationMode) async throws -> Bool {
        if isHiddenInCorner { return true }
        guard let windowRect = try await getAxRect(cm) else { return false }
        // A refresh can park the window while this frame is being read.
        if isHiddenInCorner { return true }

        let monitorRect = windowRect.center.monitorApproximation.rect
        let absolutePoint = windowRect.topLeftCorner - monitorRect.topLeftCorner
        prevUnhiddenProportionalPositionInsideWorkspaceRect = CGPoint(
            x: absolutePoint.x / monitorRect.width,
            y: absolutePoint.y / monitorRect.height,
        )
        if isFloating {
            lastFloatingSize = windowRect.size
        }
        return true
    }

    @MainActor
    func unhideFromCorner() {
        guard let savedPosition = prevUnhiddenProportionalPositionInsideWorkspaceRect,
              let nodeWorkspace, let parent
        else { return }

        switch getChildParentRelation(child: self, parent: parent) {
            case .floatingWindow:
                // The app can hide before the tree reflects its native state.
                guard !isWindowOfMacosHiddenApp() else { return }
                let workspaceRect = nodeWorkspace.workspaceMonitor.rect
                let restoredX = workspaceRect.minX + workspaceRect.width * savedPosition.x
                let restoredY = workspaceRect.minY + workspaceRect.height * savedPosition.y
                // https://github.com/nikitabobko/AeroSpace/issues/1519
                let maxX = max(workspaceRect.minX, workspaceRect.maxX - (lastFloatingSize?.width ?? 0))
                let maxY = max(workspaceRect.minY, workspaceRect.maxY - (lastFloatingSize?.height ?? 0))
                setAxFrame(CGPoint(
                    x: restoredX.coerce(in: workspaceRect.minX ... maxX),
                    y: restoredY.coerce(in: workspaceRect.minY ... maxY),
                ), nil)
            case .macosNativeHiddenAppWindow:
                return // Restore once the app is visible and the window is floating again.
            case .macosNativeFullscreenWindow, .macosNativeMinimizedWindow, .macosPopupWindow,
                 .stashedWindow, .tiling, .rootTilingContainer, .shimContainerRelation: break
        }
        prevUnhiddenProportionalPositionInsideWorkspaceRect = nil
    }

    /// Normal floating layout includes sticky windows; native states temporarily suspend it.
    var isFloating: Bool {
        switch windowParentCases {
            case .floatingWindowsContainer: true
            case .macosFullscreenWindowsContainer: false
            case .macosHiddenAppsWindowsContainer: false
            case .macosMinimizedWindowsContainer: false
            case .macosPopupWindowsContainer: false
            case .stashedWindowsContainer: false
            case .tilingContainer: false
            case .unbound: false
        }
    }

    @discardableResult
    @MainActor
    func bindAsFloatingWindow(to workspace: Workspace) -> BindingData? {
        bind(to: workspace.floatingWindowsContainer, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
    }

    @MainActor
    func returnToTiling(on workspace: Workspace, _ cm: CancellationMode) async throws {
        lastFloatingSize = (try? await getAxSize(cm)) ?? lastFloatingSize
        isAccent = false
        stickyAnchor = nil
        try await relayoutWindow(on: workspace, cm, forceTile: true)
    }

    var isStashed: Bool {
        if case .stashedWindowsContainer = windowParentCases { true } else { false }
    }

    func asMacWindow() -> MacWindow { self as! MacWindow }
}
