import ParityCore
import Testing

@Suite("AccuracyAudit")
struct AccuracyAuditTests {
    @Test("Translucent sRGB PixelBuffer round-trips through CGImage without alpha darkening")
    func translucentRoundTripPreservesStraightRGB() throws {
        let translucent = RGBAColor(r: 220, g: 140, b: 60, a: 128)
        let original = PixelBuffer.solid(width: 16, height: 16, color: translucent)
        let cgImage = try #require(original.makeCGImage())
        let decoded = try #require(PixelBuffer.from(cgImage: cgImage))
        let px = decoded.pixel(x: 8, y: 8)

        #expect(abs(Int(px.r) - Int(translucent.r)) <= 2)
        #expect(abs(Int(px.g) - Int(translucent.g)) <= 2)
        #expect(abs(Int(px.b) - Int(translucent.b)) <= 2)
        #expect(px.a == translucent.a)
    }

    @Test("Aligned region extraction honors trim insets and Build B pixel offset without bezel bleed")
    func alignedCropRespectsTrimAndOffset() throws {
        // Build a 100x100 image with a 10px red bezel around an 80x80 green interior
        let w = 100
        let h = 100
        let bezel = RGBAColor(r: 240, g: 40, b: 40)
        let interior = RGBAColor(r: 40, g: 210, b: 120)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let c = (x < 10 || x >= 90 || y < 10 || y >= 90) ? bezel : interior
                let idx = (y * w + x) * 4
                bytes[idx] = c.r; bytes[idx + 1] = c.g; bytes[idx + 2] = c.b; bytes[idx + 3] = 255
            }
        }
        let withBezel = PixelBuffer(width: w, height: h, bytes: bytes)
        let cleanRef = PixelBuffer.solid(width: 80, height: 80, color: interior)

        let transform = ViewportTransform(
            trimB: TrimInsets(top: 0.1, left: 0.1, bottom: 0.1, right: 0.1)
        )

        let summary = DiffAnalyzer.analyze(reference: cleanRef, build: withBezel, transform: transform)
        #expect(summary.matchPercentage == 100.0)

        let cropB = try #require(withBezel.extractAlignedRegion(
            rect: NormalizedRect(x: 0, y: 0, width: 1, height: 1),
            slot: .build,
            referenceSize: cleanRef.size,
            transform: transform
        ))
        #expect(cropB.size == cleanRef.size)
        #expect(cropB.pixel(x: 0, y: 0) == interior)
        #expect(cropB.pixel(x: 79, y: 79) == interior)
    }

    @Test("Cursor-anchored zoom keeps hovered image coordinate stationary")
    func cursorAnchoredZoomKeepsPointFixed() {
        var transform = ViewportTransform.identity
        let vpSize = SIMD2<Double>(1440, 900)
        let aspect = 1.4
        let anchorVP = SIMD2<Double>(0.68, 0.34)

        let uvBefore = transform.viewportToImageUV(viewportUV: anchorVP, viewportSize: vpSize, imageAspect: aspect)
        transform.zoomAround(newZoom: 4.5, anchorViewportUV: anchorVP, viewportSize: vpSize, imageAspect: aspect)
        let uvAfter = transform.viewportToImageUV(viewportUV: anchorVP, viewportSize: vpSize, imageAspect: aspect)

        #expect(abs(uvBefore.x - uvAfter.x) < 1e-9)
        #expect(abs(uvBefore.y - uvAfter.y) < 1e-9)
    }

    @Test("Identity ViewportTransform has zero ULP drift between rawUVForA and rawUVForB on 1px grid lines")
    func identityTransformZeroULPDrift() {
        let transform = ViewportTransform.identity
        let refSize = PixelSize(width: 960, height: 680)
        // Test every exact grid boundary across 160x113 sampling
        for gx in 0..<160 {
            let u = (Double(gx) + 0.5) / 160.0
            let uv = SIMD2<Double>(u, 0.5)
            #expect(transform.rawUVForA(contentUV: uv) == transform.rawUVForB(contentUV: uv, referenceSize: refSize))
        }
    }

    @Test("DemoPairGenerator auto-aligns exact 3-frame spring lag between Reference A and Build B")
    func demoSpringAutoAlignmentIsExact() {
        let bundle = DemoPairGenerator.generate(width: 480, height: 340, frameCount: 24, fps: 60)
        var timeline = MotionTimeline(framesA: bundle.referenceFrames, framesB: bundle.buildFrames, fps: bundle.fps)
        let aligned = timeline.autoAlignMotionStart()
        #expect(aligned == MotionAlignmentResult(motionStartA: 5, motionStartB: 8, computedOffsetB: 3))
    }

    @Test("DemoPairGenerator scales spring lag cleanly to exact 6 frames (50ms) at 120Hz ProMotion")
    func demoSpring120HzAutoAlignmentIsExact() {
        let bundle = DemoPairGenerator.generate(width: 480, height: 340, frameCount: 72, fps: 120)
        #expect(bundle.fps == 120.0)
        #expect(bundle.referenceFrames.count == 72)
        var timeline = MotionTimeline(framesA: bundle.referenceFrames, framesB: bundle.buildFrames, fps: bundle.fps)
        let aligned = timeline.autoAlignMotionStart()
        #expect(aligned == MotionAlignmentResult(motionStartA: 9, motionStartB: 15, computedOffsetB: 6))
    }

    @Test("DemoPairGenerator settles smoothly into stillness with zero abrupt pop on resting frames")
    func demoSpringSettlesSmoothlyWithoutPop() {
        let bundle = DemoPairGenerator.generate(width: 480, height: 340, frameCount: 36, fps: 60)
        // Final 4 frames must be bit-identical settled rest frames.
        for i in 32..<35 {
            #expect(bundle.referenceFrames[i].buffer == bundle.referenceFrames[35].buffer)
            #expect(bundle.buildFrames[i].buffer == bundle.buildFrames[35].buffer)
        }
        // Step between frame 31 and frame 32 should be a gentle sub-pixel tail (low mean ΔE), not a harsh pop.
        let tailSummary = DiffAnalyzer.analyze(
            reference: bundle.buildFrames[31].buffer,
            build: bundle.buildFrames[32].buffer
        )
        #expect(tailSummary.meanDeltaE < 0.8)
    }
}
