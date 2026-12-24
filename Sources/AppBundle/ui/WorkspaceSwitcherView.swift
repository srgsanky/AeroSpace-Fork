import AppKit
import Common
import HotKey
import SwiftUI

/// The focused workspace goes first, the previously focused workspace goes second. Empty workspaces are skipped unless
/// they are visible or previously focused
@MainActor var workspacesForSwitcher: [Workspace] {
    workspacesByRecency.filter { $0.isOccupied || $0.isVisible || $0 == prevFocusedWorkspace }
}

struct WorkspaceSwitcherApp: Identifiable {
    let pid: Int32
    let info: FocusedAppInfo
    /// All windows that the app has in the workspace are stashed, or the app itself is hidden by macOS
    let isHidden: Bool

    var id: Int32 { pid }
}

struct WorkspaceSwitcherEntry: Identifiable {
    /// Don't keep a reference to the Workspace. It can be garbage collected while the switcher is open
    let workspaceName: String
    let apps: [WorkspaceSwitcherApp]

    var id: String { workspaceName }
}

extension WorkspaceSwitcherEntry {
    @MainActor
    init(_ workspace: Workspace) {
        self.init(
            workspaceName: workspace.name,
            windows: workspace.allLeafWindowsRecursive.map { ($0.app, $0.isStashed || $0.isWindowOfMacosHiddenApp()) },
        )
    }

    init(workspaceName: String, windows: [(app: any AbstractApp, isHidden: Bool)]) {
        self.workspaceName = workspaceName
        var seenPids: Set<Int32> = []
        // Visible windows go first. That's why an app is considered hidden only if it has no visible windows
        self.apps = (windows.filter { !$0.isHidden } + windows.filter(\.isHidden))
            .filter { seenPids.insert($0.app.pid).inserted }
            .map { WorkspaceSwitcherApp(pid: $0.app.pid, info: FocusedAppInfo($0.app), isHidden: $0.isHidden) }
    }
}

@MainActor
final class WorkspaceSwitcherModel: ObservableObject {
    @Published private(set) var entries: [WorkspaceSwitcherEntry] = []
    @Published private(set) var selectedIndex = 0

    var selectedWorkspaceName: String? { entries.getOrNil(atIndex: selectedIndex)?.workspaceName }

    /// - Parameter entries: The first entry is the focused workspace
    func reset(_ entries: [WorkspaceSwitcherEntry]) {
        self.entries = entries
        selectedIndex = entries.count > 1 ? 1 : 0
    }

    func selectNext() { moveSelection(by: 1) }
    func selectPrevious() { moveSelection(by: -1) }

    private func moveSelection(by offset: Int) {
        if entries.isEmpty { return }
        selectedIndex = (selectedIndex + offset + entries.count) % entries.count
    }
}

enum WorkspaceSwitcherAction {
    case selectNext, selectPrevious, commit, cancel
}

struct WorkspaceSwitcherHotkey {
    let modifiers: NSEvent.ModifierFlags
    let key: Key
    let action: WorkspaceSwitcherAction

    static func all(heldModifiers: NSEvent.ModifierFlags, _ keyMapping: [String: Key]) -> [WorkspaceSwitcherHotkey] {
        let actions: [(NSEvent.ModifierFlags, Key?, WorkspaceSwitcherAction)] = [
            (heldModifiers, .tab, .selectNext),
            (heldModifiers.union(.shift), .tab, .selectPrevious),
            (heldModifiers, keyMapping["j"], .selectNext),
            (heldModifiers, .downArrow, .selectNext),
            (heldModifiers, keyMapping["k"], .selectPrevious),
            (heldModifiers, .upArrow, .selectPrevious),
            (heldModifiers, .return, .commit),
            (heldModifiers, .escape, .cancel),
        ]
        return actions.compactMap { modifiers, key, action in
            key.map { WorkspaceSwitcherHotkey(modifiers: modifiers, key: $0, action: action) }
        }
    }
}

/// The switcher is open for as long as the modifiers of the hotkey that opened it are held
@MainActor
final class WorkspaceSwitcherController {
    static let shared = WorkspaceSwitcherController()

    /// Don't flash the panel when the hotkey is pressed and released quickly
    private static let showDelay: Duration = .milliseconds(120)

