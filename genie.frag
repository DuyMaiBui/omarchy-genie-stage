#version 440

layout(location = 0) in vec2 uv;
layout(location = 1) in vec2 size;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  float progress;
  float tilt;
  float radius;
  vec4 thumb;
  vec4 stage;
  vec4 backing;
};

layout(binding = 1) uniform sampler2D source;

void main() {
  vec4 color = texture(source, uv);
  color += backing * (1.0 - color.a); // see-through windows keep a solid sheet

  // Rounded corners.
  vec2 corner = abs(uv - 0.5) * size - (size * 0.5 - radius);
  float outside = length(max(corner, 0.0)) - radius;

  fragColor = color * (1.0 - smoothstep(-1.0, 0.5, outside)) * qt_Opacity;
}
