import Foundation

@inline(__always)
func finiteClamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
    guard value.isFinite else { return low }
    return min(max(value, low), high)
}

public struct NormalizedRect: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x.isFinite ? x : 0
        self.y = y.isFinite ? y : 0
        self.width = width.isFinite ? max(0, width) : 0
        self.height = height.isFinite ? max(0, height) : 0
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var isEmpty: Bool { !width.isFinite || !height.isFinite || width <= 0 || height <= 0 }

    public func contains(u: Double, v: Double) -> Bool {
        guard !isEmpty, u.isFinite, v.isFinite else { return false }
        return u >= minX && u <= maxX && v >= minY && v <= maxY
    }

    public func clampedToUnit() -> NormalizedRect {
        let x0 = finiteClamp(x, 0.0, 1.0)
        let y0 = finiteClamp(y, 0.0, 1.0)
        let x1 = finiteClamp(x + width, 0.0, 1.0)
        let y1 = finiteClamp(y + height, 0.0, 1.0)
        return NormalizedRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    public func pixelRect(in size: PixelSize) -> PixelRect {
        let c = clampedToUnit()
        guard !c.isEmpty, !size.isEmpty else {
            return PixelRect(x: 0, y: 0, width: 0, height: 0)
        }
        let px = Int((c.x * Double(size.width)).rounded(.down))
        let py = Int((c.y * Double(size.height)).rounded(.down))
        let pw = max(1, Int((c.width * Double(size.width)).rounded()))
        let ph = max(1, Int((c.height * Double(size.height)).rounded()))
        let clampedW = min(pw, max(0, size.width - px))
        let clampedH = min(ph, max(0, size.height - py))
        return PixelRect(x: px, y: py, width: clampedW, height: clampedH)
    }
}

public struct PixelRect: Equatable, Hashable, Codable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = max(0, x)
        self.y = max(0, y)
        self.width = max(0, width)
        self.height = max(0, height)
    }

    public var isEmpty: Bool { width == 0 || height == 0 }
    public var formatted: String { "x:\(x), y:\(y), \(width)×\(height)px" }
}

/// Rectangular dynamic-content exclusion region (clocks, live counters, avatars, ads)
/// ignored by global diff metrics, Auto-Scan defect clustering, and CI pass/fail gates.
public struct IgnoreRegion: Identifiable, Equatable, Hashable, Codable, Sendable {
    public var id: UUID
    public var rect: NormalizedRect
    public var label: String

    public init(id: UUID = UUID(), rect: NormalizedRect, label: String = "Ignored Region") {
        self.id = id
        self.rect = rect.clampedToUnit()
        self.label = label
    }
}

public enum AnnotationSeverity: String, CaseIterable, Identifiable, Codable, Sendable {
    case critical
    case visual
    case spacing
    case motion
    case copy

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .critical: "Critical"
        case .visual: "Visual"
        case .spacing: "Spacing"
        case .motion: "Motion"
        case .copy: "Copy"
        }
    }
}

public struct RegionDiffMetrics: Equatable, Codable, Sendable {
    public var matchPercentage: Double
    public var changedPixels: Int
    public var totalPixels: Int
    public var meanDeltaE: Double
    public var maxDeltaE: Double
    public var averageColorA: RGBAColor
    public var averageColorB: RGBAColor
    /// Dominant color strictly among changed pixels (post-warp when a local shift is detected).
    public var dominantChangedColorA: RGBAColor?
    public var dominantChangedColorB: RGBAColor?
    /// Estimated local translation of Build B relative to Reference A inside this region (in pixels),
    /// measured via color-invariant edge correlation when confidence is high.
    public var estimatedShiftX: Int?
    public var estimatedShiftY: Int?
    /// Post-warp residual color drift ΔE after compensating for any detected local shift.
    public var postWarpColorDeltaE: Double?
    /// Optional Vision OCR copy diff summary (e.g., `"Deploy Now" → "Deploy…"`).
    public var ocrDiffSummary: String?
    /// Optional WCAG 2.1 contrast comparison inside this region.
    public var contrastRatioA: Double?
    public var contrastRatioB: Double?
    /// Optional APCA W3 (0.0.98G-4g) signed perceptual lightness contrast `Lc` (`-108...+106`).
    public var apcaContrastA: Double?
    public var apcaContrastB: Double?
    /// Optional design-system token names resolved from a loaded DesignTokenMap.
    public var tokenNameA: String?
    public var tokenNameB: String?
    /// Optional estimated corner radius (in pixels) for rectangular UI components inside this region.
    public var cornerRadiusA: Int?
    public var cornerRadiusB: Int?
    /// Bounds of the element inside this region on each side, in design content pixels.
    /// Only set when both sides are fully inside the region, so they are safe to compare.
    public var contentBoundsA: PixelRect?
    public var contentBoundsB: PixelRect?
    /// The area shows something else, such as other digits. A shift or a color between two
    /// different things means nothing, so neither is reported.
    public var showsOtherContent: Bool?