    let model = WorkspaceSwitcherModel()
    private lazy var panel = WorkspaceSwitcherPanel()
    private var hotkeys: [WorkspaceSwitcherHotkey] = []
    private var registeredHotkeys: [HotKey] = []
    private var modifiersReleaseTask: Task<Void, any Error>?

    private init() {}

    var isOpen: Bool { modifiersReleaseTask != nil }

    /// Shift is not included because it only reverses the direction
    static var pressedModifiers: NSEvent.ModifierFlags {
        isUnitTest ? [] : NSEvent.modifierFlags.intersection([.command, .option, .control])
    }

    func open(heldModifiers: NSEvent.ModifierFlags) {
        close()
        model.reset(workspacesForSwitcher.map(WorkspaceSwitcherEntry.init))
        hotkeys = WorkspaceSwitcherHotkey.all(heldModifiers: heldModifiers, config.keyMapping.resolve())
        registerHotkeysMissingInActiveMode()
        let monitor = focus.workspace.workspaceMonitor

        // Poll the modifiers because key events are not delivered to other apps when secure input is enabled. If the
        // release of the modifiers was missed, the switcher would stay open
        modifiersReleaseTask = Task.startUnstructured { @MainActor [self] in
            let showTime = ContinuousClock.now + Self.showDelay
            while Self.pressedModifiers.isSuperset(of: heldModifiers) {
                if !panel.isVisible && ContinuousClock.now >= showTime {
                    panel.show(model, on: monitor)
                }
                try await Task.sleep(for: .milliseconds(10))
                try checkCancellation() // The switcher could have been closed after the sleep had finished
            }
            commit()
        }
    }

    func close() {
        modifiersReleaseTask?.cancel()
        modifiersReleaseTask = nil
        for hotkey in registeredHotkeys { hotkey.isEnabled = false }
        registeredHotkeys = []
        hotkeys = []
        panel.orderOut(nil)
    }

    /// Bindings of the active mode stay enabled while the switcher is open.
    /// - Returns: true if the binding was consumed by the switcher
    func handleHotkey(_ binding: HotkeyBinding) -> Bool {
        if !isOpen { return false }
        if binding.commands.flatten().contains(where: { $0 is WorkspaceSwitcherCommand }) {
            model.selectNext()
            return true
        }
        if let hotkey = hotkeys.first(where: { $0.modifiers == binding.modifiers && $0.key == binding.keyCode }) {
            perform(hotkey.action)
            return true
        }
        close()
        return false
    }

    /// The same hotkey can't be registered twice. `handleHotkey` takes care of the ones that are bound in the active mode
    private func registerHotkeysMissingInActiveMode() {
        let bindings = activeMode.flatMap { config.modes[$0] }?.bindings.values.map(id) ?? []
        registeredHotkeys = hotkeys
            .filter { hotkey in !bindings.contains { $0.modifiers == hotkey.modifiers && $0.keyCode == hotkey.key } }
            .map { hotkey in
                HotKey(key: hotkey.key, modifiers: hotkey.modifiers, keyDownHandler: { [weak self] in
                    Task.startUnstructured { @MainActor in self?.perform(hotkey.action) }
                })
            }
    }

    private func perform(_ action: WorkspaceSwitcherAction) {
        if !isOpen { return }
        switch action {
            case .selectNext: model.selectNext()
            case .selectPrevious: model.selectPrevious()
            case .commit: commit()
            case .cancel: close()
        }
    }

    private func commit() {
        if !isOpen { return }
        let workspaceName = model.selectedWorkspaceName
        close()
        guard let workspaceName, workspaceName != focus.workspace.name,
              let token: RunSessionGuard = .isServerEnabled
        else { return }
        Task.startUnstructured { @MainActor in
            try await runLightSession(.hotkeyBinding, token) {
                _ = Workspace.get(byName: workspaceName).focusWorkspace()
            }
        }
    }
}

struct WorkspaceSwitcherLayout {
    private static let maxIconsInRow = 12
    private static let minScale: CGFloat = 0.6
    private static let screenMargin: CGFloat = 24
    static let headerHeight: CGFloat = 40

    /// Rows shrink if there are too many workspaces for the screen. Once they can't shrink anymore, the list scrolls
    let scale: CGFloat
    let nameWidth: CGFloat
    /// If a workspace has more apps, the last place is taken by the number of the apps that don't fit
    let iconsInRow: Int
    let size: CGSize

