---
name: animation-android
description: >-
  Use when implementing or debugging animation on Android - Jetpack Compose
  Animatable, animate*AsState, updateTransition, spring / SpringSpec,
  AnimatedVisibility, SharedTransitionLayout, graphicsLayer and LayerOutsets,
  draggable and VelocityTracker gestures, View animations, AGSL shaders
  (RuntimeShader, ShaderBrush, RenderEffect.createRuntimeShaderEffect), API 33
  shader fallbacks for older devices, OpenGL ES or Vulkan rendering - or when
  seeing recomposition on every frame, jank, clipped shadows during fades,
  shader recompilation, or Macrobenchmark FrameTimingMetric results.
---

# Animation on Android

Jetpack Compose, View system, AGSL and lower-level GPU specifics for the animation suite.

**REQUIRED BACKGROUND:** `animation-core`. It holds the workflow, the decision matrix, the rules and the finish checklist. This skill only adds the Android API layer. Load it first if you have not.

**Before writing code,** read two things from the project: `minSdk` (decides which fallbacks are needed) and the Compose version or BOM (decides which library APIs exist).

## Where to go

| Task | Read | Copy from |
|---|---|---|
| State-driven animation, transitions, shared elements, `graphicsLayer`, clipped overflow | `references/compose-motion.md` | — |
| Draggable element with snap points, velocity handoff, catching mid-flight | `references/compose-motion.md` → Gestures | `templates/InterruptibleDrag.kt` |
| Per-pixel effect: animated gradient, ripple, glow, glass, blur | `references/agsl-shaders.md` | `templates/Shaders.kt`, `templates/ShaderModifiers.kt` |
| Supporting devices below API 33 or 31; when to move to OpenGL ES or Vulkan | `references/fallbacks-and-gpu.md` | `templates/ShaderModifiers.kt` (gating) |
| Existing View-based UI, `AndroidView` content | `references/views-motion.md` | — |
| Jank, recomposition counts, system traces, benchmarks | `references/profiling.md` | `templates/FrameTimingBenchmark.kt` |

Read only the row you need. The templates compile as they are (see the note in each file); adapt names and parameters.

## Version gates

Device API level:

| Capability | Min API |
|---|---|
| `RenderEffect`, `Modifier.blur`, `graphicsLayer.renderEffect` | 31 |
| `RuntimeShader` (AGSL), `createRuntimeShaderEffect` | 33 |
| `RuntimeColorFilter`, `RuntimeXfermode` | 36 |

Compose library version (independent of the device):

| API | Since |
|---|---|
| `AndroidExternalSurface` | foundation 1.6 |
| `SharedTransitionLayout` (experimental), `Modifier.animateItem()`, `SeekableTransitionState` | 1.7 |
| `SharedTransitionLayout` stable | animation 1.10 |
| `LayerOutsets`, `graphicsLayer(outsets = …)` | ui 1.12 |

Do not trust memory for signatures that changed between versions (`sharedElement`, `AnchoredDraggableState`). Build: `./gradlew :app:compileDebugKotlin`.

## Android rules

These are the Android forms of the `animation-core` rules.

1. **Per-frame values are read in a lambda, never in the composable body.** `graphicsLayer { }`, `drawBehind { }`, `offset { }`. Target: zero recompositions per animation frame.
2. **Per-frame values travel as `() -> T`,** not as unwrapped parameters.
3. **`Animatable` owns anything a gesture touches.** It carries value and velocity; `stop()` catches, `snapTo` tracks, `animateTo(initialVelocity =)` hands off.
4. **The modifier that moves an element comes before the one that listens for touches on it.**
5. **Velocity comes from `draggable`, or from `addPointerInputChange`.** Never from `addPosition` with positions local to a moving element.
6. **Velocities are absolute: units of the animated value per second.** Pixels per second for a pixel offset, passed straight through. For a 0–1 fraction, divide the gesture's px/s by the travel in pixels. Never divide by the *remaining* distance (that is the Apple convention).
7. **Springs get explicit parameters and a `visibilityThreshold` in the value's units:** `0.5f` for pixels, about `0.001f` for a 0–1 fraction.
8. **`RuntimeShader` is created once in `remember`,** from constant source; only uniforms change.
9. **Every API 31+ / 33+ call sits behind an SDK check, in a `@RequiresApi` holder, next to a designed fallback.**
10. **Shader sizes are pixels:** convert `dp` in Kotlin and pass uniforms. Never hard-code pixel constants in AGSL.
11. **Hand-written frame loops check the animator duration scale themselves.** Compose's own animation APIs already do.
12. **Idle effects are removed** (`renderEffect = null`, loop not launched), not left running.

