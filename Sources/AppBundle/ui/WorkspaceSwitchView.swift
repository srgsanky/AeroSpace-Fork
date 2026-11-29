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
        let controller = NSHostingController(rootView: WorkspaceSwitchView(workspace: workspace))
        controller.sizingOptions = []
        let contentSize = controller.sizeThatFits(in: CGSize(
            width: max(1, monitor.visibleRect.width - Self.screenMargin * 2),
            height: .greatestFiniteMagnitude,
        ))
        let panelFrame = Self.frame(in: monitor.visibleRect, contentSize: contentSize)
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

    var body: some View {
        Text("Workspace \(workspace)")
            .font(.system(size: 14, weight: .medium))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}
