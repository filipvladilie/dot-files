# Full Metal pipeline

When SwiftUI shader effects are not enough and you render the animation yourself with `MTKView`, render pipelines and compute shaders. The template (`templates/ParticleRenderer.swift` + `templates/Particles.metal`) compiles against the iOS 27.1 SDK.

**Contents:** [When to drop down](#when-to-drop-down) · [Architecture](#architecture) · [Frame loop rules](#frame-loop-rules) · [Particles with compute](#particles-with-compute) · [Simulations](#fluid-and-physics-simulations) · [Multi-pass post-processing](#multi-pass-post-processing) · [Frame pacing](#frame-pacing-and-120-hz) · [Lifecycle, heat, memory](#lifecycle-heat-and-memory) · [Never](#never)

## When to drop down

Use Metal when at least one of these is true:

| Requirement | Why SwiftUI effects cannot do it |
|---|---|
| State persists between frames: trails, fluid, reaction-diffusion, feedback | Stitchable shaders see only the current frame |
| More than a few thousand moving elements | `Canvas` is CPU-bound; views are far too heavy |
| Several passes with intermediate textures: bloom, depth of field, separable blur at custom resolution | One effect is one pass over one layer |
| Several input textures, 3D geometry, custom blending or depth | Not expressible as a layer effect |
| GPU computation that is not per-pixel of a view | Needs compute |

Do **not** drop down for a look that a `layerEffect` can produce, for under about a thousand elements, or for designer-made animation (that is Lottie or Rive). The price of Metal is that pacing, lifecycle, heat, colour management and accessibility all become your job.

## Architecture

```
SwiftUI view
  └─ UIViewRepresentable            makeUIView / updateUIView / dismantleUIView
       ├─ Coordinator               owns the renderer; observes thermal state; receives touches
       └─ MTKView                   owns the drawable and the display-synced draw callback
            └─ delegate (weak) ──►  Renderer: device, queue, pipeline states, buffers, textures
```

- `MTKView.delegate` is **weak**. Something else must own the renderer: the coordinator.
- SwiftUI controls stay SwiftUI, layered above the `MTKView` in a `ZStack`. Do not draw UI in Metal.
- Use `updateUIView` to push SwiftUI state down (paused, quality tier). Use plain properties on the renderer for per-frame inputs such as touch position: both are on the main thread.

## Frame loop rules

1. **Build everything once.** Device, command queue, library, render and compute pipeline states, buffers and textures are created in `init`. Creating a pipeline state compiles shaders: doing it during a frame is a guaranteed hitch. For many pipelines, build them asynchronously at launch and consider an `MTLBinaryArchive`.
2. **Advance by real time.** `dt = now − last`, clamped (the template clamps to 1/30 s). Never a constant.
3. **Acquire the drawable late and release it early.** Ask for `currentDrawable` just before encoding the pass that needs it, and call `present` and `commit` promptly. Holding a drawable stalls the next frame.
4. **Small per-frame data** goes through `setVertexBytes` / `setFragmentBytes` / `setBytes` (up to 4 KB). No buffer management needed.
5. **Large per-frame data written by the CPU** needs a ring of buffers (three is standard) guarded by a semaphore, so the CPU never overwrites what the GPU is still reading. Data that only the GPU writes, as in the particle template, needs none of this.
6. **Encode nothing when nothing changes.** For content that only changes on input, set `enableSetNeedsDisplay = true` and `isPaused = true`, and call `setNeedsDisplay()` on change.

## Particles with compute

The template keeps all state in one GPU buffer:

```
seed once (CPU) ─► [ particle buffer ] ─► compute pass: updateParticles (in place)
                                       └► render pass: point sprites, additive blend
```

- Dispatch with `dispatchThreads(MTLSize(width: count, …), threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, …))`. Non-uniform thread groups are supported on all current iOS GPUs.
- Swift and MSL struct layouts must match byte for byte. Use `SIMD` types, order fields from largest alignment to smallest, pad explicitly, and size with `MemoryLayout<T>.stride`.
- Point sprites are the cheapest primitive (`[[point_size]]`, `[[point_coord]]`). For rotation or large sprites switch to instanced quads.
- Additive blending (`.one`, `.one`) needs no sorting. Alpha blending of overlapping particles needs back-to-front order, which costs a sort.
- Overdraw is the limit, not vertex count. 20 000 small points are cheap; 2 000 large translucent ones can be slower. Keep sprites small or render them at half resolution.
- Damp with `exp(-k * dt)`, never `*= 0.98`.

## Fluid and physics simulations

- **Ping-pong:** two textures. Each step reads A and writes B, then they swap. This is the "previous frame" that stitchable shaders lack.
- **Resolution:** simulate at a half or a quarter of drawable size and upsample with linear filtering. Fluid looks nearly the same and costs 4 to 16 times less.
- **Formats:** `.rgba16Float` for velocity and density fields; 8-bit formats quantise small velocities to zero.
- **Fixed sub-steps:** integrate with a fixed step (for example 1/120 s), running as many steps as the frame's `dt` covers. Stability then does not depend on refresh rate.
- **Compute or render:** a compute kernel with `texture2d<float, access::read_write>` is the most direct. A full-screen triangle into a render target works as well and can be faster on tile-based GPUs for simple kernels.

## Multi-pass post-processing

Typical bloom: scene → bright-pass at half resolution → blur horizontally → blur vertically at quarter resolution → composite with the scene.

Apple GPUs are tile-based deferred renderers. What keeps passes cheap:

- **Load and store actions.** `loadAction = .clear` or `.dontCare`; use `.load` only when the previous contents are really needed. `storeAction = .dontCare` for anything not read later (depth, MSAA colour before resolve). Every unnecessary load or store is a full-texture memory copy.
- **Memoryless attachments.** Depth, stencil and MSAA textures used within one pass: `storageMode = .memoryless`. They then use no RAM at all.
- **Do not bounce between render targets.** Each switch flushes the tiles. Order the work so each target is rendered once.
- **Separable blur.** A 2D blur of radius r is two 1D passes of 2r+1 reads, not one pass of (2r+1)² reads. Blur at reduced resolution, and use linear filtering to take two texels per read.
- **`MTLTextureUsage`:** set only what is needed (`.renderTarget`, `.shaderRead`). GPU-only textures use `.private` storage.
- **`framebufferOnly = true`** on the `MTKView` unless you read the drawable back.

## Frame pacing and 120 Hz

- `view.preferredFramesPerSecond = 120` requests ProMotion. On iPhone it also needs `CADisableMinimumFrameDurationOnPhone = YES` in Info.plist. The view clamps to what the display supports.
- If the GPU cannot hold 120, **lock to 60**. A steady 60 looks better than a rate wandering between 70 and 110.
- Finer control: a `CAMetalLayer` driven by your own `CADisplayLink` with `preferredFrameRateRange`, presenting with `commandBuffer.present(drawable, afterMinimumDuration:)`.
- When Metal content must move in lockstep with UIKit or SwiftUI layout (resizing, a sheet dragging over it), set `presentsWithTransaction = true` and present inside the transaction (`commit()`, `waitUntilScheduled()`, `drawable.present()`). It adds latency; use it only during the resize.
- An opaque `MTKView` composites for free. `isOpaque = false` makes the system blend it over what is behind, every frame: use transparency only when content really shows through.

## Lifecycle, heat and memory

| Event | Response |
|---|---|
| View not visible, covered, or scene not active | `view.isPaused = true` |
| `dismantleUIView` | Pause, clear the delegate, release the renderer, cancel observers |
| `ProcessInfo.thermalStateDidChangeNotification` → `.serious` | Drop to 60 fps, or reduce resolution or particle count |
| → `.critical` | 30 fps or a static frame |
| Low Power Mode (`NSProcessInfoPowerStateDidChange`) | Display is capped at 60 Hz; reduce quality, pause ambient effects |
| Memory warning | Release caches and intermediate textures that can be rebuilt |

- **Heat is the real limit for sustained effects.** A scene that holds 120 fps for one minute can be throttled to 40 after ten. Test for at least ten minutes on a device, off the charger, and watch `thermalState`.
- **Drawable size.** By default the drawable matches the screen's native pixels: about 3.6 million on a large phone. For soft content (fluid, glow, particles) set `view.contentScaleFactor` to 2 or lower, or set `drawableSize` explicitly with `autoResizeDrawable = false`. This is the single biggest saving available.
- **Texture memory** is width × height × bytes per pixel × count. Four full-resolution `.rgba16Float` targets on a Pro Max are over 100 MB.

## Never

- **Never create pipeline states, textures or buffers inside `draw(in:)`.**
- **Never advance a simulation by a constant step per frame.** Use measured `dt` or fixed sub-steps.
- **Never leave an `MTKView` unpaused while it is off-screen.** It keeps rendering.
- **Never rely on `deinit` alone to stop rendering.** Pause and detach in `dismantleUIView`.
- **Never use `.load` / `.store` by default.** Choose each action deliberately.
- **Never render soft content at full 3× resolution "because it is available".**
- **Never ignore thermal state for an effect that runs longer than a few seconds.**
- **Never write CPU data into a buffer the GPU may still be reading** without a ring of buffers.
