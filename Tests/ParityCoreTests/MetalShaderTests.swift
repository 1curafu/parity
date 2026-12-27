import Foundation
import Metal
import ParityCore
import Testing

private struct TestParityUniforms {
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
    var isLightMode: UInt32 = 0
    var backdropMode: UInt32 = 0
    var colorBlindMode: UInt32 = 0
    var backingScale: Float = 2.0
    var ignoreCount: UInt32 = 0
    var areaCount: UInt32 = 0
    var fadeAmount: Float = 1
    var showDesign: Float = 0
    var groundLevel: Float = 1
    var buildFit: SIMD4<Float> = SIMD4(0, 0, 1, 1)
}

@Suite("MetalShaders")
struct MetalShaderTests {
    @Test("Uniform layout stride is exact 192 bytes (16-byte aligned)")
    func uniformStructStride() {
        #expect(MemoryLayout<TestParityUniforms>.stride == 192)
    }

    @Test("ParityShaders.msl compiles and executes accurate Split, Premultiplied, and CIE Lab Heatmap passes on Apple Silicon GPU")
    func shadersRenderAccuratelyOnMetalGPU() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return
        }

        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let shaderURL = repoRoot.appendingPathComponent("Sources/ParityApp/Metal/ParityShaders.msl")
        let source = try String(contentsOf: shaderURL, encoding: .utf8)

        let options = MTLCompileOptions()
        options.mathMode = .fast
        let library = try device.makeLibrary(source: source, options: options)
        let vertexFn = try #require(library.makeFunction(name: "parityVertex"))
        let fragmentFn = try #require(library.makeFunction(name: "parityFragment"))

        let pipelineDesc = MTLRenderPipelineDescriptor()
        pipelineDesc.vertexFunction = vertexFn
        pipelineDesc.fragmentFunction = fragmentFn
        pipelineDesc.colorAttachments[0].pixelFormat = .rgba8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDesc)

        let w = 64
        let h = 64
        let colA = RGBAColor(r: 56, g: 189, b: 248, a: 255)
        let colB = RGBAColor(r: 80, g: 189, b: 248, a: 255)
        let cpuDeltaE = ColorMath.deltaE(colA, colB)
        #expect(cpuDeltaE > 3.0 && cpuDeltaE < 15.0)

        let texA = makeSolidTexture(device: device, width: w, height: h, color: colA)
        let texB = makeSolidTexture(device: device, width: w, height: h, color: colB)

        // 1. Verify Split Curtain renders exact A on left and exact B on right
        let splitPixels = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h,
            mode: 0, diffThreshold: 2.5, isPremulB: 0
        )
        let leftPx = splitPixels.pixel(x: 12, y: 32)
        let rightPx = splitPixels.pixel(x: 52, y: 32)
        #expect(abs(Int(leftPx.r) - Int(colA.r)) <= 1)
        #expect(abs(Int(leftPx.g) - Int(colA.g)) <= 1)
        #expect(abs(Int(leftPx.b) - Int(colA.b)) <= 1)
        #expect(abs(Int(rightPx.r) - Int(colB.r)) <= 1)
        #expect(abs(Int(rightPx.g) - Int(colB.g)) <= 1)
        #expect(abs(Int(rightPx.b) - Int(colB.b)) <= 1)

        // 2. Verify GPU CIE Lab Heatmap threshold matches CPU ColorMath.deltaE quantitatively:
        //    - When threshold < cpuDeltaE -> lights up strongly (saturated heatmap pixel, high chroma)
        //    - When threshold > cpuDeltaE -> stays dimmed grayscale reference (low saturation)
        let heatAbove = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h,
            mode: 2, diffThreshold: Float(cpuDeltaE - 1.5), isPremulB: 0
        )
        let heatBelow = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h,
            mode: 2, diffThreshold: Float(cpuDeltaE + 1.5), isPremulB: 0
        )
        let litPx = heatAbove.pixel(x: 32, y: 32)
        let dimPx = heatBelow.pixel(x: 32, y: 32)
        // A changed pixel keeps the build's exact color, a matching one turns into pale neutral grey.
        #expect(abs(Int(litPx.r) - Int(colB.r)) <= 1 && abs(Int(litPx.b) - Int(colB.b)) <= 1)
        #expect(dimPx.r == dimPx.g && dimPx.g == dimPx.b)
        #expect(Int(dimPx.r) > 200)

        // 3. Verify premultiplied translucent texture un-premultiplies cleanly on GPU
        let straightTranslucent = RGBAColor(r: 200, g: 100, b: 50, a: 128)
        let premulTranslucent = RGBAColor(r: 100, g: 50, b: 25, a: 128)
        let texStraight = makeSolidTexture(device: device, width: w, height: h, color: straightTranslucent)
        let texPremul = makeSolidTexture(device: device, width: w, height: h, color: premulTranslucent)
        let premulHeat = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texStraight, texB: texPremul, width: w, height: h,
            mode: 2, diffThreshold: 2.0, isPremulB: 1
        )
        let pPx = premulHeat.pixel(x: 32, y: 32)
        // Identical after un-premultiplying -> stays dimmed grayscale!
        #expect(abs(Int(pPx.r) - Int(pPx.g)) <= 8)

        // 4. Verify empty Welcome state (hasTexA=0, hasTexB=0) draws pure studio canvas with ZERO split line
        let emptyDark = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h,
            mode: 0, diffThreshold: 2.5, isPremulB: 0, hasTex: 0, isLightMode: 0
        )
        let emptyLight = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h,
            mode: 0, diffThreshold: 2.5, isPremulB: 0, hasTex: 0, isLightMode: 1
        )
        // Center pixel x=32 must match edge pixel x=4 (no vertical split line!)
        #expect(emptyDark.pixel(x: 32, y: 32) == emptyDark.pixel(x: 4, y: 32))
        #expect(emptyLight.pixel(x: 32, y: 32) == emptyLight.pixel(x: 4, y: 32))
        #expect(emptyLight.pixel(x: 32, y: 32).r == emptyLight.pixel(x: 32, y: 32).b)
        // 5. Verify shifted build uncovered edges & ignore masks stay dimmed (never false red) in GPU Heatmap
        let shiftedHeat = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texA, width: w, height: h,
            mode: 2, diffThreshold: 2.5, isPremulB: 0,
            buildOffsetNorm: SIMD2<Float>(0.25, 0.0)
        )
        let uncoveredLeftPx = shiftedHeat.pixel(x: 4, y: 32)
        // Left uncovered strip must stay neutral dimmed grayscale, NOT saturated crimson!
        #expect(abs(Int(uncoveredLeftPx.r) - Int(uncoveredLeftPx.g)) <= 10)

        let maskedHeat = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h,
            mode: 2, diffThreshold: Float(cpuDeltaE - 1.5), isPremulB: 0,
            ignoreRects: [SIMD4<Float>(0.0, 0.0, 1.0, 1.0)]
        )
        let maskedPx = maskedHeat.pixel(x: 32, y: 32)
        #expect(abs(Int(maskedPx.r) - Int(maskedPx.g)) <= 8)

        // 6. A whole difference area keeps the build's color, even where its pixels match.
        let half = SIMD4<Float>(0.0, 0.0, 0.5, 1.0)
        let area = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texA, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0,
            areas: [half, SIMD4<Float>(1, -1, -1, -1), .zero, SIMD4<Float>(1, -1, -1, -1)]
        )
        #expect(abs(Int(area.pixel(x: 12, y: 32).b) - Int(colA.b)) <= 1)
        #expect(area.pixel(x: 52, y: 32).r == area.pixel(x: 52, y: 32).b)

        // 7. An ignored area fades although its pixels differ. The rest keeps its color.
        let ignored = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0,
            areas: [half, SIMD4<Float>(0, -1, -1, -1), .zero, SIMD4<Float>(1, -1, -1, -1)]
        )
        #expect(ignored.pixel(x: 12, y: 32).r == ignored.pixel(x: 12, y: 32).b)
        #expect(abs(Int(ignored.pixel(x: 52, y: 32).b) - Int(colB.b)) <= 1)

        // The background around an element fades with everything else, but not inside a filled shape.
        let own = SIMD4<Float>(Float(colA.r) / 255, Float(colA.g) / 255, Float(colA.b) / 255, 0)
        let paint = SIMD4<Float>(1, own.x, own.y, own.z), all = SIMD4<Float>(0, 0, 1, 1)
        let background = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texA, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0,
            areas: [all, paint, SIMD4<Float>(0.5, 0, 0.5, 1), SIMD4<Float>(1, -1, -1, -1)]
        )
        #expect(background.pixel(x: 12, y: 32).r == background.pixel(x: 12, y: 32).b)
        #expect(abs(Int(background.pixel(x: 48, y: 32).b) - Int(colA.b)) <= 1)

        // 8. Nothing fades while the pictures match, and holding shows the exact design.
        let calm = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h, mode: 2, diffThreshold: 100, isPremulB: 0, fade: 0
        )
        #expect(abs(Int(calm.pixel(x: 32, y: 32).r) - Int(colB.r)) <= 1)
        let held = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0, showDesign: 1
        )
        #expect(abs(Int(held.pixel(x: 32, y: 32).r) - Int(colA.r)) <= 1)

        // 9. The picture's own background dissolves into the paper of the window, light or dark.
        let page = RGBAColor(r: 247, g: 243, b: 236, a: 255), texPage = makeSolidTexture(device: device, width: w, height: h, color: page)
        let ground = (0.299 * Float(page.r) + 0.587 * Float(page.g) + 0.114 * Float(page.b)) / 255
        for (light, paper) in [(UInt32(1), 255), (0, 34)] {
            let gone = try renderOffscreen(
                device: device, queue: queue, pipeline: pipeline,
                texA: texPage, texB: texPage, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0, isLightMode: light, ground: ground
            )
            #expect(abs(Int(gone.pixel(x: 32, y: 32).r) - paper) <= 1)
        }

        // Words of a light page keep a piece of it on dark paper, and only there.
        let pagePaint = SIMD4<Float>(1, Float(page.r) / 255, Float(page.g) / 255, Float(page.b) / 255)
        for (light, expected) in [(UInt32(1), 255), (0, 247)] {
            let words = try renderOffscreen(
                device: device, queue: queue, pipeline: pipeline,
                texA: texPage, texB: texPage, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0, isLightMode: light, ground: ground,
                areas: [all, pagePaint, .zero, SIMD4<Float>(1, -1, -1, -1)]
            )
            #expect(abs(Int(words.pixel(x: 32, y: 32).r) - expected) <= 1)
        }

        // 10. The heat map has one color and nothing where both pictures are the same.
        let heat = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texB, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0, alternative: 1
        ).pixel(x: 32, y: 32)
        #expect(heat.b > heat.g && heat.g > heat.r)

        // One even tint for a filled area, by how far apart it is, and its wording on top.
        let fill = SIMD4<Float>(0.6, Float(colA.r) / 255, Float(colA.g) / 255, Float(colA.b) / 255)
        let tinted = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texA, width: w, height: h, mode: 2, diffThreshold: 2.5, isPremulB: 0, alternative: 1,
            areas: [all, pagePaint, all, fill]
        ).pixel(x: 32, y: 32)
        #expect(tinted.b > tinted.g && tinted.g > tinted.r)

        // 11. Side by side, above each other: the design in the upper half.
        let above = try renderOffscreen(
            device: device, queue: queue, pipeline: pipeline,
            texA: texA, texB: texPage, width: w, height: h, mode: 3, diffThreshold: 2.5, isPremulB: 0, stacked: 1
        )
        #expect(abs(Int(above.pixel(x: 60, y: 8).r) - Int(colA.r)) <= 1)
        #expect(abs(Int(above.pixel(x: 4, y: 56).r) - Int(page.r)) <= 1)
    }

    private func makeSolidTexture(device: MTLDevice, width: Int, height: Int, color: RGBAColor) -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        let tex = device.makeTexture(descriptor: desc)!
        let buf = PixelBuffer.solid(width: width, height: height, color: color)
        buf.bytes.withUnsafeBytes { raw in
            tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: width * 4)
        }
        return tex
    }

    private func renderOffscreen(
        device: MTLDevice,
        queue: MTLCommandQueue,
        pipeline: MTLRenderPipelineState,
        texA: MTLTexture,
        texB: MTLTexture,
        width: Int,
        height: Int,
        mode: UInt32,
        diffThreshold: Float,
        isPremulB: UInt32,
        hasTex: UInt32 = 1,
        isLightMode: UInt32 = 1,
        ground: Float = 1,
        alternative: UInt32 = 0,
        stacked: UInt32 = 0,
        buildOffsetNorm: SIMD2<Float> = SIMD2<Float>(0, 0),
        ignoreRects: [SIMD4<Float>] = [],
        areas: [SIMD4<Float>] = [],
        fade: Float = 1,
        showDesign: Float = 0
    ) throws -> PixelBuffer {
        let outDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        outDesc.usage = [.renderTarget, .shaderRead]
        outDesc.storageMode = .shared
        let target = device.makeTexture(descriptor: outDesc)!

        let passDesc = MTLRenderPassDescriptor()
        passDesc.colorAttachments[0].texture = target
        passDesc.colorAttachments[0].loadAction = .clear
        passDesc.colorAttachments[0].storeAction = .store

        var uniforms = TestParityUniforms(
            viewportSize: SIMD2<Float>(Float(width), Float(height)),
            texASize: SIMD2<Float>(Float(width), Float(height)),
            texBSize: SIMD2<Float>(Float(width), Float(height)),
            fittedOrigin: SIMD2<Float>(0, 0),
            fittedSize: SIMD2<Float>(1, 1),
            buildOffsetNorm: buildOffsetNorm,
            trimA: SIMD4<Float>(0, 0, 1, 1),
            trimB: SIMD4<Float>(0, 0, 1, 1),
            splitPosition: 0.5,
            onionOpacity: 0.5,
            diffThreshold: diffThreshold,
            diffAmplification: 3.0,
            buildScale: 1.0,
            flickerShowB: 0,
            mode: mode,
            splitHorizontal: stacked,
            onionDifference: alternative,
            flickerEnabled: 0,
            hasTexA: hasTex,
            hasTexB: hasTex,
            zoom: 1.0,
            isPremultipliedA: 0,
            isPremultipliedB: isPremulB,
            isLightMode: isLightMode,
            ignoreCount: UInt32(ignoreRects.count),
            areaCount: UInt32(areas.count / 4),
            fadeAmount: fade,
            showDesign: showDesign,
            groundLevel: ground
        )

        var packedIgnores = ignoreRects + areas + [SIMD4<Float>(0, 0, 0, 0)]
        let cmd = queue.makeCommandBuffer()!
        let enc = cmd.makeRenderCommandEncoder(descriptor: passDesc)!
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<TestParityUniforms>.stride, index: 0)
        enc.setFragmentBytes(&packedIgnores, length: MemoryLayout<SIMD4<Float>>.stride * packedIgnores.count, index: 1)
        enc.setFragmentTexture(texA, index: 0)
        enc.setFragmentTexture(texB, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { raw in
            target.getBytes(raw.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return PixelBuffer(width: width, height: height, bytes: bytes)
    }
}
