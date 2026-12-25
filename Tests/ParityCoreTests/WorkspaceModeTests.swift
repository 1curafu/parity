import Foundation
import ParityCore
import Testing

@Suite("WorkspaceMode & HumanTelemetryFormatter")
struct WorkspaceModeTests {
    @Test("SensitivityPreset maps exact cutoffs, extremes, and NaN safely")
    func sensitivityPresetMapping() {
        #expect(SensitivityPreset.strict.thresholdDeltaE == 1.0)
        #expect(SensitivityPreset.balanced.thresholdDeltaE == 2.5)
        #expect(SensitivityPreset.relaxed.thresholdDeltaE == 6.0)

        #expect(SensitivityPreset.nearest(for: -5.0) == .strict)
        #expect(SensitivityPreset.nearest(for: 0.0) == .strict)
        #expect(SensitivityPreset.nearest(for: 1.74) == .strict)
        #expect(SensitivityPreset.nearest(for: 1.75) == .balanced)
        #expect(SensitivityPreset.nearest(for: 2.5) == .balanced)
        #expect(SensitivityPreset.nearest(for: 4.25) == .balanced)
        #expect(SensitivityPreset.nearest(for: 4.26) == .relaxed)
        #expect(SensitivityPreset.nearest(for: 20.0) == .relaxed)
        #expect(SensitivityPreset.nearest(for: .nan) == .balanced)
        #expect(SensitivityPreset.nearest(for: .infinity) == .balanced)
    }

