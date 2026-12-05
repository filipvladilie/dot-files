# Spring and physics presets

The same springs written for every API, so a design feels identical on both platforms. Conversion formulas are in [motion-principles.md](motion-principles.md#converting-between-them-mass--1). All rows assume mass = 1.

## Spring presets

| Preset | Use for | Apple `duration` / `bounce` | Compose `dampingRatio` / `stiffness` | Physical `stiffness` / `damping` | Settles in |
|---|---|---|---|---|---|
| `interactive` | Following or catching up to a finger | 0.15 / 0.14 | 0.86 / 1755 | 1755 / 72.1 | 0.29 s |
| `snappy` | Press states, toggles, small controls | 0.25 / 0 | 1.0 / 632 | 632 / 50.3 | 0.40 s |
| `standard` | Cards, sheets, most state changes | 0.40 / 0.15 | 0.85 / 247 | 247 / 26.7 | 0.72 s |
| `settle` | After a drag is released (pass the velocity) | 0.40 / 0.18 | 0.82 / 247 | 247 / 25.8 | 0.74 s |
| `gentle` | Full-screen and large surfaces | 0.55 / 0 | 1.0 / 131 | 131 / 22.9 | 0.90 s |
| `bouncy` | Small, playful emphasis | 0.50 / 0.30 | 0.70 / 158 | 158 / 17.6 | 1.04 s |

Under Reduce Motion, use the same preset with bounce 0 (damping ratio 1), or no movement.

Writing one preset in each API, here `standard`:

```swift
// SwiftUI
withAnimation(.spring(duration: 0.4, bounce: 0.15)) { … }
// UIKit (iOS 17+)
UIView.animate(springDuration: 0.4, bounce: 0.15) { … }
// Core Animation (iOS 17+)
CASpringAnimation(perceptualDuration: 0.4, bounce: 0.15)
// UIKit, physical form
UISpringTimingParameters(mass: 1, stiffness: 247, damping: 26.7, initialVelocity: .zero)
```

```kotlin
// Compose. For pixel values add visibilityThreshold = 0.5f
spring<Float>(dampingRatio = 0.85f, stiffness = 247f)
// Views (androidx.dynamicanimation)
SpringForce(finalPosition).setDampingRatio(0.85f).setStiffness(247f)
```

## Built-in presets and their equivalents

| Built-in | Equals | On the other platform |
|---|---|---|
| SwiftUI `.smooth` / `.spring` | duration 0.5, bounce 0 | Compose `spring(1f, 158f)` |
| SwiftUI `.snappy` | duration 0.5, bounce 0.15 | Compose `spring(0.85f, 158f)` |
| SwiftUI `.bouncy` | duration 0.5, bounce 0.3 | Compose `spring(0.7f, 158f)` |
| SwiftUI `.interactiveSpring` | response 0.15, damping fraction 0.86 | Compose `spring(0.86f, 1755f)` |
| Compose `spring()` default | damping ratio 1, stiffness 1500 | Apple duration 0.16, bounce 0 |
| Compose `Spring.StiffnessMediumLow` (400) | — | Apple duration 0.31 |
| Compose `Spring.StiffnessLow` (200) | — | Apple duration 0.44 |
| Compose `Spring.StiffnessVeryLow` (50) | — | Apple duration 0.89 |
| Compose `Spring.DampingRatioLowBouncy` (0.75) / `MediumBouncy` (0.5) / `HighBouncy` (0.2) | — | Apple bounce 0.25 / 0.5 / 0.8 |

The defaults differ a lot: an unparameterised Compose `spring()` is about three times faster than an unparameterised SwiftUI `.spring`. Always pass explicit values when matching platforms.

## Gesture constants

| Constant | Value | Notes |
|---|---|---|
| Rubber-band coefficient (iOS) | 0.55 | `(1 − 1/(x·0.55/d + 1))·d` |
| Overscroll resistance (Android, simple) | 0.33 × finger delta | Constant factor past the limit |
| Deceleration rate, normal | 0.998 per ms | Projection ≈ velocity × 0.5 s |
| Deceleration rate, fast | 0.99 per ms | Projection ≈ velocity × 0.1 s |
| Dismiss when | projected position past 50 % of travel | Using the projection means a flick needs no separate velocity threshold |
| Paging | project, round to the nearest page, clamp to ±1 page | Stops one flick from skipping several pages |

## Micro-interaction values

| Interaction | Values |
|---|---|
| Press down | scale 0.96–0.98, `snappy`, starts on touch-down |
| Release | back to 1.0 with duration 0.3, bounce 0.3 |
| Toggle thumb | `standard`; colour cross-fades linearly over 150–200 ms |
| Emphasis pop (like, success) | scale 1 → 1.3 → 1 over about 0.6 s, `bouncy` on the way back |
| Error shake | ±8 pt, three decaying oscillations, about 400 ms |
| List stagger | 30–40 ms per item, index capped at 6 |
| Skeleton shimmer | one sweep every 1.2–1.5 s, linear, shared across the whole screen |
| Spinner | appears only after a 200–300 ms delay |
