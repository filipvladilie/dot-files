# AGSL shaders in Compose

Per-pixel effects with the Android Graphics Shading Language through `RuntimeShader` (API 33+). The four shaders in `templates/Shaders.kt` compile in Skia's SkSL compiler (AGSL is SkSL), and `templates/ShaderModifiers.kt` compiles against Compose 1.12.1.

**Contents:** [Ways to use a shader](#ways-to-use-a-shader) · [AGSL essentials](#agsl-essentials) · [Uniforms](#uniforms) · [Coordinates and density](#coordinates-and-density) · [Time](#time-uniforms) · [Touch](#touch-driven-shaders) · [Compile once](#compile-once-update-uniforms) · [Blur and glass](#blur-and-glass) · [Recipes](#recipes) · [Performance](#performance) · [Never](#never)

## Ways to use a shader

| Mode | Reads the content underneath? | Offscreen layer? | Min API | Use for |
|---|---|---|---|---|
| `ShaderBrush(shader)` drawn in `drawBehind` / `drawWithContent`, or used as any `Brush` | No | No | 33 | Procedural fills: gradients, noise, glows, patterns |
| `RenderEffect.createRuntimeShaderEffect(shader, "content")` set in `graphicsLayer { renderEffect = … }` | Yes | Yes | 33 | Distortion, refraction, chromatic aberration, anything that moves or reads the composable's pixels |
| `RenderEffect.createChainEffect(outer, inner)` | Yes | Yes | 33 (31 for built-in effects alone) | Combining a runtime shader with the platform blur |
| `RuntimeColorFilter`, `RuntimeXfermode` | Colour only / blend only | No | 36 | Custom colour grading or blend modes without a layer |

Choose the first row whenever the effect does not need the pixels underneath. It needs no offscreen layer, so it is much cheaper. The glow in the template is drawn this way with `BlendMode.Plus`.

**Modifier order decides what a `RenderEffect` sees.** A layer contains only what comes *after* it in the chain:

```kotlin
Modifier.tapRipple().noiseGradientBackground(c0, c1, c2)   // the gradient is inside the layer: it ripples
Modifier.noiseGradientBackground(c0, c1, c2).tapRipple()   // the gradient is drawn outside the layer: untouched
```

When two procedural effects always appear together (a gradient and a ripple in it), merging them into one `ShaderBrush` shader that warps its own lookup coordinates is cheaper still: no content read and no offscreen layer.

## AGSL essentials

```agsl
uniform shader content;          // only for RenderEffect: the composable's pixels
uniform float2 iResolution;      // px
uniform float iTime;             // seconds
layout(color) uniform half4 iTint;

half4 main(float2 fragCoord) {                       // pixel position in, colour out
    float2 uv = fragCoord / iResolution;
    half4 src = content.eval(fragCoord);             // sample by PIXEL coordinate
    return mix(src, iTint * src.a, half(uv.x));
}
```

Differences from the GLSL you may know:

| GLSL habit | AGSL |
|---|---|
| `void main()` writing `gl_FragColor`, reading `gl_FragCoord` | `half4 main(float2 fragCoord)` returning the colour |
| Origin bottom-left | Origin **top-left**, y down, in pixels of the drawing area |
| `texture2D(sampler, uv)` with 0–1 UV | `shaderUniform.eval(pixelCoord)` |
| `vec2`, `vec4`, `mat2` | Same names work; `float2`, `half4`, `float2x2` also work and port to Metal unchanged |
| `#define`, `#include`, `#version` | No preprocessor. Share code by concatenating Kotlin strings. |
| `precision mediump float;` | Not needed. `float` is high precision, `half` is medium. |
| Loops with any bound | Loop bounds must be compile-time constants |
| Bitwise integer operations, integer `%`, `dFdx` / `fwidth` | Not available. Use float maths; pass the pixel size in for antialiasing. |
| `trunc`, `round`, `tanh`, `isnan`, `transpose` | Not available (AGSL has the GLSL ES 1.00 function set). Build them: `trunc(x)` is `sign(x) * floor(abs(x))`, `round(x)` is `floor(x + 0.5)`. |
| `while` loops | Not available. Use `for` with a literal bound. |

Colours are **premultiplied**. A function named `unpremul` (and `saturate`) already exists in the language: do not define your own with those names.

A syntax error throws `IllegalArgumentException` from the `RuntimeShader` constructor, with the compiler message. Let it crash in development; do not wrap it in `runCatching`.

**Compile-check without a device.** AGSL is Skia's SkSL, so Skia's compiler accepts or rejects the same source:

```bash
pip install skia-python
python -c "import skia,sys; skia.RuntimeEffect.MakeForShader(open(sys.argv[1]).read()); print('ok')" shader.agsl
```

It raises with the compiler's message on an error. This checks the language only: it says nothing about cost or about how the shader looks on a phone's GPU.

## Uniforms

| AGSL declaration | Kotlin |
|---|---|
| `uniform float x;` | `shader.setFloatUniform("x", value)` |
| `uniform float2 v;` / `float3` / `float4` | `setFloatUniform("v", a, b)` / `(a, b, c)` / `(a, b, c, d)` or a `FloatArray` |
| `uniform int n;` | `setIntUniform("n", value)` |
| `layout(color) uniform half4 c;` | `setColorUniform("c", color.toArgb())`. Converted into the shader's working colour space. |
| `uniform shader child;` | `setInputShader("child", otherShader)`, or bound automatically by `createRuntimeShaderEffect(shader, "child")` |
| `uniform shader image;` sampled without colour conversion | `setInputBuffer("image", bitmapShader)` |

Names are matched as strings at run time. A misspelt name throws when set; a uniform never set is zero.

## Coordinates and density

`fragCoord` is in **pixels**. Everything you compare it with must be in pixels too.

```kotlin
val radiusPx = with(LocalDensity.current) { 140.dp.toPx() }       // dp -> px before it reaches the shader
shader.setFloatUniform("iResolution", size.width, size.height)    // DrawScope / GraphicsLayerScope size is px
```

```agsl
float2 uv = fragCoord / iResolution;                                        // 0..1, stretches with the area
float2 p  = (2.0 * fragCoord - iResolution) / min(iResolution.x, iResolution.y);  // centred, aspect-correct
```

A hard-coded pixel constant in a shader (`12.0` for an amplitude) is three times larger on an mdpi screen than on an xxhdpi one. Pass sizes, radii and speeds as uniforms converted from `dp`. This is also the main difference from iOS, where shader positions are already density-independent points.

## Time uniforms

| Effect kind | Time source | In the template |
|---|---|---|
| Continuous (ambient gradient) | `withFrameNanos` loop in a `LaunchedEffect`, writing a `FloatState` | `rememberShaderTime` |
| One-shot (ripple, burst) | `Animatable(0f).animateTo(duration, tween(…, LinearEasing))` | `tapRipple` |

- Read the time state **inside** `drawBehind { }` or `graphicsLayer { }`. That makes each frame a redraw or a layer update, with no recomposition.
- Time is seconds since the effect started, as `float`. Never `System.currentTimeMillis()` or `System.nanoTime()` converted directly: those are too large for a 32-bit float and the animation stutters or freezes.
- The one-shot form is better whenever it fits: an `Animatable` stops by itself and honours the animator duration scale. A raw frame loop does neither, so it must check `rememberAnimationsDisabled()` and be gated on visibility.

## Touch-driven shaders

```kotlin
val touch = remember { mutableStateOf(Offset.Zero) }

Modifier
    .pointerInput(Unit) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)   // observe only: clicks still work
            touch.value = down.position                           // px, in this composable's space
            // … follow moves with awaitPointerEvent(), fade out when all pointers are up
        }
    }
    .drawWithContent {
        drawContent()
        shader.setFloatUniform("iTouch", touch.value.x, touch.value.y)   // draw-phase read
        drawRect(brush, blendMode = BlendMode.Plus)
    }
```

`pointerInput` positions and `fragCoord` are both pixels in the composable's own space when both modifiers are on the same element: no conversion. Do not call `consume()` in an effect that only decorates, or the element's own click and drag handling stops working.

## Compile once, update uniforms

```kotlin
val shader = remember { RuntimeShader(SRC) }          // parsed and compiled once
val brush = remember(shader) { ShaderBrush(shader) }

Modifier.drawBehind {
    shader.setFloatUniform("iTime", time.floatValue)  // cheap: uniforms only
    drawRect(brush)
}
```

- `RuntimeShader(src)` parses and compiles. Calling it per frame or per recomposition is the classic AGSL performance bug.
- Shader source must be a compile-time constant. Building the text with string templates (`"… ${radius} …"`) makes every distinct value a new program and a new compile. Variable values are uniforms.
- With `RenderEffect`, a new `createRuntimeShaderEffect(...)` wrapper is needed each frame, because the effect captures the uniform values at creation. That wrapper is cheap; the compiled program is reused.
- The first frame that uses a shader still compiles it on the render thread. For an effect triggered by a tap, draw it once at zero intensity earlier (or accept one slow first frame and say so).

## Blur and glass

- **Blur a composable's own content:** `Modifier.blur(radius)` or `RenderEffect.createBlurEffect(rx, ry, Shader.TileMode.CLAMP)`, API 31+. Below 31 `Modifier.blur` does nothing.
- **Never write blur as a loop of `content.eval` calls** when the platform blur can do it. Chain instead: `RenderEffect.createChainEffect(runtimeEffect, blurEffect)` applies the blur first, then your shader.
- **Glass over other content.** A `RenderEffect` processes the layer it is set on. Compose has no built-in backdrop effect that reads what is *behind* a composable. Options:
  1. Put the effect on the **content** layer and move the lens with uniforms. This is `glassLens` in the template, and the cheapest.
  2. Record the background into a `GraphicsLayer` (`rememberGraphicsLayer()`), and draw that layer, blurred or refracted, inside the glass composable.
  3. Use a library built on option 2 (for example Haze) when the glass is a floating bar over scrolling content.
- Glass needs a fallback for API below 33 and below 31: `fallbacks-and-gpu.md`.

## Recipes

All four are in `templates/Shaders.kt`, wired in `templates/ShaderModifiers.kt`.

| Effect | Mode | Technique |
|---|---|---|
| **Animated noise gradient** | `ShaderBrush` | Domain-warped fractal noise blending three colour uniforms |
| **Tap ripple** | `RenderEffect` | Damped travelling wave displacing `content.eval` coordinates, clamped to the bounds |
| **Touch glow** | `ShaderBrush` + `BlendMode.Plus` | Gaussian falloff from the touch point; no content read |
| **Glass lens** | `RenderEffect` | Rounded-rect SDF, finite-difference normal, refraction near the rim, per-channel offsets for chromatic aberration |

Portable building blocks (SDFs, noise, UV helpers) and the Metal equivalents: the `animation-cross-platform` skill.

## Performance

- **Area × per-pixel work.** A full-screen shader on a 1440p display is about 4 million pixels per frame. Apply effects to the smallest composable that needs them.
- **`RenderEffect` forces an offscreen layer** for the composable, every frame its content changes. Set `renderEffect = null` when the effect is idle.
- **Decide what happens at the edge.** `content.eval` outside the layer returns transparent, which shows as a see-through fringe on distortions. The templates keep the silhouette fixed by clamping: `clamp(coord, float2(0.5), iResolution - 0.5)`. If the same effect exists on iOS, do the same thing there (the iOS templates clamp too). For a free edge that can move *outward*, the layer must also be enlarged with `LayerOutsets` (ui 1.12+).
- **Count `eval` calls and noise octaves.** Each is the unit of cost. Four reads is fine; a blur loop is not.
- **`half` is medium precision,** 16 bits on many GPUs. Use `float` for coordinates, time and anything fed into `sin` or a hash. Banding or a pattern that "swims" is a precision bug.
- **Frame rate:** a slow ambient shader does not need the display's maximum rate. `rememberShaderTime(running, maxFps = 30)` in the template skips state writes between steps, and a frame with no state write does no shader work.
- **Long sessions:** seconds-since-start in a float resolves only about 8 ms after a day. If a screen can stay open that long, make the motion periodic and wrap the time value.
- **Low-end devices on API 33+ exist.** Have a cheaper tier: fewer octaves, or the static fallback.

## Never

- **Never reference `RuntimeShader` outside code guarded by an API 33 check and isolated behind `@RequiresApi`.**
- **Never construct `RuntimeShader` outside `remember`** (or outside a field initialised once).
- **Never build shader source with string interpolation.**
- **Never read the time state in the composable body.**
- **Never hard-code pixel sizes in AGSL.** Pass uniforms converted from `dp`.
- **Never pass wall-clock time as a float uniform.**
- **Never use `RenderEffect` when a `ShaderBrush` would do.**
- **Never leave a `RenderEffect` set while the effect is idle.**
- **Never catch the shader's compile exception to "fall back" silently.** A broken shader should fail in development.
