import QtQuick

// macOS style turn toward the stage: the outer edge comes forward and the inner
// edge recedes. Rotation {} has too weak a perspective at thumbnail size, so the
// projection is written out.
Matrix4x4 {
  property real angle: 0
  property real itemWidth: 0
  property real itemHeight: 0

  matrix: {
    var rad = angle * Math.PI / 180
    var cx = itemWidth / 2, cy = itemHeight / 2
    var depth = Math.max(1, itemWidth * 1.8)
    return Qt.matrix4x4(1, 0, 0, cx, 0, 1, 0, cy, 0, 0, 1, 0, 0, 0, 0, 1)
      .times(Qt.matrix4x4(Math.cos(rad), 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, Math.sin(rad) / depth, 0, 0, 1))
      .times(Qt.matrix4x4(1, 0, 0, -cx, 0, 1, 0, -cy, 0, 0, 1, 0, 0, 0, 0, 1))
  }
}
