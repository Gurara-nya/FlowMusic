#version 460 core
#include <flutter/runtime_effect.glsl>

// Coordinates and sigma are in the row's own logical pixels. Read the
// original, full resolution glyphs even when the canvas is being scaled.
uniform vec2 uSize;
uniform float uSigma;
uniform float uAlpha;
uniform sampler2D uRow;
out vec4 fragColor;

// Symmetric Gaussian weights, normalized over +/- 2.55 sigma. A rotated
// lattice avoids repeatedly sampling along the stems of a glyph.
const float a = 0.33984092;
const float b = 0.23680278;
const float c = 0.08011616;
const float d = 0.01316060;

vec4 row(vec2 uv, vec2 stepX) {
  return texture(uRow, uv) * a
      + (texture(uRow, uv - stepX) + texture(uRow, uv + stepX)) * b
      + (texture(uRow, uv - 2.0 * stepX) + texture(uRow, uv + 2.0 * stepX)) * c
      + (texture(uRow, uv - 3.0 * stepX) + texture(uRow, uv + 3.0 * stepX)) * d;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  if (uSigma <= 0.10) {
    fragColor = texture(uRow, uv) * uAlpha;
  } else {
    vec2 axis = vec2(0.912, 0.4102) * (0.8602 * uSigma);
    vec2 dx = axis / uSize;
    vec2 dy = vec2(-axis.y, axis.x) / uSize;
    vec4 result = row(uv, dx) * a
        + (row(uv - dy, dx) + row(uv + dy, dx)) * b
        + (row(uv - 2.0 * dy, dx) + row(uv + 2.0 * dy, dx)) * c
        + (row(uv - 3.0 * dy, dx) + row(uv + 3.0 * dy, dx)) * d;
    fragColor = result * uAlpha;
  }
}
