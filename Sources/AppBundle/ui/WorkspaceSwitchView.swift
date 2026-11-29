import AppKit
import Common
import SwiftUI

final class WorkspaceSwitchPanel: NSPanelHud {
    @MainActor static let shared = WorkspaceSwitchPanel()
    private var dismissTask: Task<Void, Never>?

    override private init() {
        super.init()
        ignoresMouseEvents = true
        isOpaque = false
    }

    func show(workspace: String, on monitor: Monitor) {
        dismissTask?.cancel()
        let hostingView = NSHostingView(rootView: WorkspaceSwitchView(workspace: workspace))
        let panelFrame = Self.frame(in: monitor.visibleRect, contentSize: hostingView.fittingSize)
        hostingView.frame = NSRect(origin: .zero, size: panelFrame.size)
        contentView = hostingView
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
        let margin: CGFloat = 20
        let width = min(contentSize.width, max(0, visibleRect.width - margin * 2))
        return NSRect(
            x: visibleRect.minX + (visibleRect.width - width) / 2,
            y: mainMonitor.height - visibleRect.minY - margin - contentSize.height,
            width: width,
            height: contentSize.height,
        )
    }
}

private struct WorkspaceSwitchView: View {
    let workspace: String

    var body: some View {
        Text("Switched to workspace \(workspace)")
            .font(.system(size: 14, weight: .medium))
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
    }
}
