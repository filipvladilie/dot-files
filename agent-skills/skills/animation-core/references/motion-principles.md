# Motion principles

Platform-neutral rules for how things should move. Platform skills show the API; this file says what to ask the API for.

**Contents:** [Springs](#springs) · [Easing curves](#easing-curves) · [Interruption](#interruption) · [Gesture handoff](#gesture-handoff) · [Choreography](#choreography) · [Time](#time)

## Springs

A spring animates toward a target by simulating a mass on a damped spring. It has no fixed timeline, so it can start with any velocity and be retargeted at any moment. That is why it is the default for anything interactive.

### Parameters

| Symbol | Name | Effect |
|---|---|---|
| `m` | mass | Heavier = slower, more overshoot. Leave at 1 and tune the other two. |
| `k` | stiffness | Higher = faster. |
| `c` | damping | Higher = less oscillation. |
| `ζ` | damping ratio = `c / (2·√(k·m))` | `< 1` bounces, `= 1` fastest approach with no overshoot, `> 1` sluggish. |
| `v₀` | initial velocity | Speed the value already has when the spring starts. |

Two ways of writing the same spring:

- **Physical:** `mass`, `stiffness`, `damping`. Used by Core Animation, UIKit, Android `SpringForce`.
- **Perceptual:** `duration` and `bounce` (Apple), or `dampingRatio` and `stiffness` (Compose).

### Converting between them (mass = 1)

```
stiffness     k = (2π / duration)²
dampingRatio  ζ = 1 − bounce            (bounce ≥ 0)
damping       c = 2 · ζ · √k = 4π · ζ / duration

duration        = 2π / √k
bounce          = 1 − ζ
```

These match SwiftUI's `Spring(duration:bounce:)` exactly for `bounce ≥ 0` (checked against `.stiffness` / `.damping`). For **negative bounce** (overdamped) SwiftUI uses a different mapping: read `Spring(duration:bounce:).stiffness` and `.damping` instead of deriving them.

Ready-made values for both platforms: [spring-presets.md](spring-presets.md).

### `duration` is not when it stops

`duration` is the perceptual period, roughly when it *looks* finished. The spring keeps settling for about 1.5 to 2 times longer (0.4 s / 0.15 bounce settles at about 0.72 s). So:

- Never sequence a second animation with a timer equal to `duration`. Use the completion callback.
- Set a visibility threshold in the value's units (0.5 px for positions, 0.01 for 0–1 fractions) so the animation ends when it is visually done.

### Initial velocity units differ per API

Passing the wrong unit is the most common handoff bug: the animation lurches or crawls at the start.

| API | Unit |
|---|---|
| SwiftUI `.interpolatingSpring(…, initialVelocity:)` | **Relative:** (points/s) ÷ (distance left to the target) |
| UIKit `UISpringTimingParameters(dampingRatio:initialVelocity:)` | **Relative**, per axis (`CGVector`) |
| UIKit `UIView.animate(springDuration:bounce:initialSpringVelocity:…)` | **Relative** |
| SwiftUI `Spring.value(target:initialVelocity:time:)` | Absolute: value units per second |
| Compose `Animatable.animateTo(…, initialVelocity =)` | **Absolute:** value units per second (px/s for pixels) |
| Android `SpringAnimation.setStartVelocity` | Absolute: px/s for pixel properties |

Relative velocity = `gestureVelocity / (target − current)`. Guard the division when the distance is under about a point.

### Choosing damping

| Situation | Damping ratio (bounce) |
|---|---|
| Default for UI: sheets, cards, navigation | 0.8–1.0 (0–0.2) |
| Small, playful, user-triggered (like, toggle thumb) | 0.6–0.8 (0.2–0.4) |
| Large surfaces, destructive or serious actions | 1.0 (0) |
| Reduce Motion on | 1.0 (0), or no movement at all |

Bounce scales with size: 20 % overshoot on a 24 pt icon is charming, on a full-screen sheet it is 150 pt of wobble.

## Easing curves

Use a fixed-duration curve only when nothing can interrupt the animation and no gesture feeds it: fades, colour changes, one-shot entrances, progress.

| Motion | Curve | Cubic-bezier | Typical duration |
|---|---|---|---|
| Enters the screen | Decelerate (ease-out) | `0.05, 0.7, 0.1, 1` | 250–400 ms |
| Leaves the screen | Accelerate (ease-in) | `0.3, 0, 0.8, 0.15` | 150–250 ms |
| Moves while staying on screen | Standard (ease-in-out) | `0.2, 0, 0, 1` | 200–350 ms |
| Opacity, colour, continuous rotation, progress | Linear | `0, 0, 1, 1` | 100–200 ms for fades |

Rules of thumb:

- Small elements 100–200 ms, medium 250–400 ms, full-screen 350–500 ms. Under 100 ms reads as a jump; over 500 ms feels slow.
- Exits are about a third shorter than entrances.
- Never use linear for movement. Nothing physical starts and stops instantly.
- Never scale something in from 0. Start at 0.8–0.95 combined with a fade.

## Interruption

An animation is interruptible when a new input during it produces smooth motion toward the new goal.

1. **Input is never blocked.** No disabling touches "until the animation finishes".
2. **Start from what is on screen.** Every new animation begins at the current displayed value *and velocity*, not at the previous animation's start or end.
3. **Retarget, never queue.** The latest intent replaces the current one.
4. **Catch on touch-down.** If the user can drag it, touching it while it moves stops it under the finger.
5. **Cancelled is not ended.** A gesture the system cancels (call, alert, edge swipe, parent scroll taking over) must still settle the element.
6. **Completion may not mean finished.** A completion handler can fire for an animation that was replaced. Never put required state changes only there.

Each UI framework keeps two values for an animating property: the **model** value (where it is going, what your state holds) and the **presentation** value (where it is drawn right now). Rule 2 means reading the presentation value. Each platform skill shows how.

Test for it, every time:

- Trigger the animation, then trigger its reverse halfway through.
- Trigger it five times as fast as you can.
- Grab a moving draggable element and reverse direction.

A jump, a restart from the beginning, or a pause before moving is a failure.

## Gesture handoff

The moment a finger lifts, the element must keep the finger's velocity.

**While the finger is down:** the value follows the finger 1:1, with no animation and no smoothing.

**Past a limit:** resist instead of stopping dead. iOS-style rubber band, where `x` is the distance past the limit and `d` is the size of the dragged thing:

```
offset = (1 − 1 / (x · 0.55 / d + 1)) · d
```

A constant factor (follow at about a third of the finger's speed) is the simpler and common Android choice.

**On release:** decide the destination from where the gesture would *coast to*, not where the finger let go, so that a short fast flick counts:

```
projected = position + (velocity / 1000) · r / (1 − r)      r = 0.998 (normal), 0.99 (fast)
```

With `r = 0.998` that is roughly `position + velocity × 0.5 s`. Both platforms provide it: `DragGesture.Value.predictedEndTranslation` on iOS, `decay.calculateTargetValue(value, velocity)` on Android. Then animate to the chosen destination with a spring whose initial velocity is the release velocity, in that API's unit.

**Free fling (no snap points):** use a decay animation. When it hits a bound, hand its remaining velocity to a spring so it bounces instead of stopping dead.

## Choreography

When several things move, the user should be able to follow one story.

- **One focal element.** The thing the user touched leads. Everything else supports it.
- **Stagger 20–50 ms per item** and cap the total at about 300 ms (cap the index at 6 or so). Uncapped stagger makes long lists feel slow.
- **Out before in.** Leaving content fades out quickly (about 90 ms), then entering content comes in.
- **Related things share a spring.** Elements that belong together use the same parameters and start together.
- **Overlap rather than sequence.** Start the next motion before the previous one settles.
- **At most two or three distinct motions at once.** More reads as noise.
- **Derive, do not duplicate.** Secondary effects (dim, scale, corner radius) are computed from one progress value, not animated separately. They then stay in sync through interruption for free.

## Time

Animation code runs at whatever rate the display chooses: 60, 90, 120 Hz, or less when throttled.

- Advance by measured elapsed time, never by frame count. Use the frame timestamp the platform gives you.
- Clamp the step (for example to 1/30 s). After a stall, an unclamped step makes simulations explode.
- Per-frame multipliers are frame-rate dependent. `velocity *= 0.98` damps twice as fast at 120 Hz. Write `velocity *= exp(−k · dt)`. The same goes for smoothing: `x += (target − x) · (1 − exp(−k · dt))`, not `x += (target − x) · 0.1`.
- Keep time values small. Seconds since the effect started fit a 32-bit float with sub-millisecond precision for hours; a wall-clock timestamp does not.
