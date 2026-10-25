# Try monitor-local sticky windows

This checkout adds `sticky [on|off|toggle] [--window-id <id>]`. Sticky windows stay on their
current monitor across AeroSpace workspace changes and **reserve space from the tiling tree**.
Normal tiles resize around them, including AeroSpace fullscreen tiles. Pins do not follow
focus to another monitor and are not always-on-top over ordinary floating/native fullscreen windows.

## Isolated tryout (no installation or edits to your active config)

From the repository root:

```bash
/usr/bin/swift build
.build/debug/AeroSpaceApp --config-path "$PWD/docs/config-examples/default-config.toml"
```

This uses the repository's default bindings, not your custom config. Terminal needs
Accessibility permission. The debug app temporarily disables a running release AeroSpace;
stop the debug app with Control+C to re-enable the release app. Do not run two enabled
window managers simultaneously.

Use a compiler compatible with the selected Xcode SDK. If the pinned Swiftly toolchain
fails against a newer SDK with `unknown argument: '-target-arch-variant'`, select a compatible
Xcode/toolchain pair. The commands above use Xcode's system Swift rather than Swiftly;
see [the development notes](development.md) for the standard toolchain setup.

Focus a window, then press **Control + Option + S**. Switch workspaces with Option + 1/2/etc.
Normal tiles should resize around the pinned window on every workspace. A maximized pin
is initially fitted into a right-hand half-screen panel, leaving the left side for normal tiles.
Normal-sized pins keep their frame; overlapping pins share the right panel vertically.
Press Control + Option + S again to release the space and leave an ordinary floating window.

Use the matching debug CLI from another terminal:

```bash
.build/debug/aerospace sticky --help
.build/debug/aerospace list-windows --all --format '%{window-id} %{window-state} %{workspace} %{window-title}'
.build/debug/aerospace sticky on --window-id 123
.build/debug/aerospace sticky off --window-id 123
```

The normally installed `aerospace` CLI talks to the release app, not the debug app.

## Try with your existing configuration

Run `.build/debug/AeroSpaceApp` without `--config-path`. To toggle through a shortcut, add
`ctrl-alt-s = 'sticky'` under your config's existing `[mode.main.binding]` table. Remove that
binding before restarting/reloading an older release that does not recognize `sticky`.
Alternatively, use `--window-id` with the debug CLI without changing your config.

## Manual checks

- Pin a window, switch workspaces on that monitor, and verify normal tiles never overlap it.
- Pin a maximized window: it should become a right-hand panel with normal tiles beside it.
- Resize/move the pin and verify the tiling reservation updates; unpin and verify tiles expand.
- Focus another monitor and switch its workspace: the pinned window must not follow focus.
- Swap/move whole workspaces: the pinned window must stay on the original physical monitor.
- Drag the pinned window to another monitor, or use `move-node-to-monitor`: it must now stick there.
- Disconnect/disable its monitor: it must move onscreen on an available monitor, without snapping
  back when the old monitor returns.
- Minimize/unminimize, lock/unlock, and sleep/wake; check that normal stickiness resumes.
- Stash, accent, tile, or explicitly move the window to a workspace: sticky mode must clear.

Automated coverage uses mock windows/displays; real application AX behavior, z-order, and
physical display transitions still need this hands-on testing.

Full behavior: [sticky command reference](../docs/aerospace-sticky.adoc).
