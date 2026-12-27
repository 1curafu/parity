import CoreVideo
import Foundation
import Metal
import MetalKit
import ParityCore
import QuartzCore

/// A difference area on the canvas, with how much of the build's color it keeps.
struct FadeArea {
    var rect: NormalizedRect
    var weight: Double
    var surroundings: AreaSurroundings?
    /// How strong it is on the heat map, 0 to 1.
    var heat = 1.0
}

struct ParityGPUUniforms {
    var viewportSize: SIMD2<Float>
    var texASize: SIMD2<Float>
    var texBSize: SIMD2<Float>
    var fittedOrigin: SIMD2<Float>
    var fittedSize: SIMD2<Float>
    var buildOffsetNorm: SIMD2<Float>
    var trimA: SIMD4<Float>
    var trimB: SIMD4<Float>
    var splitPosition: Float
    var onionOpacity: Float
    var diffThreshold: Float
    var diffAmplification: Float
    var buildScale: Float
    var flickerShowB: Float
    var mode: UInt32
    var splitHorizontal: UInt32
    var onionDifference: UInt32
    var flickerEnabled: UInt32
    var hasTexA: UInt32
    var hasTexB: UInt32
    var zoom: Float
    var isPremultipliedA: UInt32
    var isPremultipliedB: UInt32
    var isLightMode: UInt32
    var backdropMode: UInt32
    var colorBlindMode: UInt32
    var backingScale: Float
    var ignoreCount: UInt32 = 0
    var areaCount: UInt32 = 0
    var fadeAmount: Float = 0
    var showDesign: Float = 0
    var groundLevel: Float = 1
    /// Where the build lies in its half of Side by Side: origin and size.
    var buildFit: SIMD4<Float> = .zero
}

