import Foundation

/// Top-level studio experience mode (analogous to Figma Design vs Dev Mode).
/// Both modes share the exact same 120Hz Metal engine and optical analyzer;
/// `visual` translates metrics into plain language and hides advanced engineering controls.
public enum WorkspaceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case visual
    case engineer

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .visual: "Visual"
        case .engineer: "Engineer"
        }
    }

    public var summary: String {
        switch self {
        case .visual: "Plain-language visual comparison"
        case .engineer: "ΔE optics, design tokens, WCAG/APCA & AI prompts"
        }
    }

    public var isEngineer: Bool { self == .engineer }
}

/// Plain-language 3-step comparison sensitivity presets for Visual mode,
/// backed directly by the real perceptual CIE Lab ΔE threshold.
public enum SensitivityPreset: String, CaseIterable, Identifiable, Sendable {
    case strict
    case balanced
    case relaxed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .strict: "Strict"
        case .balanced: "Balanced"
        case .relaxed: "Relaxed"
        }
    }

    public var thresholdDeltaE: Double {
        switch self {
        case .strict: 1.0
        case .balanced: 2.5
        case .relaxed: 6.0
        }
    }

    public static func nearest(for thresholdDeltaE: Double) -> SensitivityPreset {
        guard thresholdDeltaE.isFinite else { return .balanced }
        if thresholdDeltaE < 1.75 { return .strict }
        if thresholdDeltaE <= 4.25 { return .balanced }
        return .relaxed
    }
}

/// Deterministic translator converting Parity's optical metrics (ΔE, MSSIM, shift px,
/// corner radius, WCAG/APCA, OCR, 120Hz frames) into calm, human-readable descriptions
/// for Visual mode — zero duplicated analysis logic.
public enum HumanTelemetryFormatter {
    /// Formats a Visual-mode similarity percentage without falsely rounding real sub-1% diffs up to "100%".
    public static func formattedVisualMatchPercentage(_ percentage: Double) -> String {
        guard percentage.isFinite else { return "0%" }
        let clamped = min(max(percentage, 0.0), 100.0)
        if clamped >= 99.95 { return "100%" }
        if clamped >= 99.5 { return "99.9%" }
        return String(format: "%.0f%%", clamped.rounded())
    }

    public static func matchStatusLine(matchPercentage: Double, defectCount: Int) -> String {
        if matchPercentage >= 99.95 {
            if defectCount == 0 { return "Identical" }
            return defectCount == 1 ? "1 note" : "\(defectCount) notes"
        }
        if defectCount == 1 {
            return "1 visible difference"
        }
        if defectCount > 1 {
            return "\(defectCount) visible differences"
        }
        if matchPercentage >= 99.0 {
            return "Nearly identical"
        }
        if matchPercentage >= 94.0 {
            return "Minor differences"
        }
        return "Major differences"
    }

    /// Single source of truth for Visual loupe threshold gating so text verdict and color badge never contradict.
    private static func effectiveVisualLoupeGate(for thresholdDeltaE: Double) -> Double {
        guard thresholdDeltaE.isFinite else { return 2.5 }
        if thresholdDeltaE <= 0 { return 0.1 }
        return min(max(thresholdDeltaE, 0.1), 10.0)
    }

    public static func loupeIsDifferent(deltaE: Double, thresholdDeltaE: Double) -> Bool {
        guard deltaE.isFinite else { return false }
        let gate = effectiveVisualLoupeGate(for: thresholdDeltaE)
        return deltaE >= gate && deltaE >= 0.1
    }

    public static func loupeVerdict(deltaE: Double, thresholdDeltaE: Double) -> String {
        guard deltaE.isFinite else { return "Exact match" }
        if deltaE < 0.1 {
            return "Exact match"
        }
        let gate = effectiveVisualLoupeGate(for: thresholdDeltaE)
        if deltaE < gate {
            return "Barely noticeable"
        }
        if deltaE < 15.0 {
            return "Subtle color shift"
        }
        return "Different color"
    }

    public static func shiftDescription(dx: Int, dy: Int) -> String? {
        guard dx != 0 || dy != 0 else { return nil }
        var parts: [String] = []
        if dx != 0 {
            parts.append("\(abs(dx))px \(dx > 0 ? "right" : "left")")
        }
        if dy != 0 {
            parts.append("\(abs(dy))px \(dy > 0 ? "down" : "up")")
        }
        return "Moved " + parts.joined(separator: ", ")
    }

    public static func compactSummary(for item: AnnotationItem) -> String {
        guard let m = item.metrics else {
            return item.severity.title
        }
        let shiftText = shiftDescription(dx: m.estimatedShiftX ?? 0, dy: m.estimatedShiftY ?? 0)
        let colorDE = m.effectiveColorDriftDeltaE
        let colorChanged = colorDE >= 3.0
        let textChanged = !(m.ocrDiffSummary?.isEmpty ?? true)

        if let shiftText, colorChanged {
            return "Color & position · \(shiftText.lowercased())"
        }
        if let shiftText {
            return shiftText
        }
        if textChanged {
            return "Text wording changed"
        }
        if colorChanged {
            return colorDE >= 12.0 ? "Color changed" : "Subtle color shift"
        }
        return "\(Int(m.matchPercentage.rounded()))% similar"
    }

    public static func detailChips(for metrics: RegionDiffMetrics) -> [String] {
        var chips: [String] = []
        if let shift = shiftDescription(dx: metrics.estimatedShiftX ?? 0, dy: metrics.estimatedShiftY ?? 0) {
            chips.append(shift)
        }
        let colorDE = metrics.effectiveColorDriftDeltaE
        if colorDE >= 3.0 {
            chips.append(colorDE >= 12.0 ? "Color changed" : "Subtle color shift")
        }
        if let rA = metrics.cornerRadiusA,
           let rB = metrics.cornerRadiusB,
           abs(rA - rB) >= 2 {
            chips.append(rB < rA ? "Corners sharper" : "Corners rounder")
        }
        if metrics.hasSignificantContrastChange,
           let cA = metrics.contrastRatioA,
           let cB = metrics.contrastRatioB {
            if cB < cA {
                chips.append("Lower text contrast")
            } else {
                chips.append("Stronger text contrast")
            }
        }
        if let ocr = metrics.ocrDiffSummary, !ocr.isEmpty {
            chips.append("Text changed")
        }
        return chips
    }

    public static func formattedTimecode(currentFrame: Int, frameCount: Int, fps: Double) -> String {
        let safeFPS = (fps.isFinite && fps > 0) ? fps : 60.0
        let maxIndex = max(0, frameCount - 1)
        let clamped = min(max(0, currentFrame), maxIndex)
        let currentSec = Double(clamped) / safeFPS
        let totalSec = Double(maxIndex) / safeFPS
        if totalSec >= 10.0 {
            return String(format: "%.1fs / %.1fs", currentSec, totalSec)
        }
        return String(format: "%.2fs / %.2fs", currentSec, totalSec)
    }
}
