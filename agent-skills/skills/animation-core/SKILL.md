---
name: animation-core
description: >-
  Use when designing, implementing, reviewing or debugging any UI animation or
  motion in a mobile or cross-platform app - springs, easing, transitions,
  micro-interactions, gestures (drag, swipe, fling, rubber-band), shared-element
  or hero transitions, loading and skeleton states, staggering - or when facing
  animation jumps on interruption, dropped frames, jank or hitches at 60/120Hz,
  Reduce Motion support, or the choice between framework animation, canvas
  drawing, GPU shaders, Lottie and Rive. Load before any platform animation skill.
---

# Animation Core

Platform-neutral foundations for UI and GPU animation. This skill decides *what* to build and *how it must behave*; the platform skills supply the API.

**Core principle:** an animation is finished when it survives interruption, fits the frame budget, respects Reduce Motion, cleans up after itself and has fallbacks. Looking right once in a demo is not finished.

## The suite

| Skill | Load when |
|---|---|
| `animation-core` (this) | Always, first |
| `animation-ios` | The target is iOS / iPadOS: SwiftUI, UIKit, Core Animation, Metal |
| `animation-android` | The target is Android: Compose, Views, AGSL, GLES/Vulkan |
| `animation-cross-platform` | Porting a shader between platforms, or working in Compose Multiplatform, Flutter, React Native Skia or the web |

**REQUIRED SUB-SKILL:** after this file, load the skill for each platform you will touch. Load only those.

## Workflow: from idea to 120 fps

1. **Write the motion spec** before any code. Six lines:
   - Trigger: what starts it.
   - Change: which properties, from what to what.
   - Driver: state change, gesture, or time.
   - Feel: a preset from `references/spring-presets.md`, or a curve and duration.
   - Interruption: what can happen mid-flight, and what should result.
   - Reduced motion: what happens instead.
2. **Pick the tier** from the decision matrix below. Lowest tier that can do it.
3. **Pick one source of truth.** One animated value; everything else is derived from it.
4. **Implement** on transform, opacity or draw. Platform skill for the API.
5. **Make it interruptible.** Start from the on-screen value and velocity; handle cancel.
6. **Add the Reduce Motion variant and OS fallbacks** now, not later.
7. **Bound its lifetime.** Decide what pauses it and what releases its resources.
8. **Build and measure** on a device, or report the device checks as `NOT RUN` with the steps.
9. **Run `checklist.md`** and put its report in your final message.

## Decision matrix

| Tier | Choose when | iOS | Android | You take on |
|---|---|---|---|---|
| **1. Declarative framework animation** | A state change on ordinary views, in properties the framework can interpolate | `withAnimation`, `.animation(_:value:)`, `PhaseAnimator`, `KeyframeAnimator`, `matchedGeometryEffect` | `animate*AsState`, `updateTransition`, `AnimatedVisibility`, `SharedTransitionLayout` | Almost nothing |
| **2. Gesture-driven physics** | A finger drives the value; needs velocity handoff or catching | `DragGesture` + spring handoff, `UIViewPropertyAnimator` | `Animatable` + `draggable` | Interruption logic |
| **3. Custom canvas drawing** | Shapes, paths or charts that views cannot express; up to a few hundred primitives | `Canvas` + `TimelineView` | `Canvas` / `drawBehind` + frame clock | CPU cost per frame, accessibility of the drawing |
| **4. Shader effect on UI** | A per-pixel look: distortion, noise, glow, refraction, procedural gradient. Computable from this frame's inputs alone | `.colorEffect`, `.distortionEffect`, `.layerEffect` (iOS 17+) | `RuntimeShader` as `ShaderBrush` or `RenderEffect` (API 33+) | GPU cost, an OS fallback |
| **5. Full GPU pipeline** | Thousands of particles, state that persists between frames (simulation, trails), several passes, 3D | `MTKView`, Metal render and compute | OpenGL ES 3.x or Vulkan on a surface | Lifecycle, pacing, thermal behaviour, all of it |
| **V. Pre-baked vector** | Designer-authored illustration or character animation that is not derived from UI state | Lottie, Rive | Lottie, Rive | An asset pipeline and a runtime dependency |

Rules for choosing:

- **Start at tier 1.** Move down a tier only when you can name what the current tier cannot do.
- **Tier 4 has no memory.** If the effect needs last frame's output (trails, fluid, feedback), it is tier 5.
- **Lottie plays a timeline; Rive runs a state machine.** Use Lottie for playback and scrubbing, Rive when the animation must react to inputs. Use neither for motion that has to track layout or a finger precisely: that is tier 1 or 2.
- **Tiers combine.** A tier 2 gesture driving a tier 4 shader uniform is normal.
- **Every tier down costs** maintenance, accessibility work and device testing. Say why in one sentence when you go below tier 2.

## Rules

Never:

1. Block or ignore input while something animates.
2. Start an animation from its previous start or end. Start from the on-screen value and velocity.
3. Use a fixed-duration curve for anything a gesture drives or can interrupt. Use a spring.
4. Animate layout (size, padding, constraints) per frame when a transform expresses it.
5. Read a per-frame value where it re-runs composition, `body`, or layout for a large subtree.
6. Create shaders, pipelines, paints, paths or gradients inside the per-frame path.
7. Assume 60 Hz: no `1/60`, no frame counting, no per-frame multipliers like `*= 0.98`.
8. Leave a continuous animation running off-screen, in the background, or under Reduce Motion.
9. Use an API above the project's minimum OS without a version gate **and** a designed fallback.
10. Report smoothness you did not measure. Write `NOT RUN` and give the steps.

## Debugging by symptom

| Symptom | Usual cause | Where to look |
|---|---|---|
| Jumps when interrupted or reversed | Started from the model value, not the on-screen value | `references/motion-principles.md` → Interruption |
| Lurches or stalls right after finger lifts | Velocity not handed off, or in the wrong unit | `references/motion-principles.md` → velocity units |
| Smooth at 60 Hz, stutters on 120 Hz devices | Per-frame main-thread work over about 4 ms | `references/performance-accessibility.md` → What runs where |
| Runs faster or slower on some devices | Frame-count timing or a per-frame multiplier | `references/motion-principles.md` → Time |
| Hitch only the first time | Shader or pipeline compiling on first use; cold code paths | Platform skill → profiling |
| Fine at first, hot and slow after minutes | A loop that never pauses; thermal throttling | `references/performance-accessibility.md` → Continuous animations |
| Content clipped while fading, scaling or blurring | Offscreen layer sized to the element's bounds | Platform skill: `LayerOutsets` (Android), `maxSampleOffset` (iOS) |
| Good in simulator or emulator, bad on device | Host GPU hid the real cost | Measure on a device |

## References

Read the one that matches the task; none is needed for all tasks.

| File | Contents |
|---|---|
| `references/motion-principles.md` | Spring physics and conversions, easing, interruption rules, gesture handoff maths, choreography, frame-rate-independent time |
| `references/spring-presets.md` | Named springs written for every Apple and Android API, built-in preset equivalents, gesture constants |
| `references/ui-patterns.md` | Recipes: micro-interactions, state transitions, shared element, gesture-driven, loading and skeleton states |
| `references/performance-accessibility.md` | Frame budgets, what runs where, layout thrashing, GPU cost, continuous-animation rules, Reduce Motion substitutions |
| `checklist.md` | The finish gate and the required report format |

## Before you finish

**REQUIRED:** run `checklist.md` and include its `Motion verification` table in your final message. A task without that table is not finished.
