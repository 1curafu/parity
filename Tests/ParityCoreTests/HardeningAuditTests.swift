import Foundation
import Testing
@testable import ParityCore

@Suite("HardeningAudit")
struct HardeningAuditTests {
    @Test("thresholdDeltaE == 0 reports 100% match on identical images and detects 1-LSB change")
    func zeroThresholdExactMatch() {
        let ref = PixelBuffer.solid(width: 64, height: 64, color: RGBAColor(r: 56, g: 189, b: 248))
        let same = DiffAnalyzer.analyze(reference: ref, build: ref, thresholdDeltaE: 0.0, exact: true)
        #expect(same.matchPercentage == 100.0)
        #expect(same.changedPixels == 0)
        #expect(same.ssim > 0.999)

        let defectsSame = DefectDetector.detect(
            reference: ref,
            build: ref,
            options: DefectDetector.Options(thresholdDeltaE: 0.0)
        )
        #expect(defectsSame.isEmpty)

        var bytes = ref.bytes
        bytes[0] = 57
        let tinyDiff = PixelBuffer(width: 64, height: 64, bytes: bytes)
        let res = DiffAnalyzer.analyze(reference: ref, build: tinyDiff, thresholdDeltaE: 0.0, exact: true)
        #expect(res.changedPixels == 1)
        #expect(res.matchPercentage < 100.0)
    }

    @Test("GlobalDiffSummary.empty and NaN inputs never break JSON export or crash")
    func jsonAndNaNSafety() {
        let ctx = DiffExportContext(
            sourceA: .empty(slot: .reference),
            sourceB: .empty(slot: .build),
            devicePreset: .iphonePro,
            globalSummary: .empty,
            annotations: [],
            checklist: [],
            transform: ViewportTransform(zoom: .nan, splitPosition: .nan)
        )
        let json = AIPromptExporter.renderJSON(ctx)
        #expect(json != "{}")
        #expect(json.contains("\"matchPercentage\""))

        let nanRect = NormalizedRect(x: .nan, y: .infinity, width: .nan, height: -.infinity)
        let pr = nanRect.pixelRect(in: PixelSize(width: 100, height: 100))
        #expect(pr.isEmpty)

        let m = MeasurementItem(startUV: SIMD2(.nan, 0.5), endUV: SIMD2(0.5, .infinity))
        let pm = m.pixelMetrics(in: PixelSize(width: 100, height: 100))
        #expect(pm.x1 == 0 && pm.y2 == 0)
    }

    @Test("Bezel bleed prevention and exact Scale x Offset composition order")
    func bezelBleedAndScaleOffsetOrder() {
        var transform = ViewportTransform.identity
        transform.trimB = WindowTrimPreset.iosSimulatorBezel.insets
        transform.buildOffsetPixels = SIMD2(30, 0)
        let refSize = PixelSize(width: 300, height: 300)

        // Left edge pixel shifted into negative content space must return out-of-bounds (-1, -1), NOT trimmed bezel!
        let leftRaw = transform.rawUVForB(contentUV: SIMD2(0.02, 0.5), referenceSize: refSize)
        #expect(leftRaw.x < 0 && leftRaw.y < 0)

        // With scale = 2.0 and offset = +30px (0.10 content width), Build B center (raw 0.5) sits at contentUV.x = 0.60
        var scaled = ViewportTransform.identity
        scaled.buildScale = 2.0
        scaled.buildOffsetPixels = SIMD2(30, 0)
        let centerUV = scaled.rawUVForB(contentUV: SIMD2(0.60, 0.5), referenceSize: refSize)
        #expect(abs(centerUV.x - 0.5) < 1e-6)
        #expect(abs(centerUV.y - 0.5) < 1e-6)
    }

