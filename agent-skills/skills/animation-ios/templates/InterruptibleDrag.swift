// InterruptibleDrag.swift — a draggable card that snaps between two positions
// and can be caught while it is still moving (iOS 17+).
//
// The three things this template exists to show:
//   1. CATCH       read the on-screen value when the finger lands, not the
//                  destination stored in @State.
//   2. HANDOFF     release velocity becomes the spring's initial velocity.
//   3. CANCELLING  a gesture the system cancels still settles the card.

import SwiftUI

/// Holds the value currently ON SCREEN for an animating property.
/// `@State` holds where the animation is going; this holds where it is.
/// Deliberately not observable: writing it must never invalidate a view.
final class PresentationValue: @unchecked Sendable {
    var value: CGFloat = 0   // main thread only
}

/// Offsets its content and records the in-flight value on every frame.
/// `Animatable` is what makes SwiftUI call `body` with interpolated values.
struct TrackedOffsetY: ViewModifier, Animatable {
    var y: CGFloat
    let presentation: PresentationValue

    nonisolated var animatableData: CGFloat {
        get { y }
        set { y = newValue }
    }

    func body(content: Content) -> some View {
        presentation.value = y
        return content.offset(y: y)   // offset does not trigger layout
    }
}

/// Give the content a background that extends below its frame (or negative
/// bottom padding), otherwise spring overshoot shows a gap under the card.
struct SnapCard<Content: View>: View {
    let collapsedHeight: CGFloat
    let expandedHeight: CGFloat
    let content: Content

    /// Distance from the expanded position: 0 = expanded, `travel` = collapsed.
    @State private var offsetY: CGFloat
    /// On-screen offset when the finger landed. nil while no drag is in progress.
    @State private var dragBase: CGFloat?
    @State private var presentation = PresentationValue()
    @GestureState private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var travel: CGFloat { expandedHeight - collapsedHeight }

    init(collapsedHeight: CGFloat, expandedHeight: CGFloat, @ViewBuilder content: () -> Content) {
        self.collapsedHeight = collapsedHeight
        self.expandedHeight = expandedHeight
        self.content = content()
        _offsetY = State(initialValue: expandedHeight - collapsedHeight)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: expandedHeight, alignment: .top)
            .modifier(TrackedOffsetY(y: offsetY, presentation: presentation))
            .gesture(drag)   // after the offset, so the touch area moves with the card
            .frame(maxHeight: .infinity, alignment: .bottom)
            .onChange(of: isTouching) { _, touching in
                // `onEnded` is NOT called when the system cancels a gesture
                // (alert, incoming call, edge swipe). @GestureState resets in
                // both cases, so a cancelled drag is settled from here.
                if !touching, dragBase != nil {
                    settle(velocity: 0, predictedOffset: offsetY)
                }
            }
    }

    private var drag: some Gesture {
        // minimumDistance 0: the catch must happen on touch-down, not after
        // 10pt of movement. If the card contains buttons or a scroll view,
        // put this gesture on a handle instead of the whole card.
        // .global: local coordinates would shift as the card moves.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                // First event of this touch: start from where the card IS.
                // Undo the rubber band first. A card caught while it overshoots
                // sits outside the range; banding that position again would jump.
                let base = dragBase ?? rubberBandInverse(presentation.value, in: 0...travel)
                dragBase = base

                // No animation while tracking: the finger owns the card 1:1.
                // A non-animated write also removes the spring that was in flight.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    offsetY = rubberBand(base + value.translation.height, in: 0...travel)
                }
            }
            .onEnded { value in
                settle(velocity: value.velocity.height,
                       predictedOffset: (dragBase ?? offsetY) + value.predictedEndTranslation.height)
            }
    }

    private func settle(velocity: CGFloat, predictedOffset: CGFloat) {
        dragBase = nil
        // Choose by where the flick would coast to, not where the finger let go:
        // a short fast flick must be able to cross the midpoint.
        let target: CGFloat = predictedOffset > travel / 2 ? travel : 0

        // SwiftUI takes initial velocity as a fraction of the remaining
        // distance per second, not points per second.
        let distance = target - offsetY
        let relativeVelocity = abs(distance) > 1 ? velocity / distance : 0

        // Reduce Motion keeps the settle (it is direct feedback for the drag)
        // and removes the overshoot.
        let bounce = reduceMotion ? 0.0 : 0.18
        withAnimation(.interpolatingSpring(duration: 0.4, bounce: bounce,
                                           initialVelocity: relativeVelocity)) {
            offsetY = target
        }
    }
}

/// UIScrollView-style resistance past the limits: the further you pull, the
/// less it moves. `dimension` is the size of the thing being dragged.
func rubberBand(_ x: CGFloat, in range: ClosedRange<CGFloat>,
                dimension: CGFloat = 600, coefficient: CGFloat = 0.55) -> CGFloat {
    func band(_ overshoot: CGFloat) -> CGFloat {
        (1 - 1 / (overshoot * coefficient / dimension + 1)) * dimension
    }
    if x < range.lowerBound { return range.lowerBound - band(range.lowerBound - x) }
    if x > range.upperBound { return range.upperBound + band(x - range.upperBound) }
    return x
}

/// Inverse of `rubberBand`: the raw position that is displayed at `shown`.
/// Use it to turn an on-screen position back into a drag origin.
func rubberBandInverse(_ shown: CGFloat, in range: ClosedRange<CGFloat>,
                       dimension: CGFloat = 600, coefficient: CGFloat = 0.55) -> CGFloat {
    func unband(_ overshoot: CGFloat) -> CGFloat {
        let y = min(overshoot, dimension * 0.99)   // the band never reaches `dimension`
        return y / (coefficient * (1 - y / dimension))
    }
    if shown < range.lowerBound { return range.lowerBound - unband(range.lowerBound - shown) }
    if shown > range.upperBound { return range.upperBound + unband(shown - range.upperBound) }
    return shown
}
