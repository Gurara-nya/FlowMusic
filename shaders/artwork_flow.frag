#version 460 core
#include <flutter/runtime_effect.glsl>

// Float uniforms (indices 0..38)
uniform vec2 uSize;          // 0, 1
uniform float uTime;         // 2
uniform float uDarkness;     // 3  (1.0 = dark, 0.0 = light)
uniform float uBlend;        // 4  (0.0 = previous cover, 1.0 = current cover)
uniform float uEnergy;       // 5  (0..1 overall energy)
uniform float uPulse;        // 6  (0..1 beat pulse)
uniform float uMelody;       // 7  (0..1 melodic level)
uniform float uDetail;       // 8  (0..1 high-freq ripple)
uniform vec4 uBandsLow;      // 9, 10, 11, 12  (bands 0..3)
uniform vec2 uBandsHigh;     // 13, 14         (bands 4..5)

// Frame-constant center.xy and (cos, sin) of each lens (15..38)
uniform vec4 uLens0;
uniform vec4 uLens1;
uniform vec4 uLens2;
uniform vec4 uLens3;
uniform vec4 uLens4;
uniform vec4 uLens5;

// Image samplers (accessed globally so both Impeller and SkSL compile cleanly)
uniform sampler2D uCurrent;
uniform sampler2D uPrevious;

out vec4 fragColor;

vec2 rotatePoint(vec2 p, float angle) {
  float s = sin(angle);
  float c = cos(angle);
  return vec2(c * p.x + s * p.y, c * p.y - s * p.x);
}

float lowSwell() {
  return uBandsLow.x * 0.6 + uBandsLow.y * 0.4;
}

vec4 lensTransform(int i) {
  if (i == 0) return uLens0;
  if (i == 1) return uLens1;
  if (i == 2) return uLens2;
  if (i == 3) return uLens3;
  if (i == 4) return uLens4;
  return uLens5;
}

float spotRadius(int i) {
  if (i == 0) return 0.60;
  if (i == 1) return 0.54;
  if (i == 2) return 0.46;
  if (i == 3) return 0.42;
  if (i == 4) return 0.37;
  return 0.32;
}

float spotLens(int i) {
  if (i == 0) return 0.41;
  if (i == 1) return 0.385;
  if (i == 2) return 0.33;
  if (i == 3) return 0.32;
  return 0.305;
}

float spotTwist(int i) {
  if (i == 0) return 0.336;
  if (i == 1) return -0.304;
  if (i == 2) return 0.288;
  if (i == 3) return -0.288;
  if (i == 4) return 0.304;
  return -0.32;
}

float spotLevel(int i) {
  if (i == 0) return uBandsLow.x;
  if (i == 1) return uBandsLow.y;
  if (i == 2) return uBandsLow.z;
  if (i == 3) return uBandsLow.w;
  if (i == 4) return uBandsHigh.x;
  return uBandsHigh.y;
}

vec2 spotLensUV(vec2 screenUV) {
  float minSide = max(min(uSize.x, uSize.y), 1.0);
  vec2 aspect = uSize / minSide;
  vec2 shift = vec2(0.0);
  float pull = 0.0;

  for (int i = 0; i < 6; i++) {
    float level = spotLevel(i);
    if (level > 0.001) {
      vec4 lens = lensTransform(i);
      vec2 delta = (screenUV - lens.xy) * aspect;
      vec2 quarter = vec2(delta.y, -delta.x);
      vec2 local = delta * lens.z + quarter * lens.w;
      local *= vec2(1.0 / (1.0 + level * 0.60), 1.0 + level * 0.20);
      float radius = spotRadius(i) * (0.9 + level * 0.15);
      float falloff = exp(-dot(local, local) / (radius * radius)) * level;
      // |a| <= .336. Taylor error < 0.000002 for both components.
      float a = spotTwist(i) * falloff;
      float aa = a * a;
      float c = 1.0 + aa * (-0.5 + aa / 24.0);
      float s = a * (1.0 + aa * (-1.0 / 6.0 + aa / 120.0));
      vec2 twisted = delta * c + quarter * s;
      float weight = falloff * spotLens(i);
      shift += (twisted * (1.0 - weight) - delta) / aspect;
      pull += weight;
    }
  }
  return screenUV + shift * min(1.0, 0.44 / max(pull, 0.001));
}

vec3 sampleCoverSlot(int slot, vec2 uv) {
  vec2 clamped = clamp(uv, vec2(0.002), vec2(0.998));
  if (slot == 0) {
    return texture(uCurrent, clamped).rgb;
  }
  return texture(uPrevious, clamped).rgb;
}

