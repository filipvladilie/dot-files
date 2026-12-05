# Profiling and gotchas (iOS)

How to find out why an animation drops frames, and the causes worth checking first.

**Contents:** [Ground rules](#ground-rules) · [Two kinds of hitch](#two-kinds-of-hitch) · [Instruments](#instruments) · [Quick visual checks](#quick-visual-checks) · [Offscreen rendering](#offscreen-rendering) · [SwiftUI causes](#swiftui-specific-causes) · [Thermal throttling](#thermal-throttling) · [Automated checks](#automated-checks) · [Symptom table](#symptom-to-cause)

## Ground rules

1. **Profile on a device.** The simulator runs on the Mac's CPU and GPU.
2. **Profile a Release build** (Product → Profile uses the Release configuration by default). Debug builds of SwiftUI code are several times slower.
3. **Test two devices:** the oldest you support (for raw speed) and a ProMotion device (for the 8.3 ms budget).
4. **Change one thing, measure again.** Guessing at animation performance is wrong more often than right.

## Two kinds of hitch

A frame passes through three stages, each with a deadline:

```
App (main thread)                Render server              Display
events → state → layout → draw → commit  ──►  prepare → GPU render  ──►  shown at vsync
└──────── commit hitch if late ───────┘     └─ render hitch if late ─┘
```

| | Commit hitch | Render hitch |
|---|---|---|
| Where | Your process, main thread | Render server and GPU |
| Typical causes | Slow `body` or layout, work in gesture callbacks, image decoding, synchronous I/O, too many views updating | Offscreen passes, blurs, shadows without paths, masks, too many or too large layers, expensive shaders |
| Tool | Time Profiler, SwiftUI instrument | Animation Hitches render tracks, Metal System Trace |
| Fix direction | Do less per frame on the main thread | Simplify what must be composited |

**Hitch time ratio** = milliseconds of hitching per second of animation. Under 5 ms/s is good, 5–10 is noticeable, over 10 is a real problem.

## Instruments

| Template | Shows | Use it to |
|---|---|---|
| **Animation Hitches** | Each hitch, its duration, commit versus render phase, the frame's lifetime | Start here. It classifies the problem. |
| **SwiftUI** | View body updates, their duration and count, what caused each update | Find a `body` running every frame, or a state change invalidating too much |
| **Time Profiler** | CPU time by call stack | Find what the main thread is doing during a commit hitch |
| **Metal System Trace** | Command buffer timing, GPU time per pass, shader compilation events, vsync | Diagnose full-Metal rendering, and shader compiles in the middle of an animation |
| **Allocations / Leaks** | Live objects | Prove that renderers, display links and textures are released when a view goes away |

Reading an Animation Hitches trace:

1. Select a hitch in the Hitches track.
2. If the **Commits** track shows a long commit under it, it is a commit hitch: switch to Time Profiler for that interval, main thread.
3. If the commit is short and the **Render** / **GPU** tracks are long, it is a render hitch: look for offscreen passes and shader cost.
4. A hitch only on the first run of an animation is usually compilation (shader, pipeline) or first-time image decoding.

## Quick visual checks

No profiling session needed:

| Tool | Where | Reveals |
|---|---|---|
| Color Blended Layers | Xcode → Debug → View Debugging → Rendering (device); Simulator → Debug menu | Overdraw from translucent layers (red) |
| Color Offscreen-Rendered Yellow | same menus | Layers rendered offscreen each frame |
| Color Hits Green and Misses Red | same menus | Whether a rasterised layer's cache is reused or rebuilt |
| Metal Performance HUD | Scheme → Run → Diagnostics, or Info.plist `MetalHudEnabled` = YES | Live FPS, frame time, GPU time and memory, on the device |
| GPU frame capture | Debug bar camera icon while running a Metal app | Every pass, texture and draw call of one frame |
| `let _ = Self._printChanges()` in a `body` | Debug builds only | Why SwiftUI re-evaluated that view |

## Offscreen rendering

An offscreen pass draws content into a texture first, then composites the texture. It is an extra full pass over that area, every frame the content changes.

| Trigger | Fix |
|---|---|
| Shadow with no `shadowPath` (UIKit) | Set `layer.shadowPath` |
| `.shadow()` on a complex SwiftUI view | Put the shadow on a simple background shape, not on the content |
| Mask (`layer.mask`, `.mask { }`) | Use a clip shape when the mask is just a shape; mask the smallest possible view |
| Rounded corners plus clipping over complex content | `cornerRadius` with `cornerCurve` on a layer whose content is one image or a flat colour is optimised; otherwise pre-round the content |
| Opacity on a group (`.opacity` on a container, `allowsGroupOpacity`) | Apply opacity to leaves, or accept it for the animation's duration only |
| `.blur`, materials, `UIVisualEffectView` | Shrink the blurred area; never stack blurs; avoid animating blur radius |
| `.compositingGroup()`, `.drawingGroup()` | Use deliberately (below) |
| `.layerEffect` / `.distortionEffect` | `isEnabled: false` when idle |
| `shouldRasterize` on changing content | Remove it |

`.drawingGroup()` flattens a subtree into one Metal-rendered texture. It helps when the subtree is many simple shapes that animate together (hundreds of gradients or paths). It hurts when the content is text or system controls, when the area is large, or when the content resizes every frame.

## SwiftUI-specific causes

| Cause | Sign | Fix |
|---|---|---|
| A per-frame closure (`TimelineView`, `KeyframeAnimator`) wraps a big subtree | SwiftUI instrument shows many body updates per frame | Move everything static outside the closure |
| An observed property that changes every frame is read high in the tree | The whole screen's `body` runs during a drag | Read it in the smallest leaf view; with `@Observable`, only views that read the property update |
| `GeometryReader` driving layout during animation | Layout passes every frame | `.visualEffect` (reads geometry without affecting layout) or `.onGeometryChange` |
| Animating `frame`, `padding`, font size | Layout every frame | `scaleEffect`, `offset`, or `matchedGeometryEffect` |
| `AnyView` or unstable `id` in an animated list | Views recreated, animations restart | Concrete types, stable identity |
| Large images decoded on first display during a transition | One-time hitch when the image appears | Decode ahead of time (`preparingForDisplay()`, downsampled thumbnails) |
| Eager `VStack` of many animated rows | Every row updates | `LazyVStack`, or animate only visible rows |

## Thermal throttling

Symptom: smooth for the first minute, then progressively worse, with nothing changing in the scene.

The device heats under sustained GPU or CPU load and the system lowers performance: first quietly, then by capping frame rate and dimming.

- **Detect:** log `ProcessInfo.processInfo.thermalState` transitions during a session of ten minutes or more, on a device, off the charger.
- **Prevent:** stop rendering when nothing visible changes; lower the frame rate of ambient effects; lower render resolution; keep continuous effects off-screen-safe.
- **Respond:** at `.serious` step quality down (60 → 30 fps, fewer particles, fewer noise octaves); at `.critical` show a static frame.
- Low Power Mode is separate: the display is capped at 60 Hz and background work is reduced. Check `isLowPowerModeEnabled`.

## Automated checks

- **XCTest performance tests:** `measure(metrics:)` with `XCTHitchMetric` (recent Xcode; check availability in your SDK's `XCTMetric.h`) or the `XCTOSSignpostMetric` scroll and transition metrics, on a device, in a Release build. They report hitch time ratio for a scripted interaction.
- **MetricKit in production:** `MXAnimationMetric.scrollHitchTimeRatio` (and `hitchTimeRatio` on iOS 26+) aggregates real users' hitch ratios per day.
- **Shader compile check in CI:** `xcrun -sdk iphoneos metal -c File.metal -o /dev/null`.

## Symptom to cause

| Symptom | Most likely cause |
|---|---|
| Hitch on the very first tap, never again | Shader or pipeline compiled on first use; image decoded on first display |
| Stutter while dragging, smooth when released | Work in the gesture callback: state written high in the tree, layout, logging |
| Smooth on a new phone, bad on an old one | Per-frame main-thread cost; too much overdraw |
| Bad only on ProMotion devices | Per-frame cost between 8 and 16 ms: fine at 60, late at 120 |
| Animation capped at 60 on an iPhone Pro | Missing `CADisableMinimumFrameDurationOnPhone` (display link, `CAAnimation`, `MTKView`), or Low Power Mode |
| Worse over minutes | Thermal throttling; a loop that never pauses; a leak (display link, observers) |
| Scrolling hitches under a blurred bar | Blur over fast-changing content; large blurred area |
| Shader effect clipped at the view's edge | `maxSampleOffset` too small |
| View jumps when a drag begins | Drag origin taken from `@State` (destination) instead of the on-screen value |
| CPU busy while nothing moves | A `TimelineView`, display link or `MTKView` still running |
