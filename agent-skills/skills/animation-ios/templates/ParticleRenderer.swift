// ParticleRenderer.swift — the smallest useful full-Metal animation:
// MTKView + one compute pass (simulate) + one render pass (draw point sprites).
// Shaders are in Particles.metal.
//
// Use this tier only when the decision matrix says so (thousands of particles,
// state that persists between frames, multiple passes). For 120 Hz on iPhone
// the app's Info.plist needs CADisableMinimumFrameDurationOnPhone = YES.

import MetalKit
import SwiftUI

// Must match the structs in Particles.metal field for field.
struct Particle {
    var position: SIMD2<Float>
    var velocity: SIMD2<Float>
}

struct SimUniforms {
    var touch = SIMD2<Float>(0, 0)
    var viewport = SIMD2<Float>(1, 1)
    var dt: Float = 0
    var touchStrength: Float = 0
    var pointSize: Float = 6
    var padding: Float = 0
}

enum ParticleRendererError: Error { case setupFailed }

final class ParticleRenderer: NSObject, MTKViewDelegate {
    private let queue: MTLCommandQueue
    private let simulate: MTLComputePipelineState
    private let draw: MTLRenderPipelineState
    private let particles: MTLBuffer
    private let count: Int

    private var viewport = SIMD2<Float>(1, 1)
    private var lastFrameTime: CFTimeInterval = 0
    private var isSeeded = false

    /// Finger position in PIXELS (points x contentScaleFactor); nil when up.
    var touch: SIMD2<Float>?

    /// Everything expensive happens here, exactly once. `draw(in:)` below
    /// compiles nothing and allocates no GPU resources.
    init(device: MTLDevice, pixelFormat: MTLPixelFormat, count: Int = 20_000) throws {
        guard let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let update = library.makeFunction(name: "updateParticles"),
              let vertex = library.makeFunction(name: "particleVertex"),
              let fragment = library.makeFunction(name: "particleFragment"),
              let buffer = device.makeBuffer(length: MemoryLayout<Particle>.stride * count,
                                             options: .storageModeShared)
        else { throw ParticleRendererError.setupFailed }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = pixelFormat
        attachment.isBlendingEnabled = true          // additive, premultiplied source
        attachment.sourceRGBBlendFactor = .one
        attachment.destinationRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        self.queue = queue
        self.simulate = try device.makeComputePipelineState(function: update)
        self.draw = try device.makeRenderPipelineState(descriptor: descriptor)
        self.particles = buffer
        self.count = count
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        viewport = SIMD2(Float(size.width), Float(size.height))
        if !isSeeded, size.width > 1, size.height > 1 {
            seed()
            isSeeded = true
        }
    }

    /// The only CPU write to the buffer. After this the GPU owns the state.
    private func seed() {
        let pointer = particles.contents().bindMemory(to: Particle.self, capacity: count)
        for index in 0..<count {
            pointer[index] = Particle(
                position: SIMD2(.random(in: 0...viewport.x), .random(in: 0...viewport.y)),
                velocity: SIMD2(.random(in: -60...60), .random(in: -60...60)))
        }
    }

    func draw(in view: MTKView) {
        guard isSeeded,
              let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let commands = queue.makeCommandBuffer()
        else { return }

        // Real elapsed time, clamped. Never assume 1/60: at 120 Hz the
        // simulation would run double speed, and after a stall it would explode.
        let now = CACurrentMediaTime()
        let dt = lastFrameTime == 0 ? 0 : min(now - lastFrameTime, 1.0 / 30.0)
        lastFrameTime = now

        var uniforms = SimUniforms()
        uniforms.viewport = viewport
        uniforms.dt = Float(dt)
        uniforms.touch = touch ?? .zero
        uniforms.touchStrength = touch == nil ? 0 : 6.0e7
        uniforms.pointSize = 3 * Float(view.contentScaleFactor)
        let uniformSize = MemoryLayout<SimUniforms>.stride

        if let encoder = commands.makeComputeCommandEncoder() {
            encoder.setComputePipelineState(simulate)
            encoder.setBuffer(particles, offset: 0, index: 0)
            encoder.setBytes(&uniforms, length: uniformSize, index: 1)
            encoder.dispatchThreads(
                MTLSize(width: count, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: simulate.threadExecutionWidth, height: 1, depth: 1))
            encoder.endEncoding()
        }

        if let encoder = commands.makeRenderCommandEncoder(descriptor: pass) {
            encoder.setRenderPipelineState(draw)
            encoder.setVertexBuffer(particles, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: uniformSize, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
            encoder.endEncoding()
        }

        commands.present(drawable)
        commands.commit()
    }
}

// MARK: - SwiftUI host

struct ParticleView: UIViewRepresentable {
    /// Pass true while the view is covered, scrolled away, or the scene is
    /// not active. A paused MTKView draws nothing and costs nothing.
    var isPaused = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true       // never read back: lets the system optimise
        view.isOpaque = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = Coordinator.targetFramesPerSecond()

        if let device = view.device {
            let renderer = try? ParticleRenderer(device: device, pixelFormat: view.colorPixelFormat)
            context.coordinator.renderer = renderer   // MTKView.delegate is weak: the coordinator owns it
            view.delegate = renderer
        }

        let press = UILongPressGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.handleTouch(_:)))
        press.minimumPressDuration = 0
        view.addGestureRecognizer(press)

        context.coordinator.observeThermalState(of: view)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        view.isPaused = isPaused
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
        coordinator.tearDown()   // releases pipelines and the particle buffer
    }

    @MainActor
    final class Coordinator: NSObject {
        var renderer: ParticleRenderer?
        private var thermalTask: Task<Void, Never>?

        /// Sustained GPU load heats the device and the system then throttles
        /// it for you, unevenly. Step the frame rate down first instead.
        static func targetFramesPerSecond() -> Int {
            let process = ProcessInfo.processInfo
            if process.isLowPowerModeEnabled { return 30 }   // the display is capped at 60 anyway
            switch process.thermalState {
            case .nominal, .fair: return 120                  // MTKView clamps to what the display supports
            case .serious: return 60
            default: return 30
            }
        }

        func observeThermalState(of view: MTKView) {
            thermalTask = Task { [weak view] in
                let changes = NotificationCenter.default
                    .notifications(named: ProcessInfo.thermalStateDidChangeNotification)
                    .map { _ in () }
                for await _ in changes {
                    view?.preferredFramesPerSecond = Self.targetFramesPerSecond()
                }
            }
        }

        @objc func handleTouch(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view else { return }
            switch recognizer.state {
            case .began, .changed:
                let point = recognizer.location(in: view)
                let scale = Float(view.contentScaleFactor)
                renderer?.touch = SIMD2(Float(point.x) * scale, Float(point.y) * scale)
            default:
                renderer?.touch = nil
            }
        }

        func tearDown() {
            thermalTask?.cancel()
            thermalTask = nil
            renderer = nil
        }
    }
}
