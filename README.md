# Genie Stage

A macOS-inspired stage layout for Omarchy. The window you are working on sits in the middle, the other workspaces of that monitor wait in a strip on the left as live, tilted previews, and they pour in and out with a genie transition.

![Genie Stage](preview.png)

## Features

- Stage is a layout mode of a whole monitor, added to the `SUPER + L` cycle.
- Each workspace is a stage and can hold several floating windows.
- A new app opens on its own stage; more windows of the same app join the current one.
- Drag a window onto the strip to give it a stage of its own.
- Drag a preview onto the screen to merge it into the current stage.
- Double-click the top edge of a window to fill the stage, and again to restore it (not in terminals).
- The strip slides away when a window moves over it.

## Requirements

- Omarchy with the Quickshell shell. Tested on Omarchy 4.5.0 with Hyprland 0.56.2.
- No other packages.
- Animations on, for the genie transition: `omarchy toggle animations on`.

## Install

```sh
omarchy plugin add https://github.com/DuyMaiBui/omarchy-genie-stage.git --enable
```

Then focus a monitor and press `SUPER + L` until the notification says **Stage on this monitor**.

## Keys

| Keys | Action |
| --- | --- |
| `SUPER + L` | Tiling, scrolling, floating, stage |
| `SUPER + ALT + L` | The same cycle backwards |
| `SUPER + UP` / `SUPER + DOWN` | Previous or next stage |
| `SUPER + SHIFT + U` | Move the window to its own stage |
| `SUPER + drag` | Move a window, or drop it on the strip |

## What it changes

- While enabled it takes over `SUPER + L`, `SUPER + ALT + L`, `SUPER + UP` and `SUPER + DOWN`. On monitors without Stage they behave as in stock Omarchy. If you have bound these keys yourself, your bindings are replaced until you disable the plugin and reload.
- It watches the left mouse button, without consuming it, to notice drags and double-clicks.
- No configuration file of yours is edited. The Hyprland side (`hypr/genie-stage.lua`) is loaded at runtime.
- The monitors in stage mode are listed in `~/.local/state/omarchy/genie-stage-monitors`.
- The layout button in the bar keeps Omarchy's stock cycle and does not show Stage.

## Optional menu entry

To list Stage beside the stock layouts, add this to `~/.config/omarchy/extensions/omarchy-menu.jsonc`:

```jsonc
"appearance.workspace-layout.stage": {"icon":"󱂪","label":"Stage (this monitor)","action":"~/.config/omarchy/plugins/io.github.duymaibui.genie-stage/bin/layout-toggle stage"},
```

## Update

```sh
omarchy plugin update io.github.duymaibui.genie-stage
hyprctl reload
```

## Remove

1. On each monitor in Stage, press `SUPER + L` once so its windows tile again.
2. Remove the plugin and reload Hyprland to get the stock keys back:

```sh
omarchy plugin remove io.github.duymaibui.genie-stage
hyprctl reload
rm -f ~/.local/state/omarchy/genie-stage-monitors
```

## Known limits

- Tested on two 1920x1080 monitors and a virtual monitor at scale 2. Laptop panels and vertical monitors are untested.
- A window that has never been on screen can show an empty preview.

## Building the shaders

The compiled shaders are included. To rebuild them you need `qt6-shadertools`:

```sh
/usr/lib/qt6/bin/qsb --qt6 -o genie.vert.qsb genie.vert
/usr/lib/qt6/bin/qsb --qt6 -o genie.frag.qsb genie.frag
```

## License

MIT
