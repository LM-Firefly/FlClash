#version 460 core

precision highp float;

#include <flutter/runtime_effect.glsl>

uniform float uSize;
uniform float uPixels;
uniform float uSpin;
uniform vec2 uCover;
uniform vec2 uReveal;
uniform vec3 uColor;
uniform sampler2D uFrom;
uniform sampler2D uTo;

out vec4 fragColor;

vec2 cube(vec2 v) {
  return vec2(v.x * (v.x * v.x - 3.0 * v.y * v.y),
              v.y * (3.0 * v.x * v.x - v.y * v.y));
}

// How much of a pixel at radius r lies in nine petals of radius shape.x and
// depth shape.y, where wave is the cosine and sine of nine times its angle.
float petals(vec2 shape, vec2 wave, float r, float px) {
  float waist = 1.0 - shape.y * (1.0 - wave.x) * 0.5;
  float slope = 4.5 * shape.y * wave.y / waist;
  float inside = (shape.x * waist - r) / sqrt(1.0 + slope * slope);
  return clamp(inside * px + 0.5, 0.0, 1.0) * min(shape.x * px, 1.0);
}

void main() {
  vec2 p = FlutterFragCoord().xy / uSize * 2.0 - 1.0;
  float r = length(p);
  float px = 0.5 * uPixels;
  float edge = clamp((1.0 - r) * px + 0.5, 0.0, 1.0);
  vec2 nine = cube(cube(p / max(r, 1e-4)));
  float c = cos(9.0 * uSpin), s = sin(9.0 * uSpin);
  vec2 wave = vec2(nine.x * c + nine.y * s, nine.y * c - nine.x * s);
  // The rim is the disc's own edge, never the petals'.
  float at = min(r, 1.0 - 0.5 / px);
  vec2 uv = p / max(r, 1.0) * 0.5 + 0.5;
  vec3 col = texture(uFrom, uv).rgb;
  col = mix(col, uColor, petals(uCover, wave, at, px));
  col = mix(col, texture(uTo, uv).rgb, petals(uReveal, wave, at, px));
  fragColor = vec4(col * edge, edge);
}
