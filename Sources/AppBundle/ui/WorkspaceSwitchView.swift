import AppKit
import Common
import SwiftUI

final class WorkspaceSwitchPanel: NSPanelHud {
    @MainActor static let shared = WorkspaceSwitchPanel()
    private static let screenMargin: CGFloat = 20
    private var dismissTask: Task<Void, Never>?

    override private init() {
        super.init()
        ignoresMouseEvents = true
        isOpaque = false
    }

    func show(workspace: String, on monitor: Monitor) {
        dismissTask?.cancel()
        let controller = Self.makeContentController(
            workspace: workspace,
            maxWidth: max(1, monitor.visibleRect.width - Self.screenMargin * 2),
        )
        let panelFrame = Self.frame(in: monitor.visibleRect, contentSize: controller.preferredContentSize)
        contentViewController = controller
        setFrame(panelFrame, display: true)
        orderFrontRegardless()

        dismissTask = Task.startUnstructured { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(1.2))
            } catch {
                return
            }
            self?.orderOut(nil)
            self?.dismissTask = nil
        }
    }

    static func makeContentController(workspace: String, maxWidth: CGFloat) -> NSHostingController<WorkspaceSwitchView> {
        let controller = NSHostingController(rootView: WorkspaceSwitchView(workspace: workspace))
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

struct WorkspaceSwitchView: View {
    let workspace: String
    var width: CGFloat? = nil

    var body: some View {
        Text("Workspace \(Text(verbatim: workspace).font(.system(size: 56, weight: .semibold)))")
            .font(.system(size: 14, weight: .medium))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(width: width)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}
