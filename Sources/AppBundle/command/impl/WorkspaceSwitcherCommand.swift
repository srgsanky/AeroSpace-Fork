import AppKit
import Common

struct WorkspaceSwitcherCommand: Command {
    let args: WorkspaceSwitcherCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        let switcher = WorkspaceSwitcherController.shared
        if switcher.isOpen {
            // The hotkey was pressed again before the switcher had a chance to open
            switcher.model.selectNext()
            return .succ
        }
        let modifiers = WorkspaceSwitcherController.pressedModifiers
        if modifiers.isEmpty {
            // The hotkey is already released, or the command isn't run by a hotkey. There is nothing to wait for
            return .from(bool: workspacesForSwitcher.getOrNil(atIndex: 1)?.focusWorkspace() == true)
        }
        switcher.open(heldModifiers: modifiers)
        return .succ
    }
}
