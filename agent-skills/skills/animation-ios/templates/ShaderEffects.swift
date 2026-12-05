// ShaderEffects.swift — SwiftUI wiring for Effects.metal (iOS 17+).
//
// Each type shows one way of feeding a shader:
//   RippleEffect   one-shot, time from KeyframeAnimator, origin from a tap
//   NoiseGradient  continuous, time from TimelineView, paused when not needed
//   TouchGlow      touch-driven, intensity animated through Animatable
//   GlassLens      position-driven, no time at all
// All four turn the effect OFF (isEnabled: false / paused) when idle, so an
// idle screen pays for no offscreen pass and no per-frame work.

import SwiftUI

// MARK: - Ripple: one-shot, touch-reactive distortion

/// Usage:
///     @State private var origin = CGPoint.zero
///     @State private var taps = 0
///     Card()
///         .modifier(RippleEffect(origin: origin, trigger: taps))
///         .onTapGesture { location in origin = location; taps += 1 }
struct RippleEffect<Trigger: Equatable & Sendable>: ViewModifier {
    var origin: CGPoint
    var trigger: Trigger
    // Ring spacing = speed * 2π / frequency (about 190 pt with these values).
    // Tighter rings: raise frequency. One broad shockwave: frequency 15, speed 1200.
    var amplitude: Double = 10       // points of displacement at the crest
    var frequency: Double = 30       // rad/s
    var decay: Double = 6            // 1/s: how fast each point stops oscillating
    var speed: Double = 900          // points/s the wave front travels
    var duration: TimeInterval = 1.5 // long enough for the front to cross the view and die out

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Locals, because the animator's content closure is @Sendable.
        let origin = origin, amplitude = amplitude, frequency = frequency
        let decay = decay, speed = speed, duration = duration, reduceMotion = reduceMotion

        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, elapsed in
            let active = elapsed > 0 && elapsed < duration
            view
                .layerEffect(
                    ShaderLibrary.ripple(
                        .boundingRect,       // lets the shader keep its reads inside the view
                        .float2(origin), .float(elapsed),
                        .float(amplitude), .float(frequency), .float(decay), .float(speed)),
                    // How far the shader may read from each pixel. Too small clips
                    // the distortion; too large wastes offscreen memory.
                    maxSampleOffset: CGSize(width: amplitude, height: amplitude),
                    isEnabled: active && !reduceMotion)
                // Reduce Motion: no travelling distortion, but keep a brief,
                // stationary acknowledgement of the tap.
                .brightness(active && reduceMotion ? 0.08 * max(0, 1 - elapsed / 0.25) : 0)
        } keyframes: { _ in
            MoveKeyframe(0)
            LinearKeyframe(duration, duration: duration)
        }
    }
}

// MARK: - Noise gradient: continuous ambient shader

/// Slow ambient motion does not need 120 fps: it is capped at 30 on purpose,
/// which quarters the GPU cost on a ProMotion display.
struct NoiseGradient: View {
    var color0: Color = .indigo
    var color1: Color = .purple
    var color2: Color = .pink
    /// Pass false while the view is covered or scrolled away.
    var isActive = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()
    @State private var pausedAt: Date?

    var body: some View {
        // Reduce Motion pauses the clock: the gradient stays, frozen on one frame.
        let paused = reduceMotion || scenePhase != .active || !isActive

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { context in
            // Seconds since appearance. NEVER pass timeIntervalSinceReferenceDate:
            // as a Float it only resolves ~64 s steps and the shader freezes.
            let time = context.date.timeIntervalSince(start)
            let c0 = color0, c1 = color1, c2 = color2

            // Keep this closure tiny: it re-runs every frame.
            Rectangle().visualEffect { content, proxy in
                content.colorEffect(ShaderLibrary.noiseGradient(
                    .float2(proxy.size), .float(time), .color(c0), .color(c1), .color(c2)))
            }
        }
        .onChange(of: paused) { _, isPaused in
            // Shift `start` by the time spent paused so the pattern resumes
            // where it stopped instead of jumping.
            if isPaused {
                pausedAt = .now
            } else if let pausedAt {
                start = start.addingTimeInterval(Date.now.timeIntervalSince(pausedAt))
                self.pausedAt = nil
            }
        }
    }
}

// MARK: - Touch glow: shader argument animated by SwiftUI

/// A colour change, not movement, so it stays on under Reduce Motion.
struct TouchGlow: ViewModifier {
    var radius: Double = 140
    var color: Color = .white

    @State private var touch = CGPoint.zero
    @State private var intensity = 0.0
    // Resets when the gesture ends AND when the system cancels it.
    // `onEnded` alone would leave the glow stuck on after a cancellation.
    @GestureState private var isTouching = false

    func body(content: Content) -> some View {
        content
            .modifier(GlowShader(touch: touch, radius: radius, color: color, intensity: intensity))
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, state, _ in state = true }
                    .onChanged { touch = $0.location }
            )
            .onChange(of: isTouching) { _, touching in
                withAnimation(.easeOut(duration: touching ? 0.15 : 0.5)) {
                    intensity = touching ? 0.6 : 0
                }
            }
    }
}

/// Shader arguments are plain values: SwiftUI cannot interpolate them itself.
/// Conforming the modifier to `Animatable` makes SwiftUI call `body` with the
/// in-between `intensity` on every frame of the animation.
private struct GlowShader: ViewModifier, Animatable {
    var touch: CGPoint
    var radius: Double
    var color: Color
    var intensity: Double

    nonisolated var animatableData: Double {
        get { intensity }
        set { intensity = newValue }
    }

    func body(content: Content) -> some View {
        content.colorEffect(
            ShaderLibrary.touchGlow(.float2(touch), .float(radius), .color(color), .float(intensity)),
            isEnabled: intensity > 0.001)
    }
}

// MARK: - Glass lens: refraction over existing content

/// On iOS 26+ prefer the system material (`.glassEffect()`) for controls;
/// use this for custom lenses or when supporting earlier versions.
struct GlassLens: ViewModifier {
    var center: CGPoint
    var size = CGSize(width: 180, height: 110)
    var cornerRadius: Double = 36
    var refraction: Double = 28      // maximum bend, in points
    var dispersion: Double = 0.12    // colour fringing, 0 = none

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let reach = refraction * (1 + dispersion)
        content.layerEffect(
            ShaderLibrary.glassLens(
                .boundingRect,
                .float2(center), .float2(size.width / 2, size.height / 2),
                .float(cornerRadius), .float(refraction), .float(dispersion)),
            maxSampleOffset: CGSize(width: reach, height: reach),
            isEnabled: !reduceTransparency)
    }
}

// MARK: - Warm-up

enum ShaderWarmUp {
    /// A shader is compiled the first time it is drawn, on that frame: the
    /// first tap hitches. Compile ahead of time from `.task` on the root view.
    /// (iOS 18+. On iOS 17 the first use still compiles lazily.)
    static func run() async {
        guard #available(iOS 18.0, *) else { return }
        let zero = Shader.Argument.float(0)
        let point = Shader.Argument.float2(CGPoint.zero)
        let color = Shader.Argument.color(.clear)

        try? await ShaderLibrary.ripple(.boundingRect, point, zero, zero, zero, zero, zero)
            .compile(as: .layerEffect)
        try? await ShaderLibrary.noiseGradient(point, zero, color, color, color)
            .compile(as: .colorEffect)
        try? await ShaderLibrary.touchGlow(point, zero, color, zero)
            .compile(as: .colorEffect)
        try? await ShaderLibrary.glassLens(.boundingRect, point, point, zero, zero, zero)
            .compile(as: .layerEffect)
    }
}