    public var displayColorA: RGBAColor {
        dominantChangedColorA ?? averageColorA
    }

    public var displayColorB: RGBAColor {
        dominantChangedColorB ?? averageColorB
    }

    public var formattedCornerRadiusDiff: String? {
        guard let rA = cornerRadiusA, let rB = cornerRadiusB, abs(rA - rB) >= 2 else { return nil }
        return "~\(rA)px → ~\(rB)px"
    }

    public var hasSignificantContrastChange: Bool {
        if let cA = contrastRatioA, let cB = contrastRatioB {
            if ColorMath.wcagRating(for: cA) != ColorMath.wcagRating(for: cB) { return true }
            if (cA - cB >= 1.5) || (min(cA, cB) < 4.5 && abs(cA - cB) >= 0.5) { return true }
        }
        if let lcA = apcaContrastA, let lcB = apcaContrastB {
            let absA = abs(lcA)
            let absB = abs(lcB)
            if ColorMath.apcaRating(for: lcA) != ColorMath.apcaRating(for: lcB) { return true }
            if absA - absB >= 12.0 || (min(absA, absB) < 60.0 && abs(absA - absB) >= 6.0) { return true }
        }
        return false
    }

    public var effectiveColorDriftDeltaE: Double {
        if let postWarp = postWarpColorDeltaE {
            return postWarp
        }
        return ColorMath.deltaE(displayColorA, displayColorB)
    }

    public var formattedShift: String? {
        guard let dx = estimatedShiftX, let dy = estimatedShiftY, (dx != 0 || dy != 0) else {
            return nil
        }
        var parts: [String] = []
        if dx != 0 {
            parts.append("\(dx > 0 ? "+\(dx)" : "\(dx)")px \(dx > 0 ? "right" : "left")")
        }
        if dy != 0 {
            parts.append("\(dy > 0 ? "+\(dy)" : "\(dy)")px \(dy > 0 ? "down" : "up")")
        }
        return parts.joined(separator: ", ")
    }

    public var compactShiftBadge: String? {
        guard let dx = estimatedShiftX, let dy = estimatedShiftY, (dx != 0 || dy != 0) else {
            return nil
        }
        return String(format: "%+d, %+dpx", dx, dy)
    }

    public init(
        matchPercentage: Double,
        changedPixels: Int,
        totalPixels: Int,
        meanDeltaE: Double,
        maxDeltaE: Double,
        averageColorA: RGBAColor,
        averageColorB: RGBAColor,
        dominantChangedColorA: RGBAColor? = nil,
        dominantChangedColorB: RGBAColor? = nil,
        estimatedShiftX: Int? = nil,
        estimatedShiftY: Int? = nil,
        postWarpColorDeltaE: Double? = nil,
        ocrDiffSummary: String? = nil,
        contrastRatioA: Double? = nil,
        contrastRatioB: Double? = nil,
        apcaContrastA: Double? = nil,
        apcaContrastB: Double? = nil,
        tokenNameA: String? = nil,
        tokenNameB: String? = nil,
        cornerRadiusA: Int? = nil,
        cornerRadiusB: Int? = nil,
        contentBoundsA: PixelRect? = nil,
        contentBoundsB: PixelRect? = nil
    ) {
        self.matchPercentage = finiteClamp(matchPercentage, 0, 100)
        self.changedPixels = max(0, changedPixels)
        self.totalPixels = max(0, totalPixels)
        self.meanDeltaE = meanDeltaE.isFinite ? max(0, meanDeltaE) : 0
        self.maxDeltaE = maxDeltaE.isFinite ? max(0, maxDeltaE) : 0
        self.averageColorA = averageColorA
        self.averageColorB = averageColorB
        self.dominantChangedColorA = dominantChangedColorA
        self.dominantChangedColorB = dominantChangedColorB
        self.estimatedShiftX = estimatedShiftX
        self.estimatedShiftY = estimatedShiftY
        self.postWarpColorDeltaE = postWarpColorDeltaE
        self.ocrDiffSummary = ocrDiffSummary
        self.contrastRatioA = contrastRatioA
        self.contrastRatioB = contrastRatioB
        self.apcaContrastA = apcaContrastA
        self.apcaContrastB = apcaContrastB
        self.tokenNameA = tokenNameA
        self.tokenNameB = tokenNameB
        self.cornerRadiusA = cornerRadiusA
        self.cornerRadiusB = cornerRadiusB
        self.contentBoundsA = contentBoundsA
        self.contentBoundsB = contentBoundsB
    }

