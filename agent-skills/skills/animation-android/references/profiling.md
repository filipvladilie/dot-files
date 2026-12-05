# Profiling and gotchas (Android)

How to find out why an animation janks, and the causes worth checking first.

**Contents:** [Ground rules](#ground-rules) · [Where a frame's time goes](#where-a-frames-time-goes) · [Recomposition](#finding-unnecessary-recomposition) · [System trace](#reading-a-system-trace) · [Macrobenchmark](#macrobenchmark) · [Quick device tools](#quick-device-tools) · [Shaders](#shader-specific-problems) · [Symptom table](#symptom-to-cause) · [Commands](#commands)

## Ground rules

1. **Measure a release-like build.** Debug builds run Compose without R8 and with extra checks: several times slower. A benchmark build type is non-debuggable, minified, and signed with the debug key.
2. **Measure on a device,** the slowest you support and one with a 90 or 120 Hz display. The emulator's GPU is the host's.
3. **Baseline Profiles matter.** Without one, the first runs after install are interpreted or JIT-compiled and jank no matter how good the code is. Measure with `CompilationMode.Partial()`.
4. **Change one thing, measure again.**

## Where a frame's time goes

```
UI thread                                              RenderThread            Display
input → recomposition → measure/layout → draw (record) → sync → GPU draw → swap ──► vsync
└───────────── Choreographer#doFrame ──────────────────┘       └── DrawFrames ──┘
```

| Late in | Typical causes | Fix direction |
|---|---|---|
| Recomposition | Animated state read in composition; unstable parameters; work in composable bodies | Defer the read; stabilise parameters; move work out |
| Measure / layout | Animating size or padding; deep or intrinsic-measuring layouts | Animate a `graphicsLayer` transform |
| Draw (recording) | Allocating paths, brushes or shaders in draw lambdas; huge `Canvas` loops | `drawWithCache`, `remember` |
| RenderThread / GPU | Overdraw, offscreen layers, blur, shader cost, a shader compiling | Fewer layers, smaller areas, cheaper shader |

## Finding unnecessary recomposition

For a per-frame animation the target is **zero recompositions per frame**.

| Tool | How | Shows |
|---|---|---|
| Layout Inspector | Run the app, open Layout Inspector, enable recomposition counts | Count and skip count per composable. A count climbing during an animation is the bug. |
| Composition tracing | Add `androidx.compose.runtime:runtime-tracing`, record a system trace | Composable function names inside the trace |
| Compose compiler reports | `composeCompiler { reportsDestination = layout.buildDirectory.dir("compose_compiler") }` | Which composables are restartable and skippable; which parameters are unstable |

| Cause | Fix |
|---|---|
| `animatable.value` or an animated `State` read in the composable body | Read it in `graphicsLayer {}`, `drawBehind {}`, `offset {}` |
| A per-frame value passed as a parameter | Pass `() -> T` |
| `Modifier.offset(x.dp)`, `.alpha(a)`, `.scale(s)` with animated values | Lambda forms |
| A condition derived from a fast-changing value (`scroll > 100`) read directly | `remember { derivedStateOf { … } }`: recomposes only when the result flips |
| A new lambda or object created every recomposition and passed down | `remember` it, or rely on strong skipping (default from Kotlin 2.0.20) |
| Unstable parameter types (`List`, classes from non-Compose modules) | Immutable collections, `@Immutable` / `@Stable`, or a stability configuration file |
| Lazy list items without `key` | Add stable keys |

## Reading a system trace

Android Studio: Profiler → *Capture System Activities* on a profileable release build. Or record with Perfetto and open in `ui.perfetto.dev`.

1. Find the app's **Frames** / expected-versus-actual timeline track (API 31+). Late frames are coloured.
2. Select a late frame and look at the UI thread slice `Choreographer#doFrame` beneath it. Its children say which phase was long: `Recomposer:recompose`, `measure` / `layout`, `draw`.
3. If the UI thread finished in time, look at **RenderThread**: a long `DrawFrames`, or a shader-compilation slice, means the GPU side.
4. A late frame with neither usually means the thread was not running: check for garbage collection, lock contention, or another thread holding the CPU.

Budget to compare against: 16.6 ms at 60 Hz, 11.1 ms at 90 Hz, 8.3 ms at 120 Hz, for the UI thread and RenderThread **together**.

## Macrobenchmark

Runs a scripted interaction on a device and reports frame statistics. Template: `templates/FrameTimingBenchmark.kt` (written from the library's stable API; it was not compiled in this skill's test setup).

| Metric | Meaning | Target |
|---|---|---|
| `frameDurationCpuMs` P50 / P90 / P95 / P99 | CPU time the app spent producing a frame | P95 under half the frame interval (about 4 ms at 120 Hz) |
| `frameOverrunMs` P50 / P90 / P95 / P99 (API 31+) | How far past its deadline a frame finished. Negative means early. | P99 ≤ 0 |
| `frameCount` | Frames produced in the measured block | Sanity check that the animation actually ran |

- The measured block must contain the animation: start it with a UiAutomator gesture and wait for idle.
- Compare runs on the same device, same refresh rate, similar temperature. Numbers from different devices are not comparable.
- Use `CompilationMode.None()` to see the worst case (first launch), `Partial()` for what users normally get.
- In production, `androidx.metrics:metrics-performance` (JankStats) reports janky frames from real sessions.

## Quick device tools

No project setup needed (Developer options, or adb):

| Tool | Shows |
|---|---|
| Profile HWUI rendering → *On screen as bars* | A bar per frame against the 16 ms line, coloured by stage |
| Debug GPU overdraw | How many times each pixel is drawn: blue 1×, green 2×, pink 3×, red 4×+ |
| Show refresh rate | The rate the display is actually running at |
| `adb shell dumpsys gfxinfo <package>` | Total frames, janky frame percentage, 50/90/95/99th percentile frame times |
| `adb shell dumpsys gfxinfo <package> framestats` | Per-frame timestamps for the last 120 frames |

Reset before the interaction, read after: `gfxinfo <package> reset`, perform the animation, `gfxinfo <package>`.

## Shader-specific problems

| Problem | Sign | Fix |
|---|---|---|
| Shader compiled during the animation | A single long RenderThread frame the first time the effect appears | Draw it once earlier at zero intensity; keep the `RuntimeShader` alive |
| Shader **re**compiled repeatedly | Regular spikes; `RuntimeShader(` reached from composition or a draw lambda | `remember { RuntimeShader(SRC) }` |
| Source built with string templates | A compile for every new value | Constant source, values as uniforms |
| Per-pixel cost too high | RenderThread time grows with the composable's size | Fewer `eval` calls and octaves; smaller area; lower rate |
| `RenderEffect` left on | An offscreen layer rendered while nothing animates | `renderEffect = null` when idle |
| Precision artefacts | Banding, patterns that swim, time that stutters | `float` instead of `half`; smaller time values |

For GPU-level detail (per-draw GPU time, counters) use Android GPU Inspector.

## Symptom to cause

| Symptom | Most likely cause |
|---|---|
| Janky in debug, fine in release | Debug build. Not a real problem. |
| Janky for the first seconds after install or update | No Baseline Profile; JIT warming up |
| One long frame the first time an effect shows | Shader compile; class loading; image decode |
| Smooth at 60 Hz, janky on a 120 Hz device | UI-thread work per frame between 8 and 16 ms: usually recomposition |
| Stutter while dragging, smooth when released | State read in composition during the drag; work in the pointer handler |
| Fling starts from standstill after a drag | Velocity measured from positions local to the moving element |
| Shadow or glow disappears while fading | Offscreen layer clipping: `LayerOutsets` or `ModulateAlpha` |
| Animation keeps the device warm when nothing moves | Infinite transition or frame loop still in composition; pixel `Animatable` with the default visibility threshold never settling |
| Crash on older devices only | Ungated API 31 / 33 class |
| Effect ignores "Remove animations" | Hand-written frame loop |
| Worse over minutes | Thermal throttling; a loop that never stops |

## Commands

```bash
# Reduce-motion behaviour (restore with 1)
adb shell settings put global animator_duration_scale 0

# Frame statistics around one interaction
adb shell dumpsys gfxinfo com.example.app reset
#   … perform the animation …
adb shell dumpsys gfxinfo com.example.app | grep -E "Total frames|Janky frames|percentile"

# Macrobenchmark on a connected device
./gradlew :macrobenchmark:connectedBenchmarkAndroidTest

# Static checks for the usual causes (read every hit)
grep -rnE "\.(alpha|scale|rotate)\(\s*\w+\.value" --include="*.kt" .
grep -rnE "\.offset\(\s*(x|y)\s*=\s*\w+\.value" --include="*.kt" .
grep -rn  "RuntimeShader(" --include="*.kt" . | grep -v "remember"
```
