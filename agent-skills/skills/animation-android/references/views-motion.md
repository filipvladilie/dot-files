# Android View-system motion

For existing View codebases and for View content hosted in Compose (`AndroidView`). New UI should use Compose (`compose-motion.md`); this file covers doing it properly when it must be Views.

The `androidx.dynamicanimation` snippets here are written from the library's stable API and were not compiled in this skill's test setup. Build before relying on them.

## Choosing the API

| Need | API |
|---|---|
| Animate standard view properties | `view.animate()` (`ViewPropertyAnimator`) |
| Animate any property or a custom value | `ObjectAnimator`, `ValueAnimator` |
| Physics: spring or fling with velocity | `androidx.dynamicanimation`: `SpringAnimation`, `FlingAnimation` |
| Layout change animates automatically | `TransitionManager.beginDelayedTransition(root)` |
| Complex constraint choreography | `MotionLayout` (maintained, not evolving; prefer Compose for new work) |
| Your own per-frame code | `Choreographer.postFrameCallback`, or `postInvalidateOnAnimation()` from `onDraw` |

## Property animation

```kotlin
view.animate()
    .translationY(0f)
    .alpha(1f)
    .setDuration(250)
    .setInterpolator(PathInterpolator(0.2f, 0f, 0f, 1f))
    .withLayer()            // hardware layer for the duration: cheap alpha on complex views
    .start()
```

- `ViewPropertyAnimator` starts from the property's current value and replaces a running animation of the same property. It is interruption-safe for free, but being duration-based it carries no velocity.
- Animate `translationX/Y`, `scaleX/Y`, `rotation`, `alpha`. These are render-node properties: no measure, no layout, no redraw of the view's content.
- Platform Animators honour the animator duration scale automatically.

## Physics

```kotlin
// One SpringAnimation per view and property, kept and reused.
val spring = SpringAnimation(card, DynamicAnimation.TRANSLATION_Y).apply {
    spring = SpringForce()
        .setDampingRatio(0.82f)       // preset "settle"
        .setStiffness(247f)
}

// On release: hand over the fling velocity (px/s) and go.
spring.setStartVelocity(velocityY)
spring.animateToFinalPosition(targetY)      // retargets a running animation, keeping its velocity

// On touch-down: catch.
spring.cancel()                             // stops where it is
```

```kotlin
FlingAnimation(view, DynamicAnimation.TRANSLATION_X)
    .setStartVelocity(velocityX)
    .setMinValue(minX).setMaxValue(maxX)
    .setFriction(1.1f)
    .addEndListener { _, canceled, value, velocity ->
        // At a bound, hand the remaining velocity to a spring instead of stopping dead.
        if (!canceled && (value <= minX || value >= maxX)) {
            edgeSpring.setStartVelocity(velocity)
            edgeSpring.animateToFinalPosition(value)
        }
    }
    .start()
```

Velocity from touch events:

```kotlin
private var tracker: VelocityTracker? = null

override fun onTouchEvent(event: MotionEvent): Boolean {
    when (event.actionMasked) {
        MotionEvent.ACTION_DOWN -> { spring.cancel(); tracker = VelocityTracker.obtain() }
        MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
            tracker?.computeCurrentVelocity(1000)             // 1000 = pixels per second
            val v = if (event.actionMasked == MotionEvent.ACTION_UP) tracker?.yVelocity ?: 0f else 0f
            tracker?.recycle(); tracker = null
            settle(v)                                         // CANCEL settles too, with no velocity
        }
    }
    // The view moves with the finger, so its local coordinates barely change.
    // Feed the tracker screen coordinates.
    val copy = MotionEvent.obtain(event)
    copy.setLocation(event.rawX, event.rawY)
    tracker?.addMovement(copy)
    copy.recycle()
    return true
}
```

## Rules

- **Never animate `layoutParams` (width, height, margins) per frame.** Each change is a `requestLayout()` for the hierarchy. Animate translation and scale; apply the layout change once at the end.
- **Fading a complex view:** `withLayer()` or `setLayerType(LAYER_TYPE_HARDWARE, null)` for the duration, then back to `LAYER_TYPE_NONE`. A view whose children never overlap can instead override `hasOverlappingRendering()` to return `false` and skip the offscreen buffer.
- **Cancel in `onDetachedFromWindow`.** Animators and springs hold their view.
- **Physics animations and Reduce Motion:** check `ValueAnimator.areAnimatorsEnabled()` (API 26+) and jump to the end position when it is false.
- **`ACTION_CANCEL` is a real ending.** A parent intercepting the gesture sends it. Settle the view.
- **Custom drawing per frame:** call `postInvalidateOnAnimation()`, not `invalidate()` from a `Handler` or timer, and allocate nothing in `onDraw`.
- **Shaders in Views:** `view.setRenderEffect(RenderEffect.createRuntimeShaderEffect(shader, "content"))` (API 33; plain blur effects from API 31), or `paint.shader = runtimeShader` in `onDraw`. Same gating and caching rules as in `agsl-shaders.md`.
