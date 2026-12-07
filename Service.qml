import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "Lua.js" as Lua

Item {
  id: root

  readonly property string dir: decodeURIComponent(Qt.resolvedUrl(".").toString().replace("file://", "")).replace(/\/$/, "")

  // Monitors in stage mode, written by hypr/genie-stage.lua.
  property var stageMonitors: []

  // Window handling, keys and dragging live in Hyprland. They are loaded at
  // runtime, so no configuration file of the user's is edited.
  function loadHyprland() {
    Quickshell.execDetached(["hyprctl", "eval",
      "genie_stage_dir = " + Lua.quote(root.dir) + " dofile(genie_stage_dir .. '/hypr/genie-stage.lua')"])
  }

  Component.onCompleted: {
    root.loadHyprland()
    Hyprland.refreshMonitors()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      // A reload starts a fresh Lua state, so load again.
      if (event.name === "configreloaded") root.loadHyprland()
      else if (event.name === "custom" && event.data === "genie-stage:modes") modes.reload()
      else if (event.name === "monitoraddedv2") Hyprland.refreshMonitors()
    }
  }

  FileView {
    id: modes
    path: Quickshell.env("HOME") + "/.local/state/omarchy/genie-stage-monitors"
    printErrors: false
    onLoaded: root.stageMonitors = text().split("\n").filter(line => line)
  }

  Variants {
    model: Quickshell.screens.filter(screen => {
      var monitor = Hyprland.monitorFor(screen)
      return monitor !== null && root.stageMonitors.indexOf(monitor.description || monitor.name) !== -1
    })

    StripWindow {}
  }
}