    @Test("Visual match percentage and status line avoid false 100% / Identical on sub-1% diffs")
    func visualMatchStatusGuards() {
        #expect(HumanTelemetryFormatter.formattedVisualMatchPercentage(100.0) == "100%")
        #expect(HumanTelemetryFormatter.formattedVisualMatchPercentage(99.96) == "100%")
        #expect(HumanTelemetryFormatter.formattedVisualMatchPercentage(99.6) == "99.9%")
        #expect(HumanTelemetryFormatter.formattedVisualMatchPercentage(95.1) == "95%")
        #expect(HumanTelemetryFormatter.formattedVisualMatchPercentage(.nan) == "0%")

        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 100.0, defectCount: 0) == "Identical")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 100.0, defectCount: 1) == "1 note")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 100.0, defectCount: 2) == "2 notes")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 99.6, defectCount: 0) == "Nearly identical")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 95.1, defectCount: 1) == "1 visible difference")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 95.1, defectCount: 3) == "3 visible differences")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 96.0, defectCount: 0) == "Minor differences")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 82.0, defectCount: 0) == "Major differences")
    }

    @Test("Visual loupe verdict and flagged state stay 100% consistent across all thresholds")
    func loupeVerdictAndFlagConsistency() {
        // Strict (1.0): 1.8 must be flagged AND called Subtle color shift (never Barely noticeable in red!)
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 0.0, thresholdDeltaE: 1.0) == "Exact match")
        #expect(HumanTelemetryFormatter.loupeIsDifferent(deltaE: 0.0, thresholdDeltaE: 1.0) == false)
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 0.6, thresholdDeltaE: 1.0) == "Barely noticeable")
        #expect(HumanTelemetryFormatter.loupeIsDifferent(deltaE: 0.6, thresholdDeltaE: 1.0) == false)
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 1.8, thresholdDeltaE: 1.0) == "Subtle color shift")
        #expect(HumanTelemetryFormatter.loupeIsDifferent(deltaE: 1.8, thresholdDeltaE: 1.0) == true)

        // Exact (0.0): 0.05 stays Exact match and green; 0.25 flags as Subtle color shift
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 0.05, thresholdDeltaE: 0.0) == "Exact match")
        #expect(HumanTelemetryFormatter.loupeIsDifferent(deltaE: 0.05, thresholdDeltaE: 0.0) == false)
        #expect(HumanTelemetryFormatter.loupeIsDifferent(deltaE: 0.25, thresholdDeltaE: 0.0) == true)

        // High custom Engineer threshold (18.0): gate caps at 10.0 so ΔE 16 is still Different color
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 16.0, thresholdDeltaE: 18.0) == "Different color")
        #expect(HumanTelemetryFormatter.loupeIsDifferent(deltaE: 16.0, thresholdDeltaE: 18.0) == true)
    }

    @Test("HumanTelemetryFormatter covers all shift, color, radius, contrast, OCR, and nil-metrics branches")
    func comprehensiveCompactAndDetailTranslation() {
        #expect(HumanTelemetryFormatter.shiftDescription(dx: 0, dy: 0) == nil)
        #expect(HumanTelemetryFormatter.shiftDescription(dx: 6, dy: 0) == "Moved 6px right")
        #expect(HumanTelemetryFormatter.shiftDescription(dx: 0, dy: -3) == "Moved 3px up")
        #expect(HumanTelemetryFormatter.shiftDescription(dx: -5, dy: 4) == "Moved 5px left, 4px down")

        // Nil metrics fallback
        let bareItem = AnnotationItem(index: 1, title: "Manual mark", severity: .visual, rect: NormalizedRect(x: 0, y: 0, width: 0.2, height: 0.2))
        #expect(HumanTelemetryFormatter.compactSummary(for: bareItem) == "Visual")

        // Full combined defect (shift + color + sharper radius + lower contrast + OCR)
        let fullMetrics = RegionDiffMetrics(
            matchPercentage: 29.0,
            changedPixels: 18000,
            totalPixels: 25400,
            meanDeltaE: 46.7,
            maxDeltaE: 64.0,
            averageColorA: RGBAColor(r: 56, g: 189, b: 248),
            averageColorB: RGBAColor(r: 37, g: 99, b: 235),
            dominantChangedColorA: RGBAColor(r: 56, g: 189, b: 248),
            dominantChangedColorB: RGBAColor(r: 37, g: 99, b: 235),
            estimatedShiftX: 6,
            estimatedShiftY: 4,
            ocrDiffSummary: "Ship → Deploy",
            contrastRatioA: 8.9,
            contrastRatioB: 5.1,
            apcaContrastA: 61.0,
            apcaContrastB: -79.0,
            tokenNameA: "sky-400",
            tokenNameB: "blue-600",
            cornerRadiusA: 14,
            cornerRadiusB: 10
        )
        let fullItem = AnnotationItem(index: 1, title: "Primary button", severity: .critical, rect: NormalizedRect(x: 0.1, y: 0.1, width: 0.4, height: 0.1), metrics: fullMetrics)
        #expect(HumanTelemetryFormatter.compactSummary(for: fullItem) == "Color & position · moved 6px right, 4px down")
        let fullChips = HumanTelemetryFormatter.detailChips(for: fullMetrics)
        #expect(fullChips == ["Moved 6px right, 4px down", "Color changed", "Corners sharper", "Lower text contrast", "Text changed"])

        // Pure shift with postWarpColorDeltaE = 0 (must NOT report color change!)
        let shiftOnly = RegionDiffMetrics(
            matchPercentage: 70.0, changedPixels: 200, totalPixels: 1000, meanDeltaE: 12.0, maxDeltaE: 30.0,
            averageColorA: RGBAColor(r: 56, g: 189, b: 248), averageColorB: RGBAColor(r: 37, g: 99, b: 235),
            estimatedShiftX: -4, estimatedShiftY: 0, postWarpColorDeltaE: 0.4
        )
        #expect(HumanTelemetryFormatter.compactSummary(for: AnnotationItem(index: 2, title: "Offset", rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1), metrics: shiftOnly)) == "Moved 4px left")
        #expect(HumanTelemetryFormatter.detailChips(for: shiftOnly) == ["Moved 4px left"])

        // OCR text-only, subtle color shift + rounder corners + stronger contrast, and % similar fallback
        let ocrOnly = RegionDiffMetrics(
            matchPercentage: 88.0, changedPixels: 50, totalPixels: 1000, meanDeltaE: 1.2, maxDeltaE: 4.0,
            averageColorA: RGBAColor(r: 200, g: 200, b: 200), averageColorB: RGBAColor(r: 200, g: 200, b: 200),
            ocrDiffSummary: "Save → Publish"
        )
        #expect(HumanTelemetryFormatter.compactSummary(for: AnnotationItem(index: 3, title: "Copy", rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1), metrics: ocrOnly)) == "Text wording changed")

        let subtleRound = RegionDiffMetrics(
            matchPercentage: 91.0, changedPixels: 90, totalPixels: 1000, meanDeltaE: 5.5, maxDeltaE: 7.0,
            averageColorA: RGBAColor(r: 100, g: 110, b: 120), averageColorB: RGBAColor(r: 100, g: 110, b: 120),
            postWarpColorDeltaE: 6.5, contrastRatioA: 3.2, contrastRatioB: 7.5, cornerRadiusA: 6, cornerRadiusB: 14
        )
        #expect(HumanTelemetryFormatter.compactSummary(for: AnnotationItem(index: 4, title: "Card", rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1), metrics: subtleRound)) == "Subtle color shift")
        #expect(HumanTelemetryFormatter.detailChips(for: subtleRound) == ["Subtle color shift", "Corners rounder", "Stronger text contrast"])

        let fallback = RegionDiffMetrics(
            matchPercentage: 84.0, changedPixels: 160, totalPixels: 1000, meanDeltaE: 1.5, maxDeltaE: 2.0,
            averageColorA: RGBAColor(r: 120, g: 120, b: 120), averageColorB: RGBAColor(r: 120, g: 120, b: 120)
        )
        #expect(HumanTelemetryFormatter.compactSummary(for: AnnotationItem(index: 5, title: "Misc", rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1), metrics: fallback)) == "84% similar")
        #expect(HumanTelemetryFormatter.detailChips(for: fallback).isEmpty)
    }

    @Test("Timecode formatting, WorkspaceMode Codable round-trip, and Visual HTML report omit dev jargon")
    func timecodeCodableAndVisualHTMLReport() throws {
        #expect(HumanTelemetryFormatter.formattedTimecode(currentFrame: 36, frameCount: 72, fps: 120.0) == "0.30s / 0.59s")
        #expect(HumanTelemetryFormatter.formattedTimecode(currentFrame: -5, frameCount: 0, fps: 0.0) == "0.00s / 0.00s")
        #expect(HumanTelemetryFormatter.formattedTimecode(currentFrame: 999, frameCount: 10, fps: .nan) == "0.15s / 0.15s")
        #expect(HumanTelemetryFormatter.formattedTimecode(currentFrame: 600, frameCount: 1201, fps: 60.0) == "10.0s / 20.0s")

        let encoded = try JSONEncoder().encode(WorkspaceMode.visual)
        let decoded = try JSONDecoder().decode(WorkspaceMode.self, from: encoded)
        #expect(decoded == .visual)
        #expect(!WorkspaceMode.visual.summary.isEmpty)
        #expect(!WorkspaceMode.engineer.summary.isEmpty)

        let demo = DemoPairGenerator.generateStaticPair()
        let summary = DiffAnalyzer.analyze(reference: demo.referenceFrames[0].buffer, build: demo.buildFrames[0].buffer)
        let ctx = DiffExportContext(
            sourceA: SourceDescriptor(slot: .reference, kind: .demo(name: "Before"), displayName: "Before", pixelSize: demo.referenceFrames[0].buffer.size),
            sourceB: SourceDescriptor(slot: .build, kind: .demo(name: "After"), displayName: "After", pixelSize: demo.buildFrames[0].buffer.size),
            devicePreset: .desktop1440,
            globalSummary: summary,
            annotations: demo.suggestedAnnotations,
            checklist: [],
            transform: .identity
        )
        let visualHTML = AIPromptExporter.renderInteractiveHTML(ctx, markdownPrompt: "", workspaceMode: .visual)
        #expect(visualHTML.contains("VISUAL MATCH"))
        #expect(visualHTML.contains("A · Original"))
        #expect(visualHTML.contains("Overlay (2)"))
        #expect(!visualHTML.contains("Copy AI Diff Prompt"))
        #expect(!visualHTML.contains("MSSIM"))

        let tmpHTML = FileManager.default.temporaryDirectory
            .appendingPathComponent("parity-visual-report-\(UUID().uuidString).html")
        defer { try? FileManager.default.removeItem(at: tmpHTML) }
        try AIPromptExporter.writeStandaloneHTMLReport(
            to: tmpHTML,
            context: ctx,
            reference: demo.referenceFrames[0].buffer,
            build: demo.buildFrames[0].buffer,
            workspaceMode: .visual
        )
        let savedHTML = try String(contentsOf: tmpHTML, encoding: .utf8)
        #expect(savedHTML.contains("data:image/png;base64,"))
        #expect(savedHTML.contains("VISUAL MATCH"))
        #expect(!savedHTML.contains("Copy AI Diff Prompt"))
    }
}
