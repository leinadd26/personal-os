import Metal

/// Draws the scene with one triangle and the shader in OnboardingScene.metal.
@MainActor
final class SceneRenderer {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState

    static let format = MTLPixelFormat.bgra8Unorm

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "onboardingVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "onboardingFragment")
        descriptor.colorAttachments[0].pixelFormat = Self.format
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    func draw(_ uniforms: [SIMD4<Float>], pass: MTLRenderPassDescriptor, in buffer: any MTLCommandBuffer) {
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(uniforms, length: MemoryLayout<SIMD4<Float>>.stride * uniforms.count, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}