## Common mistakes

| Mistake | Result | Fix |
|---|---|---|
| `Modifier.offset(y = anim.value.dp)` | Recomposition every frame | `graphicsLayer { translationY = anim.value }` |
| `val x by animateFloatAsState(…)` then `Modifier.alpha(x)` | Same | `graphicsLayer { alpha = x }` |
| `draggable` placed before `graphicsLayer` | Touch area stays behind while the element moves | Swap the order |
| `tracker.addPosition(t, change.position)` on the dragged element | Fling velocity near zero | `draggable`, or `addPointerInputChange` |
| `detectDragGestures` on something that must be catchable | Cannot stop it on touch-down | `awaitFirstDown` + `stop()`, or `startDragImmediately` |
| `RuntimeShader(SRC)` in a composable body or draw lambda | Recompiles constantly | `remember { RuntimeShader(SRC) }` |
| `"""… ${value} …"""` in shader source | New program per value | Uniform |
| `RuntimeShader` used with only an `if (SDK_INT >= 33)` around it | Verification failure and lint error on old devices | `@RequiresApi` object |
| No else-branch on the SDK check | Blank or broken UI below API 33 | Designed fallback |
| Fading a card and its shadow vanishes | Offscreen layer clipped to bounds | `LayerOutsets` (ui 1.12+) or `CompositingStrategy.ModulateAlpha` |
| `spring()` with defaults, expected to match iOS | About three times too fast | Explicit `dampingRatio` / `stiffness` |
| Profiling a debug build | Meaningless numbers | Release-like build on a device |

## Before you finish

**REQUIRED:** run `checklist.md` from `animation-core` and include its `Motion verification` table in your final message. These commands cover the static Android items; run them from the project root and read every hit:

```bash
# E1  minSdk and Compose version, to check every API against the tables above
grep -rnE "minSdk|compose-bom|composeBom|androidx\.compose" --include="*.gradle*" --include="*.toml" . | head -20
# B1  animated values read in composition
grep -rnE "\.(alpha|scale|rotate)\(\s*\w+\.value|\.offset\(\s*(x|y)\s*=\s*\w+\.value" --include="*.kt" .
# B2  shaders created outside remember
grep -rn "RuntimeShader(" --include="*.kt" . | grep -v "remember"
# E1/E3  every hit must be inside a @RequiresApi class that is reached only after an SDK_INT check
grep -rnE "RuntimeShader|createRuntimeShaderEffect|RenderEffect\.|RuntimeColorFilter|RuntimeXfermode" --include="*.kt" .
grep -rnE "RequiresApi|SDK_INT" --include="*.kt" .
# A2  manual velocity tracking. addPosition is fine when fed accumulated deltas or
#     coordinates of a parent that does not move; wrong when fed positions local to the moving element
grep -rn "addPosition(" --include="*.kt" .
# C3/D1  every frame loop and infinite animation needs a duration-scale check (loops only) and a visibility gate
grep -rnE "withFrameNanos|withFrameMillis|withInfiniteAnimationFrame|postFrameCallback|rememberInfiniteTransition" --include="*.kt" .
# G1  it builds, and lint is clean for NewApi
./gradlew :app:compileDebugKotlin :app:lintDebug
```

On a device:

```bash
adb shell settings put global animator_duration_scale 0     # C: check the reduced-motion behaviour, then restore with 1
```

The `[device]` items (spam test, frame times in a release-like build, the fallback run on an old API level) need a device or emulator: report them as `NOT RUN` with the steps from `references/profiling.md` unless you ran them.
