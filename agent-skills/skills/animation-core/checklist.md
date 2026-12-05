# Animation verification checklist

Run this before reporting any animation task as finished. It is the finish gate for every skill in the animation suite.

## How to run it

1. Go through sections A to G against the code you wrote or changed. A section that cannot apply is `N/A` with a few words of reason (F when there is no shader, for example).
2. Fix every `FAIL` before finishing, then re-check that section.
3. Put the report below in your final message.

**Reviewing code you were told not to change:** the same checklist is the review. Leave each `FAIL` in the table as a finding, with the line it comes from, instead of fixing it. G1 is `N/A (read-only)` if you could not build.

Each item is tagged with how it can be verified:

- **[code]** items are verified by reading the code, compiling, or running a command. They fill the *In code* column.
- **[device]** items can only be verified by running the app. They fill the *On device* column. **Never fill that column from reading code.**

| Column | Allowed values |
|---|---|
| In code | `PASS` (cite `file:line` or the command and its result) · `FAIL` (fix it; a finished task has none) · `N/A` |
| On device | `PASS` (say what you saw, or give the measured number) · `NOT RUN` (the steps go in the last line) · `N/A` |

`NOT RUN` is a normal, honest answer when you have no device. Inventing a `PASS` is not.

## Report format

REQUIRED in the final message of any animation task:

```
Motion verification
| Section | In code | On device | Evidence |
|---|---|---|---|
| A Interruption | PASS | NOT RUN | Card.swift:88 catch from on-screen value; :131 velocity handoff; :96 cancel path |
| B Frame budget | … | … | … |
| C Reduced motion | … | … | … |
| D Lifecycle and cleanup | … | … | … |
| E Fallbacks | … | … | … |
| F Shaders | … | … | … |
| G Proof | … | N/A | build or type-check command and result |
To run on a device: <the [device] items still NOT RUN, each with its steps and what counts as a pass; or "nothing">
```

A column's value for a section is the worst value of that section's items of that kind.

---

## A. Interruption safety

| ID | Kind | Check | How to verify |
|---|---|---|---|
| A1 | code | A new trigger during the animation retargets from the on-screen value: no jump to the start or end, no restart. | Find every place that starts this animation. Each starts from the presentation value, or uses a spring API that retargets by itself. |
| A2 | code | Release velocity is handed to the settle animation in that API's unit (relative on Apple spring APIs, absolute px/s on Android). | Read the release handler: velocity comes from the gesture and is passed as initial velocity, with the unit conversion. |
| A3 | code | A draggable element can be caught mid-flight. | The touch-down path stops or replaces the running animation and takes the current on-screen value as the drag origin. |
| A4 | code | A cancelled gesture still settles the element. | There is a path for cancellation separate from "ended" (iOS: `@GestureState` reset or `.cancelled`; Android: `drag` returning false, `onDragCancel`). |
| A5 | code | Nothing depends on the animation finishing. | No required state change lives only in a completion handler. Input is never disabled for the duration. |
| A6 | device | The spam test passes. | Trigger it and reverse halfway; trigger five times fast; grab a moving draggable and reverse. No jump, restart or pause. |

## B. Frame budget (60 and 120 Hz)

| ID | Kind | Check | How to verify |
|---|---|---|---|
| B1 | code | Per-frame work is transform, opacity or draw only: no layout and no UI-tree work per frame. | Trace the animated value to where it is read. Compose: inside `graphicsLayer {}`, `drawBehind {}`, `offset {}`, never the composable body. SwiftUI: `offset`/`scaleEffect`/`opacity`, and per-frame closures (`TimelineView`, `KeyframeAnimator`) hold a tiny subtree. |
| B2 | code | Nothing is created or compiled per frame. | Shaders, pipelines, paints, paths, brushes and gradients are created once (`remember`, stored property, `init`). Search the per-frame path for constructors. |
| B3 | code | Every offscreen pass has a reason and the smallest possible area. | List each blur, mask, shadow, group opacity, layer effect and RenderEffect added. Each is needed and scoped to the smallest element. |
| B4 | code | Timing uses measured elapsed time. | No `1/60`, no frame counters, no per-frame constant multipliers (`*= 0.98`). Steps are clamped. |
| B5 | code | Frame rate matches the motion. | Fast interactive motion can reach 120 Hz (iOS: `CADisableMinimumFrameDurationOnPhone` when using `CADisplayLink`, `CAAnimation` or `MTKView` on iPhone). Slow ambient motion is capped at 30–60 fps. |
| B6 | device | Frames meet the budget in a release build. | iOS: Instruments Animation Hitches, hitch time ratio under 5 ms/s. Android: Macrobenchmark `FrameTimingMetric`, `frameOverrunMs` P99 ≤ 0. On the slowest supported device and on a 120 Hz device. |

