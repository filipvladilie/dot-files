# Host wiring for cross-platform frameworks

How a shader gets loaded, fed and drawn in each cross-platform host. The shader language rules are in `dialect-map.md`; native SwiftUI and native Android wiring are in the `animation-ios` and `animation-android` skills.

API names in this file are from each framework's public documentation and were **not** compiled in this skill's test setup. Check them against the project's installed version before relying on a signature.

**Contents:** [Summary](#summary) · [Compose Multiplatform](#compose-multiplatform) · [Flutter](#flutter) · [React Native Skia](#react-native-skia) · [Web](#web) · [Rules for every host](#rules-for-every-host)

## Summary

| Host | Shader language | Position unit | Time source | Reduced-motion check | Works on old Android? |
|---|---|---|---|---|---|
| Compose Multiplatform, Android target | AGSL (`RuntimeShader`) | Pixels | `withFrameNanos` | Animator duration scale | API 33+ only |
| Compose Multiplatform, iOS / desktop / web targets | SkSL (Skiko) | Pixels | `withFrameNanos` | Platform setting through `expect`/`actual` | n/a |
| Flutter | GLSL (compiled by Flutter's tooling) | Logical pixels | `Ticker` / `AnimationController` | `MediaQuery.disableAnimationsOf(context)` | Yes (Flutter bundles its renderer) |
| React Native Skia | SkSL | Points | Reanimated clock / shared values | `useReducedMotion()` from Reanimated | Yes (Skia is bundled) |
| Web | GLSL ES 3.00 (WebGL2) or WGSL (WebGPU) | Pixels (CSS px × `devicePixelRatio`) | `requestAnimationFrame` timestamp | `matchMedia('(prefers-reduced-motion: reduce)')` | n/a |

## Compose Multiplatform

One SkSL source string in `commonMain` serves every target, because AGSL and SkSL are the same language. Only the object that wraps it differs:

| | Android | iOS, desktop, web (Skiko) |
|---|---|---|
| Compile | `android.graphics.RuntimeShader(sksl)` | `org.jetbrains.skia.RuntimeEffect.makeForShader(sksl)` then `RuntimeShaderBuilder(effect)` |
| Set a uniform | `shader.setFloatUniform("iTime", t)` | `builder.uniform("iTime", t)` |
| As a brush | `ShaderBrush(shader)` | `ShaderBrush(builder.makeShader())` |
| As an effect on content | `RenderEffect.createRuntimeShaderEffect(shader, "content").asComposeRenderEffect()` | `ImageFilter.makeRuntimeShader(builder, "content", null).asComposeRenderEffect()` |
| Availability | API 33+ | Always (Skia ships with the app) |

Structure:

```kotlin
// commonMain
const val RIPPLE_SKSL = """ … """                 // the only copy of the shader

expect class PlatformShader(sksl: String) {
    fun setFloat(name: String, vararg values: Float)
    fun asBrush(): Brush
    fun asRenderEffect(contentUniform: String): RenderEffect
}
expect val shadersSupported: Boolean               // false on Android below API 33
```

- Everything above the wrapper (time source, deferred reads in `graphicsLayer { }` / `drawBehind { }`, `remember` for the compiled shader, fallbacks) is ordinary Compose and identical to the `animation-android` skill.
- The Android `actual` still needs the API 33 gate and a designed fallback. The other targets do not.
- Positions are pixels on all targets. Convert `dp` with `LocalDensity`.
- On iOS, Compose renders through Skia into a Metal-backed view. For 120 Hz on iPhone the app's Info.plist needs `CADisableMinimumFrameDurationOnPhone`, as for any display-link-driven rendering.
- Reduce Motion on iOS is not surfaced by Compose: read `UIAccessibility.isReduceMotionEnabled` in an `actual`.

## Flutter

Shaders are GLSL files listed in `pubspec.yaml` and compiled at build time for the active backend (Impeller or Skia).

```yaml
flutter:
  shaders:
    - shaders/ripple.frag
```

```dart
final program = await FragmentProgram.fromAsset('shaders/ripple.frag');   // once, at start-up
final shader = program.fragmentShader();

// In a CustomPainter:
shader
  ..setFloat(0, size.width)     // uSize.x     Floats are set by INDEX, in declaration order.
  ..setFloat(1, size.height)    // uSize.y     A vec2 takes two slots, a vec4 four.
  ..setFloat(2, origin.dx)
  ..setFloat(3, origin.dy)
  ..setFloat(4, seconds);
canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
```

- **Shader file rules:** `#version 460 core`, `#include <flutter/runtime_effect.glsl>`, position from `FlutterFragCoord().xy`, output through `out vec4 fragColor`. Only `float`, `vec*`, `mat*` and `sampler2D` uniforms; no uniform blocks, no integers as uniforms.
- **Index-based uniforms** are the main source of bugs: reordering declarations in the shader silently scrambles the inputs. Keep a comment mapping each index to its uniform next to the Dart code.
- **Samplers** are set separately: `shader.setImageSampler(0, image)`.
- **Time:** drive repaint from an `AnimationController` or `Ticker` with `vsync`, and pass it to the painter as `repaint:` so only painting reruns, not `build`.
- **Effects on existing widgets:** `ImageFilter.shader(...)` with `ImageFiltered` or `BackdropFilter` applies a fragment shader to rendered content. It is supported on Impeller only and expects specific leading uniforms: read the API docs for your Flutter version.
- **Backend differences:** on the OpenGL ES backend, sampled textures can be vertically flipped compared with Metal and Vulkan. Test on an Android device, not only iOS.
- **Lifecycle:** dispose controllers; stop the ticker when the route is not visible (`TickerMode` does this for off-stage routes).

## React Native Skia

SkSL strings compiled at run time, drawn inside a Skia `<Canvas>`, animated on the UI thread through Reanimated.

```tsx
const effect = Skia.RuntimeEffect.Make(RIPPLE_SKSL)!;        // module scope: compile once

function Ripple() {
  const clock = useClock();                                  // milliseconds
  const uniforms = useDerivedValue(() => ({
    iResolution: [width, height],
    iTime: clock.value / 1000,
  }));
  return (
    <Canvas style={{ width, height }}>
      <Fill>
        <Shader source={effect} uniforms={uniforms} />
      </Fill>
    </Canvas>
  );
}
```

- `RuntimeEffect.Make` returns `null` on a compile error. Fail loudly in development.
- Compile at module scope or in `useMemo`. Never in the render function body.
- Uniforms as a derived value run on the UI thread: the JavaScript thread is not involved per frame, and React does not re-render.
- **Effect on other Skia content:** a `<RuntimeShader source={effect} />` image filter on a layer, with the shader declaring `uniform shader image;`. For content behind: `<BackdropFilter>`.
- Only content drawn **inside the Skia canvas** can be read by a shader. Native views (text inputs, maps, video) cannot.
- Canvas coordinates are density-independent points, like iOS. Image filters work on the rasterised layer, where pixel density matters: check sharpness on a 3× device.
- Skia is bundled, so SkSL shaders work on every supported Android version. That is the main reason to choose it over AGSL when old devices matter.
- `useReducedMotion()` (Reanimated) for the system setting; pause the clock when the screen is not focused.

## Web

| | WebGL2 | WebGPU |
|---|---|---|
| Language | GLSL ES 3.00 (`#version 300 es`, `precision highp float;`) | WGSL |
| Position | `gl_FragCoord.xy`, origin **bottom-left** | `@builtin(position)`, origin top-left |
| Inputs | `uniform` + `gl.uniform*` by location | Uniform buffer in a bind group |
| Support | Everywhere | Recent browsers; feature-detect `navigator.gpu` and fall back |

- **Size:** set the canvas's backing size to CSS size × `devicePixelRatio`, and cap the ratio at 2 for full-screen effects. Update on resize.
- **Time:** the `requestAnimationFrame` timestamp is milliseconds since page load: subtract the start and divide by 1000. Never `Date.now()`.
- **Pause:** stop the loop on `visibilitychange` (hidden) and when an `IntersectionObserver` says the canvas is off-screen. Browsers throttle hidden tabs, but not off-screen canvases in a visible tab.
- **Reduced motion:** `matchMedia('(prefers-reduced-motion: reduce)')`, and listen for changes.
- **Context loss:** handle `webglcontextlost` / `webglcontextrestored` by rebuilding programs and textures.
- **Precision:** request `highp`; some mobile GPUs give less in fragment shaders, which shows up first in hashes and large coordinates.
- Before reaching for a shader on the web, check whether CSS transforms, opacity and the Web Animations API cover it. They run on the compositor for free.

## Rules for every host

1. **One source of truth for the maths.** The canonical primitives, ported mechanically. Never tune constants separately per platform.
2. **Compile once, update inputs per frame.**
3. **Pass lengths in the host's unit,** converted from one density-independent design value.
4. **Time is seconds since the effect started,** from the host's frame callback.
5. **Stop when not visible, in the background, or under reduced motion.**
6. **Have a non-shader fallback** wherever the host can lack shader support (Android below API 33 with AGSL, browsers without WebGPU, Flutter's non-Impeller backend for content filters).
7. **Compare screenshots at a frozen time value** across platforms before calling a port done.
