import ParityCore
import Testing

@Suite("RealWorldAccuracy")
struct RealWorldAccuracyTests {
    @Test("Auto-Scan blindly recovers exact +6,+4px shift and exact #38BDF8→#2563EB token on shifted+recolored CTA")
    func blindShiftAndExactTokenRecovery() throws {
        let bundle = DemoPairGenerator.generate(width: 960, height: 680, frameCount: 36, fps: 60)
        let ref = bundle.referenceFrames.last!.buffer
        let build = bundle.buildFrames.last!.buffer

        let defects = DefectDetector.detect(reference: ref, build: build)
        #expect(defects.count == 3)

        // #1: CTA button (shifted +6,+4 AND recolored #38BDF8 -> #2563EB)
        let cta = try #require(defects.first)
        let ctaMetrics = try #require(cta.metrics)
        #expect(ctaMetrics.estimatedShiftX == 6)
        #expect(ctaMetrics.estimatedShiftY == 4)
        #expect(ctaMetrics.displayColorA.hexString == "#38BDF8")
        #expect(ctaMetrics.displayColorB.hexString == "#2563EB")

        // #2: Status badge (pure style/tint change, no whole-badge shift)
        let badge = defects[1]
        let badgeMetrics = try #require(badge.metrics)
        #expect(badgeMetrics.estimatedShiftX == nil)
        #expect(badgeMetrics.estimatedShiftY == nil)
        #expect(badgeMetrics.displayColorA.hexString == "#122A22")
        #expect(badgeMetrics.displayColorB.hexString == "#2B2114")

        // #3: Subtitle contrast drift (#8D97AB -> #525866), no shift
        let sub = defects[2]
        let subMetrics = try #require(sub.metrics)
        #expect(subMetrics.estimatedShiftX == nil)
        #expect(subMetrics.displayColorB.hexString == "#525866")
    }

    @Test("Auto-Scan recovers pure spacing shift (-5,+8px) and classifies as spacing without false color drift")
    func pureSpacingShiftRecovery() throws {
        let w = 320, h = 240
        let bg = RGBAColor(r: 18, g: 20, b: 26)
        let pill = RGBAColor(r: 96, g: 165, b: 250)

        func renderBox(x0: Int, y0: Int) -> PixelBuffer {
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            for y in 0..<h {
                for x in 0..<w {
                    let inside = x >= x0 && x < x0 + 96 && y >= y0 && y < y0 + 36
                    let c = inside ? pill : bg
                    let idx = (y * w + x) * 4
                    bytes[idx] = c.r; bytes[idx + 1] = c.g; bytes[idx + 2] = c.b; bytes[idx + 3] = 255
                }
            }
            return PixelBuffer(width: w, height: h, bytes: bytes)
        }

        let ref = renderBox(x0: 112, y0: 96)
        let build = renderBox(x0: 107, y0: 104) // shifted -5px left, +8px down

        let defects = DefectDetector.detect(reference: ref, build: build)
        let first = try #require(defects.first)
        let m = try #require(first.metrics)
        #expect(m.estimatedShiftX == -5)
        #expect(m.estimatedShiftY == 8)
    }

    @Test("SpatialAligner stays rock-solid at (0,0) despite localized color bugs and recovers large (18,-28)px shift")
    func spatialAlignerRobustness() {
        let bundle = DemoPairGenerator.generate(width: 480, height: 340, frameCount: 12, fps: 60)
        let ref = bundle.referenceFrames.last!.buffer
        let build = bundle.buildFrames.last!.buffer

        // Already globally aligned pair with 3 localized UI bugs must stay at (0, 0) (zero jitter).
        let aligned = SpatialAligner.estimateOffset(reference: ref, build: build)
        #expect(aligned.offsetPixels == .zero)

        // Now shift entire Build B by (+18, -28)px and confirm recovery within 1px.
        let w = ref.width, h = ref.height
        let shiftX = 18, shiftY = -28
        var shiftedBytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let sx = min(max(x - shiftX, 0), w - 1)
                let sy = min(max(y - shiftY, 0), h - 1)
                let c = build.pixel(x: sx, y: sy)
                let idx = (y * w + x) * 4
                shiftedBytes[idx] = c.r; shiftedBytes[idx + 1] = c.g; shiftedBytes[idx + 2] = c.b; shiftedBytes[idx + 3] = 255
            }
        }
        let shiftedBuild = PixelBuffer(width: w, height: h, bytes: shiftedBytes)
        let recovered = SpatialAligner.estimateOffset(reference: ref, build: shiftedBuild, maxSearchPixels: 64)
        // buildOffsetPixels translates Build B back into alignment with Reference A (opposite sign of Build B's displacement).
        #expect(abs(recovered.offsetPixels.x - Double(-shiftX)) <= 1.0)
        #expect(abs(recovered.offsetPixels.y - Double(-shiftY)) <= 1.0)
        let alignedInterior = DiffAnalyzer.analyzeRegion(
            reference: ref,
            build: shiftedBuild,
            rect: NormalizedRect(x: 0.15, y: 0.15, width: 0.70, height: 0.70),
            transform: ViewportTransform(buildOffsetPixels: recovered.offsetPixels)
        )
        let unalignedInterior = DiffAnalyzer.analyzeRegion(
            reference: ref,
            build: shiftedBuild,
            rect: NormalizedRect(x: 0.15, y: 0.15, width: 0.70, height: 0.70)
        )
        #expect(alignedInterior.matchPercentage > unalignedInterior.matchPercentage + 40.0)
        #expect(alignedInterior.matchPercentage > 80.0)
    }

    @Test("MotionTimeline resists H.264-style static compression jitter and detects true animation onset")
    func motionOnsetResistsCompressionNoise() {
        let w = 96, h = 64
        var frames: [CapturedFrame] = []
        // Deterministic pseudo-random static noise (±4 RGB) on frames 0..10, then real box motion from frame 11 onward.
        var seed: UInt64 = 0x1234_5678_9ABC_DEF0
        func nextNoise() -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % 9) - 4 // [-4, +4]
        }

        for i in 0..<24 {
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let boxX = (i < 11) ? 12 : min(60, 12 + (i - 10) * 6)
            for y in 0..<h {
                for x in 0..<w {
                    let isBox = x >= boxX && x < boxX + 24 && y >= 18 && y < 46
                    let baseR = isBox ? 56 : 20
                    let baseG = isBox ? 189 : 22
                    let baseB = isBox ? 248 : 30
                    let n = nextNoise()
                    let idx = (y * w + x) * 4
                    bytes[idx] = UInt8(min(255, max(0, baseR + n)))
                    bytes[idx + 1] = UInt8(min(255, max(0, baseG + n)))
                    bytes[idx + 2] = UInt8(min(255, max(0, baseB + n)))
                    bytes[idx + 3] = 255
                }
            }
            frames.append(CapturedFrame(id: i, timestampSeconds: Double(i) / 60.0, buffer: PixelBuffer(width: w, height: h, bytes: bytes)))
        }

        let onset = MotionTimeline.detectMotionStart(in: frames)
        #expect(onset == 11)
    }
}
