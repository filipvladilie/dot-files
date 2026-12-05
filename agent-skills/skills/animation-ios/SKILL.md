---
name: animation-ios
description: >-
  Use when implementing or debugging animation on iOS or iPadOS - SwiftUI
  springs, PhaseAnimator, KeyframeAnimator, matchedGeometryEffect, TimelineView,
  DragGesture velocity handoff, UIKit and Core Animation (UIViewPropertyAnimator,
  CADisplayLink, CASpringAnimation), SwiftUI Metal shaders (.metal files,
  [[ stitchable ]], ShaderLibrary, colorEffect, distortionEffect, layerEffect),
  MTKView or Metal render and compute pipelines, particle systems - or when
  seeing hitches, dropped frames, ProMotion capped at 60Hz, offscreen rendering
  or thermal throttling in Instruments.
---

# Animation on iOS

SwiftUI, UIKit / Core Animation and Metal specifics for the animation suite.

**REQUIRED BACKGROUND:** `animation-core`. It holds the workflow, the decision matrix, the rules and the finish checklist. This skill only adds the iOS API layer. Load it first if you have not.

**Baseline:** iOS 17. Check the project's deployment target before using anything newer, and gate it with `#available`.

## Where to go

| Task | Read | Copy from |
|---|---|---|
| State-driven animation, springs, phases, keyframes, matched geometry, `TimelineView` | `references/swiftui-motion.md` | — |
| Draggable element with snap points, velocity handoff, catching mid-flight | `references/swiftui-motion.md` → Gesture handoff | `templates/InterruptibleDrag.swift` |
| UIKit codebase, scrubbable or reversible transition, display link, layer animation | `references/uikit-core-animation.md` | — |
| Per-pixel effect on a SwiftUI view: ripple, noise gradient, glow, refractive glass | `references/swiftui-shaders.md` | `templates/Effects.metal`, `templates/ShaderEffects.swift` |
| Particles, simulation, multi-pass, anything needing state between frames | `references/metal-pipeline.md` | `templates/ParticleRenderer.swift`, `templates/Particles.metal` |
| Dropped frames, hitches, heat, "why is this slow" | `references/profiling.md` | — |

Read only the row you need. The templates compile as they are; adapt names and parameters.

## Version gates

| API | Min iOS |
|---|---|
| `matchedGeometryEffect` | 14 |
| `TimelineView`, `Canvas` | 15 |
| `.spring(duration:bounce:)`, `.snappy/.smooth/.bouncy`, `PhaseAnimator`, `KeyframeAnimator`, `withAnimation(…completion:)`, `DragGesture.Value.velocity`, `Spring`, `.visualEffect`, `.scrollTransition`, `.geometryGroup`, `UIView.animate(springDuration:bounce:)`, `CASpringAnimation(perceptualDuration:bounce:)` | 17 |
| `Shader`, `ShaderLibrary`, `.colorEffect`, `.distortionEffect`, `.layerEffect` | 17 |
| `Shader.compile(as:)`, `.navigationTransition(.zoom)`, `.matchedTransitionSource`, `UIView.animate(_: Animation)` | 18 |
| `.glassEffect`, `GlassEffectContainer` | 26 |
| `@Animatable` macro | Needs the iOS 26 SDK to build; deploys back to iOS 13 |

Do not trust memory for signatures. Type-check against the installed SDK:

```bash
xcrun swiftc -typecheck -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target arm64-apple-ios17.0-simulator File.swift
xcrun -sdk iphoneos metal -c Shader.metal -o /dev/null
```

## iOS rules

These are the iOS forms of the `animation-core` rules.

