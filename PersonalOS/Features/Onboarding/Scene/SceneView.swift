import CoreMotion
import MetalKit
import SwiftUI

/// The whole window as the scene's background. It only draws while something moves.
struct SceneView: UIViewRepresentable {
    let director: SceneDirector

    func makeCoordinator() -> Coordinator { Coordinator(director) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.isOpaque = true
        view.backgroundColor = UIColor(red: 0.0235, green: 0.022, blue: 0.039, alpha: 1)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.colorPixelFormat = SceneRenderer.format
        view.autoResizeDrawable = false
        view.preferredFramesPerSecond = 120
        context.coordinator.attach(view)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) { coordinator.detach(view) }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private let director: SceneDirector
        private let renderer = SceneRenderer()
        private let motion = CMMotionManager()
        private var lastFrame: CFTimeInterval?
        /// Fewer pixels when the device can't keep up. The picture stays the same size.
        private var quality = 1.0
        private var slowFrames = 0
        private var restGravity: SIMD2<Double>?

        init(_ director: SceneDirector) { self.director = director }

        func attach(_ view: MTKView) {
            guard let renderer else { return }
            view.device = renderer.device
            view.delegate = self
            director.onWake = { [weak self, weak view] in
                guard let view, view.isPaused else { return }
                self?.lastFrame = nil
                view.isPaused = false
            }
            followMotion()
        }

        func detach(_ view: MTKView) {
            view.isPaused = true
            view.delegate = nil
            director.onWake = {}
            motion.stopDeviceMotionUpdates()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let now = CACurrentMediaTime()
            // After a break everything goes on from where it was.
            director.advance(min(1 / 20, max(1 / 240, now - (lastFrame ?? now - 1 / 120))))
            lastFrame = now

            let scale = view.traitCollection.displayScale * quality
            let size = CGSize(width: (view.bounds.width * scale).rounded(), height: (view.bounds.height * scale).rounded())
            guard size.width > 0, size.height > 0 else { return }
            if view.drawableSize != size { view.drawableSize = size }
            guard let renderer, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let buffer = renderer.queue.makeCommandBuffer() else { return }
            renderer.draw(director.uniforms(width: Int(size.width), height: Int(size.height), scale: scale), pass: pass, in: buffer)
            buffer.present(drawable)
            buffer.addCompletedHandler { [weak self] buffer in
                let duration = buffer.gpuEndTime - buffer.gpuStartTime
                Task { @MainActor in self?.noteDrawing(duration) }
            }
            buffer.commit()
            if director.isResting { view.isPaused = true }
        }

        /// Six milliseconds leave enough room at 120 pictures per second.
        private func noteDrawing(_ duration: CFTimeInterval) {
            slowFrames = duration > 0.006 ? slowFrames + 1 : max(0, slowFrames - 1)
            guard slowFrames > 5, quality > 0.45 else { return }
            quality *= 0.85
            slowFrames = 0
        }

        /// The light stays where it is in the room when the device is tilted.
        private func followMotion() {
            guard motion.isDeviceMotionAvailable else { return }
            motion.deviceMotionUpdateInterval = 1 / 30
            motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let gravity = data?.gravity else { return }
                MainActor.assumeIsolated { self?.lean(SIMD2(gravity.x, gravity.y)) }
            }
        }

        private func lean(_ gravity: SIMD2<Double>) {
            // What counts is the change. The way the device is held becomes the new middle.
            let rest = restGravity ?? gravity
            restGravity = rest + (gravity - rest) * 0.02
            director.lean(x: (gravity.x - rest.x) * 1.4, y: (gravity.y - rest.y) * 1.2)
        }
    }
}