## C. Reduced motion

| ID | Kind | Check | How to verify |
|---|---|---|---|
| C1 | code | The system setting is read. | iOS: `accessibilityReduceMotion` or `isReduceMotionEnabled` in the changed code. Android: the animator duration scale is honoured (automatic for Compose animation APIs and Animators). |
| C2 | code | Every large or continuous motion has a substitute, and the state change is still perceivable. | For each motion added, name its Reduce Motion behaviour using the substitution table in `references/performance-accessibility.md`. "Nothing happens" is acceptable only when something else signals the change. |
| C3 | code | Hand-written frame loops and shader time honour it. | Every `withFrameNanos` loop, display link, `TimelineView` or time uniform is paused or frozen when the setting is on. |
| C4 | code | Related settings are respected. | Glass, blur and refraction have a Reduce Transparency fallback (iOS). Nothing flashes more than three times per second. |
| C5 | device | It behaves as designed with the setting on. | Turn on Reduce Motion (iOS) or set animator duration scale to 0 (Android) with the screen open. The substitute appears and nothing is stuck. |

## D. Lifecycle and cleanup

| ID | Kind | Check | How to verify |
|---|---|---|---|
| D1 | code | Continuous animation stops when not visible, covered, or in the background. | Find the pause condition for each loop. It reacts to visibility and to app or scene state. |
| D2 | code | Everything started is stopped. | Pair them up: display link ↔ `invalidate`, observer ↔ remove, task or coroutine ↔ cancel or a scoped launcher, animator ↔ cancel on detach. |
| D3 | code | GPU resources are released with the view. | Metal: delegate cleared and renderer released in `dismantleUIView`. Android: no shader or bitmap held by a longer-lived object; GL or Vulkan contexts and surfaces destroyed on dispose. `N/A` when the task creates none. |
| D4 | code | Idle costs nothing. | When a one-shot effect is not running it is disabled (`isEnabled: false`, `renderEffect = null`, view paused), not rendering an identity pass. |
| D5 | code | Sustained GPU work responds to heat and battery saver. | For full-pipeline rendering or continuous full-screen shaders: thermal state and low-power mode lower the frame rate or quality. `N/A` for short one-shot effects. |
| D6 | device | Nothing keeps running. | Leave the screen and return; background and foreground the app. CPU and GPU are idle while it is hidden. For sustained GPU work, run ten minutes and watch the thermal state. |

## E. API-level and OS-version fallbacks

| ID | Kind | Check | How to verify |
|---|---|---|---|
| E1 | code | Every API newer than the project's minimum OS is gated. | Read the deployment target or `minSdk` first. Check each API used against the version tables in the platform skill. iOS: `#available`. Android: `Build.VERSION.SDK_INT`. |
| E2 | code | The fallback is designed, not empty by accident. | Each gate has an else-branch that still looks intentional, or a stated reason why nothing is the right fallback. |
| E3 | code | Android: new-API classes are isolated. | Code naming API 33+ classes sits in a `@RequiresApi` class or object that old devices never load. |
| E4 | code | Library APIs exist in the project's versions. | Checked against the project's actual dependency versions (Compose BOM, Xcode SDK) by building or by reading the docs for that version. Not assumed from memory. |
| E5 | device | The fallback path was run. | Run on the lowest supported OS (device, simulator or emulator) and look at it. `N/A` when nothing is gated. |

## F. Shaders

| ID | Kind | Check | How to verify |
|---|---|---|---|
| F1 | code | It compiles and the binding matches. | Compile it (`xcrun -sdk iphoneos metal -c File.metal -o /dev/null`; an app build or a Skia compile for AGSL). Argument order and types, or uniform names, match the host code exactly. |
| F2 | code | Units are right. | iOS positions are points, Android are pixels. Sizes, radii and speeds are passed in (converted from dp on Android), not hard-coded. Size comes from the view. |
| F3 | code | Alpha and edges are right. | Output is premultiplied. `maxSampleOffset` covers the largest displacement (iOS). Reads beyond the element are either clamped to its bounds or deliberately left transparent, and the choice is the same on every platform the effect ships on. |
| F4 | code | Time is a small `float`. | Seconds since the effect started, in `float`: never `half`, never a wall-clock timestamp. |
| F5 | code | Cost is known and first use is handled. | State samples per pixel and the area covered. The shader is warmed up, or the first-use hitch is accepted and stated. |
| F6 | device | It looks right. | The effect appears where expected, at the expected size, with no fringe at the edges. For a port: screenshots at the same frozen time on each platform, side by side. |

## G. Proof

| ID | Kind | Check | How to verify |
|---|---|---|---|
| G1 | code | It builds. | State the build or type-check command and its result. If you could not build, write `FAIL` or say exactly what blocked it. |
