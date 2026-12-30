#version 460 core
// Sharpens a soft scan while it is copied (and cropped) for the reader: an
// unsharp mask that stays between the darkest and lightest pixel around, so
// lines get steeper without a pale halo, and that leaves paper grain alone.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uOrigin; // the copy's top left, in page pixels
uniform vec2 uPageSize;
uniform float uAmount;
uniform float uStep;  // page pixels between samples
uniform sampler2D uPage;

out vec4 fragColor;

vec4 at(vec2 p) {
  return texture(uPage, clamp(p, vec2(0.5), uPageSize - 0.5) / uPageSize);
}

void main() {
  vec2 p = FlutterFragCoord().xy + uOrigin;
  float s = uStep;
  vec4 c = at(p);
  vec3 n = at(p + vec2(0.0, -s)).rgb, e = at(p + vec2(s, 0.0)).rgb;
  vec3 o = at(p + vec2(0.0, s)).rgb, w = at(p + vec2(-s, 0.0)).rgb;
  vec3 ne = at(p + vec2(s, -s)).rgb, se = at(p + vec2(s, s)).rgb;
  vec3 sw = at(p + vec2(-s, s)).rgb, nw = at(p + vec2(-s, -s)).rgb;

  vec3 blur = (4.0 * c.rgb + 2.0 * (n + e + o + w) + ne + se + sw + nw) / 16.0;
  vec3 low = min(c.rgb, min(min(min(n, e), min(o, w)), min(min(ne, se), min(sw, nw))));
  vec3 high = max(c.rgb, max(max(max(n, e), max(o, w)), max(max(ne, se), max(sw, nw))));

  float range = dot(high - low, vec3(0.3, 0.59, 0.11));
  float edge = smoothstep(0.05, 0.18, range);
  vec3 sharp = clamp(c.rgb + uAmount * edge * (c.rgb - blur), low, high);
  fragColor = vec4(sharp, c.a);
}