1. **State-driven motion uses `.spring` family animations.** They retarget with velocity on their own. Fixed curves (`.easeInOut`) only for fades and things nothing can interrupt.
2. **A drag starts from the on-screen value,** read through an `Animatable` modifier (SwiftUI) or `layer.presentation()` (UIKit). Never from `@State` or `view.frame`: those hold the destination.
3. **Release velocity is passed in relative units:** points per second divided by the distance left.
4. **A gesture has two endings.** `onEnded` is not called on cancellation. Mirror the touch in `@GestureState` and settle when it resets.
5. **Per-frame closures stay tiny.** `TimelineView`, `KeyframeAnimator` and `PhaseAnimator` content closures contain one cheap view.
6. **Animate `offset`, `scaleEffect`, `rotationEffect`, `opacity`.** Not `frame`, `padding` or font size.
7. **Shader time is seconds since the effect began, as `float`.** Never a reference-date timestamp, never `half`.
8. **Idle effects are disabled** (`isEnabled: false`, `paused: true`, `isPaused = true`), not left running as a no-op.
9. **Everything started has a stop:** `CADisplayLink.invalidate()`, observer removal, task cancellation, `MTKView` paused and detached in `dismantleUIView`.
10. **`CADisplayLink`, `CAAnimation` and `MTKView` need `CADisableMinimumFrameDurationOnPhone`** in Info.plist to exceed 60 Hz on iPhone.
11. **Reduce Motion is read wherever motion is added:** `@Environment(\.accessibilityReduceMotion)` or `UIAccessibility.isReduceMotionEnabled`.

## Common mistakes

| Mistake | Result | Fix |
|---|---|---|
| `.animation(.spring)` without `value:` | Animates on unrelated changes; deprecated | `.animation(.spring, value: x)` |
| Drag offset computed from `@State` while a spring runs | Element slides out from under the finger | `templates/InterruptibleDrag.swift` |
| Velocity in points per second given to `initialVelocity` | Violent lurch on release | Divide by the remaining distance |
| Settle only in `onEnded` | Element stuck mid-way after a cancelled touch | `@GestureState` + `onChange` |
| `Date().timeIntervalSinceReferenceDate` as shader time | Shader frozen or stepping once a minute | `date.timeIntervalSince(start)` |
| Wrong shader function name or argument order | Effect silently missing | Compare the Swift call with the MSL signature |
| `maxSampleOffset` too small | Distortion clipped at the edge | Set to the maximum displacement |
| Layer effect over a `UIViewRepresentable` | Placeholder instead of content | Apply the effect to SwiftUI-drawn content only |
| Display link never invalidated | Leak; CPU busy forever | Invalidate when the view leaves the window |
| Pipeline state built in `draw(in:)` | Hitch every time | Build in `init` |
| Performance judged in the simulator | False confidence | Device, Release build |

## Before you finish

**REQUIRED:** run `checklist.md` from `animation-core` and include its `Motion verification` table in your final message. These commands cover the static iOS items; run them from the project root and read every hit:

```bash
# C1  Reduce Motion is read somewhere in the code you touched
grep -rnE "accessibilityReduceMotion|isReduceMotionEnabled" --include="*.swift" .
# A1  deprecated implicit animation without a value
grep -rnE "\.animation\(\s*\.[A-Za-z]+(\([^)]*\))?\s*\)\s*$" --include="*.swift" .
# D2  every display link has an invalidate
grep -rnE "CADisplayLink\(|\.invalidate\(\)" --include="*.swift" .
# F4  wall-clock time must not reach a shader
grep -rn "timeIntervalSinceReferenceDate" --include="*.swift" .
# B5  120 Hz key, if a display link, CAAnimation or MTKView is used
grep -rn "CADisableMinimumFrameDurationOnPhone" --include="*.plist" .
# E1  deployment target, to check every API against the version table
grep -rnE "IPHONEOS_DEPLOYMENT_TARGET|\.iOS\(" --include="*.pbxproj" --include="Package.swift" . | sort -u | head
# F1  every shader compiles
find . -name "*.metal" -exec xcrun -sdk iphoneos metal -c {} -o /dev/null \;
```

The `[device]` items (spam test, frame times, Reduce Motion toggled live, thermal behaviour) need a device: report them as `NOT RUN` with the steps from `references/profiling.md` unless you ran them.