    /// The same measurements seen from the other side, used when design and build are swapped.
    public func swapped() -> RegionDiffMetrics {
        var m = self
        m.averageColorA = averageColorB
        m.averageColorB = averageColorA
        m.dominantChangedColorA = dominantChangedColorB
        m.dominantChangedColorB = dominantChangedColorA
        m.estimatedShiftX = estimatedShiftX.map { -$0 }
        m.estimatedShiftY = estimatedShiftY.map { -$0 }
        m.contrastRatioA = contrastRatioB
        m.contrastRatioB = contrastRatioA
        m.apcaContrastA = apcaContrastB
        m.apcaContrastB = apcaContrastA
        m.tokenNameA = tokenNameB
        m.tokenNameB = tokenNameA
        m.cornerRadiusA = cornerRadiusB
        m.cornerRadiusB = cornerRadiusA
        m.contentBoundsA = contentBoundsB
        m.contentBoundsB = contentBoundsA
        if let ocr = ocrDiffSummary {
            let parts = ocr.components(separatedBy: " → ")
            m.ocrDiffSummary = parts.count == 2 ? "\(parts[1]) → \(parts[0])" : nil
        }
        return m
    }
}

public struct AnnotationItem: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var index: Int
    public var title: String
    public var note: String
    public var severity: AnnotationSeverity
    public var rect: NormalizedRect
    public var metrics: RegionDiffMetrics?
    public var frameIndex: Int?
    public var createdAt: Date
    /// Wording recognised inside the area on each side. An empty string means "looked, found none".
    public var textA: String?
    public var textB: String?
    /// The person chose to leave this difference as it is.
    public var isIgnored: Bool?
    /// Drawn by a person to carry a note, not found by the comparison. False on a found area whose
    /// `note` was written in this version, because older files used the text alone to mark a note.
    public var isNote: Bool?
    /// The person marked this difference as one that matters.
    public var isImportant: Bool?

    public init(
        id: UUID = UUID(),
        index: Int,
        title: String,
        note: String = "",
        severity: AnnotationSeverity = .visual,
        rect: NormalizedRect,
        metrics: RegionDiffMetrics? = nil,
        frameIndex: Int? = nil,
        createdAt: Date = Date(),
        textA: String? = nil,
        textB: String? = nil,
        isIgnored: Bool? = nil,
        isNote: Bool? = nil,
        isImportant: Bool? = nil
    ) {
        self.id = id
        self.index = max(1, index)
        self.title = title
        self.note = note
        self.severity = severity
        self.rect = rect.clampedToUnit()
        self.metrics = metrics
        self.frameIndex = frameIndex
        self.createdAt = createdAt
        self.textA = textA
        self.textB = textB
        self.isIgnored = isIgnored
        self.isNote = isNote
        self.isImportant = isImportant
    }

    public func swapped() -> AnnotationItem {
        var item = self
        item.metrics = metrics?.swapped()
        item.textA = textB
        item.textB = textA
        return item
    }
}

extension AnnotationItem {
    /// Items of files from earlier versions. Whatever had a text was a note then, but the scan wrote texts
    /// too, "Text: \u{201C}a\u{201D} \u{2192} \u{201C}b\u{201D} \u{00B7} ", in front of what a person had written.
    public func migrated() -> AnnotationItem {
        guard isNote == nil else { return self }
        var item = self
        while item.note.hasPrefix("Text:") {
            guard let end = item.note.range(of: " \u{00B7} ") else {
                item.note = ""
                break
            }
            item.note = String(item.note[end.upperBound...])
        }
        item.note = item.note.trimmingCharacters(in: .whitespacesAndNewlines)
        item.isNote = item.note.isEmpty ? nil : true
        return item
    }
}

public enum ComponentVerdict: String, CaseIterable, Codable, Sendable {
    case unchecked
    case same
    case differs

    public var badgeText: String {
        switch self {
        case .unchecked: "TODO"
        case .same: "SAME"
        case .differs: "DIFFERS"
        }
    }

    public mutating func cycle() {
        switch self {
        case .unchecked: self = .same
        case .same: self = .differs
        case .differs: self = .unchecked
        }
    }
}

public struct ComponentCheckItem: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var verdict: ComponentVerdict
    public var note: String

    public init(
        id: UUID = UUID(),
        name: String,
        verdict: ComponentVerdict = .unchecked,
        note: String = ""
    ) {
        self.id = id
        self.name = name
        self.verdict = verdict
        self.note = note
    }

    public static let defaultChecklist: [ComponentCheckItem] = [
        ComponentCheckItem(name: "Layout and spacing"),
        ComponentCheckItem(name: "Text and contrast"),
        ComponentCheckItem(name: "Colors and surfaces"),
        ComponentCheckItem(name: "Corners, borders and icons"),
        ComponentCheckItem(name: "Movement"),
    ]
}
