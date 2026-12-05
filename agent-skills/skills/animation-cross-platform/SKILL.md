---
name: animation-cross-platform
description: >-
  Use when porting or sharing shaders and animation code between platforms -
  translating Metal Shading Language (MSL) to or from AGSL, SkSL, GLSL or WGSL,
  making an iOS shader effect match Android or the reverse, working with
  shaders in Compose Multiplatform, Flutter (Impeller fragment shaders), React
  Native Skia or the web (WebGL, WebGPU) - or when writing shader math meant to
  be portable, such as signed distance fields (SDF), smoothstep shaping,
  Perlin, simplex or fbm noise, chromatic aberration and UV mapping.
---

# Cross-platform animation and shader translation

Mapping shader code and concepts between Metal (MSL), Android (AGSL / SkSL), GLSL and WGSL, with a library of shader maths written to port cleanly.

**REQUIRED BACKGROUND:** `animation-core` for the workflow and the finish checklist. For native host wiring, also load `animation-ios` and/or `animation-android`.

**Core principle:** write the maths once in a portable subset, and confine every platform difference to the entry point and the sampling call. Then a port is search-and-replace, not a rewrite.

## What is here

| Need | File |
|---|---|
| Type, built-in and entry-point mapping across MSL / AGSL / GLSL / WGSL; traps that change the picture silently; one effect in all four dialects | `references/dialect-map.md` |
| Loading and feeding shaders in Compose Multiplatform, Flutter, React Native Skia, WebGL / WebGPU | `references/host-wiring.md` |
| Shader maths in the canonical dialect: UV helpers, hash, value / gradient / simplex noise, fbm, SDFs and operators, antialiasing, glow, ripple and lens displacement, colour helpers | `shaders/primitives.agsl` |
| The same library for Metal | `shaders/Primitives.metal.h` |
| Type aliases that make the canonical file compile as GLSL | `shaders/glsl-shim.glsl` |

`primitives.agsl` compiles as SkSL, `Primitives.metal.h` with Apple's Metal compiler, and the AGSL file plus the shim as GLSL 450. The measured output ranges of the noise functions are in the file's comments.

## Porting workflow

1. **State the effect's contract** in four lines: inputs (size, time, touch, colours, content?), output (new colour, or displaced read), units of every length, and what happens at the edges.
2. **Put the maths in the portable subset** (`references/dialect-map.md` → Portable subset). Use the primitives rather than re-deriving noise or SDFs. If the source shader uses derivatives, integers or the preprocessor, rewrite those parts first, in the source dialect, and confirm it still looks right there.
   **A port reproduces the source's behaviour, including its quirks.** Where the source uses a modulo, keep its semantics exactly (`modTrunc` for MSL `fmod` / WGSL `%`, `modFloor` for GLSL/AGSL `mod`). If a quirk looks like a bug, report it and propose fixing both platforms together; do not silently "improve" one side.
3. **Port the body mechanically** with the mapping table. From canonical to MSL the whole diff is: entry-point signature, `atan` → `atan2`, helpers marked `static`, globals as `static constant`.
4. **Write the new entry point and sampling call** for the target host (dialect-map → Host contract).
5. **Reconcile units and inputs.** Lengths are points on iOS, pixels on Android and the web. Pass every length in from host code, converted from one density-independent design value. Same seconds-since-start time on both.
6. **Compile the port** (dialect-map → Compile-checking). Compile, do not eyeball.
7. **Compare pictures.** Freeze time at the same value on each platform, same inputs, screenshots side by side.
8. **Run the checklist** from `animation-core`, section F for each platform's shader.

## Quick map

| | MSL (SwiftUI) | AGSL / SkSL | GLSL | WGSL |
|---|---|---|---|---|
| Entry | `[[ stitchable ]] half4 f(float2 position, …)` | `half4 main(float2 fragCoord)` | `void main()` + `out vec4` | `@fragment fn main(…) -> @location(0) vec4f` |
| Position unit | points | pixels | pixels (Flutter: logical) | pixels |
| Vector type | `float2` | `float2` / `vec2` | `vec2` | `vec2f` |
| Inputs | arguments, by order | uniforms, by name | uniforms (Flutter: by index) | uniform struct |
| Read content | `layer.sample(pointPos)` | `content.eval(pixelPos)` | `texture(s, uv01)` | `textureSample(t, s, uv01)` |
| `atan` with two arguments | `atan2` | `atan` | `atan` | `atan2` |
| Modulo | `fmod` truncates | `mod` floors | `mod` floors | `%` truncates |
| Ternary on vectors | `?:` | `?:` | `?:` | `select(b, a, c)` |
| Preprocessor | yes | no | yes | no |

Full table and the traps: `references/dialect-map.md`.

## Rules

1. **Never hard-code a length in a shader.** `12.0` is 12 points on iOS and 12 pixels on Android: a third of the size on a 3× screen.
2. **Never call `mod` / `fmod` / `%` directly.** They disagree on negative inputs. In new shaders use `modFloor`. In a port, use whichever of `modFloor` / `modTrunc` reproduces the source.
3. **Never use `half` for coordinates, time or hash inputs.** Colour only.
4. **Never let two platforms drift.** A constant changed on one platform is changed in the shared source and re-ported.
5. **Never trust a port that was only read.** Compile it, then compare screenshots.
6. **Never leave edge behaviour to the platform.** Reads just outside the element are transparent on both by default, but the details differ. Clamp to the element's bounds on both platforms, or on neither.
7. **Never name a helper after a built-in.** `unpremul` and `saturate` exist in SkSL and collide there only.
8. **Never expect bit-identical noise across GPUs.** Sine-based hashes vary with the driver. Match the look, not the pixels.

## Common mistakes

| Mistake | Result | Fix |
|---|---|---|
| Effect is tiny on Android compared with iOS | Lengths in pixels compared against a points-based design | Multiply by density before passing uniforms |
| Pattern differs wherever a coordinate, angle or `r − speed·time` is negative | `fmod` (truncates) ported as `mod` (floors), or the reverse | `modTrunc` / `modFloor` to match the source |
| Angle-based effect rotated or mirrored | `atan` argument order or name | `toPolar` from the primitives |
| Edge of the element looks different between platforms | One side clamps its reads, the other does not | Same clamp on both |
| Shader will not compile on Android only | A built-in AGSL lacks (`trunc`, `round`, `fwidth`), or a helper named like a built-in | dialect-map → Types and built-ins |
| Banding, or animation that degrades after a while | `half` precision; large time values | `float`; seconds since start |
| Duplicate-symbol link error in Xcode | Same helper name in two `.metal` files | `static` helpers, or one shared header |
| Flutter shader shows the wrong values | Uniform indices out of step with declarations | Re-count float slots in declaration order |
| WGSL will not compile | Integer literal in float maths, swizzle assignment, ternary | `2.0`, rebuild the vector, `select` |

## Before you finish

**REQUIRED:** run `checklist.md` from `animation-core` and include its `Motion verification` table in your final message. For a port, fill in section F once per target dialect: F1 says whether that dialect was compiled, F6 whether screenshots were compared.
