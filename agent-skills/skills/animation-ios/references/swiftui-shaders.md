# SwiftUI shaders (Metal Shading Language)

Per-pixel effects on SwiftUI views with `[[ stitchable ]]` MSL functions (iOS 17+). Signatures below are taken from the iOS 27.1 SDK; the templates compile with `xcrun metal` and type-check in Swift 5 and Swift 6 modes.

**Contents:** [Three effect types](#three-effect-types) · [Setup](#setup) · [Arguments](#arguments-swift-to-msl) · [Coordinates](#coordinates-and-normalisation) · [Time](#time-uniforms) · [Touch](#touch-reactive-effects) · [Sampling, alpha, enable](#sampling-reach-alpha-and-enabling) · [Limits](#limits) · [Recipes](#recipes) · [Performance](#performance) · [Never](#never)

## Three effect types

| Modifier | MSL signature | Returns | Use for | Cost |
|---|---|---|---|---|
| `.colorEffect(shader)` | `half4 f(float2 position, half4 color, args…)` | New colour for this pixel | Tints, gradients, noise fills, glows that do not move pixels | Lowest: no neighbour reads |
| `.distortionEffect(shader, maxSampleOffset:)` | `float2 f(float2 position, args…)` | Where to read this pixel **from** | Waves, wobble, pure geometric warps | One read per pixel |
| `.layerEffect(shader, maxSampleOffset:)` | `half4 f(float2 position, SwiftUI::Layer layer, args…)` | New colour, with free access to the whole layer | Refraction, chromatic aberration, blur-like effects, anything needing several reads | Highest: the view is rasterised and you choose the read count |

Pick the cheapest type that can express the effect. A ripple that only moves pixels is a distortion effect; add a highlight and it becomes a layer effect.

## Setup

```metal
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>      // only needed for SwiftUI::Layer
using namespace metal;

[[ stitchable ]] half4 tint(float2 position, half4 color, half4 tintColor, float amount) {
    return mix(color, tintColor * color.a, half(amount));
}
```

```swift
Text("Hello").colorEffect(ShaderLibrary.tint(.color(.orange), .float(0.5)))
```

- Add the `.metal` file to the app target. Xcode compiles all `.metal` files into one `default.metallib`.
- `ShaderLibrary.name(args…)` looks the function up by name at run time. A typo or a signature mismatch is **not** a build error: the effect silently does nothing (and logs). Check names and argument order by hand.
- In a Swift package use `ShaderLibrary.bundle(.module).name(…)`.
- Mark helper functions `static`. All `.metal` files share one library; two non-static helpers with the same name break the build.
- Compile-check a shader without building the app: `xcrun -sdk iphoneos metal -c File.metal -o /dev/null`.

## Arguments: Swift to MSL

Arguments are positional. After the fixed leading parameters, the MSL parameters must match the Swift arguments in order and type.

| Swift `Shader.Argument` | MSL parameter |
|---|---|
| `.float(x)` | `float` |
| `.float2(x, y)`, `.float2(CGPoint)`, `.float2(CGSize)`, `.float2(CGVector)` | `float2` |
| `.float3(x, y, z)` / `.float4(x, y, z, w)` | `float3` / `float4` |
| `.color(Color)` | `half4`, premultiplied, in the destination colour space |
| `.boundingRect` | `float4` = (x, y, width, height) of the view |
| `.floatArray([Float])` | `const float *ptr, int count` (two parameters) |
| `.colorArray([Color])` | `const half4 *ptr, int count` |
| `.image(Image)` | `texture2d<half>`. At most one image per shader. |
| `.data(Data)` | `const void *ptr, int size_in_bytes` |

## Coordinates and normalisation

`position` is in **points**, in the view's own coordinate space, origin top-left, y down. It is not normalised and it is not in pixels.

Get the view's size without a `GeometryReader`:

```swift
Rectangle().visualEffect { content, proxy in
    content.colorEffect(ShaderLibrary.noiseGradient(.float2(proxy.size), .float(time), …))
}
// or let SwiftUI supply it:
content.colorEffect(ShaderLibrary.vignette(.boundingRect))
```

```metal
float2 uv = position / size;                               // 0…1, stretches with the view
float2 p  = (2.0 * position - size) / min(size.x, size.y);  // centred, aspect-correct: circles stay round
```

Because positions are points, a shader looks the same size on 2× and 3× devices with no extra work. The cost still scales with pixels.

## Time uniforms

A shader has no clock. Pass time in as a `float` argument.

| Effect kind | Time source | Template |
|---|---|---|
| Continuous (ambient gradient, noise) | `TimelineView(.animation(minimumInterval:paused:))` → `context.date.timeIntervalSince(start)` | `NoiseGradient` |
| One-shot (ripple, burst) | `.keyframeAnimator` with one track from 0 to `duration`, fired by a trigger | `RippleEffect` |
| A parameter easing between values | `Animatable` modifier passing the interpolated value as an argument | `GlowShader` |

- Time must be **seconds since something recent**, never `timeIntervalSinceReferenceDate`. That number is about 8×10⁸; as a 32-bit float its resolution is roughly a minute, so the shader visibly freezes and jumps.
- Declare time and coordinates as `float`. `half` (16-bit) loses precision within seconds.
- A continuous effect pauses when off-screen, when the scene is not active, and under Reduce Motion.
- Even seconds-since-start loses precision eventually: after a day a 32-bit float resolves only about 8 ms. If a screen can stay open that long, make the motion periodic and wrap the time value.

## Touch-reactive effects

```swift
@State private var origin = CGPoint.zero
@State private var taps = 0

Card()
    .modifier(RippleEffect(origin: origin, trigger: taps))
    .onTapGesture { location in origin = location; taps += 1 }      // location is in the view's space
```

- `onTapGesture { location in }` and `DragGesture().onChanged { $0.location }` report points in the view's local space: the same space as the shader's `position`. Apply the gesture and the effect to the same view and no conversion is needed.
- For a continuous follow (glow under the finger) use `DragGesture(minimumDistance: 0)` as a `simultaneousGesture`, and mirror the touch in `@GestureState` so a cancelled touch also ends the effect.

## Sampling reach, alpha and enabling

- **`maxSampleOffset`** is the furthest a distortion or layer effect may read from each pixel, as a `CGSize` in points. Too small and the effect is clipped at the view's edge; too large and SwiftUI allocates a bigger offscreen area than needed. Set it to the maximum displacement the shader can produce (the ripple's amplitude, the lens's refraction).
- **`layer.sample(p)`** takes points, returns premultiplied `half4` and interpolates linearly. It clamps to the *rasterised region*, which is the view's bounds grown by `maxSampleOffset`. That margin is transparent unless the view draws there. So a read just outside the view returns **transparent**, and the view's edge visibly moves with a distortion.
- **To keep the silhouette fixed,** clamp the coordinate to the view's bounds yourself: pass `.boundingRect` and read through a helper (`sampleInside` in the template). The templates do this, and the Android templates clamp the same way, so both platforms match. Choose one behaviour and use it on every platform.
- **Premultiplied alpha** in and out. To tint, multiply by `color.a`. To output a new colour over a shape, multiply it by the incoming alpha so the shape's antialiased edge survives.
- **`isEnabled:`** turns the effect off without changing the view's identity. Use it for idle states and Reduce Motion: a disabled effect costs nothing, an enabled one that returns its input still pays for the pass.

## Limits

| Limit | Consequence |
|---|---|
| Stateless: no access to previous frames | Trails, fluid, feedback effects need a full Metal pipeline (`metal-pipeline.md`) |
| Only SwiftUI-drawn content | Views backed by UIKit (`UIViewRepresentable`, maps, web views, video) do not render inside distortion and layer effects; a placeholder is drawn instead |
| `layerEffect` rasterises the view | Text and vectors become a bitmap for the effect's duration; materials behind the view are not captured |
| One image argument | For more textures, pack them or move to Metal |
| First use compiles the shader | A hitch on the first frame that uses it, unless warmed up (below) |
| Simulator renders on the Mac's GPU | It proves correctness, never performance |

## Recipes

All four are in `templates/Effects.metal` with wiring in `templates/ShaderEffects.swift`.

| Effect | Type | Technique |
|---|---|---|
| **Ripple** | layer | Damped travelling wave: `amplitude · sin(frequency · t′) · exp(−decay · t′)` with `t′ = time − distance / speed`, displacing along the direction from the tap |
| **Noise gradient** | color | Domain-warped fractal noise: one noise field offsets the lookup of another, the result blends three colours |
| **Glow** | color | Gaussian falloff from a point, `exp(−d² / r²)`, added to the colour |
| **Liquid / refractive glass** | layer | A rounded-rect signed distance field gives distance to the rim and, by finite differences, the surface normal. Reads are bent along the normal near the rim, by a different amount per colour channel, plus a thin specular line |

On iOS 26+ prefer the system material for standard controls (`.glassEffect(.regular.interactive(), in: .capsule)` inside a `GlassEffectContainer`): it is free, adapts to content and honours accessibility settings. Write a custom lens only for a custom look or for earlier OS versions.

Portable versions of the building blocks (SDFs, noise, UV helpers): the `animation-cross-platform` skill.

## Performance

- **Warm up (iOS 18+):** `try await shader.compile(as: .layerEffect)` from a `.task` early in the app's life. See `ShaderWarmUp` in the template. On iOS 17 the first use compiles lazily.
- **Cap the rate** of slow effects: `TimelineView(.animation(minimumInterval: 1.0 / 30))`.
- **Shrink the area.** Apply the effect to the smallest view that needs it, not to the screen.
- **Count reads.** Each `layer.sample` is a texture read. Four is fine; a 9×9 blur loop is 81 per pixel and will not hold 120 Hz full-screen.
- **Count noise octaves.** Each fbm octave is four lattice lookups. Remove octaves before lowering anything else.
- **Stacking effects** means one offscreen pass each. Combine them into one shader where possible.

## Never

- **Never pass `timeIntervalSinceReferenceDate` (or any large timestamp) as shader time.**
- **Never declare coordinates or time as `half`.**
- **Never return non-premultiplied colour.**
- **Never set `maxSampleOffset` to `.zero` on an effect that displaces,** or to a huge "safe" value.
- **Never leave an effect enabled while idle.** Use `isEnabled: false`.
- **Never apply a layer or distortion effect to a container holding UIKit-backed views.**
- **Never assume a missing or misnamed shader fails loudly.** Verify the name and argument list.
- **Never judge shader performance in the simulator.**