/// 120Hz Apple Silicon Metal renderer for all Parity comparison modes.
/// Uses ping-pong CPU texture ring buffers (zero GPU/CPU tearing), periodic CVMetalTextureCacheFlush,
/// monotonic Flicker clock, and on-demand redraw support (0% idle GPU usage).
@MainActor
final class MetalComparisonRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let shaderLibrary: MTLLibrary
    private var cachedOffscreenPipeline: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?
    private let fallbackTexture: MTLTexture
    private var liveUploadCounter: Int = 0

    weak var attachedView: MTKView?

    /// Display-synced 120Hz callback invoked on MainActor right before each Metal frame encodes uniforms.
    var onBeforeDraw: ((CFTimeInterval) -> Void)?

    // Ping-pong CPU texture pairs prevent CPU writes from racing with an in-flight GPU frame.
    private var ringA: [MTLTexture?] = [nil, nil]
    private var ringB: [MTLTexture?] = [nil, nil]
    private var ringIndexA: Int = 0
    private var ringIndexB: Int = 0

    private(set) var textureA: MTLTexture?
    private(set) var textureB: MTLTexture?
    private var cvTextureRefA: CVMetalTexture?
    private var cvTextureRefB: CVMetalTexture?

    var mode: ComparisonMode = .split
    var transform: ViewportTransform = .identity
    var onionOpacity: Double = 0.5
    var onionStyle: OnionBlendStyle = .normal
    var showsHeatMap = false
    var diffThreshold: Double = 2.5
    var diffAmplification: Double = 3.0
    var flickerEnabled: Bool = false
    var flickerHz: Double = 4.0
    var isLightMode: Bool = false
    var backdropMode: CanvasBackdrop = .auto
    var colorBlindMode: ColorBlindnessMode = .none
    var ignoreRegions: [IgnoreRegion] = []
    /// Difference areas with how much of the build's color each keeps, 0 to 1.
    var areas: [FadeArea] = []
    var fadeAmount: Double = 0
    var showDesign: Double = 0
    /// Brightness of the build's own background. It becomes the paper when matching areas fade.
    private(set) var groundLevel: Float = 1

    private var startTime: CFTimeInterval = CACurrentMediaTime()

    override init() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            fatalError("Parity requires a Metal-capable Mac.")
        }
        self.device = device
        self.commandQueue = queue

        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &self.textureCache)

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: 1,
            height: 1,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        let dummy = device.makeTexture(descriptor: desc)!
        var zeroPixel: [UInt8] = [0, 0, 0, 0]
        dummy.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zeroPixel, bytesPerRow: 4)
        self.fallbackTexture = dummy

        let library: MTLLibrary
        if let defaultLib = device.makeDefaultLibrary(),
           defaultLib.makeFunction(name: "parityVertex") != nil {
            library = defaultLib
        } else {
            let shaderSource: String
            if let shaderURL = Bundle.main.url(forResource: "ParityShaders", withExtension: "msl"),
               let loaded = try? String(contentsOf: shaderURL, encoding: .utf8) {
                shaderSource = loaded
            } else {
                shaderSource = Self.fallbackMSLSource
            }
            let compileOptions = MTLCompileOptions()
            compileOptions.mathMode = .safe
            do {
                library = try device.makeLibrary(source: shaderSource, options: compileOptions)
            } catch {
                fatalError("Failed to compile Parity Metal shaders: \(error)")
            }
        }

        self.shaderLibrary = library

        let pipelineDesc = MTLRenderPipelineDescriptor()
        pipelineDesc.vertexFunction = library.makeFunction(name: "parityVertex")
        pipelineDesc.fragmentFunction = library.makeFunction(name: "parityFragment")
        pipelineDesc.colorAttachments[0].pixelFormat = .bgra8Unorm

        do {
            self.pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDesc)
        } catch {
            fatalError("Failed to create Parity render pipeline state: \(error)")
        }

        super.init()
    }

    private var isContinuous = false
    private var framesLeft = 0

    func setContinuousRendering(_ continuous: Bool) {
        isContinuous = continuous
        requestRedraw()
    }

    func requestRedraw() {
        // A few frames from the display's own clock. Marking the view as needing display is lost when
        // it happens during layout, and then the picture stays stretched or in the old appearance.
        framesLeft = 3
        guard let view = attachedView, view.isPaused else { return }
        view.enableSetNeedsDisplay = false
        view.isPaused = false
    }

    func upload(pixelBuffer: PixelBuffer, to slot: SourceSlot) {
        guard !pixelBuffer.isEmpty else {
            clear(slot: slot)
            return
        }
        // Clamp oversized assets safely under Apple Silicon 16384px Metal texture limit.
        let safeBuf: PixelBuffer
        if pixelBuffer.width > 16384 || pixelBuffer.height > 16384 {
            let scale = 16384.0 / Double(max(pixelBuffer.width, pixelBuffer.height))
            let nw = max(1, Int((Double(pixelBuffer.width) * scale).rounded()))
            let nh = max(1, Int((Double(pixelBuffer.height) * scale).rounded()))
            if let cg = pixelBuffer.makeCGImage(),
               let resized = Self.downscaleCGImage(cg, width: nw, height: nh),
               let downBuf = PixelBuffer.from(cgImage: resized) {
                safeBuf = downBuf
            } else {
                return
            }
        } else {
            safeBuf = pixelBuffer
        }

        let nextIdx = (slot == .reference) ? ((ringIndexA + 1) & 1) : ((ringIndexB + 1) & 1)
        let candidate = (slot == .reference) ? ringA[nextIdx] : ringB[nextIdx]
        let texture: MTLTexture
        if let candidate,
           candidate.width == safeBuf.width,
           candidate.height == safeBuf.height,
           candidate.pixelFormat == .rgba8Unorm {
            texture = candidate
        } else {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: safeBuf.width,
                height: safeBuf.height,
                mipmapped: false
            )
            desc.usage = [.shaderRead]
            desc.storageMode = .shared
            guard let created = device.makeTexture(descriptor: desc) else { return }
            texture = created
        }

        safeBuf.bytes.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, safeBuf.width, safeBuf.height),
                mipmapLevel: 0,
                withBytes: ptr,
                bytesPerRow: safeBuf.bytesPerRow
            )
        }

        switch slot {
        case .reference:
            ringIndexA = nextIdx
            ringA[nextIdx] = texture
            cvTextureRefA = nil
            textureA = texture
        case .build:
            ringIndexB = nextIdx
            ringB[nextIdx] = texture
            cvTextureRefB = nil
            textureB = texture
            groundLevel = Self.groundLevel(of: safeBuf)
        }
        requestRedraw()
    }

    /// For a live window, whose frames go straight to the graphics card.
    func measureGround(of buffer: PixelBuffer) { groundLevel = Self.groundLevel(of: buffer) }

    /// The brightness that covers most of the picture.
    private static func groundLevel(of buffer: PixelBuffer) -> Float {
        var counts = [Int](repeating: 0, count: 17), sums = [Double](repeating: 0, count: 17)
        for y in 0..<32 {
            for x in 0..<32 {
                let c = buffer.sampleNormalized(u: (Double(x) + 0.5) / 32, v: (Double(y) + 0.5) / 32)
                let level = (0.299 * Double(c.r) + 0.587 * Double(c.g) + 0.114 * Double(c.b)) / 255
                counts[Int(level * 16)] += 1
                sums[Int(level * 16)] += level
            }
        }
        guard let most = counts.indices.max(by: { counts[$0] < counts[$1] }), counts[most] > 0 else { return 1 }
        return Float(sums[most] / Double(counts[most]))
    }

    /// Zero-copy live frame upload from ScreenCaptureKit BGRA CVPixelBuffer.
    func upload(cvPixelBuffer: CVPixelBuffer, to slot: SourceSlot) {
        guard let cache = textureCache else { return }
        let width = CVPixelBufferGetWidth(cvPixelBuffer)
        let height = CVPixelBufferGetHeight(cvPixelBuffer)
        guard width > 0, height > 0 else { return }

        var cvTexOut: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            cache,
            cvPixelBuffer,
            nil,
            .bgra8Unorm,
            width,
            height,
            0,
            &cvTexOut
        )
        guard status == kCVReturnSuccess,
              let cvTex = cvTexOut,
              let metalTex = CVMetalTextureGetTexture(cvTex) else {
            return
        }

        switch slot {
        case .reference:
            cvTextureRefA = cvTex
            textureA = metalTex
        case .build:
            cvTextureRefB = cvTex
            textureB = metalTex
        }

        liveUploadCounter += 1
        if liveUploadCounter >= 24 {
            liveUploadCounter = 0
            CVMetalTextureCacheFlush(cache, 0)
        }
        requestRedraw()
    }

    func clear(slot: SourceSlot) {
        switch slot {
        case .reference:
            cvTextureRefA = nil
            textureA = nil
            ringA = [nil, nil]
        case .build:
            cvTextureRefB = nil
            textureB = nil
            ringB = [nil, nil]
        }
        if let cache = textureCache {
            CVMetalTextureCacheFlush(cache, 0)
        }
        requestRedraw()
    }

    var referenceAspectRatio: Double {
        if let a = textureA, a.height > 0 {
            let trimmedW = Double(a.width) * transform.trimA.activeWidth
            let trimmedH = Double(a.height) * transform.trimA.activeHeight
            return trimmedW / max(1.0, trimmedH)
        }
        if let b = textureB, b.height > 0 {
            let trimmedW = Double(b.width) * transform.trimB.activeWidth
            let trimmedH = Double(b.height) * transform.trimB.activeHeight
            return trimmedW / max(1.0, trimmedH)
        }
        return 16.0 / 10.0
    }

    /// The build's own shape. Side by Side shows it as it is, never pressed into the design's shape.
    var buildAspectRatio: Double {
        guard let b = textureB, b.height > 0 else { return referenceAspectRatio }
        return Double(b.width) * transform.trimB.activeWidth / max(1, Double(b.height) * transform.trimB.activeHeight)
    }

    private func currentFlickerShowB() -> Float {
        let elapsed = max(0, CACurrentMediaTime() - startTime)
        let phase = Int(floor(elapsed * max(0.5, flickerHz) * 2.0))
        return (phase & 1) == 1 ? 1.0 : 0.0
    }

    private func makeUniforms(drawableW: Double, drawableH: Double, backingScale: Float, flickerShowB: Float) -> ParityGPUUniforms {
        let fitted = transform.fittedImageRect(
            viewportSize: SIMD2<Double>(drawableW, drawableH),
            imageAspect: referenceAspectRatio,
            sideBySide: mode == .sideBySide,
            half: mode == .sideBySide ? 0 : nil
        )

        let buildFit = mode != .sideBySide ? fitted : transform.fittedImageRect(
            viewportSize: SIMD2<Double>(drawableW, drawableH), imageAspect: buildAspectRatio, sideBySide: true, half: 1
        )

        // When only Build B is loaded, use Build B dimensions as reference base so 1px nudges don't explode offscreen.
        let baseTex = textureA ?? textureB
        let texAW = Float(textureA?.width ?? baseTex?.width ?? 1)
        let texAH = Float(textureA?.height ?? baseTex?.height ?? 1)
        let texBW = Float(textureB?.width ?? 1)
        let texBH = Float(textureB?.height ?? 1)

        let refSize = PixelSize(width: Int(texAW), height: Int(texAH))
        let contentSize = transform.contentPixelSize(referenceSize: refSize)
        let offsetNorm = SIMD2<Float>(
            Float(transform.buildOffsetPixels.x) / Float(max(1, contentSize.width)),
            Float(transform.buildOffsetPixels.y) / Float(max(1, contentSize.height))
        )

        return ParityGPUUniforms(
            viewportSize: SIMD2<Float>(Float(drawableW), Float(drawableH)),
            texASize: SIMD2<Float>(texAW, texAH),
            texBSize: SIMD2<Float>(texBW, texBH),
            fittedOrigin: SIMD2<Float>(Float(fitted.x), Float(fitted.y)),
            fittedSize: SIMD2<Float>(Float(fitted.width), Float(fitted.height)),
            buildOffsetNorm: offsetNorm,
            trimA: SIMD4<Float>(
                Float(transform.trimA.left),
                Float(transform.trimA.top),
                Float(transform.trimA.activeWidth),
                Float(transform.trimA.activeHeight)
            ),
            trimB: SIMD4<Float>(
                Float(transform.trimB.left),
                Float(transform.trimB.top),
                Float(transform.trimB.activeWidth),
                Float(transform.trimB.activeHeight)
            ),
            splitPosition: Float(transform.splitPosition),
            onionOpacity: Float(onionOpacity),
            diffThreshold: Float(diffThreshold),
            diffAmplification: Float(diffAmplification),
            buildScale: Float(transform.buildScale),
            flickerShowB: flickerShowB,
            mode: mode.shaderModeIndex,
            splitHorizontal: (mode == .sideBySide ? transform.isStacked : transform.splitOrientation == .horizontal) ? 1 : 0,
            onionDifference: (mode == .diffHeatmap ? showsHeatMap : onionStyle == .difference) ? 1 : 0,
            flickerEnabled: flickerEnabled ? 1 : 0,
            hasTexA: textureA != nil ? 1 : 0,
            hasTexB: textureB != nil ? 1 : 0,
            zoom: Float(transform.zoom),
            isPremultipliedA: cvTextureRefA != nil ? 1 : 0,
            isPremultipliedB: cvTextureRefB != nil ? 1 : 0,
            isLightMode: isLightMode ? 1 : 0,
            backdropMode: backdropMode.shaderIndex,
            colorBlindMode: colorBlindMode.shaderIndex,
            backingScale: max(1.0, backingScale),
            ignoreCount: UInt32(min(ignoreRegions.count, 16)),
            areaCount: UInt32(min(areas.count, 32)),
            fadeAmount: Float(fadeAmount),
            showDesign: Float(showDesign),
            groundLevel: groundLevel,
            buildFit: SIMD4<Float>(Float(buildFit.x), Float(buildFit.y), Float(buildFit.width), Float(buildFit.height))
        )
    }

    private func packedAreas() -> [SIMD4<Float>] {
        var rects: [SIMD4<Float>] = ignoreRegions.prefix(16).map { r in
            SIMD4<Float>(Float(r.rect.x), Float(r.rect.y), Float(r.rect.width), Float(r.rect.height))
        }
        for area in areas.prefix(32) {
            rects.append(SIMD4<Float>(Float(area.rect.x), Float(area.rect.y), Float(area.rect.width), Float(area.rect.height)))
            let bg = area.surroundings?.background
            rects.append(SIMD4<Float>(Float(area.weight), bg.map { Float($0.r) / 255 } ?? -1, bg.map { Float($0.g) / 255 } ?? -1, bg.map { Float($0.b) / 255 } ?? -1))
            let solid = area.surroundings?.solid
            rects.append(SIMD4<Float>(Float(solid?.x ?? 0), Float(solid?.y ?? 0), Float(solid?.width ?? 0), Float(solid?.height ?? 0)))
            let fill = area.surroundings?.fill
            rects.append(SIMD4<Float>(Float(area.heat), fill.map { Float($0.r) / 255 } ?? -1, fill.map { Float($0.g) / 255 } ?? -1, fill.map { Float($0.b) / 255 } ?? -1))
        }
        if rects.isEmpty {
            rects.append(SIMD4<Float>(0, 0, 0, 0))
        }
        return rects
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        requestRedraw()
    }

    func draw(in view: MTKView) {
        onBeforeDraw?(CACurrentMediaTime())

        guard let drawable = view.currentDrawable,
              let passDesc = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else {
            rest(view)
            return
        }

        let drawableW = max(1.0, Double(view.drawableSize.width))
        let drawableH = max(1.0, Double(view.drawableSize.height))
        let scale = Float(view.window?.backingScaleFactor ?? 2.0)

        var uniforms = makeUniforms(
            drawableW: drawableW,
            drawableH: drawableH,
            backingScale: scale,
            flickerShowB: currentFlickerShowB()
        )

        var packed = packedAreas()
        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ParityGPUUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&packed, length: MemoryLayout<SIMD4<Float>>.stride * packed.count, index: 1)
        encoder.setFragmentTexture(textureA ?? fallbackTexture, index: 0)
        encoder.setFragmentTexture(textureB ?? fallbackTexture, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
        rest(view)
    }

    /// Stops the clock when nothing moves any more.
    private func rest(_ view: MTKView) {
        framesLeft -= 1
        guard !isContinuous, framesLeft <= 0 else { return }
        view.isPaused = true
        view.enableSetNeedsDisplay = true
    }

    /// Renders the exact current Metal comparison shader offscreen into a CGImage
    /// for PNG exports, animated GIF/MP4 recording, and visual QA snapshots.
    func renderOffscreenCGImage(pixelWidth: Int, pixelHeight: Int, backingScale: Float = 2.0) -> CGImage? {
        let clampedW = min(max(pixelWidth, 1), 8192)
        let clampedH = min(max(pixelHeight, 1), 8192)
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: clampedW,
            height: clampedH,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let target = device.makeTexture(descriptor: desc),
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return nil
        }

        let passDesc = MTLRenderPassDescriptor()
        passDesc.colorAttachments[0].texture = target
        passDesc.colorAttachments[0].loadAction = .clear
        let bg = isLightMode ? 1 : 0.1333
        passDesc.colorAttachments[0].clearColor = MTLClearColor(red: bg, green: bg, blue: bg, alpha: 1.0)
        passDesc.colorAttachments[0].storeAction = .store

        let offscreenPipeline: MTLRenderPipelineState
        if let cached = cachedOffscreenPipeline {
            offscreenPipeline = cached
        } else {
            let offscreenDesc = MTLRenderPipelineDescriptor()
            offscreenDesc.vertexFunction = shaderLibrary.makeFunction(name: "parityVertex")
            offscreenDesc.fragmentFunction = shaderLibrary.makeFunction(name: "parityFragment")
            offscreenDesc.colorAttachments[0].pixelFormat = .rgba8Unorm
            guard let created = try? device.makeRenderPipelineState(descriptor: offscreenDesc) else {
                return nil
            }
            cachedOffscreenPipeline = created
            offscreenPipeline = created
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else {
            return nil
        }

        var uniforms = makeUniforms(
            drawableW: Double(clampedW),
            drawableH: Double(clampedH),
            backingScale: backingScale,
            flickerShowB: currentFlickerShowB()
        )

        var packed = packedAreas()
        encoder.setRenderPipelineState(offscreenPipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ParityGPUUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&packed, length: MemoryLayout<SIMD4<Float>>.stride * packed.count, index: 1)
        encoder.setFragmentTexture(textureA ?? fallbackTexture, index: 0)
        encoder.setFragmentTexture(textureB ?? fallbackTexture, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: clampedW * clampedH * 4)
        bytes.withUnsafeMutableBytes { raw in
            target.getBytes(raw.baseAddress!, bytesPerRow: clampedW * 4, from: MTLRegionMake2D(0, 0, clampedW, clampedH), mipmapLevel: 0)
        }
        return PixelBuffer(width: clampedW, height: clampedH, bytes: bytes).makeCGImage()
    }

    private static func downscaleCGImage(_ cg: CGImage, width: Int, height: Int) -> CGImage? {
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: cs,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private static let fallbackMSLSource: String = """
    #include <metal_stdlib>
    using namespace metal;
    struct VertexOut { float4 position [[position]]; float2 uv; };
    struct ParityUniforms {
        float2 viewportSize; float2 texASize; float2 texBSize;
        float2 fittedOrigin; float2 fittedSize; float2 buildOffsetNorm;
        float4 trimA; float4 trimB;
        float splitPosition; float onionOpacity; float diffThreshold; float diffAmplification;
        float buildScale; float flickerShowB;
        uint mode; uint splitHorizontal; uint onionDifference; uint flickerEnabled;
        uint hasTexA; uint hasTexB; float zoom;
        uint isPremultipliedA; uint isPremultipliedB; uint isLightMode;
        uint backdropMode; uint colorBlindMode; float backingScale; uint ignoreCount;
        uint areaCount; float fadeAmount; float showDesign; float groundLevel;
        float4 buildFit;
    };
    vertex VertexOut parityVertex(uint vid [[vertex_id]]) {
        float2 p[3] = { float2(-1,-1), float2(3,-1), float2(-1,3) };
        VertexOut o; o.position = float4(p[vid], 0, 1);
        o.uv = float2((p[vid].x + 1)*0.5, 1 - (p[vid].y + 1)*0.5);
        return o;
    }
    fragment float4 parityFragment(VertexOut in [[stage_in]], constant ParityUniforms &u [[buffer(0)]],
                                   constant float4 *packed [[buffer(1)]],
                                   texture2d<float> texA [[texture(0)]], texture2d<float> texB [[texture(1)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float2 c = (in.uv - u.fittedOrigin) / max(u.fittedSize, float2(1e-5));
        if (c.x < 0 || c.x > 1 || c.y < 0 || c.y > 1) return float4(0.05, 0.055, 0.07, 1);
        float4 a = u.hasTexA ? texA.sample(s, u.trimA.xy + c * u.trimA.zw) : float4(0);
        float4 b = u.hasTexB ? texB.sample(s, u.trimB.xy + (c - u.buildOffsetNorm) * u.trimB.zw) : float4(0);
        return (in.uv.x < u.splitPosition) ? a : b;
    }
    """
}
