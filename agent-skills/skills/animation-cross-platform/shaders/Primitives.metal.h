// Primitives.metal.h — MSL port of primitives.agsl. Keep the two in sync.
//
// Add this header to the app target and `#include "Primitives.metal.h"` from
// your .metal files. Every function is `static`: all .metal files in a target
// link into ONE default.metallib, so non-static helpers with the same name in
// two files fail the build with duplicate symbols.
//
// What changed from the AGSL original (the whole diff):
//   atan(y, x)        -> atan2(y, x)
//   const float X     -> static constant float X   (program-scope rule)
//   float f(...)      -> static float f(...)
// Everything else is byte-for-byte the same.

#ifndef ANIMATION_PRIMITIVES_METAL_H
#define ANIMATION_PRIMITIVES_METAL_H

#include <metal_stdlib>
using namespace metal;

static constant float PI  = 3.14159265;
static constant float TAU = 6.28318531;

// ---- Coordinates -----------------------------------------------------------

static float2 uvNormalized(float2 p, float2 size) {
    return p / size;
}

static float2 uvCentered(float2 p, float2 size) {
    return (2.0 * p - size) / min(size.x, size.y);
}

static float2 rotate2(float2 v, float angle) {
    float s = sin(angle);
    float c = cos(angle);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

static float modFloor(float x, float y) {
    return x - y * floor(x / y);
}

static float modTrunc(float x, float y) {
    float q = x / y;
    return x - y * sign(q) * floor(abs(q));
}

static float2 toPolar(float2 v) {
    return float2(length(v), modFloor(atan2(v.y, v.x), TAU));
}

// ---- Shaping ---------------------------------------------------------------

static float remap(float x, float inMin, float inMax, float outMin, float outMax) {
    return outMin + (outMax - outMin) * clamp((x - inMin) / (inMax - inMin), 0.0, 1.0);
}

static float pulse(float x, float a, float b, float w) {
    return smoothstep(a - w, a + w, x) - smoothstep(b - w, b + w, x);
}

// ---- Hash and noise --------------------------------------------------------

static float hash21(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

static float2 grad2(float2 p) {
    float a = TAU * hash21(p);
    return float2(cos(a), sin(a));
}

static float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float gradientNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float a = dot(grad2(i), f);
    float b = dot(grad2(i + float2(1.0, 0.0)), f - float2(1.0, 0.0));
    float c = dot(grad2(i + float2(0.0, 1.0)), f - float2(0.0, 1.0));
    float d = dot(grad2(i + float2(1.0, 1.0)), f - float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float simplexNoise(float2 p) {
    const float F2 = 0.36602540;
    const float G2 = 0.21132487;
    float2 i = floor(p + (p.x + p.y) * F2);
    float2 x0 = p - i + (i.x + i.y) * G2;
    float2 i1 = (x0.x > x0.y) ? float2(1.0, 0.0) : float2(0.0, 1.0);
    float2 x1 = x0 - i1 + G2;
    float2 x2 = x0 - 1.0 + 2.0 * G2;
    float3 w = max(0.5 - float3(dot(x0, x0), dot(x1, x1), dot(x2, x2)), 0.0);
    w = w * w * w * w;
    float3 g = float3(dot(grad2(i), x0), dot(grad2(i + i1), x1), dot(grad2(i + 1.0), x2));
    return 99.0 * dot(w, g);
}

static float fbm(float2 p) {
    float sum = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 5; i++) {
        sum += amp * gradientNoise(p);
        p = rotate2(p, 0.5) * 2.02 + 17.0;
        amp *= 0.5;
    }
    return sum;
}

// ---- Signed distance fields ------------------------------------------------

static float sdCircle(float2 p, float radius) {
    return length(p) - radius;
}

static float sdBox(float2 p, float2 halfSize) {
    float2 d = abs(p) - halfSize;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

static float sdRoundBox(float2 p, float2 halfSize, float radius) {
    return sdBox(p, halfSize - radius) - radius;
}

static float sdSegment(float2 p, float2 a, float2 b) {
    float2 pa = p - a;
    float2 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

static float opUnion(float a, float b)     { return min(a, b); }
static float opIntersect(float a, float b) { return max(a, b); }
static float opSubtract(float a, float b)  { return max(a, -b); }

static float opSmoothUnion(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float aaFill(float d, float px) {
    return clamp(0.5 - d / px, 0.0, 1.0);
}

static float aaStroke(float d, float halfWidth, float px) {
    return aaFill(abs(d) - halfWidth, px);
}

static float glow(float d, float radius) {
    float x = max(d, 0.0) / radius;
    return exp(-x * x);
}

// ---- Displacement fields ---------------------------------------------------

static float2 rippleOffset(float2 p, float2 origin, float t,
                           float speed, float amplitude, float frequency, float decay) {
    float2 v = p - origin;
    float dist = length(v);
    float local = max(t - dist / speed, 0.0);
    float wave = amplitude * sin(frequency * local) * exp(-decay * local);
    float2 dir = dist > 0.0001 ? v / dist : float2(0.0);
    return dir * wave;
}

static float2 lensOffset(float d, float2 n, float rimWidth, float strength) {
    float rim = 1.0 - clamp(-d / rimWidth, 0.0, 1.0);
    return -n * rim * rim * strength;
}

// ---- Colour ----------------------------------------------------------------

static half4 premultiply(half4 c) {
    return half4(c.rgb * c.a, c.a);
}

static half4 unpremultiply(half4 c) {
    return c.a > 0.0 ? half4(c.rgb / c.a, c.a) : half4(0.0);
}

static float luma(float3 rgb) {
    return dot(rgb, float3(0.2126, 0.7152, 0.0722));
}

static float3 palette(float t, float3 a, float3 b, float3 c, float3 d) {
    return a + b * cos(TAU * (c * t + d));
}

#endif // ANIMATION_PRIMITIVES_METAL_H
