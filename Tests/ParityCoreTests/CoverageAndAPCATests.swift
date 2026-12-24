import Foundation
import Testing
@testable import ParityCore

@Suite("APCA W3 Contrast & Comprehensive Core Coverage")
struct CoverageAndAPCATests {

    // MARK: - APCA W3 (0.0.98G-4g) Reference Vectors & ColorMath

    @Test("APCA W3 0.0.98G-4g matches published official reference test vectors")
    func apcaReferenceVectors() {
        // Black text on white background -> Lc +106.04
        let bow = ColorMath.apcaContrast(text: .black, background: .white)
        #expect(abs(bow - 106.04) < 0.15)
        #expect(ColorMath.apcaRating(for: bow) == "Body")

        // White text on black background -> Lc -107.88
        let wob = ColorMath.apcaContrast(text: .white, background: .black)
        #expect(abs(wob - (-107.88)) < 0.15)
        #expect(ColorMath.apcaRating(for: wob) == "Body")

        // Mid gray #888888 on white -> Lc +63.1 (UI tier)
        let midGray = RGBAColor(r: 0x88, g: 0x88, b: 0x88)
        let grayOnWhite = ColorMath.apcaContrast(text: midGray, background: .white)
        #expect(abs(grayOnWhite - 63.1) < 0.25)
        #expect(ColorMath.apcaRating(for: grayOnWhite) == "UI")

        // Mid gray #888888 on black -> Lc -38.6 (Low tier)
        let grayOnBlack = ColorMath.apcaContrast(text: midGray, background: .black)
        #expect(abs(grayOnBlack - (-38.6)) < 0.3)
        #expect(ColorMath.apcaRating(for: grayOnBlack) == "Low")

        // Large tier check (45 <= |Lc| < 60)
        #expect(ColorMath.apcaRating(for: 52.0) == "Large")
        #expect(ColorMath.apcaRating(for: -48.0) == "Large")

        // Identical / near-identical colors -> 0.0
        #expect(ColorMath.apcaContrast(text: midGray, background: midGray) == 0.0)
        #expect(ColorMath.apcaContrast(text: RGBAColor(r: 120, g: 120, b: 120), background: RGBAColor(r: 122, g: 122, b: 122)) == 0.0)

        // Semi-transparent dark text on white composites cleanly before APCA
        let semiBlack = RGBAColor(r: 0, g: 0, b: 0, a: 128)
        let semiLc = ColorMath.apcaContrast(text: semiBlack, background: .white)
        #expect(semiLc > 55.0 && semiLc < 75.0)
    }

    @Test("ColorMath utilities, RGBAColor helpers, and CIEDE2000 hue wrap-around")
    func colorMathFullPaths() {
        #expect(ColorMath.srgbToLinear(0.02) > 0)
        #expect(ColorMath.srgbToLinear(0.5) > 0.2)
        #expect(abs(ColorMath.srgbByteToLinear(255) - 1.0) < 1e-6)

        let translucent = RGBAColor(r: 56, g: 189, b: 248, a: 128)
        #expect(translucent.hexString == "#38BDF8")
        #expect(translucent.hexWithAlpha == "#38BDF880")
        #expect(translucent.displayHex == "#38BDF880")
        #expect(RGBAColor.white.displayHex == "#FFFFFF")
        #expect(abs(translucent.normalized.w - (128.0 / 255.0)) < 1e-6)

        #expect(ColorMath.compositeOver(.white, background: .black) == .white)
        #expect(ColorMath.compositeOver(.clear, background: .black) == .black)
        let blended = ColorMath.compositeOver(RGBAColor(r: 255, g: 0, b: 0, a: 128), background: .black)
        #expect(blended.r >= 127 && blended.r <= 129 && blended.a == 255)

        // fastPerceptualDistance matches deltaE
        let red = RGBAColor(r: 239, g: 68, b: 68)
        let magenta = RGBAColor(r: 236, g: 72, b: 153)
        let lime = RGBAColor(r: 132, g: 204, b: 22)
        #expect(ColorMath.fastPerceptualDistance(red, magenta) == ColorMath.deltaE(red, magenta))

        // Exercise all CIEDE2000 hue-average branches (>180, <360, >=360, achromatic, transparent)
        #expect(ColorMath.deltaE2000(red, red) == 0)
        #expect(ColorMath.deltaE2000(.clear, RGBAColor(r: 255, g: 0, b: 0, a: 0)) == 0)
        #expect(ColorMath.deltaE2000(red, magenta) > 10)
        #expect(ColorMath.deltaE2000(magenta, lime) > 20)
        #expect(ColorMath.deltaE2000(lime, magenta) > 20)
        #expect(ColorMath.deltaE2000(.white, red) > 20)
        #expect(ColorMath.deltaE2000(RGBAColor(r: 250, g: 20, b: 30), RGBAColor(r: 250, g: 20, b: 210)) > 15)
        #expect(ColorMath.deltaE2000(RGBAColor(r: 250, g: 20, b: 210), RGBAColor(r: 250, g: 20, b: 30)) > 15)

        #expect(ColorMath.wcagRating(for: 8.0) == "AAA")
        #expect(ColorMath.wcagRating(for: 5.0) == "AA")
        #expect(ColorMath.wcagRating(for: 3.5) == "AA Large")
        #expect(ColorMath.wcagRating(for: 2.0) == "FAIL")
    }

