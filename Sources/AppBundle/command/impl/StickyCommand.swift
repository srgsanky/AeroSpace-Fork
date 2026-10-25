import Common

struct StickyCommand: Command {
    let args: StickyCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        guard let window = target.windowOrNil else { return .fail(io.err(noWindowIsFocused)) }
        let enabled = switch args.toggle {
            case .on: true
            case .off: false
            case .toggle: !window.isSticky
        }
        do {
            try await StickyWindows.set(window, enabled: enabled)
            return .succ
        } catch {
            return .fail(io.err(error.localizedDescription))
        }
    }
}
