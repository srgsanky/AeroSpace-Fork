import AppKit
import Common

/// Session-local monitor identity and the last known onscreen frame. Never use the monitor's
/// left-to-right index as identity: it changes when displays are rearranged or disconnected.
struct StickyWindowAnchor: Equatable, Sendable {
    let displayId: CGDirectDisplayID?
    let monitorRect: Rect
    let frame: Rect

    init(monitor: Monitor, frame: Rect) {
        displayId = monitor.displayId
        monitorRect = monitor.rect
        self.frame = frame
    }

    func resolve(in monitors: [Monitor]) -> Monitor? {
        if let displayId {
            return monitors.first { $0.displayId == displayId } ?? monitors.first(where: \.isMain) ?? monitors.first
        }
        return monitors.first { $0.rect.topLeftCorner == monitorRect.topLeftCorner }
            ?? monitors.first(where: \.isMain) ?? monitors.first
    }
}

/// The seam for sticky membership, monitor anchoring, and workspace reconciliation.
/// Windows remain ordinary floating tree leaves, owned by their monitor's visible workspace.
@MainActor
enum StickyWindows {
    static func set(_ window: Window, enabled: Bool) async throws {
        if !enabled {
            window.stickyAnchor = nil
            return
        }
        if window.isSticky { return }
        guard window.layoutReason == .standard,
              window.parent is TilingContainer || window.parent is FloatingWindowsContainer,
              let workspace = window.nodeWorkspace
        else { throw StickyWindowError.ineligible(window.windowId) }
        guard try await !window.isMacosFullscreen(.nonCancellable),
              try await !window.isMacosMinimized(.nonCancellable),
              !window.isWindowOfMacosHiddenApp()
        else { throw StickyWindowError.ineligible(window.windowId) }
        guard let frame = try await window.getAxRect(.nonCancellable) else {
            throw StickyWindowError.inaccessible(window.windowId)
        }
        // An explicitly targeted invisible window belongs to its workspace's monitor, not the
        // screen corner in which AeroSpace has parked it.
        let monitor = workspace.isVisible ? frame.center.monitorApproximation : workspace.workspaceMonitor
        let wasHidden = window.isHiddenInCorner
        let restoredFrame = wasHidden
            ? Rect(topLeftX: monitor.visibleRect.minX, topLeftY: monitor.visibleRect.minY, width: frame.width, height: frame.height)
            : frame
        window.clearCornerParkingForRestore()
        window.isAccent = false
        window.isFullscreen = false
        window.stickyAnchor = StickyWindowAnchor(monitor: monitor, frame: restoredFrame)
        bind(window, to: monitor.activeWorkspace)
        if wasHidden {
            window.setAxFrame(restoredFrame.topLeftCorner, restoredFrame.size)
        }
    }

    /// Run after workspace assignments settle, before callbacks, focus synchronization, or hiding.
    /// In particular, do not reconcile between the two halves of a workspace swap.
    static func reconcile() {
        let monitors = monitors
        if monitors.isEmpty { return } // A transient empty screen snapshot is not a disconnect.
        // Read existing containers only: the lazy workspace accessor creates containers and
        // changes MRU even when there are no sticky windows. Transfer most-recent first so an
        // otherwise empty destination keeps the same sticky window focused.
        let windows = Workspace.all.flatMap { workspace in
            workspace.children.compactMap { $0 as? FloatingWindowsContainer }.flatMap { container in
                container.mruChildren.compactMap { $0 as? Window }.filter(\.isSticky)
            }
        }
        for window in windows {
            guard let anchor = window.stickyAnchor, let monitor = anchor.resolve(in: monitors) else { continue }
            if window.nodeWorkspace != monitor.activeWorkspace {
                bind(window, to: monitor.activeWorkspace)
            }
            if anchor.monitorRect != monitor.rect || anchor.displayId != monitor.displayId {
                relocate(window, from: anchor, to: monitor)
            }
        }
    }

    /// Capture real user movement without making sticky windows follow the mouse or global focus.
    static func didMoveWithMouse(_ window: Window, frame: Rect, monitor: Monitor) {
        guard window.isSticky else { return }
        window.stickyAnchor = StickyWindowAnchor(monitor: monitor, frame: frame)
    }

