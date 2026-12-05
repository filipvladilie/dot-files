# SwiftUI motion

Declarative animation, physics and gesture handoff in SwiftUI. Baseline is iOS 17; newer APIs are marked. Every snippet here type-checks against the iOS 27.1 SDK.

**Contents:** [Choosing the API](#choosing-the-api) · [Springs](#springs) · [Scoping an animation](#scoping-an-animation) · [PhaseAnimator](#phaseanimator) · [KeyframeAnimator](#keyframeanimator) · [matchedGeometryEffect and zoom](#matchedgeometryeffect-and-zoom-transitions) · [TimelineView](#timelineview) · [Gesture handoff and catching](#gesture-velocity-handoff-and-catching) · [Animating custom values](#animating-custom-values) · [Reduce Motion](#reduce-motion) · [Never](#never)

## Choosing the API

| Need | API | Min iOS |
|---|---|---|
| A state change animates | `withAnimation(_:)`, `.animation(_:value:)` | 13 |
| Run code when it finishes | `withAnimation(_:completionCriteria:_:completion:)` | 17 |
| A fixed sequence of discrete steps (pulse, pop) | `PhaseAnimator` / `.phaseAnimator` | 17 |
| Several properties on independent timelines | `KeyframeAnimator` / `.keyframeAnimator` | 17 |
| One element morphs between two layouts in the same hierarchy | `matchedGeometryEffect` | 14 |
| Thumbnail zooms into a pushed or presented screen | `.navigationTransition(.zoom(sourceID:in:))` + `.matchedTransitionSource` | 18 |
| Something redraws every frame from the clock | `TimelineView(.animation)` (+ `Canvas`) | 15 |
| Finger drives a value, then a spring takes over | `DragGesture` + `.interpolatingSpring(…initialVelocity:)` | 17 for `velocity` |
| Effect tied to scroll position | `.scrollTransition`, `.visualEffect` | 17 |
| Text or symbol changes | `.contentTransition(.numericText())`, `.symbolEffect` | 16 / 17 |
| System glass material | `.glassEffect`, `GlassEffectContainer` | 26 |

## Springs

```swift
withAnimation(.spring(duration: 0.4, bounce: 0.15)) { isOpen.toggle() }   // preset "standard"
withAnimation(.snappy) { … }    // duration 0.5, bounce 0.15
withAnimation(.smooth) { … }    // duration 0.5, bounce 0
withAnimation(.bouncy) { … }    // duration 0.5, bounce 0.3
```

Two spring families behave differently when a new animation arrives mid-flight:

| Family | On retarget | Use for |
|---|---|---|
| `.spring`, `.snappy`, `.smooth`, `.bouncy`, `.interactiveSpring` | The new spring **replaces** the old one and inherits its velocity | State-driven animation. Interruption-safe with no extra work. |
| `.interpolatingSpring(…)` | Springs **add**: each runs to completion and their effects sum | The settle after a gesture, because it is the family that accepts `initialVelocity` |

`Spring` is also a value type you can inspect or step yourself:

```swift
let spring = Spring(duration: 0.4, bounce: 0.2)
spring.stiffness; spring.damping; spring.settlingDuration        // physical parameters
spring.value(target: 1.0, initialVelocity: 0.0, time: 0.1)       // evaluate at a time
spring.update(value: &value, velocity: &velocity, target: 1.0, deltaTime: dt)   // step it
```

Cross-platform values: `animation-core` → `references/spring-presets.md`.

## Scoping an animation

```swift
// Animate only when `isOn` changes. Always pass `value:`.
Circle().scaleEffect(isOn ? 1.2 : 1).animation(.snappy, value: isOn)

// Animate only the modifiers inside the closure (iOS 17).
Circle().animation(.bouncy) { content in content.scaleEffect(isOn ? 1.2 : 1) }

// Opt a subtree out of an animation that is happening around it.
Label().transaction { $0.animation = nil }

// Completion (iOS 17). Fires when the spring is perceptually done, not when it settles.
withAnimation(.spring(duration: 0.45, bounce: 0.2)) { expanded.toggle() } completion: { didFinish() }
```

- `withAnimation` animates everything that depends on the state it changes. `.animation(_:value:)` animates only the view it is attached to. Prefer the narrow one when a wide one causes unrelated views to animate.
- A state write with **no** animation (or `transaction.disablesAnimations = true`) removes the spring in flight on that property and jumps. That is how to stop an animation, and how tracking a finger works.
- When a parent animates and a child snaps to its final layout, add `.geometryGroup()` to the parent (iOS 17).

## PhaseAnimator

Steps through a list of discrete phases, animating between each. For a pop, a pulse, a multi-step attention cue.

```swift
enum Pulse: CaseIterable { case rest, up, settle }

Image(systemName: "heart.fill")
    .phaseAnimator(Pulse.allCases, trigger: likes) { view, phase in
        view.scaleEffect(phase == .up ? 1.3 : 1)
    } animation: { phase in
        switch phase {
        case .rest: .smooth(duration: 0.2)
        case .up: .spring(duration: 0.25, bounce: 0.5)
        case .settle: .spring(duration: 0.4, bounce: 0.3)
        }
    }
```

- **With `trigger:`** it runs through the phases once per change and returns to the first.
- **Without `trigger:`** it loops forever. That is a continuous animation: it must be removed when off-screen and under Reduce Motion.

## KeyframeAnimator

Several properties, each on its own track, on one fixed timeline.

```swift
struct Wobble { var scale = 1.0; var angle = Angle.zero; var lift = 0.0 }

Image(systemName: "bell.fill")
    .keyframeAnimator(initialValue: Wobble(), trigger: taps) { view, value in
        view.scaleEffect(value.scale).rotationEffect(value.angle).offset(y: value.lift)
    } keyframes: { _ in
        KeyframeTrack(\.scale) {
            SpringKeyframe(1.2, duration: 0.15, spring: .snappy)
            SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
        }
        KeyframeTrack(\.lift) {
            CubicKeyframe(-18, duration: 0.18)
            SpringKeyframe(0, duration: 0.4, spring: .bouncy)
        }
        KeyframeTrack(\.angle) {
            LinearKeyframe(.degrees(8), duration: 0.08)
            LinearKeyframe(.degrees(-8), duration: 0.16)
            SpringKeyframe(.zero, duration: 0.3)
        }
    }
```

- The content closure runs **every frame**. Keep it to cheap modifiers on one view (transform, opacity, a shader argument). Never put layout-affecting modifiers or a large subtree in it.
- It is a timeline, not physics. It does not take a velocity and does not follow a finger. Do not use it for gesture-driven motion.
- The `keyframes` closure receives the current value, so a re-trigger mid-run can start its tracks from where the animation is.
- It is also a clean way to produce an elapsed-time value for a one-shot shader: a single track from `0` to `duration` (see `templates/ShaderEffects.swift`).

## matchedGeometryEffect and zoom transitions

```swift
@Namespace private var ns

if expanded {
    RoundedRectangle(cornerRadius: 24).matchedGeometryEffect(id: "card", in: ns).frame(height: 300)
} else {
    RoundedRectangle(cornerRadius: 12).matchedGeometryEffect(id: "card", in: ns).frame(width: 80, height: 80)
}
// …
withAnimation(.spring(duration: 0.45, bounce: 0.2)) { expanded.toggle() }
```

Rules:

- Both views live in the **same view hierarchy** and use the same `Namespace` and `id`.
- Only one view per `id` is the source at a time: use `if/else`, so one is inserted as the other is removed. Two visible sources give undefined results.
- The state change must be inside `withAnimation` (or covered by `.animation(_:value:)`).
- Attach the modifier at the same level in both states, on the view whose frame should match.
- It matches geometry only. Corner radius, colour and content must be animated or cross-faded by you.
- If an ancestor clips (a `ScrollView`, `.clipped()`), the travelling view is cut off: raise it with `.zIndex` or move the effect above the clipping container.

It does **not** work across navigation pushes, sheets or full-screen covers, which are separate hierarchies. For those use the zoom transition (iOS 18):

```swift
NavigationLink {
    DetailView(item).navigationTransition(.zoom(sourceID: item.id, in: ns))
} label: {
    Thumbnail(item).matchedTransitionSource(id: item.id, in: ns)
}
```

The zoom transition is interruptible and gesture-driven by the system. On iOS 17 fall back to the default push.

## TimelineView

Redraws its content on a schedule. With `.animation` that is every frame.

```swift
TimelineView(.animation(minimumInterval: nil, paused: !isVisible)) { context in
    let t = context.date.timeIntervalSince(start)        // seconds since `start`
    Canvas { ctx, size in
        let x = size.width * (0.5 + 0.4 * sin(t))
        ctx.fill(Path(ellipseIn: CGRect(x: x - 10, y: size.height / 2 - 10, width: 20, height: 20)),
                 with: .color(.blue))
    }
}
```

- The content closure re-runs **every frame**. Put only the animated thing inside: a `Canvas`, or one view with a shader. Static siblings go outside.
- `paused:` must become `true` when the view is not visible, the scene is inactive, or Reduce Motion is on.
- `minimumInterval:` caps the rate. Use `1.0 / 30` for slow ambient motion.
- Compute time as `context.date.timeIntervalSince(start)`. Do not accumulate it in `@State` (writing state from the closure invalidates the view again).
- `Canvas` is immediate-mode drawing and handles a few hundred primitives per frame comfortably. Resolve images, symbols and text once outside the hot loop. Beyond that scale, move to Metal.
- `Canvas` content is invisible to VoiceOver. Add `.accessibilityLabel` or an accessibility representation.

## Gesture velocity handoff and catching

Complete, compiled implementation: `templates/InterruptibleDrag.swift`. The three ideas in it:

**1. Read the on-screen value.** `@State` holds the animation's destination. During a spring the value on screen is somewhere in between, and SwiftUI does not expose it. An `Animatable` modifier receives it every frame:

```swift
final class PresentationValue: @unchecked Sendable { var value: CGFloat = 0 }

struct TrackedOffsetY: ViewModifier, Animatable {
    var y: CGFloat
    let presentation: PresentationValue
    nonisolated var animatableData: CGFloat { get { y } set { y = newValue } }
    func body(content: Content) -> some View {
        presentation.value = y          // called each frame with the in-flight value
        return content.offset(y: y)
    }
}
```

**2. Catch.** On the first `onChanged` of a touch, take `presentation.value` as the drag origin and write the state **without animation**. That removes the running spring, so the element stops under the finger. (Measured: a spring from 0 to 300 interrupted at 157 stays at 157 after a non-animated write.)

```swift
let base = dragBase ?? presentation.value
dragBase = base
var transaction = Transaction()
transaction.disablesAnimations = true
withTransaction(transaction) { offsetY = base + value.translation.height }
```

**3. Hand off.** On release, pick the target from `predictedEndTranslation`, convert velocity to SwiftUI's relative unit, and start an interpolating spring:

```swift
let distance = target - offsetY
let relativeVelocity = abs(distance) > 1 ? value.velocity.height / distance : 0
withAnimation(.interpolatingSpring(duration: 0.4, bounce: 0.18, initialVelocity: relativeVelocity)) {
    offsetY = target
}
```

Details that matter:

- `DragGesture(minimumDistance: 0)` so the catch happens on touch-down, not after 10 pt of movement. Put it on a handle if the content has buttons or scrolls.
- `coordinateSpace: .global`. Local coordinates move with the view being dragged.
- `onEnded` is **not** called when the system cancels a gesture. Mirror the touch in `@GestureState` (it resets on both end and cancel) and settle from `.onChange` of it.
- Attach `.gesture` after the offset modifier so the touch area moves with the element.

- When rubber-banding, convert the caught on-screen position back to a raw position before using it as the drag origin (`rubberBandInverse` in the template). A card caught while it overshoots is outside the range, and banding that position a second time makes it jump.
- The caught value is the last frame SwiftUI rendered, so at high speed it can be a few points behind. That is the limit of this technique; a display-link-driven spring removes it at the cost of owning the physics.

If the element is only ever toggled by state (never dragged), none of this is needed: `.spring` retargets with velocity on its own.

### Tap and drag on the same element

A card that is dragged *and* reacts to taps (a ripple, a selection) needs both gestures to see the touch:

```swift
VStack { /* card content */ }
    .modifier(RippleEffect(origin: tapPoint, trigger: taps))
    .onTapGesture { location in tapPoint = location; taps += 1 }   // on the card: local space = shader space
    .modifier(TrackedOffsetY(y: offsetY, presentation: presentation))
    .simultaneousGesture(drag)                                     // not .gesture
```

- Use `.simultaneousGesture` for the drag. A child's gesture takes priority over a parent's plain `.gesture`, so the tap would otherwise get the touch first and the catch would not happen on touch-down.
- Put the tap on the view that carries the shader, **inside** the offset modifier. Its `location` is then already in the shader's coordinate space, wherever the card currently is.
- A `DragGesture(minimumDistance: 0)` also fires for a plain tap. Its release then settles the card to the snap point it is already at, which is harmless. If a tap must do nothing to the card, skip the settle when the translation is under a few points.
- Confirm on a device that a tap ripples under the finger and that touching a moving card stops it at once: gesture arbitration is the part most likely to differ from what the code suggests.

## Animating custom values

SwiftUI interpolates a value only if the type holding it is `Animatable`.

- **A custom `Shape`**: implement `animatableData` (use `AnimatablePair` for several values).
- **A shader argument or any modifier input**: wrap it in a `ViewModifier` that conforms to `Animatable`. SwiftUI then calls `body` each frame with the interpolated value (see `GlowShader` in `templates/ShaderEffects.swift`).
- In Swift 6 language mode mark the property `nonisolated var animatableData`, because `ViewModifier` is main-actor isolated and `Animatable` is not.
- With the iOS 26 SDK or later, the `@Animatable` macro synthesises `animatableData` from the stored properties; mark exclusions with `@AnimatableIgnored`. It is a compile-time macro and deploys back to iOS 13.

## Reduce Motion

```swift
@Environment(\.accessibilityReduceMotion) private var reduceMotion

.animation(reduceMotion ? nil : .snappy, value: isOn)                  // state change: no movement
withAnimation(.spring(duration: 0.4, bounce: reduceMotion ? 0 : 0.18)) { … }   // settle: no overshoot
.transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
```

Which substitution fits which motion: `animation-core` → `references/performance-accessibility.md`.

## Never

- **Never use `.animation(_:)` without `value:`.** It is deprecated and animates on every change, including ones you did not intend.
- **Never start a drag from the `@State` value while a spring is running.** That is the destination, not the position: the element slides out from under the finger.
- **Never rely on `onEnded` alone** to finish a gesture.
- **Never animate `.frame`, `.padding` or font size on a large subtree** when `scaleEffect` or `offset` would do. Those do not trigger layout.
- **Never put a large subtree inside a `TimelineView(.animation)`, `KeyframeAnimator` or `PhaseAnimator` content closure.**
- **Never change a view's `id` to restart an animation.** It destroys the view and its state.
- **Never use `GeometryReader` in a per-frame path to read size.** Use `.visualEffect { content, proxy in … }` or `.onGeometryChange`.
- **Never leave `repeatForever` or an untriggered `PhaseAnimator` running off-screen.**