    @Test("Pure spacing shift classifies strictly as .spacing without hallucinating color drift")
    func pureSpacingPostWarpDisentanglement() {
        let w = 240, h = 160
        var bytesA = [UInt8](repeating: 0, count: w * h * 4)
        var bytesB = [UInt8](repeating: 0, count: w * h * 4)
        let bg = RGBAColor(r: 18, g: 20, b: 26)
        let fg = RGBAColor(r: 96, g: 165, b: 250)

        func fill(_ buf: inout [UInt8], rectX: Int, rectY: Int) {
            for y in 0..<h {
                for x in 0..<w {
                    let inside = x >= rectX && x < rectX + 84 && y >= rectY && y < rectY + 34
                    let c = inside ? fg : bg
                    let i = (y * w + x) * 4
                    buf[i] = c.r; buf[i + 1] = c.g; buf[i + 2] = c.b; buf[i + 3] = 255
                }
            }
        }
        fill(&bytesA, rectX: 78, rectY: 62)
        fill(&bytesB, rectX: 73, rectY: 70) // Pure (-5, +8)px shift, exact same fill color!

        let bufA = PixelBuffer(width: w, height: h, bytes: bytesA)
        let bufB = PixelBuffer(width: w, height: h, bytes: bytesB)
        let defects = DefectDetector.detect(reference: bufA, build: bufB)

        #expect(defects.count == 1)
        let first = try! #require(defects.first)
        #expect(first.severity == .spacing)
        #expect(first.metrics?.estimatedShiftX == -5)
        #expect(first.metrics?.estimatedShiftY == 8)
        #expect((first.metrics?.effectiveColorDriftDeltaE ?? 99) < 3.0)
        #expect(!first.title.contains("color"))
    }

    @Test("IgnoreRegion excludes dynamic content from global Match % and Auto-Scan defects")
    func ignoreRegionExclusion() {
        let w = 160, h = 120
        let ref = PixelBuffer.solid(width: w, height: h, color: RGBAColor(r: 20, g: 22, b: 28))
        var bytesB = ref.bytes
        // Paint bright clock widget in top-right corner
        for y in 10..<30 {
            for x in 110..<150 {
                let i = (y * w + x) * 4
                bytesB[i] = 248; bytesB[i + 1] = 113; bytesB[i + 2] = 113; bytesB[i + 3] = 255
            }
        }
        let build = PixelBuffer(width: w, height: h, bytes: bytesB)

        let unmasked = DiffAnalyzer.analyze(reference: ref, build: build, exact: true)
        #expect(unmasked.changedPixels == 800)

        let mask = IgnoreRegion(
            rect: NormalizedRect(x: 105.0 / 160.0, y: 5.0 / 120.0, width: 50.0 / 160.0, height: 30.0 / 120.0),
            label: "Clock"
        )
        let masked = DiffAnalyzer.analyze(reference: ref, build: build, ignoreRegions: [mask], exact: true)
        #expect(masked.matchPercentage == 100.0)
        #expect(masked.changedPixels == 0)
        #expect(masked.ignoredPixels > 0)

        let maskedDefects = DefectDetector.detect(
            reference: ref,
            build: build,
            options: DefectDetector.Options(ignoreRegions: [mask])
        )
        #expect(maskedDefects.isEmpty)
    }

