# UI animation patterns

Recipes for the motion most apps need. Each says what moves, with which spec, and what goes wrong. Numbers come from [spring-presets.md](spring-presets.md); API names are in the platform skills.

**Contents:** [Micro-interactions](#micro-interactions) · [State transitions](#state-transitions) · [Shared element](#shared-element--hero-transitions) · [Gesture-driven](#gesture-driven-animation) · [Loading states](#loading-and-skeleton-states)

## Micro-interactions

Small, fast feedback that confirms an input. Budget: first visible response within 100 ms of the touch.

| Pattern | Recipe | Pitfalls |
|---|---|---|
| Press | Scale to 0.96–0.98 and dim slightly on **touch-down** with `snappy`. Spring back with a little bounce on release. | Responding on tap-up feels laggy. Scaling a large container looks like the screen breathing: scale the control only. |
| Toggle | Thumb moves with `standard`. Track colour cross-fades linearly, 150–200 ms. | Easing the colour with a bouncy spring makes it flash past the target. |
| Emphasis (like, add to cart, success) | Scale 1 → 1.3 → 1 as phases or keyframes. Fire the haptic at the peak. | Looping it. One play per event. |
| Error | Horizontal shake: ±8 pt, three decaying oscillations, about 400 ms, plus a colour change. | Shake alone is invisible under Reduce Motion: the colour and message carry it there. |
| Value change | Roll or cross-fade the digits that changed. | Animating layout width as digits change: reserve the width or use tabular figures. |
| Selection moving between items | One indicator slides between positions with `standard`. | Fading one indicator out and another in loses the connection. |

Pair motion with haptics at the same instant. Never rely on motion alone to signal success or failure.

## State transitions

Content appearing, disappearing or swapping in place.

| Transition | Recipe |
|---|---|
| Enter | Fade in plus a small move (8–24 pt) or scale from 0.9–0.96. Decelerate curve or a spring without bounce. |
| Exit | Fade out, a third shorter than the entrance, accelerate curve. Usually no movement. |
| Swap unrelated content | Fade through: old out in about 90 ms, new in over about 210 ms. Not a simultaneous cross-fade, which looks muddy. |
| Swap sibling content (tabs, steps) | Shared axis: both slide the same direction, about 30 pt, with a fade. Direction encodes order. |
| Container changes size | Animate the container's bounds with a spring and cross-fade its contents. |
| List insert / remove / reorder | The framework's item-placement animation, with **stable keys**. |

Pitfalls:

- Animating size relayouts everything inside on every frame. For anything heavier than a few views, animate a transform on a fixed-size layer and swap to the real layout at the end, or use the framework's bounds-matching API (shared bounds, matched geometry).
- A view that changes identity (new key or id) is destroyed and recreated: its animation restarts and its state is lost. Keep identity stable across the transition.
- Entrance animations on every scroll-in make scrolling exhausting. Play once per appearance of the screen, not per appearance of the cell.

## Shared element / hero transitions

One element visibly travels from one layout to another (thumbnail to detail, pill to sheet).

Requirements for it to read as one object:

1. **Same visual at both ends:** same image and crop. If the content differs, treat it as a container transform: bounds morph while the two contents cross-fade.
2. **Corner radius, shadow and clip animate with the bounds.**
3. **It draws above everything else while travelling,** so siblings and scroll containers do not clip it.
4. **Text does not morph.** Cross-fade text, or scale it as a snapshot. Re-wrapping text every frame is janky and ugly.
5. **Interruptible both ways:** tapping back mid-transition reverses from the current position. With back gestures it follows the finger.
6. **Unique, matching keys** on both sides. A duplicated key makes the element jump or vanish.
7. **Reduce Motion:** cross-fade between the two screens instead.

Spec: `standard` or `gentle`. Everything not shared fades: out quickly on the source side, in late on the destination side.

## Gesture-driven animation

The universal recipe, valid for sheets, cards, carousels, swipe actions, pull-to-refresh and drag-to-reorder:

1. **Track 1:1.** While the finger is down the value equals finger movement. No animation, no smoothing, no lag.
2. **Resist past limits** (rubber band), never hard-stop.
3. **On release, project** where the gesture would coast to.
4. **Choose the destination from the projection** (nearest snap point, dismiss or stay, which page).
5. **Spring there, carrying the release velocity.**
6. **Catch on touch-down** when it is touched mid-flight.
7. **Settle on cancel** to the nearest valid position.

Formulas and unit rules: [motion-principles.md](motion-principles.md#gesture-handoff).

| Variant | Specifics |
|---|---|
| Sheet / card with detents | Snap points are the detents. Destination = detent nearest the projected position. |
| Swipe to dismiss | Dismiss if the projected position passes about half the travel. On dismiss, continue in the direction of travel and fade. |
| Swipe actions in a row | Rubber-band past the full reveal. Full-swipe commit fires a haptic as the threshold is crossed, in both directions. |
| Carousel / pager | Project, round to a page, clamp to one page per flick. |
| Free fling | Decay animation. At a bound, hand the remaining velocity to a spring. |
| Pull to refresh | Rubber-band the pull. Haptic at the trigger threshold. Hold the indicator in place while loading. |
| Drag to reorder | Lift: scale 1.03–1.05 plus a shadow. Neighbours move aside with `standard`. Drop springs to the slot. |
| Progress-linked chrome (collapsing header, scrim) | Derive every secondary property from the one scroll or drag value, in the draw phase. No separate animations. |

Pitfalls:

- Measuring velocity from positions local to the moving element gives roughly zero, because the element moves with the finger. Use coordinates that do not move with it, or accumulate deltas.
- Nested scrolling: decide which one moves first (usually the inner scroll until it reaches its edge), and hand the leftover velocity across.
- A minimum drag distance makes sense to disambiguate taps, but not while the element is already moving: then touch-down must catch immediately.
- A hard flick makes the settle spring overshoot further than the bounce setting suggests, because overshoot grows with release velocity. A fixed strip of extra background under a bottom card will be outrun. Clamp the velocity handed to the spring, or bound the value and finish with a second animation, and test with the fastest flick you can make.
- Velocity measured while the element was moving at a fraction of the finger's speed (the rubber-band zone) must be scaled by the same fraction before it is handed off.
- A finger that rests before lifting has no velocity. Check that the tracker reports about zero after a pause, not the speed from before it.
- Programmatic changes (an `expand()` call, a state change from elsewhere) that arrive while a finger is down must wait for the release. Otherwise two writers fight over the same value.

## Loading and skeleton states

| Element | Recipe |
|---|---|
| Spinner | Show only after 200–300 ms. Once shown, keep it at least about 500 ms so it does not flash. |
| Skeleton | Grey shapes matching the final layout's sizes and positions, so nothing jumps when content arrives. |
| Shimmer | One linear highlight sweeping across the **whole screen** every 1.2–1.5 s: a single clock and a single gradient in screen space. Low contrast. |
| Content arrival | Cross-fade skeleton to content in 150–200 ms. Arrivals within the same frame window fade together; do not stagger by network order. |
| Determinate progress | Animate each change with a short ease. Never move backwards. |
| Indeterminate progress | A loop, so it follows the continuous-animation rules: stop when off-screen or in the background. |

Pitfalls:

- A separate shimmer animation per cell means dozens of out-of-phase animations and a recomposition or layout each. Drive all of them from one value.
- Implement the sweep as a gradient offset in a draw call or on a layer transform. A shimmer that triggers layout costs more than the real content.
- Reduce Motion: no sweep. Use static placeholders or a slow opacity pulse.
- A skeleton shown for under about 300 ms is worse than nothing. Apply the spinner delay to skeletons too.
