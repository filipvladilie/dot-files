# UIKit and Core Animation

For UIKit codebases, and for the cases where SwiftUI's declarative model is not enough: scrubbable or reversible transitions, custom view-controller transitions, direct layer control, a frame callback. Every snippet type-checks against the iOS 27.1 SDK.

**Contents:** [Choosing the API](#choosing-the-api) · [UIViewPropertyAnimator](#uiviewpropertyanimator) · [Model and presentation layers](#model-and-presentation-layers) · [Spring APIs](#spring-apis) · [CADisplayLink](#cadisplaylink) · [120 Hz on iPhone](#120-hz-on-iphone) · [Never](#never)

## Choosing the API

| Need | API |
|---|---|
| Simple animated property change | `UIView.animate(springDuration:bounce:…)` (iOS 17), or `UIView.animate(.spring(…)) { }` with a SwiftUI `Animation` (iOS 18) |
| Interruptible, pausable, scrubbable, reversible | `UIViewPropertyAnimator` |
| Finger-driven screen transition | `UIPercentDrivenInteractiveTransition` or an animator-based interactive transition |
| Layer property UIKit does not animate (path, stroke end, custom) | `CABasicAnimation` / `CASpringAnimation` / `CAKeyframeAnimation` |
| Your own per-frame code | `CADisplayLink` |

## UIViewPropertyAnimator

The UIKit tool for interruption. It can be stopped where it is, scrubbed, and continued with new timing.

```swift
func settle(to target: CGPoint, gestureVelocity: CGPoint) {
    // 1. Stop whatever is running and keep the view where it is ON SCREEN.
    let current = view.layer.presentation()?.position ?? view.center
    animator?.stopAnimation(true)            // true = no completion call, stay put
    view.center = current

    // 2. Velocity relative to the distance left: (points/s) / points.
    let dx = target.x - current.x, dy = target.y - current.y
    let relative = CGVector(dx: dx == 0 ? 0 : gestureVelocity.x / dx,
                            dy: dy == 0 ? 0 : gestureVelocity.y / dy)

    // 3. New spring from here, carrying that velocity.
    let timing = UISpringTimingParameters(dampingRatio: 0.82, initialVelocity: relative)
    let next = UIViewPropertyAnimator(duration: 0.45, timingParameters: timing)
    next.addAnimations { self.view.center = target }
    next.startAnimation()
    animator = next
}
```

Scrubbing a transition with a gesture, then finishing it:

```swift
animator?.pauseAnimation()
animator?.fractionComplete = progress                    // 0…1, driven by the pan
// on release:
animator?.isReversed = shouldCancel
animator?.continueAnimation(withTimingParameters: UISpringTimingParameters(dampingRatio: 1),
                            durationFactor: 0)
```

- With `UISpringTimingParameters(dampingRatio:initialVelocity:)` the `duration` you pass is used. With the `mass:stiffness:damping:` initialiser the duration is computed from the physics and yours is ignored.
- `isInterruptible` and `isUserInteractionEnabled` are both true by default, so animating views keep receiving touches. Do not turn them off for interactive UI.
- An animator that is stopped with `stopAnimation(false)` must be finished with `finishAnimation(at:)` before it is released.

## Model and presentation layers

Every `CALayer` has two trees. `layer.position` is the **model**: the final value, set immediately when an animation starts. `layer.presentation()?.position` is what is on screen this frame.

- To start from where something visibly is, read `presentation()`.
- Hit-testing uses the model layer. A view animating across the screen receives touches at its **destination**. To touch a moving view, hit-test against `presentation()` yourself.
- When adding an explicit `CAAnimation`, set the model value to the end value first, then add the animation with `fromValue` taken from the presentation layer. Otherwise the layer snaps back when the animation is removed.

```swift
let spring = CASpringAnimation(perceptualDuration: 0.4, bounce: 0.2)     // iOS 17
spring.keyPath = "position.y"
spring.fromValue = layer.presentation()?.position.y ?? layer.position.y
spring.toValue = target
spring.duration = spring.settlingDuration        // otherwise it is cut off at the default 0.25 s
layer.position.y = target                        // model value first
layer.add(spring, forKey: "settle")              // same key replaces the previous animation
```

Changing a standalone layer's property animates implicitly over 0.25 s. To change it instantly (tracking a finger, for example), wrap it:

```swift
CATransaction.begin()
CATransaction.setDisableActions(true)
layer.position = fingerLocation
CATransaction.commit()
```

## Spring APIs

| API | Parameters | Initial velocity |
|---|---|---|
| `UIView.animate(springDuration:bounce:initialSpringVelocity:delay:options:animations:)` (iOS 17) | perceptual | relative |
| `UIView.animate(_ animation: Animation, changes:)` (iOS 18) | any SwiftUI `Animation` | through the animation |
| `UISpringTimingParameters(dampingRatio:initialVelocity:)` | damping ratio + animator duration | relative `CGVector` |
| `UISpringTimingParameters(mass:stiffness:damping:initialVelocity:)` | physical | relative `CGVector` |
| `CASpringAnimation(perceptualDuration:bounce:)` (iOS 17) | perceptual | `initialVelocity` property |
| `CASpringAnimation` + `mass`, `stiffness`, `damping` | physical | `initialVelocity` property |

With the block-based `UIView.animate`, always pass `[.allowUserInteraction, .beginFromCurrentState]` for anything the user can interrupt. Without the first, touches are blocked for the duration. Without the second, a second animation may start from the model value.

## CADisplayLink

A callback once per display refresh, for custom physics or drawing.

```swift
func start() {
    let link = CADisplayLink(target: self, selector: #selector(step(_:)))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
    link.add(to: .main, forMode: .common)       // .common keeps it firing during scrolling
    self.link = link
}

@objc private func step(_ link: CADisplayLink) {
    let dt = link.targetTimestamp - link.timestamp     // real interval; varies with refresh rate
    advance(by: min(dt, 1.0 / 30))
}

func stop() {
    link?.invalidate()                          // the ONLY way to release it
    link = nil
}
```

- A display link **retains its target**. If the target also holds the link, neither is freed until `invalidate()` is called. `deinit` will never run to do it for you: invalidate from `viewWillDisappear`, `didMoveToWindow` (when the window becomes nil), or an explicit stop.
- Pause it (`isPaused = true`) whenever nothing is moving. A display link that fires with nothing to do still costs power and can hold the display at a high rate.
- Use `targetTimestamp` (when the frame will be shown) for animation time, not `timestamp`.

## 120 Hz on iPhone

- Standard UIKit and SwiftUI animations use ProMotion rates automatically.
- On **iPhone**, `CADisplayLink`, `CAAnimation` and `MTKView` are limited to 60 Hz unless Info.plist contains `CADisableMinimumFrameDurationOnPhone = YES`. iPad Pro does not need the key.
- Request a rate with `preferredFrameRateRange` on the display link or the `CAAnimation`. Suggested: `CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)` for fast, finger-driven motion; leave `.default` for everything else.
- Low Power Mode caps the display at 60 Hz regardless. Never assume the rate; measure `dt`.

## Never

- **Never read `view.frame` or `layer.position` to find where an animating view is.** Those are the destination. Read `layer.presentation()`.
- **Never call `UIView.animate` without `.allowUserInteraction` and `.beginFromCurrentState`** for interruptible UI.
- **Never keep a `CADisplayLink` without a guaranteed `invalidate()` path.**
- **Never animate a shadow without setting `layer.shadowPath`.** Without it the shadow is recomputed from the layer's alpha every frame, offscreen.
- **Never animate constraints with `layoutIfNeeded()` in a hot path for large hierarchies.** Animate `transform` and commit the layout change at the end.
- **Never set `shouldRasterize` on a layer whose content changes every frame.** The cache is rebuilt each frame, which is slower than no cache.
- **Never use `Timer` to drive animation.** It is not synchronised with the display.
