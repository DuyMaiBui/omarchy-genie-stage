import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons

// The thumbnail that follows the pointer while a stage is dragged out.
PanelWindow {
  id: proxy

  property var window: null
  property point at
  property int thumbWidth: 180

  visible: window !== null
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

  ClippingRectangle {
    x: proxy.at.x - width / 2
    y: proxy.at.y - height / 2
    width: preview.implicitWidth
    height: preview.implicitHeight
    radius: Style.space(10)
    color: Commons.Color.popups.background
    opacity: 0.85

    ScreencopyView {
      id: preview
      anchors.fill: parent
      captureSource: proxy.window ? proxy.window.wayland : null
      constraintSize: Qt.size(proxy.thumbWidth * 1.3, proxy.thumbWidth)
      live: true
    }
  }
}
