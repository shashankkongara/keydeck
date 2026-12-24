import CoreGraphics
import Metal
import SwiftUI

/// Metal set-up shared by the background and the cards. Shaders compile off the main
/// thread; until they're ready, or if that fails, the views draw plain SwiftUI gradients.
@MainActor final class LookMetal: ObservableObject {
    static let shared = LookMetal()

    struct Aurora { let device: MTLDevice, queue: MTLCommandQueue, ink: MTLRenderPipelineState, finish: MTLRenderPipelineState }
    struct Foil { let device: MTLDevice, queue: MTLCommandQueue, kernel: MTLComputePipelineState }

    @Published private(set) var aurora: Aurora?
    @Published private(set) var foil: Foil?

    private init() {
        // Set LOOK_NO_METAL=1 to see the fallback.
        guard ProcessInfo.processInfo.environment["LOOK_NO_METAL"] == nil else { return }
        Task.detached(priority: .userInitiated) {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
            let foil = Self.makeFoil(device, queue)
            await MainActor.run { self.foil = foil }
            let aurora = Self.makeAurora(device, queue)
            await MainActor.run { self.aurora = aurora }
        }
    }

    nonisolated private static func makeFoil(_ device: MTLDevice, _ queue: MTLCommandQueue) -> Foil? {
        guard let library = try? device.makeLibrary(source: Shaders.common + Shaders.foil, options: nil),
              let function = library.makeFunction(name: "foil"),
              let kernel = try? device.makeComputePipelineState(function: function) else { return nil }
        return Foil(device: device, queue: queue, kernel: kernel)
    }

    nonisolated private static func makeAurora(_ device: MTLDevice, _ queue: MTLCommandQueue) -> Aurora? {
        guard let library = try? device.makeLibrary(source: Shaders.common + Shaders.aurora, options: nil) else { return nil }
        func pipeline(_ fragment: String, _ format: MTLPixelFormat) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "fullscreen")
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = format
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let ink = pipeline("ink", .rgba16Float), let finish = pipeline("finish", .bgra8Unorm) else { return nil }
        return Aurora(device: device, queue: queue, ink: ink, finish: finish)
    }
}

extension Color {
    /// Linear sRGB for the shaders.
    var linear: SIMD4<Float> {
        let c = resolve(in: EnvironmentValues())
        let r = max(0, c.linearRed), g = max(0, c.linearGreen), b = max(0, c.linearBlue)
        // Yellow and orange turn to brown when they're dark. Leaning them toward red keeps them glowing like embers.
        let warm = r > 0 ? min(max((min(r, g) - b) / r, 0), 1) * min(max((r - g) / r * 4, 0), 1) : 0
        return SIMD4(r, g * (1 - 0.62 * warm), b, 1)
    }
}

/// Everything the foil shader needs. Matches `FoilIn` in the shader: float4s only, so the layouts agree.
struct FoilInput {
    var frame: SIMD4<Float>     // width, height, corner radius, margin (points)
    var state: SIMD4<Float>     // tilt x, tilt y, lift 0...1, pixels per point
    var a: SIMD4<Float>
    var b: SIMD4<Float>
}

extension LookMetal.Foil {
    /// Draws one card surface, with its glow in the margin around it.
    func image(_ input: FoilInput) -> CGImage? {
        let scale = input.state.w, margin = input.frame.w
        let w = Int(((input.frame.x + 2 * margin) * scale).rounded()), h = Int(((input.frame.y + 2 * margin) * scale).rounded())
        guard w > 0, h > 0, w <= 8192, h <= 8192,
              let buffer = device.makeBuffer(length: w * h * 4, options: .storageModeShared),
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        var input = input, width = UInt32(w)
        encoder.setComputePipelineState(kernel)
        encoder.setBuffer(buffer, offset: 0, index: 0)
        encoder.setBytes(&input, length: MemoryLayout<FoilInput>.stride, index: 1)
        encoder.setBytes(&width, length: 4, index: 2)
        let tw = kernel.threadExecutionWidth, th = max(1, kernel.maxTotalThreadsPerThreadgroup / tw)
        encoder.dispatchThreadgroups(MTLSize(width: (w + tw - 1) / tw, height: (h + th - 1) / th, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed,
              // The image keeps the buffer alive instead of copying it.
              let data = CGDataProvider(dataInfo: Unmanaged.passRetained(buffer).toOpaque(), data: buffer.contents(), size: w * h * 4,
                                        releaseData: { info, _, _ in info.map { Unmanaged<AnyObject>.fromOpaque($0).release() } }),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