    var padding: CGFloat { 14 * scale }
    var rowHeight: CGFloat { 92 * scale }
    var rowSpacing: CGFloat { 6 * scale }
    var columnSpacing: CGFloat { 24 * scale }
    var nameFontSize: CGFloat { WorkspaceSwitchView.workspaceNameFontSize * scale }
    var nameHeight: CGFloat { 72 * scale }
    var nameHorizontalPadding: CGFloat { 12 * scale }
    var dividerSize: CGSize { CGSize(width: 1.5, height: 64 * scale) }
    var iconSize: CGFloat { 60 * scale }
    /// Wider than the icon to have a place for the app name
    var appWidth: CGFloat { max(84, 98 * scale) }
    var appNameSpacing: CGFloat { 4 * scale }
    var appNameFontSize: CGFloat { max(10, 12 * scale) }
    var labelFontSize: CGFloat { max(11, 17 * scale) }
    var trailingLabelWidth: CGFloat { labelFontSize * 4.5 }

    @MainActor
    init(_ entries: [WorkspaceSwitcherEntry], in visibleSize: CGSize) {
        let available = CGSize(
            width: visibleSize.width - Self.screenMargin * 2,
            height: visibleSize.height - Self.screenMargin * 2,
        )
        let unscaled = WorkspaceSwitcherLayout(scale: 1)
        let scale = ((available.height - Self.headerHeight) / unscaled.listHeight(rows: entries.count)).coerce(in: Self.minScale ... 1)
        let metrics = WorkspaceSwitcherLayout(scale: scale)

        let nameFont = NSFont.systemFont(ofSize: metrics.nameFontSize, weight: .semibold)
        let widestName = entries
            .map { ($0.workspaceName as NSString).size(withAttributes: [.font: nameFont]).width }
            .max() ?? 0
        // Longer names are shown in a smaller font
        let nameWidth = (ceil(widestName) + metrics.nameHorizontalPadding * 2).coerce(in: metrics.nameHeight ... 260 * scale)

        let widthWithoutIcons = metrics.padding * 4 + nameWidth + metrics.dividerSize.width + metrics.columnSpacing * 3 + metrics.trailingLabelWidth
        let iconsThatFit = Int((available.width - widthWithoutIcons) / metrics.appWidth)
        let iconsInRow = max(1, min(entries.map(\.apps.count).max() ?? 0, Self.maxIconsInRow, iconsThatFit))

        self.init(
            scale: scale,
            nameWidth: nameWidth,
            iconsInRow: iconsInRow,
            size: CGSize(
                width: max(min(640, available.width), widthWithoutIcons + CGFloat(iconsInRow) * metrics.appWidth),
                height: min(available.height, Self.headerHeight + metrics.listHeight(rows: entries.count)),
            ),
        )
    }

    private init(scale: CGFloat, nameWidth: CGFloat = 0, iconsInRow: Int = 0, size: CGSize = .zero) {
        self.scale = scale
        self.nameWidth = nameWidth
        self.iconsInRow = iconsInRow
        self.size = size
    }

    private func listHeight(rows: Int) -> CGFloat {
        CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) * rowSpacing + padding
    }

    func split(_ apps: [WorkspaceSwitcherApp]) -> (shown: [WorkspaceSwitcherApp], overflowCount: Int) {
        if apps.count <= iconsInRow { return (apps, 0) }
        let shown = Array(apps.prefix(iconsInRow - 1))
        return (shown, apps.count - shown.count)
    }
}

private final class WorkspaceSwitcherPanel: NSPanelHud {
    override init() {
        super.init()
        ignoresMouseEvents = true
        isOpaque = false
        animationBehavior = .none
    }

    func show(_ model: WorkspaceSwitcherModel, on monitor: Monitor) {
        let visibleRect = monitor.visibleRect
        let layout = WorkspaceSwitcherLayout(model.entries, in: CGSize(width: visibleRect.width, height: visibleRect.height))
        let hostingView = NSHostingView(rootView: WorkspaceSwitcherView(model: model, layout: layout))
        hostingView.sizingOptions = []
        contentView = hostingView
        setFrame(WorkspaceSwitchPanel.frame(in: visibleRect, contentSize: layout.size, anchor: .center), display: true)
        invalidateShadow()
        orderFrontRegardless()
    }
}

