# Keybindings

The active custom bindings are configured in `~/.config/aerospace/aerospace.toml` under `[mode.main.binding]`.

## Workspace switcher

Hold <kbd>⌥ Option</kbd> and press <kbd>Tab</kbd> to list workspaces from the most to the least recently used, with icons of the apps in each one. Apps that have only stashed windows, or are hidden by macOS, are dimmed. The previous workspace is selected first, so a quick <kbd>⌥ Option</kbd> + <kbd>Tab</kbd> switches back and forth without showing the list.

| Key (while holding <kbd>⌥ Option</kbd>) | Action |
| --- | --- |
| <kbd>Tab</kbd>, <kbd>J</kbd>, or <kbd>↓</kbd> | Select the next workspace. |
| <kbd>⇧ Shift</kbd> + <kbd>Tab</kbd>, <kbd>K</kbd>, or <kbd>↑</kbd> | Select the previous workspace. |
| Release <kbd>⌥ Option</kbd>, or press <kbd>Enter</kbd> | Switch to the selected workspace. |
| <kbd>Esc</kbd> | Close the switcher without switching. |

It's bound in the repository default config. To use it in a custom config, replace the `alt-tab` binding under `[mode.main.binding]`:

```toml
alt-tab = 'workspace-switcher'
```

## Monitors

To swap the focused workspace with the active workspace on another monitor, press and release <kbd>⌃ Control</kbd> + <kbd>⇧ Shift</kbd> + <kbd>Tab</kbd>, then press a direction key:

| Key | Direction |
| --- | --- |
| <kbd>H</kbd> | Left |
| <kbd>J</kbd> | Down |
| <kbd>K</kbd> | Up |
| <kbd>L</kbd> | Right |

This uses **Control**, not Command. Press <kbd>Esc</kbd> after the initial shortcut to cancel without swapping.

## Built-in display

With one or more active external displays attached, press and release <kbd>⌥ Option</kbd> + <kbd>⇧ Shift</kbd> + <kbd>;</kbd>, then press <kbd>D</kbd> to toggle the built-in display.

The first use with a new external-display configuration asks for confirmation and restores the built-in display after 15 seconds if it is not confirmed. AeroSpace also restores it when the last external display disconnects or AeroSpace stops unexpectedly.

## Sticky reserved-space windows

The active config now includes this binding under `[mode.main.binding]` (also included in the repository default):

```toml
ctrl-alt-s = 'sticky'
```

Control + Option + S pins the focused window to its current monitor across workspace switches. Tiled windows resize around its reserved space, rather than appearing underneath it. Oversized or overlapping pins are fitted into a right-hand half-screen panel. It does not follow focus to other monitors and is not always-on-top. Toggle again to release the reserved space and leave an ordinary floating window. `sticky on` and `sticky off` are also available from the CLI.

See [the isolated debug tryout](dev-docs/sticky-windows-tryout.md) to test without changing your installed app or active config.

## Stashed windows

AeroSpace calls per-window hiding **stashing**. This is distinct from macOS hiding an entire application.

| Keybinding | Command | Action |
| --- | --- | --- |
| <kbd>⌘ Cmd</kbd> + <kbd>H</kbd> | `stash` | Stash the focused window. |
| <kbd>⌘ Cmd</kbd> + <kbd>⌥ Option</kbd> + <kbd>H</kbd> | `stash-picker` | Open the stashed-window picker for the current workspace. |

In the picker, use <kbd>J</kbd>/<kbd>↓</kbd> and <kbd>K</kbd>/<kbd>↑</kbd> to select a window, <kbd>Enter</kbd> to restore it, or <kbd>Esc</kbd> to cancel.
