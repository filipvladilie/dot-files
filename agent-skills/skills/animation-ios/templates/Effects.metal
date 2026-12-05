// Effects.metal — SwiftUI stitchable shader templates (iOS 17+).
//
// Add this file to the app target. Xcode compiles every .metal file into
// default.metallib and SwiftUI looks functions up by name:
// ShaderLibrary.<functionName>(args...). Swift wiring is in ShaderEffects.swift.
//
// Conventions every function here follows:
//   - `position` is in POINTS in the view's own space, origin top-left.
//   - Colours are premultiplied alpha, in and out.
//   - Coordinates and time are `float`; only final colours are `half`.
//   - Helpers are `static`: all .metal files link into one library, so a
//     non-static helper with a common name breaks the build elsewhere.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// ---- Helpers ---------------------------------------------------------------

static constant float TAU = 6.28318531;

static float hash21(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

static float2 grad2(float2 p) {
    float a = TAU * hash21(p);
    return float2(cos(a), sin(a));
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

static float2 rotate2(float2 v, float angle) {
    float s = sin(angle);
    float c = cos(angle);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// 4 octaves. Each octave is 4 lattice lookups, so this is the cost centre:
// drop octaves before dropping resolution.
static float fbm(float2 p) {
    float sum = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 4; i++) {
        sum += amp * gradientNoise(p);
        p = rotate2(p, 0.5) * 2.02 + 17.0;
        amp *= 0.5;
    }
    return sum;
}

static float sdRoundBox(float2 p, float2 halfSize, float radius) {
    float2 d = abs(p) - (halfSize - radius);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

// Reads the layer with the coordinate kept inside the view's bounds, so the
// view's silhouette stays fixed while its interior distorts.
// `bounds` is the Swift-side `.boundingRect` argument: (x, y, width, height).
//
// Without this clamp, layer.sample() reads the margin that maxSampleOffset adds
// around the view. That margin is transparent, so the view's edge would move
// with the distortion and show a see-through fringe. Use plain layer.sample()
// if a free-moving edge is what you want, and do the same on Android.
static half4 sampleInside(SwiftUI::Layer layer, float2 p, float4 bounds) {
    return layer.sample(clamp(p, bounds.xy + 0.5, bounds.xy + bounds.zw - 0.5));
}

// ---- 1. Ripple — use with .layerEffect ------------------------------------
// A damped wave travelling outward from `origin`. `time` = seconds since the tap.
// maxSampleOffset on the Swift side must be >= amplitude.
// Ring spacing = speed * 2π / frequency.

[[ stitchable ]] half4 ripple(float2 position, SwiftUI::Layer layer, float4 bounds,
                              float2 origin, float time,
                              float amplitude, float frequency, float decay, float speed) {
    float2 v = position - origin;
    float dist = length(v);
    float local = max(time - dist / speed, 0.0);   // seconds since the front passed here
    float wave = amplitude * sin(frequency * local) * exp(-decay * local);
    float2 dir = dist > 0.0001 ? v / dist : float2(0.0);

    half4 color = sampleInside(layer, position + dir * wave, bounds);
    // Lighten crests, darken troughs: makes the wave readable on flat colour.
    color.rgb += half3(0.25 * wave / max(amplitude, 0.0001)) * color.a;
    return color;
}

// ---- 2. Noise gradient — use with .colorEffect -----------------------------
// Slow domain-warped noise blended across three colours. Apply to a filled
// shape; multiplying by color.a keeps that shape's antialiased edge.

[[ stitchable ]] half4 noiseGradient(float2 position, half4 color,
                                     float2 size, float time,
                                     half4 c0, half4 c1, half4 c2) {
    // Divide by the SHORT side so the pattern does not stretch with the view.
    float2 p = position / max(min(size.x, size.y), 1.0) * 1.6;
    float w = fbm(p + float2(0.0, 0.11 * time));
    float a = fbm(p + 2.0 * float2(w, -w) + float2(0.05 * time, 0.0)) * 1.4 + 0.5;
    float b = w * 1.4 + 0.5;

    half4 c = mix(c0, c1, half(smoothstep(0.2, 0.8, a)));
    c = mix(c, c2, half(smoothstep(0.35, 0.9, b)));
    return c * color.a;
}

// ---- 3. Touch glow — use with .colorEffect ---------------------------------
// Additive radial glow centred on the finger. `intensity` 0..1 is animated
// from Swift; at 0 the Swift side disables the effect entirely.

[[ stitchable ]] half4 touchGlow(float2 position, half4 color,
                                 float2 touch, float radius, half4 glowColor, float intensity) {
    float d = distance(position, touch);
    float g = exp(-(d * d) / (radius * radius)) * intensity;
    half4 lit = color + glowColor * half(g) * color.a;
    return half4(min(lit.rgb, half3(1.0)), color.a);
}

// ---- 4. Glass lens — use with .layerEffect ---------------------------------
// A rounded-rect lens that refracts what is underneath, with chromatic
// aberration at the rim. maxSampleOffset must be >= refraction * (1 + dispersion).
// 4 texture samples + 5 SDF evaluations per pixel inside the lens.

[[ stitchable ]] half4 glassLens(float2 position, SwiftUI::Layer layer, float4 bounds,
                                 float2 center, float2 halfSize, float cornerRadius,
                                 float refraction, float dispersion) {
    float2 p = position - center;
    float d = sdRoundBox(p, halfSize, cornerRadius);
    half4 base = layer.sample(position);
    if (d > 1.0) { return base; }                  // outside the lens: untouched

    // Outward normal = gradient of the SDF, by central differences 1pt apart.
    float2 ex = float2(1.0, 0.0);
    float2 ey = float2(0.0, 1.0);
    float2 g = float2(sdRoundBox(p + ex, halfSize, cornerRadius) - sdRoundBox(p - ex, halfSize, cornerRadius),
                      sdRoundBox(p + ey, halfSize, cornerRadius) - sdRoundBox(p - ey, halfSize, cornerRadius));
    float gl = length(g);
    float2 n = gl > 0.0001 ? g / gl : float2(0.0);

    float rimWidth = min(halfSize.x, halfSize.y) * 0.7;
    float rim = 1.0 - clamp(-d / rimWidth, 0.0, 1.0);   // 0 at the centre, 1 at the edge
    float2 bend = -n * rim * rim * refraction;         // sample from further inside

    // Chromatic aberration: each channel bends by a slightly different amount.
    half4 mid = sampleInside(layer, position + bend, bounds);
    half4 c;
    c.r = sampleInside(layer, position + bend * (1.0 + dispersion), bounds).r;
    c.g = mid.g;
    c.b = sampleInside(layer, position + bend * (1.0 - dispersion), bounds).b;
    c.a = mid.a;

    // Thin specular rim so the edge reads as glass.
    c.rgb += half3(pow(rim, 8.0) * 0.35) * c.a;

    return mix(base, c, half(clamp(0.5 - d, 0.0, 1.0)));   // 1pt antialiased edge
}
