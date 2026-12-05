# Shader dialect map

How one fragment shader is written in Metal Shading Language, AGSL / SkSL, GLSL and WGSL, and what silently changes meaning between them.

**Contents:** [Model](#model) · [Host contract](#host-contract) · [Types and built-ins](#types-and-built-ins) · [Silent differences](#silent-differences) · [Portable subset](#portable-subset) · [Worked example](#worked-example-one-ripple-four-dialects) · [Compile-checking](#compile-checking-each-dialect)

## Model

Treat **AGSL-flavoured code with `float2` / `half4` type names** as the canonical dialect:

| Target | Effort from canonical |
|---|---|
| AGSL (Android), SkSL (React Native Skia, Compose Multiplatform via Skiko) | None: same language |
| MSL (SwiftUI, Metal) | Near zero: change the entry point, `atan` → `atan2`, mark helpers `static`, make globals `static constant` |
| GLSL ES / GLSL (WebGL, Flutter) | A type-alias shim (`shaders/glsl-shim.glsl`) plus a new entry point |
| WGSL (WebGPU) | A rewrite of syntax, mechanical but manual. The maths is unchanged. |

Keep **all** platform-specific code in two places: the entry point (how inputs arrive, how the result leaves) and the content-sampling call. Everything between is shared maths. `shaders/primitives.agsl` and `shaders/Primitives.metal.h` are the same file under that rule; the diff between them is three kinds of line.

## Host contract

What each host gives the shader and expects back.

| | SwiftUI (MSL) | Android (AGSL) | Flutter (GLSL) | WebGPU (WGSL) |
|---|---|---|---|---|
| Entry point | `[[ stitchable ]] half4 f(float2 position, …)` | `half4 main(float2 fragCoord)` | `void main()`, writes `out vec4 fragColor` | `@fragment fn main(@builtin(position) p: vec4f) -> @location(0) vec4f` |
| Position | Argument | Argument | `FlutterFragCoord().xy` | `p.xy` |
| **Position unit** | **Points** (density-independent) | **Pixels** | Logical pixels | Pixels |
| Origin | Top-left, y down | Top-left, y down | Top-left, y down | Top-left, y down |
| Inputs | Extra function arguments, in order | `uniform` globals, set by name | `uniform` globals, set by **index** in declaration order | Fields of a uniform struct in a bind group |
| Size of the area | Pass it (`.float2(proxy.size)` / `.boundingRect`) | Pass it (`iResolution`) | Pass it | Pass it |
| Read content | `layer.sample(position)` in **points** | `content.eval(coord)` in **pixels** | `texture(sampler, uv)` with **0–1** UV | `textureSample(tex, samp, uv)` with **0–1** UV |
| Read outside bounds | Transparent margin of `maxSampleOffset`, then clamped | Transparent | Depends on the sampler | Depends on the sampler |
| Colour | Premultiplied `half4` | Premultiplied `half4` | Premultiplied `vec4` | Whatever the pipeline's blend state expects |
| Raw WebGL / OpenGL note | — | — | — | `gl_FragCoord` origin is **bottom-left** in plain GL: flip y |

Two rows cause most cross-platform bugs:

- **Units.** The same constant (`12.0` for an amplitude) is 12 points on iOS and 12 pixels on Android, which is a third of the size on a 3× screen. Never hard-code lengths. Pass them as inputs, converted from `dp` on Android.
- **Content sampling.** Points, pixels or 0–1 UV depending on the host. Keep the shared maths in the host's position unit and convert only at the sampling call.

## Types and built-ins

| Concept | MSL | AGSL / SkSL | GLSL | WGSL |
|---|---|---|---|---|
| Vectors | `float2` `float3` `float4` | `float2` … or `vec2` … | `vec2` `vec3` `vec4` | `vec2f` `vec3f` `vec4f` |
| Medium precision | `half`, `half4` | `half`, `half4` | `mediump` qualifier | none (`f32`; `f16` is an extension) |
| Matrices | `float2x2` | `float2x2` or `mat2` | `mat2` | `mat2x2f` |
| Two-argument arctangent | `atan2(y, x)` | `atan(y, x)` | `atan(y, x)` | `atan2(y, x)` |
| Modulo | `fmod(x, y)` (truncates) | `mod(x, y)` (floors) | `mod(x, y)` (floors) | `x % y` (truncates) |
| Clamp to 0–1 | `saturate(x)` | `saturate(x)` | `clamp(x, 0.0, 1.0)` | `saturate(x)` |
| Inverse square root | `rsqrt(x)` | `inversesqrt(x)` | `inversesqrt(x)` | `inverseSqrt(x)` |
| Fractional part, mix, step, smoothstep, length, dot, normalize, floor, abs, min, max, sin, cos, exp, pow | same names | same names | same names | same names |
| Ternary on vectors | `c ? a : b` | `c ? a : b` | `c ? a : b` | `select(b, a, c)`: note the argument order |
| Screen-space derivatives | `dfdx` `dfdy` `fwidth` | not available | `dFdx` `dFdy` `fwidth` (ES 3.0+) | `dpdx` `dpdy` `fwidth` |
| Discard the fragment | not in stitchable shaders | return transparent | `discard` | `discard` |
| Global constant | `static constant float K = 1.0;` | `const float K = 1.0;` | `const float K = 1.0;` | `const K = 1.0;` |
| Helper function | `static float f(float2 p)` | `float f(float2 p)` | `float f(vec2 p)` | `fn f(p: vec2f) -> f32` |
| Output parameter | `float2 &p` | `inout float2 p` | `inout vec2 p` | pointer (`ptr<function, vec2f>`) |
| Truncate / round | `trunc` `round` | **not available** | `trunc` `round` (ES 3.00+) | `trunc` `round` |
| Loop bounds | free | compile-time constant; no `while` | constant in ES 1.00, free in ES 3.00+ | free |
| Preprocessor | yes | **no** | yes | no |
| Integers and bit operations | yes | no `&`, `|`, `%` on integers; no `%` on floats | ES 3.00+ | yes |

AGSL is the smallest of the four: it has the GLSL ES 1.00 function set. Checked against the SkSL compiler, these are **missing**: `trunc`, `round`, `tanh`, `isnan`, `transpose`, `fwidth`, `dFdx`. These are present: `sign`, `mod`, `exp2`, `inversesqrt`, `saturate`, `distance`, `reflect`, `inverse`.

## Silent differences

These compile everywhere and produce different pictures.

| Trap | Detail | Portable form |
|---|---|---|
| Modulo of negatives | `mod(-0.25, 1.0)` is `0.75`; `fmod(-0.25, 1.0)` is `-0.25` | New shader: `modFloor`. **Porting an existing shader: reproduce what the source does.** A source using MSL `fmod` or WGSL `%` needs `modTrunc` on AGSL/GLSL, or the picture changes wherever the argument is negative. If the truncation is itself a bug in the source, say so and fix both platforms in one change. |
| `atan` argument order | `atan(y, x)` everywhere it has two arguments, but named `atan2` in MSL and WGSL. One-argument `atan(y / x)` loses the quadrant. | Wrap it once in `toPolar` |
| Length units | Points on iOS, pixels on Android | Pass every length as an input |
| `half` precision | 16-bit: about three significant decimal digits. Fine for colour, ruinous for coordinates, time and hashes. | `float` for everything except final colour |
| Sine-based hash | `fract(sin(x) * 43758.5)` depends on the GPU's `sin` precision; patterns can differ between devices and break down for large inputs | Keep hash inputs small (wrap coordinates and time); never assume two devices match bit for bit |
| `pow` with a negative base | Undefined in every dialect | `pow(abs(x), y)` or restructure |
| Division by zero, `normalize` of a zero vector | NaN, which then spreads through `mix` and `min` | Guard: `len > 0.0001 ? v / len : float2(0.0)` |
| `smoothstep` with `edge0 >= edge1` | Undefined | Keep the edges ordered; use `1.0 - smoothstep(a, b, x)` to invert |
| Reading outside the content | Android returns transparent. SwiftUI returns its `maxSampleOffset` margin, which is also transparent unless the view draws there, and clamps only beyond that margin. So by default the element's edge moves with a distortion on both. | Decide once, then do the same everywhere: clamp the coordinate to the element's bounds on **both** platforms (fixed silhouette), or on **neither** (free edge). On Android a free edge that moves *outward* also needs the layer enlarged (`LayerOutsets`, ui 1.12+): check that pairing on a device. |
| `atan(0, 0)` | Undefined in AGSL and GLSL; MSL's `atan2(0, 0)` normally gives 0 | Guard the centre pixel when the angle at the origin matters |
| Premultiplied alpha | Adding light to a premultiplied colour must be scaled by alpha; channel-splitting assumes opaque content | Multiply additions by `color.a` |
| Names already taken | SkSL rejects a helper with the same name and parameter types as one of its built-ins ("duplicate definition of intrinsic function"): `saturate(float)`, `unpremul(half4)`, `inversesqrt(float)`. The same helper compiles in MSL and GLSL. | Give your own helpers distinct names (`unpremultiply`) |
| WGSL strictness | No implicit `int` → `float` (`2.0 * x`, not `2 * x`), no swizzle assignment (`c.rgb += …`), no overloading | Write explicit float literals from the start; rebuild vectors instead of assigning to swizzles |

## Portable subset

Code that follows these rules ports by search-and-replace:

1. **Types:** `float`, `float2/3/4`, `half4` for final colour only, `float2x2`. Always explicit float literals (`2.0`, never `2`).
2. **Functions:** only the "same names" row above, plus `clamp` and `atan` wrapped in one helper.
3. **No** `mod`, no derivatives, no integers beyond a constant loop counter, no bit operations, no preprocessor, no global mutable state.
4. **Loops** have literal bounds.
5. **Helpers are pure:** inputs through parameters, result through the return value. No reading of uniforms inside helpers (MSL has no uniform globals).
6. **Lengths, sizes and time arrive as inputs.** No magic pixel constants.
7. **Sampling happens only in the entry point** (or in one tiny wrapper), because the call and its coordinate unit differ per host.
8. **Guard every division and `normalize`.**
9. **Antialias with an explicit pixel size** (`aaFill(d, px)`), since `fwidth` is not portable.

## Worked example: one ripple, four dialects

The maths block in the middle is identical; only the first and last lines change. The AGSL and MSL versions are the ones in the platform templates; the WGSL version passes a WebGPU validator; the Flutter version follows Flutter's GLSL rules but was not compiled with Flutter's own shader compiler here.

**AGSL (Android)** — pixels, uniforms by name:

```agsl
uniform shader content;
uniform float2 iResolution;
uniform float2 iOrigin;
uniform float iTime;
uniform float iAmplitude;
uniform float iFrequency;
uniform float iDecay;
uniform float iSpeed;

half4 main(float2 fragCoord) {
    float2 v = fragCoord - iOrigin;
    float dist = length(v);
    float local = max(iTime - dist / iSpeed, 0.0);
    float wave = iAmplitude * sin(iFrequency * local) * exp(-iDecay * local);
    float2 dir = dist > 0.0001 ? v / dist : float2(0.0);
    float2 coord = clamp(fragCoord + dir * wave, float2(0.5), iResolution - 0.5);   // keep reads inside the element
    return content.eval(coord);
}
```

**MSL (SwiftUI `layerEffect`)** — points, inputs as arguments:

```metal
[[ stitchable ]] half4 ripple(float2 position, SwiftUI::Layer layer, float4 bounds,
                              float2 origin, float time,
                              float amplitude, float frequency, float decay, float speed) {
    float2 v = position - origin;
    float dist = length(v);
    float local = max(time - dist / speed, 0.0);
    float wave = amplitude * sin(frequency * local) * exp(-decay * local);
    float2 dir = dist > 0.0001 ? v / dist : float2(0.0);
    float2 coord = clamp(position + dir * wave, bounds.xy + 0.5, bounds.xy + bounds.zw - 0.5);  // same clamp as Android
    return layer.sample(coord);                 // `bounds` is the Swift-side .boundingRect argument
}
```

**GLSL (Flutter)** — logical pixels in, 0–1 UV for the sampler:

```glsl
#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uOrigin;
uniform float uTime;
uniform float uAmplitude;
uniform float uFrequency;
uniform float uDecay;
uniform float uSpeed;
uniform sampler2D uContent;

out vec4 fragColor;

void main() {
    vec2 p = FlutterFragCoord().xy;
    vec2 v = p - uOrigin;
    float dist = length(v);
    float local = max(uTime - dist / uSpeed, 0.0);
    float wave = uAmplitude * sin(uFrequency * local) * exp(-uDecay * local);
    vec2 dir = dist > 0.0001 ? v / dist : vec2(0.0);
    vec2 uv = clamp((p + dir * wave) / uSize, 0.0, 1.0);                            // samplers take 0..1
    fragColor = texture(uContent, uv);
}
```

**WGSL (WebGPU)** — pixels in, 0–1 UV for the sampler, no ternary:

```wgsl
struct Uniforms {
    size: vec2f,
    origin: vec2f,
    time: f32,
    amplitude: f32,
    frequency: f32,
    decay: f32,
    speed: f32,
}

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var contentTexture: texture_2d<f32>;
@group(0) @binding(2) var contentSampler: sampler;

@fragment
fn main(@builtin(position) fragCoord: vec4f) -> @location(0) vec4f {
    let p = fragCoord.xy;
    let v = p - u.origin;
    let dist = length(v);
    let local = max(u.time - dist / u.speed, 0.0);
    let wave = u.amplitude * sin(u.frequency * local) * exp(-u.decay * local);
    let dir = select(vec2f(0.0), v / dist, dist > 0.0001);                          // select(ifFalse, ifTrue, cond)
    let uv = clamp((p + dir * wave) / u.size, vec2f(0.0), vec2f(1.0));
    return textureSample(contentTexture, contentSampler, uv);
}
```

To make the four look the same on screen, the *inputs* must agree: the same amplitude in density-independent units means `12` on iOS, `12 * density` on Android, `12` logical pixels on Flutter and `12 * devicePixelRatio` on the web.

## Compile-checking each dialect

Compile every port. Reading is not enough: the SkSL built-in name clash in the table above was found by compiling.

| Dialect | Command or method |
|---|---|
| MSL | `xcrun -sdk iphoneos metal -c File.metal -o /dev/null` |
| AGSL / SkSL | Build and run the app (compile errors throw from `RuntimeShader(...)`), or compile with Skia: `skia.RuntimeEffect.MakeForShader(source)` from the `skia-python` package |
| GLSL | `glslangValidator -S frag file.frag` for plain GLSL; `flutter build` for Flutter shaders |
| WGSL | `naga file.wgsl`, `tint file.wgsl`, or `device.createShaderModule` plus `getCompilationInfo()` in a browser |

Then compare pictures, not code: freeze time at the same value on each platform, feed the same inputs in each platform's unit, and put the screenshots side by side.
