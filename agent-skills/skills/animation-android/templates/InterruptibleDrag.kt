// InterruptibleDrag.kt — a draggable card that snaps between two positions
// and can be caught while it is still moving.
//
// The three things this template exists to show:
//   1. CATCH    Animatable owns the on-screen value. stop() freezes it where it
//               is, and startDragImmediately skips touch slop while it moves.
//   2. HANDOFF  the fling velocity becomes the spring's initial velocity.
//   3. DEFERRED READ  the offset is read in graphicsLayer {}, so a 120 Hz drag
//               causes zero recompositions and zero relayouts.

package motion.templates

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.calculateTargetValue
import androidx.compose.animation.core.spring
import androidx.compose.animation.rememberSplineBasedDecay
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import kotlinx.coroutines.launch

/**
 * Place inside a Box aligned to the bottom. Give the content a background that
 * extends below its bounds, otherwise spring overshoot shows a gap under the card.
 */
@Composable
fun SnapCard(
    collapsedHeight: Dp,
    expandedHeight: Dp,
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit,
) {
    val travelPx = with(LocalDensity.current) { (expandedHeight - collapsedHeight).toPx() }

    // Distance from the expanded position: 0 = expanded, travelPx = collapsed.
    // Animatable is the single owner of value AND velocity, on screen and in flight.
    val offsetY = remember { Animatable(travelPx) }
    val scope = rememberCoroutineScope()
    val decay = rememberSplineBasedDecay<Float>()

    // Where the finger has dragged to, before resistance. Accumulated here rather
    // than read back from offsetY, so no delta is lost when two arrive before the
    // launched snapTo has run. A plain holder: nothing needs to observe it.
    val rawOffset = remember { floatArrayOf(0f) }

    // Past either end the card follows at a third of the finger's travel.
    fun resisted(raw: Float): Float = when {
        raw < 0f -> raw * OVERDRAG_RESISTANCE
        raw > travelPx -> travelPx + (raw - travelPx) * OVERDRAG_RESISTANCE
        else -> raw
    }
    // Inverse of [resisted]: turns an on-screen position back into a drag origin.
    // Without it, a card caught while it overshoots would be resisted twice and jump.
    fun unresisted(shown: Float): Float = when {
        shown < 0f -> shown / OVERDRAG_RESISTANCE
        shown > travelPx -> travelPx + (shown - travelPx) / OVERDRAG_RESISTANCE
        else -> shown
    }

    val dragState = rememberDraggableState { delta ->
        rawOffset[0] += delta
        val target = resisted(rawOffset[0])
        scope.launch { offsetY.snapTo(target) }
    }

    Box(
        modifier
            .fillMaxWidth()
            .height(expandedHeight)
            // 1. Move first, so the touch area travels with the card.
            //    Lambda form = read in the layer phase, not in composition.
            //    (Modifier.offset(y = offsetY.value.dp) would recompose every frame.)
            .graphicsLayer { translationY = offsetY.value }
            // 2. Then listen. `draggable` tracks velocity from pointer deltas, which
            //    stays correct while the element moves under the finger. A manual
            //    VelocityTracker.addPosition(change.position) here would read ~0.
            .draggable(
                state = dragState,
                orientation = Orientation.Vertical,
                // While the card is animating, take the touch at once instead of
                // waiting for touch slop: that is what makes it catchable.
                startDragImmediately = offsetY.isRunning,
                // Runs to completion before the first delta is delivered.
                onDragStarted = {
                    offsetY.stop()                              // freeze where it is
                    rawOffset[0] = unresisted(offsetY.value)    // drag from the on-screen position
                },
                onDragStopped = { velocity ->
                    // Choose by where the fling would coast to, not where the
                    // finger let go: a short fast flick must cross the midpoint.
                    val projected = decay.calculateTargetValue(offsetY.value, velocity)
                    val target = if (projected > travelPx / 2f) travelPx else 0f
                    // animateTo honours the system animator duration scale, so
                    // "Remove animations" turns this into an instant snap.
                    offsetY.animateTo(
                        targetValue = target,
                        animationSpec = spring(
                            dampingRatio = 0.82f,   // preset "settle": same spring as
                            stiffness = 247f,       // duration 0.4 / bounce 0.18 on iOS
                            // Pixels: half a pixel is invisible. The default 0.01
                            // keeps the animation alive long after it looks done.
                            visibilityThreshold = 0.5f),
                        initialVelocity = velocity)
                },
            ),
        content = content,
    )
}

private const val OVERDRAG_RESISTANCE = 0.33f
