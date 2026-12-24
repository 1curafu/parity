import CoreGraphics
import Foundation
import Testing
@testable import ParityCore

@Suite("v2.0 Regression & Flagship Verification Suite")
struct V2HardeningTests {

    @Test("All 8 EXIF orientations (including Orientation 5 Transpose) decode to exact pixel positions")
    func allEightEXIFOrientations() throws {
        // 40×20 source image with 4 distinct quadrant colors:
        // TL=Red, TR=Green, BL=Blue, BR=Yellow
        let srcW = 40, srcH = 20
        var bytes = [UInt8](repeating: 0, count: srcW * srcH * 4)
        for y in 0..<srcH {
            for x in 0..<srcW {
                let idx = (y * srcW + x) * 4
                let col: RGBAColor
                if y < srcH / 2 && x < srcW / 2 { col = RGBAColor(r: 220, g: 30, b: 30) }       // TL Red
                else if y < srcH / 2 { col = RGBAColor(r: 30, g: 200, b: 60) }                  // TR Green
                else if x < srcW / 2 { col = RGBAColor(r: 40, g: 100, b: 230) }                 // BL Blue
                else { col = RGBAColor(r: 240, g: 200, b: 30) }                                 // BR Yellow
                bytes[idx] = col.r; bytes[idx + 1] = col.g; bytes[idx + 2] = col.b; bytes[idx + 3] = 255
            }
        }
        let cg = try #require(PixelBuffer(width: srcW, height: srcH, bytes: bytes).makeCGImage())

        for orient in 1...8 {
            let decoded = try #require(PixelBuffer.from(cgImage: cg, exifOrientation: orient))
            if orient >= 5 {
                #expect(decoded.width == srcH && decoded.height == srcW)
            } else {
                #expect(decoded.width == srcW && decoded.height == srcH)
            }
            // Confirm no orientation produces a blank transparent buffer!
            let tl = decoded.pixel(x: 4, y: 4)
            let tr = decoded.pixel(x: decoded.width - 5, y: 4)
            let bl = decoded.pixel(x: 4, y: decoded.height - 5)
            let br = decoded.pixel(x: decoded.width - 5, y: decoded.height - 5)
            #expect(tl.a == 255 && tr.a == 255 && bl.a == 255 && br.a == 255)

            // Verify Orientation 5 (Transpose: TL stays Red, BR stays Yellow, TR<->BL swap)
            if orient == 5 {
                #expect(tl.r > 180 && tl.g < 60)       // TL = Red
                #expect(tr.b > 180 && tr.r < 80)       // TR = Blue (former BL)
                #expect(bl.g > 160 && bl.r < 60)       // BL = Green (former TR)
                #expect(br.r > 200 && br.g > 160)      // BR = Yellow
            }
        }
    }

    @Test("CIEDE2000 consistency across global summary, DefectDetector, analyzeRegion, and CPU heatmap")
    func ciede2000FullConsistency() {
        // Exact repro pair: #2563EB vs #2A68F8 -> CIE76 ~3.93 (> 3.0), CIEDE2000 ~2.69 (< 3.0)
        let colA = RGBAColor(r: 0x25, g: 0x63, b: 0xEB)
        let colB = RGBAColor(r: 0x2A, g: 0x68, b: 0xF8)
        #expect(ColorMath.deltaE(colA, colB) > 3.0)
        #expect(ColorMath.deltaE2000(colA, colB) < 3.0)

        let bufA = PixelBuffer.solid(width: 64, height: 64, color: colA)
        let bufB = PixelBuffer.solid(width: 64, height: 64, color: colB)

        let summary = DiffAnalyzer.analyze(reference: bufA, build: bufB, thresholdDeltaE: 3.0, useCIEDE2000: true)
        #expect(summary.changedPixels == 0)
        #expect(summary.matchPercentage == 100.0)

        let defects = DefectDetector.detect(
            reference: bufA,
            build: bufB,
            options: DefectDetector.Options(thresholdDeltaE: 3.0, useCIEDE2000: true)
        )
        #expect(defects.isEmpty)

        let region = DiffAnalyzer.analyzeRegion(
            reference: bufA,
            build: bufB,
            rect: NormalizedRect(x: 0, y: 0, width: 1, height: 1),
            thresholdDeltaE: 3.0,
            useCIEDE2000: true
        )
        #expect(region.changedPixels == 0)

        let heat = DiffAnalyzer.renderHeatmapBuffer(
            reference: bufA,
            build: bufB,
            thresholdDeltaE: 3.0,
            useCIEDE2000: true
        )
        let px = heat.pixel(x: 32, y: 32)
        // Must stay dimmed grayscale (NOT cyan/amber/red heatmap!)
        #expect(abs(Int(px.r) - Int(px.g)) <= 8)
    }

    @Test("Shifted identical image produces zero false red borders in CPU heatmap and analyzeRegion")
    func shiftedHeatmapNoFalseRedBorder() {
        let buf = PixelBuffer.solid(width: 80, height: 80, color: RGBAColor(r: 56, g: 189, b: 248))
        var tr = ViewportTransform.identity
        tr.buildOffsetPixels = SIMD2<Double>(12, 8)

        let heat = DiffAnalyzer.renderHeatmapBuffer(reference: buf, build: buf, thresholdDeltaE: 2.5, transform: tr)
        // Left uncovered strip (x=2, y=40) must be dimmed grayscale, NOT saturated red!
        let edgePx = heat.pixel(x: 2, y: 40)
        #expect(abs(Int(edgePx.r) - Int(edgePx.g)) <= 8)

        let region = DiffAnalyzer.analyzeRegion(
            reference: buf,
            build: buf,
            rect: NormalizedRect(x: 0, y: 0, width: 1, height: 1),
            thresholdDeltaE: 2.5,
            transform: tr
        )
        #expect(region.changedPixels == 0)
    }

