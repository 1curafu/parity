import ParityCore
import Testing

@Suite("WorkspaceMode & HumanTelemetryFormatter")
struct WorkspaceModeTests {
    @Test("SensitivityPreset maps round-trip cleanly across strict, balanced, and relaxed thresholds")
    func sensitivityPresetMapping() {
        #expect(SensitivityPreset.strict.thresholdDeltaE == 1.0)
        #expect(SensitivityPreset.balanced.thresholdDeltaE == 2.5)
        #expect(SensitivityPreset.relaxed.thresholdDeltaE == 6.0)

        #expect(SensitivityPreset.nearest(for: 0.5) == .strict)
        #expect(SensitivityPreset.nearest(for: 1.0) == .strict)
        #expect(SensitivityPreset.nearest(for: 2.5) == .balanced)
        #expect(SensitivityPreset.nearest(for: 4.0) == .balanced)
        #expect(SensitivityPreset.nearest(for: 6.0) == .relaxed)
        #expect(SensitivityPreset.nearest(for: 12.0) == .relaxed)
    }

    @Test("HumanTelemetryFormatter produces calm plain-language verdicts without engineering jargon")
    func plainLanguageVerdicts() {
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 100.0, defectCount: 0) == "Identical")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 99.2, defectCount: 0) == "Nearly identical")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 95.1, defectCount: 1) == "1 visible difference")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 95.1, defectCount: 3) == "3 visible differences")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 96.0, defectCount: 0) == "Minor differences")
        #expect(HumanTelemetryFormatter.matchStatusLine(matchPercentage: 82.0, defectCount: 0) == "Major differences")

        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 0.0, thresholdDeltaE: 2.5) == "Exact match")
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 1.8, thresholdDeltaE: 2.5) == "Barely noticeable")
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 8.5, thresholdDeltaE: 2.5) == "Subtle color shift")
        #expect(HumanTelemetryFormatter.loupeVerdict(deltaE: 46.7, thresholdDeltaE: 2.5) == "Different color")
    }

    @Test("HumanTelemetryFormatter translates 2D shifts, corner radii, and contrast into clear sentences")
    func shiftAndDetailChipsTranslation() {
        #expect(HumanTelemetryFormatter.shiftDescription(dx: 0, dy: 0) == nil)
        #expect(HumanTelemetryFormatter.shiftDescription(dx: 6, dy: 4) == "Moved 6px right, 4px down")
        #expect(HumanTelemetryFormatter.shiftDescription(dx: -5, dy: -2) == "Moved 5px left, 2px up")

        let metrics = RegionDiffMetrics(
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
        let item = AnnotationItem(index: 1, title: "Primary button", severity: .critical, rect: NormalizedRect(x: 0.1, y: 0.1, width: 0.4, height: 0.1), metrics: metrics)

        #expect(HumanTelemetryFormatter.compactSummary(for: item) == "Color & position · moved 6px right, 4px down")
        let chips = HumanTelemetryFormatter.detailChips(for: metrics)
        #expect(chips.contains("Moved 6px right, 4px down"))
        #expect(chips.contains("Color changed"))
        #expect(chips.contains("Corners sharper"))
        #expect(chips.contains("Lower text contrast"))
        #expect(chips.contains("Text changed"))
    }

    @Test("HumanTelemetryFormatter formats 120Hz motion timecodes cleanly")
    func motionTimecodeFormatting() {
        #expect(HumanTelemetryFormatter.formattedTimecode(currentFrame: 36, frameCount: 72, fps: 120.0) == "0.30s / 0.59s")
        #expect(HumanTelemetryFormatter.formattedTimecode(currentFrame: 0, frameCount: 1, fps: 60.0) == "0.00s / 0.00s")
        #expect(HumanTelemetryFormatter.formattedTimecode(currentFrame: 600, frameCount: 1201, fps: 60.0) == "10.0s / 20.0s")
        #expect(WorkspaceMode.visual.isEngineer == false)
        #expect(WorkspaceMode.engineer.isEngineer == true)
        #expect(WorkspaceMode.visual.title == "Visual")
        #expect(WorkspaceMode.engineer.title == "Engineer")
    }
}
