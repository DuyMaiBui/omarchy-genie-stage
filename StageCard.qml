import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons

// One stage in the strip: its windows stacked, most recent in front.
Item {
  id: card

  required property var strip
  required property int stage // workspace id
  readonly property var windows: strip.windowsOf(stage)
  readonly property bool away: stage === strip.staged || strip.flying.indexOf(stage) >= 0
  property bool settled: false
  property real appear: 0

  width: strip.stripWidth
  height: strip.thumbHeight
  y: strip.columnTop + strip.slotOf(stage) * strip.pitch
  opacity: away ? 0 : appear

  Behavior on y {
    enabled: card.settled && !card.away && !card.strip.held
    NumberAnimation { duration: Style.duration(420); easing.type: Easing.OutCubic }
  }
  NumberAnimation on appear { from: 0; to: 1; duration: Style.duration(260) }
  Component.onCompleted: Qt.callLater(() => card.settled = true)

  Item {
    id: body
    anchors.fill: parent
    scale: hover.containsMouse ? 1.06 : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

    Repeater {
      model: ScriptModel { values: card.windows.slice(0, 3) }

      delegate: Item {
        id: sheet

        required property var modelData
        readonly property int depth: Math.max(0, card.windows.indexOf(modelData))
        readonly property real aspect: preview.hasContent && preview.sourceSize.height > 0
          ? preview.sourceSize.width / preview.sourceSize.height : 1.6
        readonly property rect box: card.strip.thumbRect(depth, aspect)

        x: box.x
        y: box.y
        z: -depth
        width: box.width
        height: box.height

        RectangularShadow {
          anchors.fill: parent
          radius: Style.space(10)
          blur: Style.space(18)
          offset: Qt.vector2d(0, 5)
          color: Qt.rgba(0, 0, 0, 0.5)
          transform: Tilt { angle: card.strip.tilt; itemWidth: sheet.width; itemHeight: sheet.height }
        }

        ClippingRectangle {
          anchors.fill: parent
          radius: Style.space(10)
          color: Commons.Color.popups.background
          // Rendered to a texture so the tilted edges stay smooth.
          layer.enabled: true
          layer.smooth: true
          layer.textureSize: Qt.size(width * 2, height * 2)
          transform: Tilt { angle: card.strip.tilt; itemWidth: sheet.width; itemHeight: sheet.height }

          ScreencopyView {
            id: preview
            anchors.fill: parent
            captureSource: sheet.modelData.wayland
            live: true
          }
        }
      }
    }

    Row {
      x: Style.space(10)
      y: card.height - Style.space(28)
      spacing: -Style.space(8)

      Repeater {
        model: card.windows.map(t => t.wayland ? t.wayland.appId : "")
          .filter((id, i, all) => all.indexOf(id) === i).slice(0, 3)

        Image {
          required property string modelData
          readonly property var entry: DesktopEntries.heuristicLookup(modelData)
          width: Math.min(Style.space(36), card.strip.thumbWidth * 0.24)
          height: width
          sourceSize: Qt.size(width * 2, height * 2)
          source: Quickshell.iconPath(entry ? entry.icon : modelData, "application-x-executable")
        }
      }
    }
  }

  Text {
    anchors.top: parent.bottom
    anchors.topMargin: Style.space(10)
    anchors.horizontalCenter: parent.horizontalCenter
    width: card.width - Style.space(12)
    opacity: hover.containsMouse ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(160) } }
    textFormat: Text.PlainText
    text: card.windows.length === 0 ? ""
      : card.windows[0].title + (card.windows.length > 1 ? "  +" + (card.windows.length - 1) : "")
    elide: Text.ElideRight
    horizontalAlignment: Text.AlignHCenter
    color: Commons.Color.bar.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  // Click switches to the stage; dragging it onto the stage merges it in.
  MouseArea {
    id: hover

    property point start
    property bool dragging: false

    anchors.fill: parent
    enabled: !card.away
    hoverEnabled: true
    preventStealing: true
    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

    onPressed: mouse => {
      start = Qt.point(mouse.x, mouse.y)
      dragging = false
    }
    onPositionChanged: mouse => {
      if (!pressed) return
      if (Math.abs(mouse.x - start.x) + Math.abs(mouse.y - start.y) > 14) dragging = true
      if (dragging) card.strip.dragTo(card.windows[0], mapToItem(null, mouse.x, mouse.y))
    }
    onReleased: mouse => {
      if (!dragging) card.strip.switchTo(card.stage)
      else card.strip.drop(card.stage, mapToItem(null, mouse.x, mouse.y))
      dragging = false
    }
    onCanceled: {
      dragging = false
      card.strip.dragTo(null, Qt.point(0, 0))
    }
  }
}
