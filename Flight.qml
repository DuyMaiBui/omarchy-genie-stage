import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Click-through overlay for the hand-over between two stages. Each window of the
// old stage is drawn back into the strip and each window of the new one pours
// out of it (genie). Entries are { window, thumb, rect }.
PanelWindow {
  id: flight

  property bool active: false
  property var leaving: []
  property var arriving: []
  property var pending: []
  property var steps: null
  property real progress: 0
  property real tilt: 34
  property bool covering: false
  property bool freezing: false // a screen snapshot exists
  property bool flying: false
  readonly property int travel: Style.duration(520)
  readonly property var curve: [0.32, 0.72, 0.0, 1.0, 1.0, 1.0]

  signal landed()

  function start(old, next, callbacks) {
    flight.arriving = []
    flight.leaving = old
    flight.pending = next
    flight.steps = callbacks
    flight.progress = 0
    flight.covering = false
    flight.flying = false
    flight.active = true
    flight.freezing = true
    waiting.enter(0)
    waiting.restart()
  }

  function finish() {
    flight.active = false
    flight.freezing = false
    flight.covering = false
    flight.flying = false
    flight.leaving = []
    flight.arriving = []
  }

  function allReady(copies) {
    for (var i = 0; i < copies.count; i++) {
      var item = copies.itemAt(i)
      if (!item || !item.ready) return false
    }
    return true
  }

  visible: active
  anchors {
    left: true
    top: true
    right: true
    bottom: true
  }
  exclusionMode: ExclusionMode.Ignore
  color: "transparent"
  mask: Region {}
  WlrLayershell.namespace: "genie-stage-fly"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  // 0: freeze the screen and photograph the old windows. 1: freeze shown, switch
  // underneath. 2: photograph the new windows, then hide them. 3: fly.
  Timer {
    id: waiting
    property int phase: 0
    property int ticks: 0
    property int steady: 0
    function enter(next) { phase = next; ticks = 0; steady = 0 }

    interval: 16
    repeat: true
    onTriggered: {
      ticks += 1
      var ready = phase === 0 ? !!freeze.item && freeze.item.hasContent && flight.allReady(olds)
        : phase === 2 ? flight.allReady(news) : true
      steady = ready ? steady + 1 : 0
      if (steady >= (phase === 0 || phase === 2 ? 1 : 3)) {
        if (phase === 0) {
          flight.covering = true
          enter(1)
        } else if (phase === 1) {
          flight.steps.swap()
          flight.arriving = flight.pending
          enter(2)
        } else if (phase === 2) {
          flight.steps.hide()
          enter(3)
        } else {
          stop()
          flight.flying = true
          flight.covering = false
          flight.freezing = false
          motion.restart()
        }
      } else if (ticks > 25) {
        stop()
        if (phase < 2) flight.steps.swap()
        flight.steps.abort()
        flight.finish()
      }
    }
  }

  NumberAnimation {
    id: motion
    target: flight
    property: "progress"
    from: 0
    to: 1
    duration: flight.travel
    easing.type: Easing.InOutSine // the shader shapes the rest
    onFinished: settle.restart()
  }

  // Real windows are back underneath: show the cards, then drop the copies a
  // few frames later so there is never a frame with neither.
  Timer {
    id: settle
    interval: 60
    onTriggered: {
      flight.landed()
      leave.restart()
    }
  }

  Timer {
    id: leave
    interval: 50
    onTriggered: flight.finish()
  }

  component Ghost: Item {
    id: ghost

    required property var modelData
    property real level: 0 // 0 in the thumbnail, 1 on the stage
    readonly property bool ready: shot.hasContent
    readonly property rect thumb: modelData.thumb
    readonly property rect home: modelData.rect

    anchors.fill: parent

    ScreencopyView {
      id: shot
      width: ghost.home.width
      height: ghost.home.height
      captureSource: ghost.modelData.window.wayland
      live: false
    }

    ShaderEffectSource {
      id: texture
      sourceItem: shot
      hideSource: true
      visible: false
    }

    ShaderEffect {
      anchors.fill: parent
      visible: flight.flying && shot.hasContent

      property var source: texture
      property real progress: ghost.level
      property real tilt: flight.tilt * Math.PI / 180
      property real radius: Style.space(10) + (Style.cornerRadius - Style.space(10)) * ghost.level
      property vector4d thumb: Qt.vector4d(ghost.thumb.x, ghost.thumb.y, ghost.thumb.width, ghost.thumb.height)
      property vector4d stage: Qt.vector4d(ghost.home.x, ghost.home.y, ghost.home.width, ghost.home.height)
      property color backing: Commons.Color.popups.background

      mesh: GridMesh { resolution: Qt.size(96, 24) }
      vertexShader: Qt.resolvedUrl("genie.vert.qsb")
      fragmentShader: Qt.resolvedUrl("genie.frag.qsb")
    }

    // The window border, faded in as the picture settles so it does not pop.
    Rectangle {
      x: ghost.home.x - 2
      y: ghost.home.y - 2
      width: ghost.home.width + 4
      height: ghost.home.height + 4
      radius: Style.cornerRadius + 2
      color: "transparent"
      border.width: 2
      border.color: Commons.Color.accent
      opacity: flight.flying ? Math.max(0, ghost.level * 6 - 5) : 0
    }
  }

  // A new snapshot each time: a reused view still holds the last flight's frame.
  Loader {
    id: freeze
    anchors.fill: parent
    active: flight.freezing
    opacity: flight.covering ? 1 : 0
    sourceComponent: ScreencopyView {
      captureSource: flight.screen
      live: false
    }
  }

  Repeater {
    id: olds
    model: flight.leaving
    Ghost { level: 1 - flight.progress }
  }

  Repeater {
    id: news
    model: flight.arriving
    Ghost { level: flight.progress }
  }
}
