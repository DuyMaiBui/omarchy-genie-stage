#version 440

// Liquid "genie" flight between a tilted thumbnail and the stage window.
// progress 0 = thumbnail, 1 = stage. The right edge leads and the left edge
// lags, which stretches the picture into a neck. Rebuild after editing:
//   /usr/lib/qt6/bin/qsb --qt6 -o genie.vert.qsb genie.vert
//   /usr/lib/qt6/bin/qsb --qt6 -o genie.frag.qsb genie.frag

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 uv;
layout(location = 1) out vec2 size;

layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  float progress;
  float tilt;    // radians
  float radius;
  vec4 thumb;    // x, y, width, height
  vec4 stage;
  vec4 backing;
};

const float LAG = 0.55;
const float RIPPLE = 18.0;

void main() {
  uv = qt_MultiTexCoord0;

  float q = smoothstep(0.0, 1.0, clamp((progress - (1.0 - uv.x) * LAG) / (1.0 - LAG), 0.0, 1.0));

  // Thumbnail end, with the same perspective as Tilt.qml.
  vec2 local = (uv - 0.5) * thumb.zw;
  float w = 1.0 + local.x * sin(tilt) / (thumb.z * 1.8);
  vec2 near = thumb.xy + thumb.zw * 0.5 + vec2(local.x * cos(tilt), local.y) / w;

  vec2 far = stage.xy + uv * stage.zw;

  vec2 pos = mix(near, far, q);
  pos.y += sin(uv.x * 9.0 - progress * 11.0) * RIPPLE * 4.0 * q * (1.0 - q);

  size = mix(thumb.zw, stage.zw, q);
  gl_Position = qt_Matrix * vec4(pos, 0.0, 1.0);
}