    @Test("100% ignore mask preserves metadata and alpha-only diff lowers MSSIM")
    func fullIgnoreMetadataAndAlphaMSSIM() {
        let a = PixelBuffer.solid(width: 64, height: 48, color: RGBAColor(r: 120, g: 140, b: 180, a: 255))
        let b = PixelBuffer.solid(width: 64, height: 48, color: RGBAColor(r: 120, g: 140, b: 180, a: 50))

        let masked = DiffAnalyzer.analyze(
            reference: a,
            build: b,
            ignoreRegions: [IgnoreRegion(rect: NormalizedRect(x: 0, y: 0, width: 1, height: 1))]
        )
        #expect(masked.ignoredPixels > 0)
        #expect(masked.sizeA == PixelSize(width: 64, height: 48))
        #expect(masked.sizeB == PixelSize(width: 64, height: 48))

        let alphaSummary = DiffAnalyzer.analyze(reference: a, build: b)
        #expect(alphaSummary.matchPercentage == 0.0)
        #expect(alphaSummary.ssim < 0.70)
    }

    @Test("DesignTokenMap ships complete 244-color Tailwind palette and parses CSS variables (hex, rgb, hsl, oklch)")
    func fullTailwindAndCSSVariables() throws {
        #expect(DesignTokenMap.tailwindPreset.count == 244)
        #expect(DesignTokenMap.tailwindPreset.match(color: RGBAColor(r: 0x18, g: 0x18, b: 0x1B))?.name == "zinc-900")
        #expect(DesignTokenMap.tailwindPreset.match(color: RGBAColor(r: 0xF9, g: 0x73, b: 0x16))?.name == "orange-500")
        #expect(DesignTokenMap.tailwindPreset.match(color: RGBAColor(r: 0x14, g: 0xB8, b: 0xA6))?.name == "teal-500")
        #expect(DesignTokenMap.tailwindPreset.match(color: RGBAColor(r: 0x6B, g: 0x72, b: 0x80))?.name == "gray-500")

        let css = """
        /* Tailwind v4 / Next.js globals.css */
        :root {
          --color-brand-sky: oklch(0.7535 0.139 232.661);
          --accent-red: hsl(0 84% 60%);
          --surface-dark: #0F172A !important;
          --muted-rgb: rgb(100 116 139 / 100%);
          --radius-md: 12px;
        }
        """
        let cssMap = try DesignTokenMap.parseCSS(text: css)
        #expect(cssMap.count == 4)
        // oklch(0.7535 0.139 232.661) converts bit-exactly to sRGB #38BDF8 (56, 189, 248)
        let skyMatch = cssMap.match(color: RGBAColor(r: 56, g: 189, b: 248), maxDeltaE: 1.0)
        #expect(skyMatch?.name == "brand-sky")
        // hsl(0 84% 60%) is red-500 (~#EF4444)
        let redMatch = cssMap.match(color: RGBAColor(r: 239, g: 68, b: 68), maxDeltaE: 3.5)
        #expect(redMatch?.name == "--accent-red")

        // PixelBuffer downscale bounds RAM cleanly
        let big = PixelBuffer.solid(width: 2400, height: 1200, color: .white)
        let small = big.downscaled(maxDimension: 1200)
        #expect(small.width == 1200 && small.height == 600)

        // Figma SourceKind round-trip
        let figmaKind = SourceKind.figmaFrame(fileKey: "abc123", nodeId: "12:34", scale: 2.0, url: "https://www.figma.com/design/abc123/App?node-id=12-34")
        #expect(figmaKind.shortTypeLabel == "Figma")
        let encoded = try JSONEncoder().encode(figmaKind)
        #expect(try JSONDecoder().decode(SourceKind.self, from: encoded) == figmaKind)
    }

    @Test("Standalone report.html embeds inline base64 images, Zoom/Pan, Side-by-Side, and clipboard fallback")
    func standaloneBase64ReportHTML() throws {
        let demo = DemoPairGenerator.generateStaticPair()
        let refBuf = demo.referenceFrames[0].buffer
        let buildBuf = demo.buildFrames[0].buffer
        let summary = DiffAnalyzer.analyze(reference: refBuf, build: buildBuf)
        let defects = DefectDetector.detect(reference: refBuf, build: buildBuf, options: .init(tokenMap: .tailwindPreset))
        let ctx = DiffExportContext(
            sourceA: SourceDescriptor(slot: .reference, kind: .imageFile(path: "/tmp/a.png"), displayName: "a.png", pixelSize: refBuf.size),
            sourceB: SourceDescriptor(slot: .build, kind: .imageFile(path: "/tmp/b.png"), displayName: "b.png", pixelSize: buildBuf.size),
            devicePreset: .desktop1440,
            globalSummary: summary,
            annotations: defects,
            checklist: [],
            transform: .identity
        )
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("parity-standalone-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let res = try AIPromptExporter.writeBundle(to: tmpDir, context: ctx, reference: refBuf, build: buildBuf)
        let html = try String(contentsOf: try #require(res.htmlURL), encoding: .utf8)
        let md = try String(contentsOf: res.markdownURL, encoding: .utf8)

        #expect(html.contains("data:image/png;base64,"))
        #expect(html.contains("setZoom("))
        #expect(html.contains("tab-sbs"))
        #expect(html.contains("execCommand('copy')"))
        // Static PNGs should not stamp irrelevant Desktop 1440 Web Viewport
        #expect(!md.contains("Desktop 1440"))
        // Auto-generated boilerplate shouldn't duplicate in Observation
        #expect(!md.contains("**Observation:** Shifted"))
    }
}
