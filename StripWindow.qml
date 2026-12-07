import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import "Lua.js" as Lua

// Stage Manager: every workspace of this monitor is a stage, the strip lists the
// ones not on screen. Window rules and hooks live in hypr/genie-stage.lua.
PanelWindow {
  id: strip

  required property var modelData
  screen: modelData

  readonly property var monitor: Hyprland.monitorFor(screen)

  // A fixed, narrow column (never over a tenth of the screen) that slides away
  // when a window on stage moves into it. Thumbnails keep one size.
  // stripWidth matches strip_for() in hypr/genie-stage.lua.
  readonly property int stripWidth: Math.min(160, Math.round(screen.width * 0.1))
  readonly property real unit: stripWidth / 160
  readonly property int columnWidth: Math.round(188 * unit) // thumbnails are centred on this, turned edge inside the strip
  property bool covered: false
  property bool held: false // left button down: do not hide yet, a drop may be coming
  readonly property int thumbWidth: Math.round(180 * unit)
  readonly property int thumbHeight: Math.round(thumbWidth * 0.62)
  readonly property real tilt: 34
  readonly property int pitch: thumbHeight + Style.space(40)
  readonly property int edge: Style.space(20)
  readonly property int gap: 12 // gaps_out plus border

  function measure() {
    if (flight.active || !strip.monitor) return
    var covering = strip.windows.some(t => {
      var info = t.lastIpcObject
      return t.workspace.id === strip.active && info && info.at && info.at[0] - strip.monitor.x < strip.stripWidth - 12
    })
    if (covering && strip.held && !strip.covered) return
    strip.covered = covering
  }

  // Hyprland sends no event while a window is moved or resized, so look often.
  Timer {
    interval: 150
    running: true
    repeat: true
    onTriggered: {
      Hyprland.refreshToplevels()
      strip.measure()
    }
  }

  // hypr/genie-stage.lua needs the visible width for drops and double-clicks.
  readonly property int reach: covered ? 0 : stripWidth
  // Deferred, so one measurement sends one value: two sends could arrive swapped.
  onReachChanged: Qt.callLater(strip.tellHyprland)
  function tellHyprland() {
    strip.run("genie_stage_strip = genie_stage_strip or {} genie_stage_strip[" + Lua.quote(strip.screen.name) + "] = " + Number(strip.reach))
  }

  // In case a button release is never reported.
  Timer {
    id: release
    interval: 8000
    onTriggered: strip.held = false
  }

  readonly property var windows: Hyprland.toplevels.values.filter(
    t => t.wayland && t.workspace && t.workspace.id > 0 && t.monitor === strip.monitor)

  // Addresses by recency, newest first, to stack each stage's windows.
  property var recent: []

  function windowsOf(stage) {
    var rank = t => { var i = strip.recent.indexOf(t.address); return i < 0 ? 9999 : i }
    return strip.windows.filter(t => t.workspace.id === stage).sort((a, b) => rank(a) - rank(b))
  }

  // Stages in workspace order, so cards never trade places.
  readonly property var stages: strip.windows.map(t => t.workspace.id)
    .filter((id, i, all) => all.indexOf(id) === i).sort((a, b) => a - b)
  readonly property int active: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : 0
  // The column holds still while the switch happens underneath the copies.
  property int pinned: 0
  readonly property int staged: pinned > 0 ? pinned : active
  readonly property var queued: stages.filter(id => id !== strip.staged)
  readonly property real columnTop: Math.max(edge, (height - queued.length * pitch) / 2)
  property var flying: [] // stages whose copies are in the air

  function slotOf(stage) { return strip.queued.filter(id => id < stage).length }

  // A window's thumbnail inside its card, depth 0 in front.
  function thumbRect(depth, aspect) {
    var height = Math.min(strip.thumbHeight - 14, (strip.thumbWidth - 14) / aspect)
    var width = height * aspect
    var shift = Math.min(depth, 2) * 7
    return Qt.rect((strip.columnWidth - width) / 2 + shift - 7, (strip.thumbHeight - height) / 2 - shift + 7, width, height)
  }

  function run(lua) { Quickshell.execDetached(["hyprctl", "eval", lua]) }

  // Fresh window geometry, then continue.
  Process {
    id: query
    property var then: null
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        var byAddress = {}
        JSON.parse(text).forEach((c, z) => byAddress[c.address.slice(2)] = Object.assign(c, { z: z }))
        query.then(byAddress)
      }
    }
  }

  function withClients(then) {
    if (query.running) return
    query.then = then
    query.running = true
  }

  function target(address) { return "window = " + Lua.quote("address:0x" + address) }
  function propLua(addresses, name, value) {
    return addresses.map(a => "hl.dispatch(hl.dsp.window.set_prop({ prop = '" + name + "', value = '" + value
      + "', " + strip.target(a) + " })) ").join("")
  }
  function laterLua(ms, body) { return "hl.timer(function() " + body + "end, { type = 'oneshot', timeout = " + ms + " }) " }
  // The user's own workspace animation, switched off around a stage change only
  // if it is on, and put back with the same values.
  property var slide: null
  Process {
    id: animations
    command: ["hyprctl", "animations", "-j"]
    running: true
    stdout: StdioCollector {
      onStreamFinished: strip.slide = JSON.parse(text)[0].find(a => a.name === "workspaces") || null
    }
  }
  function slideLua(on) {
    var a = strip.slide
    if (!a || !a.enabled) return ""
    return "hl.animation({ leaf = 'workspaces', enabled = " + on + ", speed = " + Number(a.speed)
      + ", bezier = " + Lua.quote(a.bezier) + (a.style ? ", style = " + Lua.quote(a.style) : "") + " }) "
  }

  // Keep the pointer where it is, whatever the user's own warp setting.
  function stillPointerLua(body) {
    return "local warps = hl.get_config('cursor.no_warps') hl.config({ cursor = { no_warps = true } }) "
      + body + "hl.config({ cursor = { no_warps = warps } }) "
  }

  // Switch stages with Hyprland's animations held still. Hyprland undoes this and
  // hideLua on its own timers, so both recover even if the shell dies mid-flight.
  function quietLua(stage) {
    var everyone = strip.windows.map(t => t.address)
    return strip.propLua(everyone, "no_anim", "1") + strip.slideLua(false)
      + strip.stillPointerLua("hl.dispatch(hl.dsp.focus({ workspace = '" + Number(stage) + "' })) ")
      + strip.laterLua(900, strip.propLua(everyone, "no_anim", "unset") + strip.slideLua(true))
  }

  function hideLua(addresses, ms) {
    var tag = sign => addresses.map(a => "hl.dispatch(hl.dsp.window.tag({ tag = '" + sign + "genie-stage-hidden', "
      + strip.target(a) + " })) ").join("")
    return tag("+") + strip.laterLua(ms, tag("-"))
  }

  // Flight entries for one stage as it sits (or will sit) in the given slot.
  function entries(stage, slot, clients) {
    var top = strip.screen.height - strip.height + strip.columnTop - scroller.contentY + slot * strip.pitch
    return strip.windowsOf(stage).map((window, depth) => {
      var c = clients[window.address]
      if (!c) return null
      var thumb = strip.thumbRect(depth, c.size[0] / c.size[1])
      return {
        window: window,
        z: c.z,
        thumb: Qt.rect(thumb.x, top + thumb.y, thumb.width, thumb.height),
        rect: Qt.rect(c.at[0] - strip.monitor.x, c.at[1] - strip.monitor.y, c.size[0], c.size[1])
      }
    }).filter(e => e).sort((a, b) => a.z - b.z) // back to front, as Hyprland draws
  }

  function switchTo(stage) {
    if (flight.active || stage === strip.active) return
    if (flight.travel === 0) {
      strip.run(strip.quietLua(stage))
      return
    }
    strip.withClients(clients => {
      var previous = strip.active
      var from = strip.slotOf(stage)
      var to = strip.stages.filter(id => id !== stage && id < previous).length
      var next = strip.entries(stage, from, clients)
      flight.start(strip.entries(previous, to, clients), next, {
        swap: () => {
          strip.pinned = previous
          strip.run(strip.quietLua(stage))
        },
        hide: () => {
          strip.flying = [stage, previous]
          strip.pinned = 0
          strip.run(strip.hideLua(next.map(e => e.window.address), flight.travel + 90))
        },
        abort: () => strip.pinned = 0
      })
    })
  }

  // The stage above or below the one on screen, in strip order, wrapping around.
  // A press during a flight is kept (the latest one) and taken on landing.
  property int pendingStep: 0
  function step(direction) {
    if (flight.active) {
      strip.pendingStep = direction
      return
    }
    var others = strip.stages.filter(id => id !== strip.active)
    if (!others.length) return
    var ahead = others.filter(id => direction > 0 ? id > strip.active : id < strip.active)
    var pool = ahead.length ? ahead : others
    strip.switchTo(direction > 0 ? pool[0] : pool[pool.length - 1])
  }
  function takePendingStep() {
    var direction = strip.pendingStep
    strip.pendingStep = 0
    if (direction) strip.step(direction)
  }

  function dragTo(window, point) {
    proxy.window = window
    proxy.at = Qt.point(point.x, point.y + strip.screen.height - strip.height)
  }

  // Dropped on the stage: that card's windows join the one on screen.
  function drop(stage, point) {
    proxy.window = null
    if (point.x <= strip.stripWidth || stage === strip.active || !strip.active) return
    var x = point.x, y = point.y + strip.screen.height - strip.height
    strip.withClients(clients => {
      var lua = ""
      strip.windowsOf(stage).slice().reverse().forEach((window, i) => {
        var c = clients[window.address]
        if (!c) return
        var left = Math.max(strip.stripWidth + strip.gap, Math.min(x - c.size[0] / 2 + i * 36, strip.screen.width - c.size[0] - strip.gap))
        var top = Math.max(strip.screen.height - strip.height + strip.gap, Math.min(y - c.size[1] / 2 + i * 36, strip.screen.height - c.size[1] - strip.gap))
        lua += "hl.dispatch(hl.dsp.window.move({ workspace = '" + strip.active + "', follow = false, " + strip.target(window.address) + " })) "
          + "hl.dispatch(hl.dsp.window.move({ x = " + Math.round(strip.monitor.x + left) + ", y = " + Math.round(strip.monitor.y + top) + ", " + strip.target(window.address) + " })) "
          + "hl.dispatch(hl.dsp.focus({ " + strip.target(window.address) + " })) "
      })
      strip.run(strip.stillPointerLua(lua))
    })
  }

  function remember() {
    var t = Hyprland.activeToplevel
    if (t) strip.recent = [t.address].concat(strip.recent.filter(a => a !== t.address)).slice(0, 60)
  }

  Component.onCompleted: {
    Hyprland.refreshToplevels()
    strip.remember()
    strip.tellHyprland()
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() { strip.remember() }
    function onRawEvent(event) {
      if (event.name === "configreloaded") {
        strip.tellHyprland()
        animations.running = true
      }
      if (event.name !== "custom") return
      if (event.data === "genie-stage:hold") {
        strip.held = true
        release.restart()
      } else if (event.data === "genie-stage:release") {
        release.stop()
        strip.held = false
      } else if (event.data.indexOf("genie-stage:step:" + strip.screen.name + ":") === 0) {
        strip.step(Number(event.data.split(":")[3]))
      }
    }
  }

  Flight {
    id: flight
    screen: strip.screen
    tilt: strip.tilt
    onLanded: strip.flying = []
    onActiveChanged: if (!active) Qt.callLater(strip.takePendingStep)
  }

  DragProxy {
    id: proxy
    screen: strip.screen
    thumbWidth: strip.thumbWidth
  }

  anchors {
    left: true
    top: true
    bottom: true
  }
  // Room for a stacked card; reserves nothing, and only the strip takes the pointer.
  implicitWidth: strip.columnWidth + 24
  exclusiveZone: 0
  mask: Region {
    width: strip.covered ? 0 : strip.stripWidth
    height: strip.height
  }
  color: "transparent"
  WlrLayershell.namespace: "genie-stage"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  Flickable {
    id: scroller

    width: strip.stripWidth
    height: parent.height
    x: strip.covered ? -width : 0
    opacity: strip.covered ? 0 : 1
    Behavior on x { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: Style.duration(220) } }
    contentHeight: Math.max(height, strip.queued.length * strip.pitch + 2 * strip.edge)
    boundsBehavior: Flickable.StopAtBounds

    // The staged workspace keeps its card, hidden, so its previews stay warm.
    Repeater {
      model: ScriptModel { values: strip.stages }

      delegate: StageCard {
        required property int modelData
        strip: stripRef.value
        stage: modelData
      }
    }
  }

  QtObject {
    id: stripRef
    readonly property var value: strip
  }
}
