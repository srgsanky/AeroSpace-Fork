import AppKit
import Common
import SwiftUI

/// Briefly announces the focused workspace and the focused app. 'switch-tile-placement' config option controls the position
@MainActor
final class SwitchTiles {
    static let shared = SwitchTiles()
    private lazy var mainPanel = WorkspaceSwitchPanel()
    /// Used only when the focused app tile is shown separately from the workspace tile
    private lazy var separateAppPanel = WorkspaceSwitchPanel()
    private var dismissTask: Task<Void, Never>?
    private var isWorkspaceTileVisible = false
    private var pendingTiles: PendingTiles? = nil

    private struct PendingTiles {
        let withWorkspaceTile: Bool
    }

    private init() {}

    func showWorkspace(_ focus: LiveFocus) {
        showOrPostpone(focus, withWorkspaceTile: true)
    }

    /// Focus moved to another window of the same workspace.
    /// If the workspace tile is still on screen, keep it to avoid moving the app tile while it's being read.
    func showFocusedApp(_ focus: LiveFocus) {
        let withWorkspaceTile = isWorkspaceTileVisible || pendingTiles?.withWorkspaceTile == true
        if focus.windowOrNil == nil && !withWorkspaceTile {
            dismiss()
        } else {
            showOrPostpone(focus, withWorkspaceTile: withWorkspaceTile)
        }
    }

    /// Should be called once windows are laid out
    func showPendingTiles() async {
        if pendingTiles == nil { return }
        let focusBefore = focus
        let windowRect: Rect?
        do {
            windowRect = try await focusBefore.windowOrNil?.getRectAfterLayout()
        } catch {
            return // The session is canceled. The next session shows the tiles
        }
        // Another session could have shown the tiles or changed the focus while the window rect was being requested
        guard let pendingTiles, focusBefore == focus else { return }
        show(focusBefore, withWorkspaceTile: pendingTiles.withWorkspaceTile, windowRect: windowRect)
    }

    private func showOrPostpone(_ focus: LiveFocus, withWorkspaceTile: Bool) {
        if config.switchTilePlacement.dependsOnFocusedWindow && focus.windowOrNil != nil {
            // Windows are laid out after the focus change is announced. The current window position may be outdated
            pendingTiles = PendingTiles(withWorkspaceTile: withWorkspaceTile)
        } else {
            show(focus, withWorkspaceTile: withWorkspaceTile, windowRect: nil)
        }
    }

    private func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        pendingTiles = nil
        isWorkspaceTileVisible = false
        mainPanel.orderOut(nil)
        separateAppPanel.orderOut(nil)
    }

    private func show(_ focus: LiveFocus, withWorkspaceTile: Bool, windowRect: Rect?) {
        let placement = config.switchTilePlacement
        guard let anchors = placement.anchors(windowRect: windowRect) else {
            dismiss()
            return
        }
        dismissTask?.cancel()
        pendingTiles = nil
        isWorkspaceTileVisible = withWorkspaceTile

        let visibleRect = focus.workspace.workspaceMonitor.visibleRect
        let workspace = withWorkspaceTile ? focus.workspace.name : nil
        let focusedApp = focus.windowOrNil.map { FocusedAppInfo($0.app) }
        if anchors.workspace == anchors.focusedApp {
            mainPanel.show(workspace, focusedApp, placement.arrangement, anchors.workspace, in: visibleRect)
            separateAppPanel.orderOut(nil)
        } else {
            mainPanel.show(workspace, nil, placement.arrangement, anchors.workspace, in: visibleRect)
            separateAppPanel.show(nil, focusedApp, placement.arrangement, anchors.focusedApp, in: visibleRect)
        }

        dismissTask = Task.startUnstructured { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(1.2))
            } catch {
                return
            }
            self?.dismiss()
        }
    }
}

extension Window {
    @MainActor
    fileprivate func getRectAfterLayout() async throws -> Rect? {
        if parent is TilingContainer, let lastAppliedLayoutPhysicalRect { return lastAppliedLayoutPhysicalRect }
        return try await getAxRect(.cancellable)
    }
}

enum SwitchTileAnchor: Equatable {
    case topLeft, topCenter, center, bottomCenter
    case centerOf(Rect)
}

enum SwitchTileArrangement {
    case column, leadingColumn, row
}

extension SwitchTilePlacement {
    var dependsOnFocusedWindow: Bool {
        switch self {
            case .workspaceTopAppOnWindow, .focusedWindow: true
            case .topCenter, .center, .bottomCenter, .topLeft, .topRow, .workspaceTopAppBottom, .noTiles: false
        }
    }

    var arrangement: SwitchTileArrangement {
        switch self {
            case .topLeft: .leadingColumn
            case .topRow: .row
            case .topCenter, .center, .bottomCenter, .workspaceTopAppBottom, .workspaceTopAppOnWindow, .focusedWindow, .noTiles: .column
        }
    }

