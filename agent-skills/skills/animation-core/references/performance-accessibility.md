# Performance and accessibility guardrails

What an animation is allowed to cost, and what it owes users who asked for less motion.

**Contents:** [Frame budget](#frame-budget) · [What runs where](#what-runs-where) · [Layout thrashing](#layout-thrashing) · [GPU cost](#gpu-cost) · [Continuous animations](#continuous-animations) · [Adapting to the device](#adapting-to-the-device) · [Reduced motion](#reduced-motion) · [Other accessibility settings](#other-accessibility-settings)

## Frame budget

| Refresh rate | Time per frame | Realistic budget for app code |
|---|---|---|
| 60 Hz | 16.7 ms | about 8 ms |
| 90 Hz | 11.1 ms | about 5 ms |
| 120 Hz (ProMotion, LTPO) | 8.3 ms | about 4 ms |

The whole pipeline must fit in one interval: your code on the main thread, the framework's layout and draw, the render thread, the GPU. Your code gets roughly half.

- A frame that misses its deadline is shown one or more intervals late. That is a hitch (iOS) or jank (Android).
- Code that was fine at 60 Hz can miss every other frame at 120 Hz. Uneven delivery looks worse than a steady 60.
- Variable-refresh displays pick a rate from what the app produces. Requesting 120 Hz for something slow wastes battery and heats the device.

**Match the frame rate to the motion.** Fast, finger-driven motion gets the maximum rate. Slow ambient motion (drifting gradients, idle loops) should be capped at 30–60 fps.

## What runs where

Cheapest first. Animate the highest row that can express the change.

| What changes per frame | iOS | Android (Compose) | Cost |
|---|---|---|---|
| Transform, opacity | Applied by the render server; no layout, no redraw | Layer property set in a `graphicsLayer { }` block | Lowest |
| Pixels of one element (colour, path, shader uniform) | Redraw of that layer or canvas | Draw phase only (`drawBehind { }`, `Canvas`) | Low to medium |
| Size or position in layout | Layout pass plus redraw of everything affected | Layout phase (`layout`, `offset { }`), or measure plus layout | High |
| Structure of the UI tree | View body re-evaluation and diff | Recomposition | Highest |

The per-frame path should stay in the first two rows. Rows three and four are for the start and end of an animation, not for every frame.

## Layout thrashing

Animating a property that feeds layout (width, height, padding, constraints, font size, text content) reruns layout for the element and everything that depends on it, every frame.

Instead:

- Move with a translation transform, not by changing position or padding.
- Resize with a scale transform, then swap in the final layout when the animation ends. Counter-scale or cross-fade content that must not stretch.
- For container morphs use the framework's bounds-matching API (matched geometry, shared bounds), which is built to do this once.
- If layout really must animate, keep the affected subtree small and free of text reflow.
- Derive secondary values in the draw or layer phase from one animated value, rather than threading a per-frame value through the UI tree.

## GPU cost

Cost is roughly **pixels covered × work per pixel × number of passes**.

- **Pixels.** A full-screen effect on a 3× phone is 3 to 4 million pixels: nearly half a billion per second per pass at 120 Hz. Shrink the area, or render at reduced resolution and scale up.
- **Offscreen passes.** These render to a temporary texture and composite it back: masks, shadows without an explicit path, group opacity, blur, blend modes, any effect that samples the content underneath. Each one is another full pass over its area. Have a reason for each.
- **Overdraw.** Stacked translucent layers shade the same pixel repeatedly. Flatten, or make things opaque.
- **Per-pixel work.** Texture reads dominate. A blur written as a loop of samples is the classic mistake: use the platform blur, or blur a downsampled copy. Noise octaves and loops multiply cost in the same way.
- **First use.** Shaders and pipelines compile when first used unless prepared earlier: a hitch on the first tap. Warm them up.
- **Measure on a device.** Simulators and emulators use the host GPU and say nothing about phone performance.

## Continuous animations

Anything that runs without input (loops, shimmers, ambient shaders, particles) must:

1. **Stop when not visible:** scrolled away, covered by another screen, or the app in the background.
2. **Stop under Reduce Motion,** showing a static frame instead.
3. **Run no faster than the motion needs** (see the frame-rate rule above).
4. **Take time from the frame clock,** not from a counter or a wall-clock timer.
5. **Cost nothing when idle.** A one-shot effect removes itself (effect disabled, layer released) when it ends, rather than rendering a no-op every frame.
6. **Release what it holds** when its view goes away: display links, coroutines, observers, textures, buffers, pipelines.

An animation that keeps running off-screen is the most common cause of "the app gets hot and slow after a few minutes".

## Adapting to the device

| Signal | iOS | Android | Response |
|---|---|---|---|
| Heat | `ProcessInfo.thermalState` and its change notification | `PowerManager` thermal status listener (API 29+) | `serious`/`severe`: halve the frame rate or resolution, reduce particle counts and octaves. `critical`: static frame. |
| Battery saver | `isLowPowerModeEnabled` (display capped at 60 Hz) | `PowerManager.isPowerSaveMode` | Stop ambient effects, cap at 30–60 fps. |
| Weak hardware | Oldest supported device | `ActivityManager.isLowRamDevice`, performance class | Start at a lower quality tier. |

Design quality tiers up front: full, then reduced (fewer octaves, half resolution, 30 fps), then static. The lowest tier doubles as the Reduce Motion and old-OS fallback, so it is never wasted work.

## Reduced motion

Some users get dizzy or nauseous from screen motion. When they ask the system for less, the app must comply.

| Platform | How to read it |
|---|---|
| iOS, SwiftUI | `@Environment(\.accessibilityReduceMotion)` |
| iOS, UIKit | `UIAccessibility.isReduceMotionEnabled`, plus `UIAccessibility.reduceMotionStatusDidChangeNotification` |
| Android | Animator duration scale: `Settings.Global.ANIMATOR_DURATION_SCALE == 0f` ("Remove animations"), or `!ValueAnimator.areAnimatorsEnabled()` |

On Android, Compose's animation APIs and platform Animators apply the scale automatically. **Hand-written frame loops and shader time uniforms do not**: check the setting yourself.

Reduce Motion means *replace*, not *delete*:

| Motion | Under Reduce Motion |
|---|---|
| Slide, zoom or scale transitions between screens or states | Cross-fade, 150–250 ms |
| Spring overshoot | Same spring with no bounce, or an instant change |
| Parallax, tilt, 3D rotation | Removed |
| Autoplaying loops, ambient shaders, particles | One static frame |
| Shimmer | Static placeholder, or a slow opacity pulse |
| Distortion effects (ripple, wobble, lens) | A colour or brightness change in the same place |
| Direct manipulation (dragging, scrubbing) | **Kept.** It tracks the user's own movement. Remove only the bounce on release. |
| Progress and activity indicators | **Kept.** They carry essential information. |

Rules:

- The state change must still be perceivable. If motion was the only signal, add another: colour, icon, text, haptic.
- Completion handlers must still run when the animation is skipped.
- Do not globally set every duration to zero. That removes fades as well, which Reduce Motion users generally want to keep.
- React while running: the setting can change under a live app.

## Other accessibility settings

| Setting | API | Response |
|---|---|---|
| Prefer Cross-Fade Transitions (iOS) | `UIAccessibility.prefersCrossFadeTransitions` | Navigation and modal transitions cross-fade. |
| Reduce Transparency (iOS) | `@Environment(\.accessibilityReduceTransparency)` | Replace blur, glass and refraction with a solid or nearly opaque surface. |
| Animated images / autoplay | iOS: `accessibilityPlayAnimatedImages`, `UIAccessibility.isVideoAutoplayEnabled` | Do not autoplay; offer a play control. |
| Flashing | — | Never flash more than three times per second (WCAG 2.3.1). Applies to strobing shaders too. |
| Long-running motion | — | Motion that starts by itself and lasts over five seconds needs a way to pause, stop or hide it (WCAG 2.2.2). |
| Screen readers | VoiceOver, TalkBack | Canvas, shader and GPU-rendered content is invisible to them: add labels and traits to the hosting view. Do not hide controls behind a gesture that has no accessible alternative. |
