import ParityCore
import Testing

@Suite("DiffAnalyzer")
struct DiffAnalyzerTests {
    @Test("Identical buffers yield 100% match and no diff bounding box")
    func identicalBuffers() {
        let a = PixelBuffer.solid(width: 64, height: 64, color: RGBAColor(r: 20, g: 24, b: 32))
        let summary = DiffAnalyzer.analyze(reference: a, build: a)
        #expect(summary.matchPercentage == 100.0)
        #expect(summary.changedPixels == 0)
        #expect(summary.diffBoundingBox == nil)
        #expect(!summary.sizeMismatch)
    }

    @Test("Localized quadrant change is detected in both global and regional analysis")
    func localizedDifference() {
        let w = 64
        let h = 64
        let base = RGBAColor(r: 18, g: 20, b: 28)
        let accent = RGBAColor(r: 245, g: 158, b: 11)

        let ref = PixelBuffer.solid(width: w, height: h, color: base)
        var bytes = ref.bytes
        // Paint bottom-right quadrant [32..64, 32..64]
        for y in 32..<h {
            for x in 32..<w {
                let idx = (y * w + x) * 4
                bytes[idx] = accent.r
                bytes[idx + 1] = accent.g
                bytes[idx + 2] = accent.b
                bytes[idx + 3] = accent.a
            }
        }
        let build = PixelBuffer(width: w, height: h, bytes: bytes)

        let summary = DiffAnalyzer.analyze(reference: ref, build: build, thresholdDeltaE: 2.5)
        #expect(abs(summary.matchPercentage - 75.0) < 1.5)
        #expect(summary.diffBoundingBox != nil)
        if let bbox = summary.diffBoundingBox {
            #expect(bbox.x >= 0.45 && bbox.y >= 0.45)
        }

        // Top-left quadrant should still be 100% match
        let cleanRegion = DiffAnalyzer.analyzeRegion(
            reference: ref,
            build: build,
            rect: NormalizedRect(x: 0, y: 0, width: 0.45, height: 0.45)
        )
        #expect(cleanRegion.matchPercentage == 100.0)

        // Bottom-right quadrant should be 0% match with accurate average colors
        let dirtyRegion = DiffAnalyzer.analyzeRegion(
            reference: ref,
            build: build,
            rect: NormalizedRect(x: 0.55, y: 0.55, width: 0.40, height: 0.40)
        )
        #expect(dirtyRegion.matchPercentage == 0.0)
        #expect(dirtyRegion.averageColorA == base)
        #expect(dirtyRegion.averageColorB == accent)
    }

    @Test("Alignment offset compensates shifted build image")
    func alignmentOffsetCompensatesShift() {
        let w = 60
        let h = 40
        var bytesA = [UInt8](repeating: 0, count: w * h * 4)
        var bytesB = [UInt8](repeating: 0, count: w * h * 4)

        // Draw a white 10x10 square at x=20 in A, and x=24 in B (shifted +4px right)
        for y in 10..<20 {
            for x in 20..<30 {
                let idxA = (y * w + x) * 4
                bytesA[idxA] = 255; bytesA[idxA + 1] = 255; bytesA[idxA + 2] = 255; bytesA[idxA + 3] = 255
                let idxB = (y * w + (x + 4)) * 4
                bytesB[idxB] = 255; bytesB[idxB + 1] = 255; bytesB[idxB + 2] = 255; bytesB[idxB + 3] = 255
            }
        }
        let bufA = PixelBuffer(width: w, height: h, bytes: bytesA)
        let bufB = PixelBuffer(width: w, height: h, bytes: bytesB)

        let unaligned = DiffAnalyzer.analyze(reference: bufA, build: bufB)
        #expect(unaligned.changedPixels > 0)

        // Shifting B left by -4px aligns the squares back on top of each other
        let alignedTransform = ViewportTransform(buildOffsetPixels: SIMD2<Double>(-4, 0))
        let aligned = DiffAnalyzer.analyze(reference: bufA, build: bufB, transform: alignedTransform)
        #expect(aligned.changedPixels < unaligned.changedPixels)
        #expect(aligned.matchPercentage > 99.0)
    }

    @Test("DemoPairGenerator produces non-empty pair with measurable defects")
    func demoPairIntegrity() {
        let bundle = DemoPairGenerator.generate(width: 480, height: 340, frameCount: 16, fps: 60)
        #expect(bundle.referenceFrames.count == 16)
        #expect(bundle.buildFrames.count == 16)
        #expect(bundle.suggestedAnnotations.count == 2)

        let summary = DiffAnalyzer.analyze(
            reference: bundle.referenceFrames.last!.buffer,
            build: bundle.buildFrames.last!.buffer
        )
        #expect(summary.matchPercentage < 99.5)
        #expect(summary.matchPercentage > 50.0)
    }
}