    @Test("DiffAnalyzer measures APCA Lc alongside WCAG inside DemoPairGenerator CTA")
    func demoPairPopulatesAPCAAndWCAG() {
        let demo = DemoPairGenerator.generateStaticPair()
        let defects = DefectDetector.detect(
            reference: demo.referenceFrames[0].buffer,
            build: demo.buildFrames[0].buffer,
            options: DefectDetector.Options(tokenMap: .tailwindPreset)
        )
        let ctaDefect = defects.first { $0.metrics?.apcaContrastA != nil && $0.metrics?.apcaContrastB != nil }
        #expect(ctaDefect != nil)
        if let m = ctaDefect?.metrics, let lcA = m.apcaContrastA, let lcB = m.apcaContrastB {
            #expect(abs(lcA) > 40)
            #expect(abs(lcB) > 40)
            #expect(m.hasSignificantContrastChange)
        }
    }

    // MARK: - DesignTokenMap Full Format Matrix

    @Test("DesignTokenMap parses all hex, rgb/rgba, Style Dictionary, W3C DTCG formats and handles errors")
    func designTokenMapComprehensive() throws {
        // parseColorString all formats
        #expect(DesignTokenMap.parseColorString("#F80") == RGBAColor(r: 255, g: 136, b: 0, a: 255))
        #expect(DesignTokenMap.parseColorString("#F808") == RGBAColor(r: 255, g: 136, b: 0, a: 136))
        #expect(DesignTokenMap.parseColorString("#38BDF8") == RGBAColor(r: 56, g: 189, b: 248, a: 255))
        #expect(DesignTokenMap.parseColorString("#38BDF880") == RGBAColor(r: 56, g: 189, b: 248, a: 128))
        #expect(DesignTokenMap.parseColorString("rgb(10, 20, 30)") == RGBAColor(r: 10, g: 20, b: 30, a: 255))
        #expect(DesignTokenMap.parseColorString("rgba(10, 20, 30, 0.5)") == RGBAColor(r: 10, g: 20, b: 30, a: 128))
        #expect(DesignTokenMap.parseColorString("rgba(10, 20, 30, 50%)") == RGBAColor(r: 10, g: 20, b: 30, a: 128))
        #expect(DesignTokenMap.parseColorString("rgb(10 20 30 / 128)") == RGBAColor(r: 10, g: 20, b: 30, a: 128))
        #expect(DesignTokenMap.parseColorString("#12") == nil)
        #expect(DesignTokenMap.parseColorString("#GGGGGG") == nil)
        #expect(DesignTokenMap.parseColorString("rgba(1, 2, 3, nope)") == nil)
        #expect(DesignTokenMap.parseColorString("not-a-color") == nil)

        // Style Dictionary + W3C DTCG + colors root stripping + non-color skipping
        let json = """
        {
          "colors": {
            "brand": {
              "500": { "value": "#38BDF8", "type": "color", "description": "Primary sky" },
              "spacing": { "value": "16px", "type": "dimension" }
            },
            "accent": { "$value": "rgb(37, 99, 235)", "$type": "color" }
          },
          "tieA": "#10B981",
          "tieB": "#10B981"
        }
        """
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("parity-tokens-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        try Data(json.utf8).write(to: tempURL)

        let map = try DesignTokenMap.load(from: tempURL)
        #expect(!map.isEmpty)
        #expect(map.count == 4)

        let m1 = map.match(color: RGBAColor(r: 56, g: 189, b: 248))
        #expect(m1?.name == "brand-500")
        #expect(m1?.isExact == true)

        // Deterministic alphabetical tie-breaker between tieA and tieB
        let tieMatch = map.match(color: RGBAColor(r: 16, g: 185, b: 129))
        #expect(tieMatch?.name == "tieA")

        // Empty map & noColorTokensFound error
        let emptyMap = DesignTokenMap(entries: [])
        #expect(emptyMap.isEmpty)
        #expect(emptyMap.match(color: .white) == nil)
        #expect(DesignTokenMap.TokenMapError.noColorTokensFound.errorDescription?.contains("No valid") == true)

        var threwNoTokens = false
        do {
            _ = try DesignTokenMap.parse(data: Data(#"{"spacing": "16px"}"#.utf8))
        } catch DesignTokenMap.TokenMapError.noColorTokensFound {
            threwNoTokens = true
        }
        #expect(threwNoTokens)
    }

    // MARK: - Models: SourceDescriptor, DevicePreset, MeasurementItem, SessionDocument

    @Test("SourceDescriptor, DevicePreset, TrimInsets, MeasurementItem & ComponentVerdict cover all branches")
    func modelsFullCoverage() throws {
        #expect(PixelSize(width: -5, height: 0).aspectRatio == 1.0)
        #expect(PixelSize(width: 200, height: 100).aspectRatio == 2.0)
        #expect(PixelSize(width: 200, height: 100).formatted == "200×100")

        #expect(SourceSlot.reference.id == "reference")
        #expect(SourceSlot.reference.badge == "A")
        #expect(SourceSlot.reference.label == "Reference")
        #expect(SourceSlot.build.id == "build")
        #expect(SourceSlot.build.badge == "B")
        #expect(SourceSlot.build.label == "Build")

        let allKinds: [SourceKind] = [
            .empty,
            .demo(name: "Proto"),
            .clipboard(label: "Clipboard"),
            .frozenCapture(appName: "Safari", title: "Home"),
            .imageFile(path: "/tmp/a.png"),
            .videoFile(path: "/tmp/a.mp4"),
            .webURL(url: "https://example.com", preset: .desktop1440),
            .htmlFile(path: "/tmp/index.html", preset: .iphonePro),
            .liveWindow(windowID: 42, appName: "Simulator", title: "iPhone 16 Pro")
        ]
        for kind in allKinds {
            #expect(!kind.shortTypeLabel.isEmpty)
            let encoded = try JSONEncoder().encode(kind)
            let decoded = try JSONDecoder().decode(SourceKind.self, from: encoded)
            #expect(decoded == kind)
        }
        #expect(SourceKind.liveWindow(windowID: 1, appName: "A", title: "B").isLiveStream)
        #expect(!SourceKind.imageFile(path: "x").isLiveStream)
        #expect(SourceKind.demo(name: "D").isDemo)
        #expect(!SourceKind.empty.isDemo)
        #expect(SourceDescriptor.empty(slot: .reference).displayName.contains("Reference"))
        #expect(SourceDescriptor.empty(slot: .build).displayName.contains("Build"))

        for preset in DevicePreset.allCases {
            #expect(preset.id == preset.rawValue)
            #expect(!preset.title.isEmpty)
            #expect(preset.pixelSize.width > 0 && preset.pixelSize.height > 0)
            #expect(preset.summary.contains("×"))
        }
        for trim in WindowTrimPreset.allCases {
            #expect(trim.id == trim.rawValue)
            #expect(!trim.title.isEmpty)
            let mapped = trim.insets.mapUV(SIMD2<Double>(0.5, 0.5))
            #expect(mapped.x >= 0 && mapped.x <= 1)
        }
        #expect(TrimInsets.zero.isZero)

        let horiz = MeasurementItem(startUV: SIMD2(0.1, 0.5), endUV: SIMD2(0.6, 0.5)).pixelMetrics(in: PixelSize(width: 200, height: 100))
        #expect(horiz.compactBadge == "100px W")
        let vert = MeasurementItem(startUV: SIMD2(0.5, 0.1), endUV: SIMD2(0.5, 0.9)).pixelMetrics(in: PixelSize(width: 200, height: 100))
        #expect(vert.compactBadge == "80px H")
        let diag = MeasurementItem(startUV: SIMD2(0.0, 0.0), endUV: SIMD2(0.3, 0.4)).pixelMetrics(in: PixelSize(width: 100, height: 100))
        #expect(diag.compactBadge == "50px (30×40)")
        let emptyM = MeasurementItem(startUV: SIMD2(0, 0), endUV: SIMD2(1, 1)).pixelMetrics(in: .zero)
        #expect(emptyM.distance == 0)

        var verdict = ComponentVerdict.unchecked
        verdict.cycle(); #expect(verdict == .same)
        verdict.cycle(); #expect(verdict == .differs)
        verdict.cycle(); #expect(verdict == .unchecked)
    }

    @Test("ParitySessionDocument decodes legacy v1 JSON and round-trips v2 with embedded PNGs")
    func sessionDocumentV1AndV2() throws {
        // Minimal legacy v1 payload (no schemaVersion, no v2 fields)
        let v1JSON = """
        {
          "sourceA": { "slot": "reference", "kind": { "demo": { "name": "Proto" } }, "displayName": "Proto", "subtitle": "", "pixelSize": { "width": 100, "height": 100 } },
          "sourceB": { "slot": "build", "kind": { "demo": { "name": "Build" } }, "displayName": "Build", "subtitle": "", "pixelSize": { "width": 100, "height": 100 } }
        }
        """
        let v1 = try ParitySessionDocument.decodeJSON(Data(v1JSON.utf8))
        #expect(v1.schemaVersion == 1)
        #expect(v1.mode == .split)
        #expect(v1.diffThreshold == 2.5)
        #expect(v1.embeddedPNGDataA == nil)

        // Full v2 round-trip with embedded PNGs, timeline & clamping
        let pngStub = Data([0x89, 0x50, 0x4E, 0x47])
        let v2 = ParitySessionDocument(
            sourceA: SourceDescriptor(slot: .reference, kind: .clipboard(label: "Clip A"), displayName: "Clip A", pixelSize: PixelSize(width: 100, height: 100)),
            sourceB: SourceDescriptor(slot: .build, kind: .frozenCapture(appName: "Sim", title: "iOS"), displayName: "Frozen B", pixelSize: PixelSize(width: 100, height: 100)),
            mode: .diffHeatmap,
            transform: .identity,
            devicePreset: .iphonePro,
            trimPresetA: .none,
            trimPresetB: .iosSimulatorBezel,
            onionOpacity: .nan,
            onionStyle: .difference,
            diffThreshold: 200.0,
            diffAmplification: 50.0,
            flickerHz: 100.0,
            flickerEnabled: true,
            emulateReducedMotion: true,
            ignoreAntialiasing: true,
            canvasBackdrop: .checker,
            colorBlindnessMode: .deuteranopia,
            annotations: [],
            measurements: [MeasurementItem(startUV: SIMD2(0.1, 0.1), endUV: SIMD2(0.5, 0.1), label: "Gap")],
            ignoreRegions: [IgnoreRegion(rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1), label: "Clock")],
            checklist: ComponentCheckItem.defaultChecklist,
            notes: "PR #42",
            timelineCurrentFrame: 12,
            timelineFrameOffsetB: -2,
            timelineLoopStart: 5,
            timelineLoopEnd: 20,
            embeddedPNGDataA: pngStub,
            embeddedPNGDataB: pngStub
        )
        #expect(v2.onionOpacity == 0.0)
        #expect(v2.diffThreshold == 100.0)
        #expect(v2.diffAmplification == 10.0)
        #expect(v2.flickerHz == 20.0)

        let data = try v2.encodeJSON()
        let decoded = try ParitySessionDocument.decodeJSON(data)
        #expect(decoded.schemaVersion == ParitySessionDocument.currentSchemaVersion)
        #expect(decoded.embeddedPNGDataA == pngStub)
        #expect(decoded.timelineCurrentFrame == 12)
        #expect(decoded.timelineFrameOffsetB == -2)
        #expect(decoded.colorBlindnessMode == .deuteranopia)
    }

    // MARK: - MotionTimeline Edge Cases

    @Test("MotionTimeline handles empty, single-frame, loop wrapping, and out-of-bounds offset cleanly")
    func motionTimelineEdgeCases() {
        var empty = MotionTimeline()
        #expect(!empty.hasFrames)
        #expect(empty.durationSeconds == 0)
        #expect(empty.currentTimeSeconds == 0)
        empty.step(by: 1)
        empty.seek(to: 5)
        #expect(empty.currentFrame == 0)
        #expect(empty.frameDivergenceCurve().isEmpty)
        #expect(empty.peakDivergenceFrame() == nil)
        #expect(empty.autoAlignMotionStart() == nil)
        #expect(MotionTimeline.detectMotionStart(in: []) == nil)

        let solidBlack = PixelBuffer.solid(width: 24, height: 24, color: .black)
        let solidWhite = PixelBuffer.solid(width: 24, height: 24, color: .white)
        let framesA = (0..<6).map { i in
            CapturedFrame(id: i, timestampSeconds: Double(i) / 60.0, buffer: i >= 2 ? solidWhite : solidBlack)
        }
        let framesB = (0..<6).map { i in
            CapturedFrame(id: i, timestampSeconds: Double(i) / 60.0, buffer: i >= 4 ? solidWhite : solidBlack)
        }

        var timeline = MotionTimeline(framesA: framesA, framesB: framesB, fps: 60, frameOffsetB: 3, currentFrame: 2, loopStart: 4, loopEnd: 1)
        #expect(timeline.hasFrames)
        #expect(timeline.durationSeconds > 0)
        // Step backward wraps cleanly inside [1, 4] even when loopStart > loopEnd
        timeline.step(by: -2)
        #expect(timeline.currentFrame == 4)
        timeline.step(by: 1)
        #expect(timeline.currentFrame == 1)

        // Overhang frames where bIndex >= count append 0 to curve
        let curve = timeline.frameDivergenceCurve()
        #expect(curve.count == 6)
        #expect(curve[5] == 0)
        #expect(timeline.peakDivergenceFrame() != nil)

        let aligned = timeline.autoAlignMotionStart()
        #expect(aligned?.computedOffsetB == 2)
    }

    // MARK: - AIPromptExporter Full Formats (APCA, SARIF, JUnit XML escaping, Batch HTML)

    @Test("AIPromptExporter renders APCA Lc, interactive HTML controls, SARIF severities, JUnit escaping & Batch HTML")
    func exporterFullMatrix() throws {
        let m = RegionDiffMetrics(
            matchPercentage: 70,
            changedPixels: 30,
            totalPixels: 100,
            meanDeltaE: 25.0,
            maxDeltaE: 48.0,
            averageColorA: RGBAColor(r: 56, g: 189, b: 248),
            averageColorB: RGBAColor(r: 37, g: 99, b: 235),
            dominantChangedColorA: RGBAColor(r: 56, g: 189, b: 248),
            dominantChangedColorB: RGBAColor(r: 37, g: 99, b: 235),
            estimatedShiftX: 4,
            estimatedShiftY: -2,
            postWarpColorDeltaE: 32.0,
            ocrDiffSummary: #""Deploy Now" → "Deploy…""#,
            contrastRatioA: 8.9,
            contrastRatioB: 4.1,
            apcaContrastA: 78.0,
            apcaContrastB: -49.0,
            tokenNameA: "sky-400",
            tokenNameB: "blue-600",
            cornerRadiusA: 14,
            cornerRadiusB: 10
        )

        let annotations: [AnnotationItem] = [
            AnnotationItem(index: 1, title: "Crit `cta` | pipe", note: "Line1\nLine2", severity: .critical, rect: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), metrics: m, frameIndex: 3),
            AnnotationItem(index: 1, title: "Dup index visual", note: "Note", severity: .visual, rect: NormalizedRect(x: 0.3, y: 0.1, width: 0.2, height: 0.2), metrics: m),
            AnnotationItem(index: 3, title: "Spacing issue", severity: .spacing, rect: NormalizedRect(x: 0.5, y: 0.1, width: 0.2, height: 0.2)),
            AnnotationItem(index: 4, title: "Motion lag", severity: .motion, rect: NormalizedRect(x: 0.1, y: 0.5, width: 0.2, height: 0.2)),
            AnnotationItem(index: 5, title: "Copy typo", severity: .copy, rect: NormalizedRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2))
        ]

        let ctx = DiffExportContext(
            sourceA: SourceDescriptor(slot: .reference, kind: .imageFile(path: "/tmp/a.png"), displayName: "ref.png", pixelSize: PixelSize(width: 200, height: 200)),
            sourceB: SourceDescriptor(slot: .build, kind: .imageFile(path: "/tmp/b.png"), displayName: "build.png", pixelSize: PixelSize(width: 200, height: 200)),
            devicePreset: .desktop1440,
            globalSummary: GlobalDiffSummary(matchPercentage: 92.5, diffPercentage: 7.5, changedPixels: 300, totalPixels: 4000, ignoredPixels: 10, meanDeltaE: 4.2, maxDeltaE: 48.0, psnr: 26.5, ssim: 0.91, diffBoundingBox: NormalizedRect(x: 0.1, y: 0.1, width: 0.6, height: 0.6), sizeMismatch: false, sizeA: PixelSize(width: 200, height: 200), sizeB: PixelSize(width: 200, height: 200)),
            annotations: annotations,
            measurements: [MeasurementItem(startUV: SIMD2(0.1, 0.2), endUV: SIMD2(0.4, 0.2), label: "Button gap")],
            ignoreRegions: [IgnoreRegion(rect: NormalizedRect(x: 0, y: 0, width: 0.05, height: 0.05), label: "Clock")],
            checklist: [ComponentCheckItem(name: "CTA", verdict: .differs, note: "Wrong radius")],
            transform: .identity,
            timeline: TimelineExportInfo(frameCountA: 30, frameCountB: 30, currentFrame: 3, fps: 60, frameOffsetB: 1),
            notes: "Verify dark & light modes"
        )

        let md = AIPromptExporter.renderMarkdown(ctx, includeRelativeCropPaths: true)
        #expect(md.contains("APCA Lc +78 (Body) → -49 (Large)"))
        #expect(md.contains("issue-01-reference.png"))
        #expect(md.contains("issue-01-02-reference.png"))
        #expect(md.contains("Button gap"))

        let html = AIPromptExporter.renderInteractiveHTML(ctx, markdownPrompt: md)
        #expect(html.contains("toggleTheme()"))
        #expect(html.contains("pointerdown"))
        #expect(html.contains("Lc +78→-49"))

        let sarif = AIPromptExporter.renderSARIF(ctx)
        #expect(sarif.contains("parity/critical"))
        #expect(sarif.contains("parity/copy"))

        let cases: [AIPromptExporter.BatchCaseResult] = [
            .init(relativePath: "ok.png", status: "pass", matchPercentage: 100, meanDeltaE: 0, ssim: 1, defectCount: 0, durationSeconds: 0.1),
            .init(relativePath: #"bad<&>"'.png"#, status: "fail", matchPercentage: 91.2, meanDeltaE: 3.1, ssim: 0.88, defectCount: 2, failureMessage: #"Diff <95% & "bad""#, reportRelativePath: "bad/report.html", durationSeconds: 0.2)
        ]
        let junit = AIPromptExporter.renderJUnitXML(suiteName: "Suite & <Test>", cases: cases)
        #expect(junit.contains("&amp;"))
        #expect(junit.contains("&lt;"))
        #expect(junit.contains("&quot;"))
        #expect(junit.contains("&apos;"))

        let batchHTML = AIPromptExporter.renderBatchIndexHTML(cases: cases, thresholdDeltaE: 2.5, failUnder: nil)
        #expect(batchHTML.contains("No fail-under gate"))
        #expect(batchHTML.contains("bad/report.html"))
        #expect(batchHTML.contains("Open Report →"))
    }
}
