#version 320 es

precision highp float;

#include <flutter/runtime_effect.glsl>

// x=left, y=top, z=width, w=height in glass-local canvas coordinates.
uniform vec4 u_bounds;
// x=timeSec, y=sloshEnergy(0..1), z=foamIntensity(0..1), w=fizz(0..1)
uniform vec4 u_params;
uniform vec4 u_top_color;
uniform vec4 u_mid_color;
uniform vec4 u_bot_color;
uniform vec4 u_foam_color;

// 32 normalized liquid column heights packed into 8 vec4 uniforms.
uniform vec4 u_h0;
uniform vec4 u_h1;
uniform vec4 u_h2;
uniform vec4 u_h3;
uniform vec4 u_h4;
uniform vec4 u_h5;
uniform vec4 u_h6;
uniform vec4 u_h7;

layout(location = 0) out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float pickComponent(vec4 v, int c) {
  if (c == 0) return v.x;
  if (c == 1) return v.y;
  if (c == 2) return v.z;
  return v.w;
}

float samplePackedHeight(int index) {
  int clamped = index < 0 ? 0 : (index > 31 ? 31 : index);
  int vecIdx = clamped / 4;
  int comp = clamped - vecIdx * 4;
  if (vecIdx == 0) return pickComponent(u_h0, comp);
  if (vecIdx == 1) return pickComponent(u_h1, comp);
  if (vecIdx == 2) return pickComponent(u_h2, comp);
  if (vecIdx == 3) return pickComponent(u_h3, comp);
  if (vecIdx == 4) return pickComponent(u_h4, comp);
  if (vecIdx == 5) return pickComponent(u_h5, comp);
  if (vecIdx == 6) return pickComponent(u_h6, comp);
  return pickComponent(u_h7, comp);
}

float sampleSmoothHeight(float u) {
  float fIdx = clamp(u, 0.0, 1.0) * 31.0;
  int i0 = int(floor(fIdx));
  int i1 = i0 < 31 ? i0 + 1 : 31;
  float frac = fIdx - float(i0);
  return mix(samplePackedHeight(i0), samplePackedHeight(i1), frac);
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 uv = clamp((pos - u_bounds.xy) / max(u_bounds.zw, vec2(1.0)), vec2(0.0), vec2(1.0));

  float t = u_params.x;
  float slosh = clamp(u_params.y, 0.0, 1.0);
  float foamAmt = clamp(u_params.z, 0.0, 1.0);
  float fizz = clamp(u_params.w, 0.0, 1.0);

  float hNorm = clamp(sampleSmoothHeight(uv.x), 0.02, 1.0);
  float surfaceY = 1.0 - hNorm;
  float depth = clamp((uv.y - surfaceY) / max(hNorm, 0.05), 0.0, 1.0);

  // Subsurface color falloff from surface highlight to deep interior.
  vec4 baseCol = depth < 0.45
      ? mix(u_top_color, u_mid_color, depth / 0.45)
      : mix(u_mid_color, u_bot_color, (depth - 0.45) / 0.55);

  vec3 rgb = baseCol.rgb;
  float alpha = baseCol.a;

  // Subsurface daylight transmission just beneath the surface.
  float subsurface = exp(-depth * 4.5) * 0.18;
  rgb += u_top_color.rgb * subsurface;

  // Drifting caustic shimmer through upper/mid liquid depth.
  float w1 = sin(uv.x * 15.0 + t * 2.2 + uv.y * 5.0);
  float w2 = cos(uv.x * 10.5 - t * 1.7 + sin(uv.y * 7.5 + t * 0.8));
  float caustic = smoothstep(0.35, 0.98, 0.5 + 0.5 * (w1 * w2));
  float causticMask = exp(-depth * 2.2) * (0.14 + 0.16 * slosh);
  rgb += mix(u_top_color.rgb, vec3(1.0), 0.55) * caustic * causticMask;

  // Procedural foam noise near the top surface and fizz sparkle.
  float nFoam = valueNoise(vec2(uv.x * 26.0 + t * 0.6, uv.y * 22.0 - t * 0.35));
  float foamZone = exp(-depth * 11.0) * smoothstep(0.32, 0.85, nFoam + foamAmt * 0.45);
  rgb = mix(rgb, u_foam_color.rgb, clamp(foamZone * foamAmt, 0.0, 0.85));

  if (fizz > 0.05) {
    float sparkleNoise = valueNoise(vec2(uv.x * 36.0, uv.y * 36.0 + t * 2.8));
    float fizzSpeck = smoothstep(0.84, 0.97, sparkleNoise) * fizz;
    rgb = mix(rgb, vec3(1.0, 0.96, 0.88), fizzSpeck * 0.35);
  }

  // Fresnel edge highlight along left & right glass walls + crisp meniscus.
  float wallDist = abs(uv.x * 2.0 - 1.0);
  float fresnel = pow(wallDist, 3.2) * (0.28 + 0.12 * slosh);
  float meniscus = exp(-depth * 24.0) * 0.25;
  rgb = mix(rgb, vec3(1.0, 0.99, 0.95), clamp(fresnel + meniscus, 0.0, 0.55));
  alpha = clamp(alpha + fresnel * 0.18 + meniscus * 0.12, 0.0, 1.0);

  fragColor = vec4(rgb * alpha, alpha);
}
