public struct WorkspaceSwitcherCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .workspaceSwitcher,
        help: workspace_switcher_help_generated,
        flags: [:],
        posArgs: [],
    )
}