    /// Tiles with equal anchors are shown together. nil means that the tiles are turned off
    func anchors(windowRect: Rect?) -> (workspace: SwitchTileAnchor, focusedApp: SwitchTileAnchor)? {
        let window: SwitchTileAnchor = windowRect.map { .centerOf($0) } ?? .center
        return switch self {
            case .topCenter, .topRow: (.topCenter, .topCenter)
            case .center: (.center, .center)
            case .bottomCenter: (.bottomCenter, .bottomCenter)
            case .topLeft: (.topLeft, .topLeft)
            case .workspaceTopAppBottom: (.topCenter, .bottomCenter)
            case .workspaceTopAppOnWindow: (.topCenter, window)
            case .focusedWindow: (window, window)
            case .noTiles: nil
        }
    }
}

final class WorkspaceSwitchPanel: NSPanelHud {
    private static let screenMargin: CGFloat = 20

    override init() {
        super.init()
        ignoresMouseEvents = true
        isOpaque = false
    }

    fileprivate func show(
        _ workspace: String?,
        _ focusedApp: FocusedAppInfo?,
        _ arrangement: SwitchTileArrangement,
        _ anchor: SwitchTileAnchor,
        in visibleRect: Rect,
    ) {
        if workspace == nil && focusedApp == nil {
            orderOut(nil)
            return
        }
        let controller = Self.makeContentController(
            workspace: workspace,
            focusedApp: focusedApp,
            arrangement: arrangement,
            maxWidth: max(1, visibleRect.width - Self.screenMargin * 2),
        )
        contentViewController = controller
        setFrame(Self.frame(in: visibleRect, contentSize: controller.preferredContentSize, anchor: anchor), display: true)
        orderFrontRegardless()
    }

    static func makeContentController(
        workspace: String?,
        focusedApp: FocusedAppInfo?,
        arrangement: SwitchTileArrangement = .column,
        maxWidth: CGFloat,
    ) -> NSHostingController<WorkspaceSwitchView> {
        let controller = NSHostingController(rootView: WorkspaceSwitchView(
            workspace: workspace,
            focusedApp: focusedApp,
            arrangement: arrangement,
        ))
        controller.sizingOptions = []
        controller.preferredContentSize = controller.sizeThatFits(in: CGSize(
            width: maxWidth,
            height: .greatestFiniteMagnitude,
        ))
        // AppKit may first lay out this content at the previous, narrower panel width.
        controller.rootView.width = ceil(controller.preferredContentSize.width)
        return controller
    }

    static func frame(in visibleRect: Rect, contentSize: CGSize, anchor: SwitchTileAnchor = .topCenter) -> NSRect {
        let margin = screenMargin
        let width = min(ceil(contentSize.width), max(0, visibleRect.width - margin * 2))
        let height = ceil(contentSize.height)

        let minX = visibleRect.minX + margin
        let minY = visibleRect.minY + margin
        let maxX = max(minX, visibleRect.maxX - margin - width)
        let maxY = max(minY, visibleRect.maxY - margin - height)
        let centerX = visibleRect.center.x - width / 2
        let topLeft = switch anchor {
            case .topLeft: CGPoint(x: minX, y: minY)
            case .topCenter: CGPoint(x: centerX, y: minY)
            case .center: CGPoint(x: centerX, y: visibleRect.center.y - height / 2)
            case .bottomCenter: CGPoint(x: centerX, y: maxY)
            case .centerOf(let rect):
                // A window can be partially off-screen
                CGPoint(
                    x: (rect.center.x - width / 2).coerce(in: minX ... maxX),
                    y: (rect.center.y - height / 2).coerce(in: minY ... maxY),
                )
        }
        return NSRect(x: topLeft.x, y: mainMonitor.height - topLeft.y - height, width: width, height: height)
    }
}

struct FocusedAppInfo {
    let name: String
    let icon: NSImage?
}

extension FocusedAppInfo {
    init(_ app: any AbstractApp) {
        self.init(
            name: app.name ?? "Unknown application",
            icon: NSRunningApplication(processIdentifier: app.pid)?.icon,
        )
    }
}

struct WorkspaceSwitchView: View {
    static let workspaceNameFontSize: CGFloat = 56

    let workspace: String?
    let focusedApp: FocusedAppInfo?
    let arrangement: SwitchTileArrangement
    var width: CGFloat? = nil

    private var layout: AnyLayout {
        switch arrangement {
            case .column: AnyLayout(VStackLayout(spacing: 8))
            case .leadingColumn: AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            case .row: AnyLayout(HStackLayout(spacing: 8))
        }
    }

    var body: some View {
        layout {
            if let workspace {
                Text("Workspace \(Text(verbatim: workspace).font(.system(size: Self.workspaceNameFontSize, weight: .semibold)))")
                    .font(.system(size: 14, weight: .medium))
                    .bannerTile()
            }
            if let focusedApp {
                HStack(spacing: 10) {
                    FocusedAppIcon(app: focusedApp)
                        .frame(width: 40, height: 40)
                    Text(verbatim: focusedApp.name)
                        .font(.system(size: 20, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .bannerTile()
                .layoutPriority(1)
            }
        }
        .frame(width: width)
    }
}

struct FocusedAppIcon: View {
    let app: FocusedAppInfo

    var body: some View {
        if let icon = app.icon {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "macwindow")
                .font(.system(size: 28))
        }
    }
}

extension View {
    fileprivate func bannerTile() -> some View {
        multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}