    static func moveToMonitor(_ window: Window, _ monitor: Monitor) {
        guard let anchor = window.stickyAnchor else { return }
        relocate(window, from: anchor, to: monitor)
    }

    /// Read pin geometry before laying out tiles, not afterward. Return the exact frames used
    /// for reservation, including any fitting needed to make an oversized pin usable.
    static func prepareLayout(on workspace: Workspace, gap: CGSize) async throws -> StickyLayout {
        let area = workspace.workspaceMonitor.visibleRectPaddedByOuterGaps
        guard TrayMenuModel.shared.isEnabled else { return StickyLayout(frames: [], tilingRect: area) }
        let candidates = workspace.children.compactMap { $0 as? FloatingWindowsContainer }
            .flatMap { $0.children.compactMap { $0 as? Window } }.filter(\.isSticky)
        for window in candidates { try await rememberFrame(window) }
        let windows = candidates.filter { $0.isSticky && $0.isFloating && $0.nodeWorkspace === workspace && $0.layoutReason == .standard }
        let plan = StickyLayout.make(in: area, frames: windows.map { $0.stickyAnchor.orDie().frame }, gap: gap,
                                     allowRepositioning: isUnitTest || !isLeftMouseButtonDown)
        for (window, frame) in zip(windows, plan.frames) {
            guard let anchor = window.stickyAnchor, anchor.frame != frame,
                  let monitor = anchor.resolve(in: monitors)
            else { continue }
            window.stickyAnchor = StickyWindowAnchor(monitor: monitor, frame: frame)
            window.lastFloatingSize = frame.size
            window.setAxFrame(frame.topLeftCorner, frame.size)
        }
        return plan
    }

    private static func rememberFrame(_ window: Window) async throws {
        guard let anchor = window.stickyAnchor,
              let frame = try await window.getAxRect(.cancellable)
        else { return }
        guard window.stickyAnchor == anchor, window.isFloating else { return }
        // Reconciliation already chose the monitor. Do not infer an anchor from an asynchronous
        // AX frame here; it can still contain a pre-move or pre-disconnection position.
        window.stickyAnchor = StickyWindowAnchor(monitor: anchor.resolve(in: monitors) ?? mainMonitor, frame: frame)
        window.lastFloatingSize = frame.size
    }

    private static func bind(_ window: Window, to workspace: Workspace) {
        let recent = workspace.mostRecentVisibleWindowRecursive
        window.bind(to: workspace.floatingWindowsContainer, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST, updateMru: false)
        // Creating a previously absent floating container also changes workspace MRU.
        recent?.markAsMostRecentChild()
    }

    private static func relocate(_ window: Window, from anchor: StickyWindowAnchor, to monitor: Monitor) {
        let area = monitor.visibleRect
        let oldArea = anchor.monitorRect
        let width = min(anchor.frame.width, area.width)
        let height = min(anchor.frame.height, area.height)
        let xRatio = (anchor.frame.minX - oldArea.minX) / max(oldArea.width, 1)
        let yRatio = (anchor.frame.minY - oldArea.minY) / max(oldArea.height, 1)
        let frame = Rect(
            topLeftX: (monitor.rect.minX + xRatio * monitor.rect.width).coerce(in: area.minX ... max(area.minX, area.maxX - width)),
            topLeftY: (monitor.rect.minY + yRatio * monitor.rect.height).coerce(in: area.minY ... max(area.minY, area.maxY - height)),
            width: width,
            height: height,
        )
        window.stickyAnchor = StickyWindowAnchor(monitor: monitor, frame: frame)
        window.lastFloatingSize = frame.size
        window.setAxFrame(frame.topLeftCorner, frame.size)
    }
}

enum StickyWindowError: Error, LocalizedError {
    case ineligible(UInt32)
    case inaccessible(UInt32)

    var errorDescription: String? {
        switch self {
            case .ineligible(let id): "Can't make window \(id) sticky: it must be tiled or floating, not stashed, minimized, hidden, or native fullscreen"
            case .inaccessible(let id): "Can't access the frame of window \(id)"
        }
    }
}
