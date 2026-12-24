import Foundation
import ParityCore
import Testing

@Suite("ProEngines")
struct ProEnginesTests {
    @Test("DefectDetector automatically locates distinct localized visual defect clusters")
    func defectDetectorFindsDistinctClusters() {
        let w = 200
        let h = 200
        let bg = RGBAColor(r: 18, g: 20, b: 26)
        let bugA = RGBAColor(r: 56, g: 189, b: 248)
        let bugB = RGBAColor(r: 245, g: 158, b: 11)

        let ref = PixelBuffer.solid(width: w, height: h, color: bg)
        var bytes = ref.bytes
        // Cluster 1: top-left 28x24 box
        for y in 20..<44 {
            for x in 18..<46 {
                let idx = (y * w + x) * 4
                bytes[idx] = bugA.r; bytes[idx + 1] = bugA.g; bytes[idx + 2] = bugA.b; bytes[idx + 3] = 255
            }
        }
        // Cluster 2: bottom-right 34x26 box
        for y in 148..<174 {
            for x in 140..<174 {
                let idx = (y * w + x) * 4
                bytes[idx] = bugB.r; bytes[idx + 1] = bugB.g; bytes[idx + 2] = bugB.b; bytes[idx + 3] = 255
            }
        }
        let build = PixelBuffer(width: w, height: h, bytes: bytes)

        let defects = DefectDetector.detect(reference: ref, build: build)
        #expect(defects.count == 2)
        // Ranked by impact: larger bottom-right cluster first or both present with high ΔE
        for d in defects {
            #expect(d.metrics != nil)
            #expect((d.metrics?.meanDeltaE ?? 0) > 10.0)
        }
    }

    @Test("SpatialAligner recovers exact 2D pixel shift between reference and shifted build")
    func spatialAlignerRecoversExactOffset() {
        let w = 160
        let h = 120
        let bg = RGBAColor(r: 16, g: 18, b: 22)
        let fg = RGBAColor(r: 240, g: 242, b: 248)

        var bytesA = [UInt8](repeating: 0, count: w * h * 4)
        var bytesB = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let idx = (y * w + x) * 4
                bytesA[idx] = bg.r; bytesA[idx + 1] = bg.g; bytesA[idx + 2] = bg.b; bytesA[idx + 3] = 255
                bytesB[idx] = bg.r; bytesB[idx + 1] = bg.g; bytesB[idx + 2] = bg.b; bytesB[idx + 3] = 255
            }
        }

        // Draw asymmetric L-shaped feature at (44, 34) in A and shifted by (+9px, -6px) in B
        let shiftX = 9
        let shiftY = -6
        for y in 34..<84 {
            for x in 44..<94 {
                let isFeature = (x < 58) || (y > 68)
                guard isFeature else { continue }
                let idxA = (y * w + x) * 4
                bytesA[idxA] = fg.r; bytesA[idxA + 1] = fg.g; bytesA[idxA + 2] = fg.b; bytesA[idxA + 3] = 255
                let bx = x + shiftX
                let by = y + shiftY
                if bx >= 0 && bx < w && by >= 0 && by < h {
                    let idxB = (by * w + bx) * 4
                    bytesB[idxB] = fg.r; bytesB[idxB + 1] = fg.g; bytesB[idxB + 2] = fg.b; bytesB[idxB + 3] = 255
                }
            }
        }

        let bufA = PixelBuffer(width: w, height: h, bytes: bytesA)
        let bufB = PixelBuffer(width: w, height: h, bytes: bytesB)

        let res = SpatialAligner.estimateOffset(reference: bufA, build: bufB, maxSearchPixels: 24)
        // Compensating shift to bring B back onto A is (-9, +6)
        #expect(abs(res.offsetPixels.x - Double(-shiftX)) <= 1.0)
        #expect(abs(res.offsetPixels.y - Double(-shiftY)) <= 1.0)
        #expect(res.scoreAfter < res.scoreBefore)
    }

    @Test("MeasurementItem computes exact pixel deltas and formats clean badges")
    func caliperMeasurementMath() {
        let size = PixelSize(width: 1000, height: 500)
        let horiz = MeasurementItem(startUV: SIMD2<Double>(0.1, 0.5), endUV: SIMD2<Double>(0.25, 0.5))
        let hm = horiz.pixelMetrics(in: size)
        #expect(hm.x1 == 100 && hm.x2 == 250)
        #expect(abs(hm.distance - 150.0) < 1e-6)
        #expect(hm.compactBadge == "150px W")

        let diag = MeasurementItem(startUV: SIMD2<Double>(0.0, 0.0), endUV: SIMD2<Double>(0.03, 0.08))
        let dm = diag.pixelMetrics(in: size)
        #expect(abs(dm.dx - 30.0) < 1e-6)
        #expect(abs(dm.dy - 40.0) < 1e-6)
        #expect(abs(dm.distance - 50.0) < 1e-6)
    }

    @Test("ParitySessionDocument round-trips cleanly through JSON")
    func sessionDocumentRoundTrip() throws {
        let doc = ParitySessionDocument(
            sourceA: SourceDescriptor(slot: .reference, kind: .imageFile(path: "/tmp/a.png"), displayName: "a.png", pixelSize: PixelSize(width: 960, height: 680)),
            sourceB: SourceDescriptor(slot: .build, kind: .imageFile(path: "/tmp/b.png"), displayName: "b.png", pixelSize: PixelSize(width: 960, height: 680)),
            mode: .diffHeatmap,
            transform: ViewportTransform(zoom: 2.0, buildOffsetPixels: SIMD2<Double>(-4, 3)),
            devicePreset: .iphonePro,
            trimPresetA: .none,
            trimPresetB: .iosSimulatorBezel,
            onionOpacity: 0.45,
            onionStyle: .difference,
            diffThreshold: 3.0,
            diffAmplification: 4.0,
            flickerHz: 5.0,
            emulateReducedMotion: true,
            annotations: [AnnotationItem(index: 1, title: "CTA shift", rect: NormalizedRect(x: 0.2, y: 0.7, width: 0.5, height: 0.1))],
            measurements: [MeasurementItem(startUV: SIMD2<Double>(0.1, 0.1), endUV: SIMD2<Double>(0.3, 0.1))],
            checklist: [ComponentCheckItem(name: "CTA", verdict: .differs)],
            notes: "Verify dark & light"
        )
        let data = try doc.encodeJSON()
        let decoded = try ParitySessionDocument.decodeJSON(data)
        #expect(decoded.mode == .diffHeatmap)
        #expect(decoded.transform.buildOffsetPixels == SIMD2<Double>(-4, 3))
        #expect(decoded.annotations.count == 1)
        #expect(decoded.measurements.count == 1)
        #expect(decoded.checklist.first?.verdict == .differs)
    }

    @Test("MotionTimeline divergence curve locates peak spring overshoot frame")
    func motionDivergenceCurveFindsPeak() {
        let bundle = DemoPairGenerator.generate(width: 320, height: 220, frameCount: 36, fps: 60)
        let timeline = MotionTimeline(framesA: bundle.referenceFrames, framesB: bundle.buildFrames, fps: 60)
        let curve = timeline.frameDivergenceCurve(sampleGrid: 24)
        #expect(curve.count == 36)
        let peak = timeline.peakDivergenceFrame(sampleGrid: 24)
        #expect(peak != nil)
        // Peak divergence happens during active spring lag/overshoot (before settled frames 32..35)
        if let peak {
            #expect(peak >= 4 && peak < 32)
            #expect(curve[peak] > curve[35])
        }
    }
}
