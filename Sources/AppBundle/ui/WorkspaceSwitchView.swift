import AppKit
import Common
import SwiftUI

final class WorkspaceSwitchPanel: NSPanelHud {
    @MainActor static let shared = WorkspaceSwitchPanel()
    private static let screenMargin: CGFloat = 20
    private var dismissTask: Task<Void, Never>?
    private var hasWorkspaceTile = false

    override private init() {
        super.init()
        ignoresMouseEvents = true
        isOpaque = false
    }

    func showWorkspace(_ focus: LiveFocus) {
        show(focus, withWorkspaceTile: true)
    }

    /// Focus moved to another window of the same workspace.
    /// If the workspace tile is still on screen, keep it to avoid moving the app tile while it's being read.
    func showFocusedApp(_ focus: LiveFocus) {
        let withWorkspaceTile = isVisible && hasWorkspaceTile
        if focus.windowOrNil == nil && !withWorkspaceTile {
            dismiss()
        } else {
            show(focus, withWorkspaceTile: withWorkspaceTile)
        }
    }

    private func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        orderOut(nil)
    }

    private func show(_ focus: LiveFocus, withWorkspaceTile: Bool) {
        dismissTask?.cancel()
        hasWorkspaceTile = withWorkspaceTile
        let visibleRect = focus.workspace.workspaceMonitor.visibleRect
        let controller = Self.makeContentController(
            workspace: withWorkspaceTile ? focus.workspace.name : nil,
            focusedApp: focus.windowOrNil.map { FocusedAppInfo($0.app) },
            maxWidth: max(1, visibleRect.width - Self.screenMargin * 2),
        )
        contentViewController = controller
        setFrame(Self.frame(in: visibleRect, contentSize: controller.preferredContentSize), display: true)
        orderFrontRegardless()

        dismissTask = Task.startUnstructured { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(1.2))
            } catch {
                return
            }
            self?.dismiss()
        }
    }

    static func makeContentController(
        workspace: String?,
        focusedApp: FocusedAppInfo?,
        maxWidth: CGFloat,
    ) -> NSHostingController<WorkspaceSwitchView> {
        let controller = NSHostingController(rootView: WorkspaceSwitchView(workspace: workspace, focusedApp: focusedApp))
        controller.sizingOptions = []
        controller.preferredContentSize = controller.sizeThatFits(in: CGSize(
            width: maxWidth,
            height: .greatestFiniteMagnitude,
        ))
        // AppKit may first lay out this content at the previous, narrower panel width.
        controller.rootView.width = ceil(controller.preferredContentSize.width)
        return controller
    }

    static func frame(in visibleRect: Rect, contentSize: CGSize) -> NSRect {
        let margin = screenMargin
        let width = min(ceil(contentSize.width), max(0, visibleRect.width - margin * 2))
        let height = ceil(contentSize.height)
        return NSRect(
            x: visibleRect.minX + (visibleRect.width - width) / 2,
            y: mainMonitor.height - visibleRect.minY - margin - height,
            width: width,
            height: height,
        )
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
    let workspace: String?
    let focusedApp: FocusedAppInfo?
    var width: CGFloat? = nil

    var body: some View {
        VStack(spacing: 8) {
            if let workspace {
                Text("Workspace \(Text(verbatim: workspace).font(.system(size: 56, weight: .semibold)))")
                    .font(.system(size: 14, weight: .medium))
                    .bannerTile()
            }
            if let focusedApp {
                HStack(spacing: 10) {
                    icon(of: focusedApp)
                        .frame(width: 40, height: 40)
                    Text(verbatim: focusedApp.name)
                        .font(.system(size: 20, weight: .medium))
                }
                .bannerTile()
            }
        }
        .frame(width: width)
    }

    @ViewBuilder
    private func icon(of app: FocusedAppInfo) -> some View {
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