struct WorkspaceSwitcherView: View {
    private static let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)

    @ObservedObject var model: WorkspaceSwitcherModel
    let layout: WorkspaceSwitcherLayout

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Workspaces", systemImage: "square.stack")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("⇥ next   ⇧⇥ previous   esc cancel")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, layout.padding * 2)
            .frame(height: WorkspaceSwitcherLayout.headerHeight)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: layout.rowSpacing) {
                        ForEach(Array(model.entries.enumerated()), id: \.element.id) { index, entry in
                            WorkspaceSwitcherRow(
                                entry: entry,
                                isFocused: index == 0,
                                isSelected: index == model.selectedIndex,
                                layout: layout,
                            )
                        }
                    }
                    .padding(.horizontal, layout.padding)
                    .padding(.bottom, layout.padding)
                }
                .onAppear { scrollToSelected(proxy, model.selectedIndex) }
                .onChange(of: model.selectedIndex) { scrollToSelected(proxy, $0) }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .background(.regularMaterial, in: Self.shape)
        .overlay { Self.shape.strokeBorder(.white.opacity(0.2), lineWidth: 1) }
        .clipShape(Self.shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Workspace switcher")
    }

    private func scrollToSelected(_ proxy: ScrollViewProxy, _ index: Int) {
        if let entry = model.entries.getOrNil(atIndex: index) { proxy.scrollTo(entry.id) }
    }
}

private struct WorkspaceSwitcherRow: View {
    let entry: WorkspaceSwitcherEntry
    let isFocused: Bool
    let isSelected: Bool
    let layout: WorkspaceSwitcherLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18 * layout.scale, style: .continuous)
        HStack(spacing: layout.columnSpacing) {
            Text(verbatim: entry.workspaceName)
                .font(.system(size: layout.nameFontSize, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, layout.nameHorizontalPadding)
                .frame(width: layout.nameWidth, height: layout.nameHeight)
            Capsule()
                .fill(.primary.opacity(0.2))
                .frame(width: layout.dividerSize.width, height: layout.dividerSize.height)
            apps
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isSelected)
            if isFocused {
                Text("Current")
                    .font(.system(size: layout.labelFontSize))
                    .foregroundStyle(.secondary)
                    .frame(width: layout.trailingLabelWidth, alignment: .trailing)
            }
        }
        .padding(.horizontal, layout.padding)
        .frame(height: layout.rowHeight)
        .background(isSelected ? Color.accentColor.opacity(0.35) : .clear, in: shape)
        .overlay { shape.strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var apps: some View {
        let (shown, overflowCount) = layout.split(entry.apps)
        HStack(alignment: .top, spacing: 0) {
            if shown.isEmpty && overflowCount == 0 {
                Text("Empty")
                    .font(.system(size: layout.labelFontSize))
                    .foregroundStyle(.secondary)
                    .padding(.leading, (layout.appWidth - layout.iconSize) / 2)
            }
            ForEach(shown) { app in
                VStack(spacing: layout.appNameSpacing) {
                    FocusedAppIcon(app: app.info)
                        .frame(width: layout.iconSize, height: layout.iconSize)
                        .opacity(app.isHidden ? 0.4 : 1)
                    // Always takes up the space. Otherwise, the icons would move when the selection changes
                    Text(verbatim: app.info.name)
                        .font(.system(size: layout.appNameFontSize))
                        .foregroundStyle(app.isHidden ? .secondary : .primary)
                        .lineLimit(1)
                        .padding(.horizontal, 2)
                        .opacity(isSelected ? 1 : 0)
                }
                .frame(width: layout.appWidth)
            }
            if overflowCount > 0 {
                Text(verbatim: "+\(overflowCount)")
                    .font(.system(size: layout.labelFontSize, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: layout.appWidth, height: layout.iconSize)
            }
        }
    }

    private var accessibilityLabel: String {
        let apps = entry.apps.map { $0.isHidden ? "\($0.info.name) hidden" : $0.info.name }
        return (["Workspace \(entry.workspaceName)"] + (apps.isEmpty ? ["empty"] : apps)).joined(separator: ", ")
    }
}