    @Test("Alpha-safe CIE76, CIEDE2000, Interactive HTML, SARIF, and Session v2 round-trip")
    func colorMetricsAndExports() throws {
        // Two fully transparent pixels with different RGB must have zero ΔE
        let invisA = RGBAColor(r: 255, g: 0, b: 0, a: 0)
        let invisB = RGBAColor(r: 0, g: 255, b: 0, a: 0)
        #expect(ColorMath.deltaE(invisA, invisB) == 0.0)
        #expect(ColorMath.deltaE2000(invisA, invisB) == 0.0)

        // CIEDE2000 returns realistic perceptual distance
        let sky = RGBAColor(r: 56, g: 189, b: 248)
        let royal = RGBAColor(r: 37, g: 99, b: 235)
        let de00 = ColorMath.deltaE2000(sky, royal)
        #expect(de00 > 15.0 && de00 < 50.0)

        // MotionTimeline handles inverted loop bounds safely without out-of-bounds crash
        let frame = CapturedFrame(id: 0, timestampSeconds: 0, buffer: PixelBuffer.solid(width: 8, height: 8, color: .black))
        var tl = MotionTimeline(framesA: [frame, frame, frame], framesB: [frame, frame, frame], loopStart: 2, loopEnd: 0)
        tl.step(by: 1)
        #expect(tl.currentFrame >= 0 && tl.currentFrame < 3)

        // Interactive HTML + SARIF + Session v2
        let demo = DemoPairGenerator.generateStaticPair()
        let ref = demo.referenceFrames[0].buffer
        let build = demo.buildFrames[0].buffer
        let summary = DiffAnalyzer.analyze(reference: ref, build: build)
        let ctx = DiffExportContext(
            sourceA: SourceDescriptor(slot: .reference, kind: .clipboard(label: "A"), displayName: "Ref `A`", pixelSize: ref.size),
            sourceB: SourceDescriptor(slot: .build, kind: .frozenCapture(appName: "Sim", title: "iOS"), displayName: "Build | B", pixelSize: build.size),
            devicePreset: .desktop1440,
            globalSummary: summary,
            annotations: demo.suggestedAnnotations,
            ignoreRegions: [IgnoreRegion(rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1), label: "Clock")],
            checklist: [],
            transform: .identity
        )
        let md = AIPromptExporter.renderMarkdown(ctx)
        #expect(md.contains("SSIM"))
        #expect(md.contains("Ref \\`A\\`"))

        let sarif = AIPromptExporter.renderSARIF(ctx)
        #expect(sarif.contains("2.1.0") && sarif.contains("parity/critical"))

        let html = AIPromptExporter.renderInteractiveHTML(ctx, markdownPrompt: md)
        #expect(html.contains("full-reference.png") && html.contains("Copy AI Diff Prompt"))