vec3 coverLayersSlot(int slot, vec2 uv) {
  vec2 point = (uv - 0.5) * uSize;
  float side = max(max(uSize.x, uSize.y), 1.0);
  float diag = max(length(uSize), 1.0);
  float zoom = 1.0 + uEnergy * 0.02 + lowSwell() * 0.053 + uPulse * 0.06;

  vec2 base = rotatePoint(point, uTime * 0.065) / (diag * zoom) + 0.5;
  vec3 color = sampleCoverSlot(slot, base);

  for (int i = 1; i < 3; i++) {
    float fi = float(i);
    float angle = (i == 1) ? (-uTime * 0.085 + 1.7) : (uTime * 0.055 + 3.8);
    vec2 offset = (i == 1) ? vec2(-0.36, -0.27) : vec2(0.32, 0.30);
    offset += vec2(sin(uTime * 0.09 + fi), cos(uTime * 0.07 + fi)) * (0.12 + uMelody * 0.045);
    vec2 sampleUV = rotatePoint(point / (side * zoom) - offset, angle) + 0.5;
    float edge = min(min(sampleUV.x, sampleUV.y), min(1.0 - sampleUV.x, 1.0 - sampleUV.y));
    float alpha = smoothstep(0.0, 0.24, edge) * 0.78;
    color = mix(color, sampleCoverSlot(slot, sampleUV), alpha);
  }
  return color;
}

vec3 artworkCompositionSlot(int slot, vec2 lensUV, vec2 flowUV) {
  vec3 flow = coverLayersSlot(slot, flowUV);
  float shortSide = max(min(uSize.x, uSize.y), 1.0);
  vec2 motifSize = vec2(shortSide * 1.42);
  float wide = smoothstep(1.0, 1.6, uSize.x / max(uSize.y, 1.0));
  vec2 center = vec2(mix(0.5, 0.65, wide), 0.48);

  vec2 drift = vec2(sin(uTime * 0.27) * 0.085, sin(uTime * 0.21) * 0.055) * shortSide;
  float tilt = sin(uTime * 0.19) * 0.11;
  float breathing = 1.0 + uEnergy * 0.013 + lowSwell() * 0.06 + uPulse * 0.027;
  vec2 point = (lensUV - center) * uSize - drift;
  vec2 motifUV = rotatePoint(point, tilt) / (motifSize * breathing) + 0.5;

  vec2 margin = min(motifUV, 1.0 - motifUV);
  vec2 feather = smoothstep(vec2(0.0), vec2(0.18), margin);
  return mix(flow, sampleCoverSlot(slot, motifUV), 0.54 * feather.x * feather.y);
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 screenUV = fragCoord / safeSize;

  vec2 lensUV = spotLensUV(screenUV);
  vec2 uv = lensUV;
  vec2 p = uv - 0.5;

  float fold = 0.065 + uEnergy * 0.02 + lowSwell() * 0.08
      + uPulse * 0.06 + uMelody * 0.04;
  uv += vec2(sin(p.y * 7.0 + uTime * 0.31), cos(p.x * 6.0 - uTime * 0.27)) * (uDetail * 0.008);
  uv += vec2(sin(p.y * 4.8 + uTime * 0.13), cos(p.x * 4.1 - uTime * 0.11)) * fold;
  uv = rotatePoint(uv - 0.5, sin(uTime * 0.10) * 0.13 + uPulse * 0.04) * 0.84 + 0.5;

  vec3 color;
  if (uBlend >= 0.999) {
    color = artworkCompositionSlot(0, lensUV, uv);
  } else if (uBlend <= 0.001) {
    color = artworkCompositionSlot(1, lensUV, uv);
  } else {
    color = mix(
      artworkCompositionSlot(1, lensUV, uv),
      artworkCompositionSlot(0, lensUV, uv),
      uBlend
    );
  }

  float luminance = dot(color, vec3(0.299, 0.587, 0.114));
  color = clamp(luminance + (color - luminance) * mix(1.4, 0.92, uDarkness), 0.0, 1.0);

  color *= mix(0.96, 0.72, uDarkness);
  float peak = max(color.r, max(color.g, color.b));
  float brightness = dot(color, vec3(0.299, 0.587, 0.114));
  float colorAllowance = 0.65 * (1.0 - uDarkness);
  float highlight = mix(peak, brightness, colorAllowance);
  float ceiling = mix(0.80, 0.68, uDarkness);
  color *= min(1.0, ceiling / max(highlight, 0.001));

  float lightBottomShade = smoothstep(0.55, 1.0, screenUV.y) * 0.05;
  float darkBottomShade = smoothstep(0.15, 1.0, screenUV.y) * 0.15;
  float bottomShade = mix(lightBottomShade, darkBottomShade, uDarkness);
  float edgeShade = smoothstep(0.28, 0.75, length(screenUV - 0.5)) * (0.10 * uDarkness);
  color *= (1.0 - bottomShade - edgeShade);

  // Leave the music's color and six optical lenses in motion, but limit
  // their contribution behind the lyrics even with a near-white cover.
  vec3 graphite = vec3(0.067, 0.076, 0.093);
  color = mix(color, graphite + 0.32 * color, uDarkness);
  float noise = fract(52.9829189 * fract(dot(fragCoord, vec2(0.06711056, 0.00583715)))) - 0.5;
  color = clamp(max(color, vec3(0.015)) + noise / 255.0, 0.0, 1.0);

  fragColor = vec4(color, 1.0);
}
