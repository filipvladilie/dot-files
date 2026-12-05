# API-level fallbacks and lower-level GPU

Two escalation questions: what to do on devices too **old** for the effect, and when the effect is too **big** for `RuntimeShader` and needs OpenGL ES or Vulkan.

**Contents:** [API levels](#what-needs-which-api-level) · [Gating pattern](#gating-pattern) · [Designing fallbacks](#designing-fallbacks) · [Testing fallbacks](#testing-fallbacks) · [When to escalate](#when-to-escalate-to-opengl-es-or-vulkan) · [Choosing the stack](#choosing-the-stack) · [Rules for a custom pipeline](#rules-for-a-custom-pipeline)

## What needs which API level

| Capability | Min API | Android |
|---|---|---|
| `ValueAnimator.areAnimatorsEnabled()` | 26 | 8.0 |
| Thermal status (`PowerManager.currentThermalStatus`, listener) | 29 | 10 |
| `Surface.setFrameRate`, thermal headroom | 30 | 11 |
| `RenderEffect` (blur, colour filter, chain, offset), `View.setRenderEffect`, `Modifier.blur`, `graphicsLayer.renderEffect` | 31 | 12 |
| Frame timeline jank data, `frameOverrunMs` in Macrobenchmark, `PerformanceHintManager` | 31 | 12 |
| **`RuntimeShader` (AGSL), `RenderEffect.createRuntimeShaderEffect`** | **33** | **13** |
| Predictive back (opt-in) | 33 | 13 |
| `RuntimeColorFilter`, `RuntimeXfermode` | 36 | 16 |

Compose library features (`SharedTransitionLayout`, `animateItem`, `LayerOutsets`) depend on the **library version**, not the device. Check the project's Compose BOM.

Read `minSdk` from the module's Gradle file before designing the effect. If it is 33 or higher, no fallback path is needed for shaders.

## Gating pattern

```kotlin
@Composable
fun Modifier.noiseGradientBackground(c0: Color, c1: Color, c2: Color): Modifier {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
        return background(Brush.linearGradient(listOf(c0, c1, c2)))     // designed fallback
    }
    return then(Api33Shaders.noiseGradient(c0, c1, c2, time))
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private object Api33Shaders {
    // every mention of RuntimeShader lives here
}
```

Three parts, all required:

1. **A runtime check** on `Build.VERSION.SDK_INT`.
2. **Isolation.** Code that names API 33 classes sits in its own `@RequiresApi` class or object. A class that mixes old and new API can fail verification on old devices and run slower (lint: `ClassVerificationFailure`), and lint's `NewApi` check then guards every call site.
3. **A fallback that returns something intentional,** in the same function, so no caller can forget it.

Full version with four effects: `templates/ShaderModifiers.kt`.

## Designing fallbacks

Design the fallback as the *lowest quality tier* of the effect, not as an afterthought. The same tier then serves old devices, "Remove animations", battery saver and thermal throttling.

| Effect on API 33+ | API 31–32 | API below 31 |
|---|---|---|
| Animated noise gradient | Static `Brush.linearGradient` in the same colours, or one whose offsets drift slowly | Same |
| Tap ripple distortion | Standard Material ripple | Same |
| Touch glow | `Brush.radialGradient` drawn with `BlendMode.Plus` | Same |
| Refractive glass | `RenderEffect.createBlurEffect` on the content plus a translucent tint | Translucent tinted surface with a hairline border |
| Background blur | `Modifier.blur` / `createBlurEffect` | Scrim (semi-opaque surface colour) |
| Chromatic aberration, film grain, other decoration | Leave it out | Leave it out |

Guidelines:

- **Keep the meaning, drop the decoration.** Feedback (a tap was registered) must survive on every tier. Atmosphere may disappear.
- **Same colours and layout on every tier,** so screenshots and design review stay comparable.
- **Do not port the shader to `GLSurfaceView` for old devices.** It means two rendering paths and a surface that does not composite like a normal view. Only worth it when the effect *is* the product.
- **Within API 33+ there are still weak GPUs.** Add a cheaper shader tier (fewer noise octaves, smaller area) chosen by `ActivityManager.isLowRamDevice` or the device performance class, and stepped down under thermal pressure.

## Testing fallbacks

- Run on emulator images at the boundaries: API 32 and 33, API 30 and 31, and `minSdk`.
- `adb shell settings put global animator_duration_scale 0`, then `1`, with the effect on screen.
- Lint must be clean for `NewApi` and `ClassVerificationFailure`.
- A fallback that has never been run is not a fallback. If you cannot run it, report it as unverified.

## When to escalate to OpenGL ES or Vulkan

`RuntimeShader` computes one frame from that frame's inputs. Leave it when at least one of these is true:

| Requirement | Why AGSL cannot do it |
|---|---|
| State persists between frames: trails, fluid, feedback, cellular automata | No access to previous output |
| More than a few thousand independently moving elements | No vertex stage, no instancing; Compose `Canvas` is CPU-bound |
| Several passes with intermediate textures at chosen resolutions | One effect is one pass |
| 3D geometry, depth, several textures, custom blending | Not expressible |
| The effect must run below API 33 and has no acceptable fallback | AGSL does not exist there |

Otherwise stay with AGSL. A custom pipeline makes pacing, lifecycle, context loss, heat and accessibility your job.

## Choosing the stack

| Option | Choose when | Cost |
|---|---|---|
| **OpenGL ES 3.x** on a surface | The default for in-app effects: particles (instancing, transform feedback), render-to-texture, post-processing. ES 3.1 adds compute. | Moderate. Runs on essentially every device. |
| **AndroidX `graphics-core`** (`GLRenderer`, `GLFrameBufferRenderer`) | You want GL with the thread, EGL setup and surface plumbing handled | Lower than raw GL |
| **Vulkan** (NDK) | You already have an engine or renderer; you need explicit control over frame timing and multi-threaded command recording | High: several times the code, more driver variance on older devices |
| **Engine or library** (Filament for 3D, a game engine) | The content is a 3D scene | A dependency; least rendering code |

OpenGL ES is the pragmatic choice for a UI effect. Newer Android versions run GLES through ANGLE on top of Vulkan, so the platform's direction is Vulkan underneath, but that does not change which API is cheaper to write against.

Hosting the surface in Compose (foundation 1.6+):

```kotlin
AndroidExternalSurface(modifier = modifier) {
    onSurface { surface, width, height ->
        // Start the render thread and create the EGL surface here.
        surface.onChanged { newWidth, newHeight -> /* resize the viewport */ }
        surface.onDestroyed { /* stop the render thread, destroy the EGL surface */ }
    }
}
```

| Host | Backed by | Trade-off |
|---|---|---|
| `AndroidExternalSurface` | `SurfaceView` | Own surface composited by the system: fastest, lowest latency. Does not blend or transform exactly like a normal composable. |
| `AndroidEmbeddedExternalSurface` | `TextureView` | Drawn as part of the app's own frame: clips, fades and transforms like any composable. Costs an extra copy and a frame or more of latency. |

Use the first for full-screen or background effects, the second only when the effect must be animated or clipped as an ordinary element.

## Rules for a custom pipeline

1. **Own render thread.** Never block the main thread on GL or Vulkan calls. Pass input (touch, parameters) through a lock-free or synchronised handoff.
2. **Create everything once.** Programs, pipelines, buffers, textures and framebuffers at start-up. Compiling a program or building a pipeline during a frame is a hitch; cache program binaries or a pipeline cache across launches.
3. **Pace to the display.** Drive frames from `Choreographer` or the Android Frame Pacing library (Swappy). Tell the system the intended rate with `Surface.setFrameRate` (API 30+): the maximum for fast interactive content, 30–60 for ambient.
4. **Advance by measured time,** clamped. Never by a constant per frame.
5. **Stop when not visible.** Pause the render thread in `onPause` / when the surface is destroyed / when the composable leaves composition. A surface nobody sees must not render.
6. **Release in order** on teardown: GPU objects, then the EGL surface and context (or the Vulkan swapchain and device). Handle surface recreation and context loss by rebuilding.
7. **Watch heat.** Register a thermal status listener (API 29+). At `THERMAL_STATUS_MODERATE` reduce resolution or rate; at `SEVERE` drop to a static frame. Honour `PowerManager.isPowerSaveMode`.
8. **Render soft content at reduced resolution.** Fluid, glow and particles look the same at half size and cost a quarter.
9. **Check `ANIMATOR_DURATION_SCALE` yourself.** Nothing in a custom pipeline honours "Remove animations" automatically.
10. **It is invisible to TalkBack.** Give the hosting composable semantics.