        let fixedDate = Date(timeIntervalSince1970: 1_766_500_000)
        let fixedAnns = demo.suggestedAnnotations.map { item in
            var copy = item
            copy.createdAt = fixedDate
            return copy
        }
        let doc = ParitySessionDocument(
            savedAt: fixedDate,
            sourceA: ctx.sourceA,
            sourceB: ctx.sourceB,
            mode: .diffHeatmap,
            transform: .identity,
            devicePreset: .desktop1440,
            trimPresetA: .none,
            trimPresetB: .none,
            onionOpacity: 0.5,
            onionStyle: .normal,
            diffThreshold: 2.5,
            diffAmplification: 3.0,
            flickerHz: 4.0,
            flickerEnabled: true,
            emulateReducedMotion: false,
            ignoreAntialiasing: true,
            canvasBackdrop: .dark,
            colorBlindnessMode: .deuteranopia,
            annotations: fixedAnns,
            measurements: [],
            ignoreRegions: ctx.ignoreRegions,
            checklist: [],
            notes: "v2 test",
            timelineCurrentFrame: 0,
            timelineFrameOffsetB: 3
        )
        let decoded = try ParitySessionDocument.decodeJSON(try doc.encodeJSON())
        #expect(decoded == doc)
        #expect(decoded.schemaVersion == 2)
    }

    @Test("DesignTokenMap parses flat, Tailwind, W3C DTCG and rgb() and maps tokens, corner radius, WCAG contrast and JUnit XML")
    func tokensRadiusWCAGAndJUnit() throws {
        let json = """
        {
          "brand": {
            "primary": { "$value": "#38BDF8", "$type": "color" },
            "fallback": { "value": "rgb(37, 99, 235)" }
          },
          "colors": {
            "slate": { "900": "#0F172A" }
          },
          "danger": "#dc2626",
          "short": "#fff"
        }
        """
        let map = try DesignTokenMap.parse(data: Data(json.utf8))
        #expect(map.count == 5)
        #expect(map.match(color: RGBAColor(r: 56, g: 189, b: 248))?.name == "brand.primary")
        #expect(map.match(color: RGBAColor(r: 37, g: 99, b: 235))?.name == "brand.fallback")
        #expect(map.match(color: RGBAColor(r: 15, g: 23, b: 42))?.name == "slate-900")
        #expect(map.match(color: RGBAColor(r: 255, g: 255, b: 255))?.name == "short")

        // Run DefectDetector with Tailwind token preset on the Demo pair
        let demo = DemoPairGenerator.generateStaticPair()
        let ref = demo.referenceFrames[0].buffer
        let build = demo.buildFrames[0].buffer
        let defects = DefectDetector.detect(
            reference: ref,
            build: build,
            options: DefectDetector.Options(tokenMap: DesignTokenMap.tailwindPreset)
        )
        #expect(defects.count == 3)

        // Defect #1 (CTA): sky-400 -> blue-600 + corner radius ~14..16px -> ~10px
        let cta = try #require(defects.first?.metrics)
        #expect(cta.tokenNameA == "sky-400")
        #expect(cta.tokenNameB == "blue-600")
        #expect(cta.cornerRadiusA != nil && cta.cornerRadiusB != nil)
        #expect((cta.cornerRadiusA ?? 0) > (cta.cornerRadiusB ?? 99))
        #expect(cta.formattedCornerRadiusDiff != nil)

        // Subtitle defect: WCAG contrast drops from AA (>= 4.5) to FAIL (< 3.5)
        let subtitleDefect = defects.first { d in
            guard let cA = d.metrics?.contrastRatioA, let cB = d.metrics?.contrastRatioB else { return false }
            return cA >= 4.5 && cB < 3.5
        }
        #expect(subtitleDefect != nil)
        #expect(subtitleDefect?.metrics?.hasSignificantContrastChange == true)

        // JUnit XML + Batch Index HTML
        let cases = [
            AIPromptExporter.BatchCaseResult(
                relativePath: "home/hero.png",
                status: "pass",
                matchPercentage: 100.0,
                meanDeltaE: 0.0,
                ssim: 1.0,
                defectCount: 0,
                durationSeconds: 0.12
            ),
            AIPromptExporter.BatchCaseResult(
                relativePath: "checkout/cta & badge.png",
                status: "fail",
                matchPercentage: 95.06,
                meanDeltaE: 2.87,
                ssim: 0.879,
                defectCount: 3,
                failureMessage: "Match 95.06% < 99.00%",
                reportRelativePath: "checkout_cta_badge/report.html",
                durationSeconds: 0.25
            )
        ]
        let junit = AIPromptExporter.renderJUnitXML(cases: cases)
        #expect(junit.contains(#"tests="2" failures="1""#))
        #expect(junit.contains("checkout/cta &amp; badge.png"))
        #expect(junit.contains("VisualDiffFailure"))

        let indexHTML = AIPromptExporter.renderBatchIndexHTML(cases: cases, thresholdDeltaE: 2.5, failUnder: 99.0)
        #expect(indexHTML.contains("Parity Batch Diff"))
        #expect(indexHTML.contains("checkout_cta_badge/report.html"))

        // Verify GPU shader enum mappings stay contiguous and unambiguous
        #expect(ComparisonMode.allCases.map(\.shaderModeIndex) == [0, 1, 2, 3])
        #expect(ComparisonMode.allCases.allSatisfy { !$0.title.isEmpty && !$0.shortcutDigit.isEmpty && !$0.symbolName.isEmpty })
        #expect(CanvasBackdrop.allCases.map(\.shaderIndex) == [0, 1, 2, 3])
        #expect(CanvasBackdrop.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(ColorBlindnessMode.allCases.map(\.shaderIndex) == [0, 1, 2, 3, 4])
        #expect(ColorBlindnessMode.allCases.allSatisfy { !$0.title.isEmpty && !$0.shortTitle.isEmpty })
        #expect(OnionBlendStyle.allCases.allSatisfy { !$0.title.isEmpty })
        var orient = SplitOrientation.vertical
        orient.toggle()
        #expect(orient == .horizontal)
        orient.toggle()
        #expect(orient == .vertical)
    }
}
