# Jetpack Compose motion

Declarative animation, physics and gesture handoff in Compose. Every snippet here compiles against Compose 1.12.1 with Kotlin 2.4; version-sensitive APIs are marked.

**Contents:** [Choosing the API](#choosing-the-api) · [Deferred reads](#deferred-reads-the-rule-that-matters-most) · [Specs](#animation-specs) · [Animatable](#animatable) · [updateTransition](#updatetransition) · [Gestures and velocity](#gestures-and-velocity) · [SharedTransitionLayout](#sharedtransitionlayout) · [graphicsLayer and clipping](#graphicslayer-clipping-and-layeroutsets) · [Lists and visibility](#lists-and-visibility) · [Duration scale](#animator-duration-scale) · [Never](#never)

## Choosing the API

| Need | API |
|---|---|
| One value follows a state | `animateFloatAsState`, `animateDpAsState`, `animateColorAsState`, … |
| Several values change together on one state | `updateTransition` |
| A transition that can be scrubbed (predictive back, drag progress) | `SeekableTransitionState` + `rememberTransition` |
| Content appears, disappears or swaps | `AnimatedVisibility`, `AnimatedContent`, `Crossfade` |
| A value driven by code or a gesture, with velocity and interruption | `Animatable` |
| An element travels between two layouts or screens | `SharedTransitionLayout` |
| A loop | `rememberInfiniteTransition` |
| Items in a lazy list move, appear, disappear | `Modifier.animateItem()` |
| Raw per-frame callback (shader time, custom simulation) | `withFrameNanos` in a `LaunchedEffect` |

## Deferred reads: the rule that matters most

Compose works in three phases: **composition** (run composables), **layout** (measure and place), **drawing**. A state read re-runs the phase it was read in, and everything after it. Reading an animated value in composition recomposes that composable on every frame.

```kotlin
// BAD: both values are read in composition. The composable recomposes at 120 Hz.
val alpha by animateFloatAsState(if (selected) 1f else 0.4f, label = "alpha")
Box(Modifier.alpha(alpha).offset(y = scroll.value.dp).background(tint.value))

// GOOD: the same values, read inside lambdas that run in the layer and draw phases.
val alpha by animateFloatAsState(if (selected) 1f else 0.4f, label = "alpha")
val tint by animateColorAsState(if (selected) Color.Red else Color.Gray, label = "tint")
Box(
    Modifier
        .graphicsLayer { this.alpha = alpha; translationY = scrollOffset() }   // layer phase
        .drawBehind { drawRect(tint) }                                         // draw phase
)
```

`val x by …` only delegates. The read happens wherever `x` is *used*, so using it inside the lambda is what defers it.

| Instead of (composition read) | Use (deferred read) | Re-runs |
|---|---|---|
| `Modifier.alpha(a)`, `.scale(s)`, `.rotate(r)` | `Modifier.graphicsLayer { alpha = a; scaleX = s; rotationZ = r }` | Layer properties only |
| `Modifier.offset(x.dp, y.dp)` | `Modifier.graphicsLayer { translationY = y }` or `Modifier.offset { IntOffset(x, y) }` | Layer only / placement only |
| `Modifier.background(color)` | `Modifier.drawBehind { drawRect(color) }` | Draw only |
| `Modifier.size(animated)`, `.padding(animated)` | Scale with `graphicsLayer`; if layout must change, `Modifier.layout { }` | Layout of that node |
| Child parameter `progress: Float` | `progress: () -> Float` | Wherever the child calls it |

Pass lambdas (or `State<T>`) down through composables, never the unwrapped per-frame value.

## Animation specs

```kotlin
spring<Float>(dampingRatio = 0.85f, stiffness = 247f, visibilityThreshold = 0.5f)  // physics; default choice
tween<Float>(durationMillis = 200, easing = LinearEasing)                          // fades, colour
keyframes<Float> { durationMillis = 400; 1.2f at 120; 1f at 400 }                  // fixed timelines
snap<Float>()                                                                      // no animation
```

- `spring()` with no arguments is damping ratio 1, stiffness 1500: much faster than a default iOS spring. Pass explicit values. Presets: `animation-core` → `references/spring-presets.md`.
- **`visibilityThreshold`** decides when a spring counts as finished. The typed helpers (`animateDpAsState` and friends) set a sensible one. A raw `Animatable(0f)` holding pixels defaults to `0.01`: the animation keeps running, and keeps frames being produced, long after it looks done. For pixel values pass `0.5f`.
- Springs for anything interruptible; `tween` only for fades and colour.

## Animatable

A value holder that animates in a coroutine. It owns the current value **and velocity**, which makes interruption correct by construction.

```kotlin
val offsetY = remember { Animatable(0f) }

scope.launch { offsetY.animateTo(target, spring(0.82f, 247f, 0.5f), initialVelocity = v) }
scope.launch { offsetY.snapTo(fingerY) }      // jump, no animation: used while dragging
scope.launch { offsetY.stop() }               // freeze where it is
```

- `animateTo`, `snapTo`, `animateDecay` and `stop` are mutually exclusive. A new call **cancels the running one** and starts from the current value. `animateTo` also starts from the current velocity unless you pass another.
- `animate*AsState` is built on the same mechanism: retargeting mid-flight is smooth without extra work.
- Other types: `Animatable(Offset.Zero, Offset.VectorConverter)`, `Animatable(0.dp, Dp.VectorConverter)`, and `androidx.compose.animation.Animatable(Color.Red)` for colours.
- Read `.value` in a layer or draw lambda (see above). `isRunning` is state too: reading it in composition is fine, it changes twice per animation.
- Create it in `remember`. Start animations from `LaunchedEffect(key)` or event handlers, never directly in the composable body.

Fling with bounds, handing the leftover velocity to a spring:

```kotlin
x.updateBounds(lowerBound = 0f, upperBound = max)
val result = x.animateDecay(velocity, decay)             // decay = rememberSplineBasedDecay<Float>()
if (result.endReason == AnimationEndReason.BoundReached) {
    x.animateTo(x.value, spring(), initialVelocity = result.endState.velocity)
}
```

## updateTransition

Several properties animating in step from one state. Because they share a `Transition`, they stay in sync when interrupted or reversed.

```kotlin
val transition = updateTransition(state, label = "card")
val corner by transition.animateDp(label = "corner") { if (it == CardState.Expanded) 0.dp else 24.dp }
val lift by transition.animateFloat(
    label = "lift",
    transitionSpec = {
        if (CardState.Collapsed isTransitioningTo CardState.Expanded) spring(dampingRatio = 0.8f, stiffness = 380f)
        else spring(stiffness = Spring.StiffnessMedium)
    },
) { if (it == CardState.Expanded) 1f else 0f }

Box(Modifier.graphicsLayer {
    shadowElevation = lift * 24.dp.toPx()
    shape = RoundedCornerShape(corner)
    clip = true
})
```

- `label` on the transition and each property shows up in Android Studio's Animation Preview.
- `AnimatedVisibility` and `AnimatedContent` expose their `transition`: add properties to it rather than running separate animations beside it.

A transition that follows the predictive-back gesture, then finishes or cancels:

```kotlin
val seekable = remember { SeekableTransitionState(Screen.Detail) }
val transition = rememberTransition(seekable, label = "nav")

PredictiveBackHandler(enabled = inDetail) { progress ->
    try {
        progress.collect { event -> seekable.seekTo(event.progress, targetState = Screen.List) }
        seekable.animateTo(Screen.List)             // gesture committed
    } catch (e: CancellationException) {
        seekable.animateTo(Screen.Detail)           // gesture cancelled: animate back
    }
}
```

## Gestures and velocity

Complete, compiled implementation of a two-position card: `templates/InterruptibleDrag.kt`. The core of it:

```kotlin
Modifier
    .graphicsLayer { translationY = offsetY.value }          // 1. move first
    .draggable(                                              // 2. then listen
        state = rememberDraggableState { delta -> scope.launch { offsetY.snapTo(offsetY.value + delta) } },
        orientation = Orientation.Vertical,
        startDragImmediately = offsetY.isRunning,            // catch mid-flight, no touch slop
        onDragStarted = { offsetY.stop() },
        onDragStopped = { velocity ->
            val projected = decay.calculateTargetValue(offsetY.value, velocity)
            offsetY.animateTo(snapTargetFor(projected), spring(0.82f, 247f, 0.5f), initialVelocity = velocity)
        },
    )
```

**Modifier order matters.** With `graphicsLayer` before `draggable`, the touch area moves with the element. Reversed, the touch area stays at the original position while the element moves away from it.

**Accumulate the drag yourself.** The snippet above reads `offsetY.value` when each delta arrives, but the launched `snapTo` runs slightly later: two deltas arriving back to back would both start from the same value and one would be lost. The template keeps its own running position (set in `onDragStarted`, advanced by each delta) and snaps to that. It also applies overdrag resistance to that raw position and inverts it when catching, so a card caught while it overshoots does not jump.

**The velocity pitfall.** A pointer's `position` is relative to the element. If the element follows the finger, that position barely changes, so `VelocityTracker.addPosition(change.uptimeMillis, change.position)` reports roughly zero. Use one of:

- `draggable` / `anchoredDraggable`, which track velocity correctly for you.
- `tracker.addPointerInputChange(change)`, which accumulates deltas instead of reading absolute positions.
- A `pointerInput` placed on a parent that does not move.

Manual two-dimensional drag with a `VelocityTracker`, catching on touch-down:

```kotlin
val offset = remember { Animatable(Offset.Zero, Offset.VectorConverter) }

Modifier
    .graphicsLayer { translationX = offset.value.x; translationY = offset.value.y }
    .pointerInput(Unit) {
        val tracker = VelocityTracker()
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            scope.launch { offset.stop() }                       // catch
            tracker.resetTracking()
            tracker.addPointerInputChange(down)
            val lifted = drag(down.id) { change ->
                tracker.addPointerInputChange(change)
                scope.launch { offset.snapTo(offset.value + change.positionChange()) }
                change.consume()
            }
            // `drag` returns false when the gesture was cancelled: settle with no velocity.
            val v = if (lifted) tracker.calculateVelocity() else Velocity.Zero
            scope.launch {
                offset.animateTo(Offset.Zero, spring(dampingRatio = 0.7f, stiffness = 300f),
                    initialVelocity = Offset(v.x, v.y))
            }
        }
    }
```

- Compose velocities are absolute: pixels per second. Pass them straight to `initialVelocity`.
- `detectDragGestures` waits for touch slop before it reports anything, so it cannot catch a moving element on touch-down. Use `awaitFirstDown` as above when catching matters.
- For three or more snap points consider `AnchoredDraggableState` with `Modifier.anchoredDraggable`. Its API changed across foundation 1.6, 1.7 and 1.8: check the project's version before writing against it.
- A draggable sheet containing a scrolling list needs a `nestedScroll` connection to pass leftover scroll and fling between them.

## SharedTransitionLayout

```kotlin
@OptIn(ExperimentalSharedTransitionApi::class)       // required before animation 1.10
@Composable
fun SharedDemo(selected: Int?, onSelect: (Int?) -> Unit) {
    SharedTransitionLayout {
        AnimatedContent(targetState = selected, label = "detail") { id ->
            if (id == null) {
                Row {
                    repeat(3) { i ->
                        Box(
                            Modifier
                                .sharedElement(rememberSharedContentState(key = "thumb-$i"), this@AnimatedContent)
                                .size(64.dp)
                                .clickable { onSelect(i) }
                        )
                    }
                }
            } else {
                Box(
                    Modifier
                        .sharedElement(
                            rememberSharedContentState(key = "thumb-$id"),
                            this@AnimatedContent,
                            boundsTransform = { _, _ -> spring(dampingRatio = 0.9f, stiffness = 380f) },
                        )
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .clickable { onSelect(null) }
                )
            }
        }
    }
}
```

Rules:

- **`sharedElement`** when both ends show the same content (an image). **`sharedBounds`** when the content differs and only the container should morph: the contents cross-fade.
- The modifier goes **before** size modifiers in the chain.
- Keys must match on both sides and be unique on screen. Use a data class (`SharedKey(id, part)`) rather than strings once there is more than one shared element per item.
- The second argument is the enclosing `AnimatedVisibilityScope`: `this@AnimatedContent`, `this@AnimatedVisibility`, or the scope a Navigation `composable { }` provides.
- Pass the first two arguments **positionally**. The first parameter was renamed between releases (`state` to `sharedContentState`).
- Text: use `sharedBounds` and add `Modifier.skipToLookaheadSize()` so it does not re-wrap every frame.
- Things that must stay on top during the transition (bottom bar, FAB): `Modifier.renderInSharedTransitionScopeOverlay()`.
- Images loaded asynchronously must have their size known up front, or the element jumps when the image arrives.
- Versions: experimental from animation 1.7, stable from 1.10 (December 2025). With Navigation Compose it follows predictive back automatically.

## graphicsLayer, clipping and LayerOutsets

`Modifier.graphicsLayer { }` gives a composable its own render layer. Changing layer properties (`translationX/Y`, `scaleX/Y`, `rotationX/Y/Z`, `alpha`, `transformOrigin`, `cameraDistance`, `shadowElevation`, `shape`, `clip`, `renderEffect`) redraws nothing: the existing layer is re-composited.

**Implicit clipping.** A layer is rendered into an offscreen buffer when any of these hold: `alpha < 1`, `compositingStrategy = CompositingStrategy.Offscreen`, a `renderEffect`, a `colorFilter`, or a blend mode other than `SrcOver`. That buffer is the size of the composable. Anything drawn outside its bounds (a child's shadow, a glow, a child scaled up on press, a badge) is cut off for as long as the layer is offscreen. Typical report: "the shadow disappears while it fades in".

Three fixes:

```kotlin
// 1. LayerOutsets (ui 1.12+): enlarge the layer beyond the composable's bounds.
Box(Modifier.graphicsLayer(alpha = 0.5f, outsets = LayerOutsets(24.dp)))

// Same thing in the lambda form, for animated layers.
Box(Modifier.graphicsLayer {
    alpha = fade()
    outsets = LayerOutsets(vertical = 24.dp, horizontal = 8.dp)
})

// 2. ModulateAlpha: no offscreen buffer at all, so nothing to clip.
//    Only correct when the content does not overlap itself (overlaps show through).
Box(Modifier.graphicsLayer { alpha = fade(); compositingStrategy = CompositingStrategy.ModulateAlpha })
```

3. Before ui 1.12: put padding *inside* the layered composable so its bounds already include the overflow.

`LayerOutsets` facts: values are `Dp` and non-negative; constructors are `LayerOutsets(left, top, right, bottom)`, `LayerOutsets(all)`, `LayerOutsets(vertical, horizontal)`, and `LayerOutsets.Zero`; `clip` and the shadow still use the original size. A larger layer is a larger buffer: size the outsets to the overflow, not generously.

Other layer notes:

- `renderEffect` works on API 31+ only (and runtime shaders on 33+). See `agsl-shaders.md` and `fallbacks-and-gpu.md`.
- For `rotationX` / `rotationY`, set `cameraDistance` (for example `12f * density`) or the perspective is extreme.
- `Modifier.alpha()`, `.scale()`, `.rotate()` are `graphicsLayer` underneath, but take the value as a parameter, so it is read in composition.

## Lists and visibility

```kotlin
LazyColumn { items(rows, key = { it.id }) { Row(Modifier.animateItem()) { /* … */ } } }

AnimatedVisibility(
    visible,
    enter = fadeIn(tween(150)) + slideInVertically(spring(stiffness = 380f)) { it / 4 },
    exit = fadeOut(tween(100)),
) { /* … */ }
```

- `animateItem()` (foundation 1.7+, replacing `animateItemPlacement`) needs stable `key`s. Without them every item is treated as new.
- Stagger: one `Animatable` per item, started after `delay(index.coerceAtMost(6) * 40L)`, applied in `graphicsLayer`.
- Shimmer: one `rememberInfiniteTransition` value hoisted above the list and read inside `drawWithCache { onDrawBehind { … } }` of each placeholder. Not one transition per item.
- `rememberInfiniteTransition` runs for as long as it is in composition, whether or not it is visible. Remove it from composition when it is not needed.

## Animator duration scale

The user's "Animator duration scale" setting (0 when "Remove animations" is on) reaches Compose as `MotionDurationScale`:

- All Compose animation APIs honour it. At 0, `animateTo` jumps to the target and finishes; transitions switch instantly.
- **A hand-written frame loop does not** (`withFrameNanos`, `withFrameMillis`, `withInfiniteAnimationFrameNanos`). Check the setting and stop the loop: `rememberAnimationsDisabled()` in `templates/ShaderModifiers.kt`.
- At 0 the state change is instant, so make sure something other than motion shows it happened.
- Test with `adb shell settings put global animator_duration_scale 0` (restore with `1`).

The frame clock stops while the activity is stopped, so composition-scoped loops do not run in the background. They do keep running while merely covered or scrolled out of view: gate them yourself.

## Never

- **Never read `Animatable.value` or an animated `State` in the composable body** for a per-frame value. Read it in `graphicsLayer {}`, `drawBehind {}`, `offset {}` or `layout {}`.
- **Never pass a per-frame `Float` down as a parameter.** Pass `() -> Float`.
- **Never use `Modifier.offset(x.dp, y.dp)`, `.alpha(v)`, `.scale(v)` with animated values.** Use the lambda forms.
- **Never feed `VelocityTracker.addPosition` positions local to an element that moves with the finger.**
- **Never put `draggable` / `pointerInput` before the modifier that moves the element.**
- **Never create an `Animatable` without `remember`,** or start an animation from the composable body.
- **Never leave a pixel `Animatable` on the default visibility threshold.**
- **Never assume `spring()` defaults match another platform.**
- **Never animate `size` or `padding` on a large subtree** when a scale would do.
- **Never fix clipped overflow by removing the fade.** Use `LayerOutsets` or `ModulateAlpha`.
