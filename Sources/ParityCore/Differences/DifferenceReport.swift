import Foundation

/// The single answer to "what differs". The title, list, marks, copied text and report all read
/// from it, so their counts cannot disagree.
public struct DifferenceReport: Equatable, Sendable {
    public struct Note: Identifiable, Equatable, Sendable {
        public var id: UUID
        public var number: Int
        public var text: String
        public var rect: NormalizedRect
    }

    /// Every difference in reading order, whatever its state. Numbers never change with a filter.
    public var all: [Difference]
    public var notes: [Note]
    /// Areas a person asked not to check at all.
    public var skippedAreas: [IgnoreRegion]
    public var unit: MeasureUnit

    public static let empty = DifferenceReport(all: [], notes: [], skippedAreas: [], unit: .pixels)

    public init(all: [Difference], notes: [Note], skippedAreas: [IgnoreRegion], unit: MeasureUnit) {
        self.all = all
        self.notes = notes
        self.skippedAreas = skippedAreas
        self.unit = unit
    }

    public var shown: [Difference] { all.filter { $0.state == .shown } }
    public var hidden: [Difference] { all.filter { $0.state == .hidden } }
    public var ignored: [Difference] { all.filter { $0.state == .ignored } }

    /// - Parameter sensitivity: color-only differences weaker than this are hidden, never dropped.
    public static func build(
        items: [AnnotationItem],
        motion: MotionDifference? = nil,
        isMotionIgnored: Bool = false,
        motionNote: String = "",
        isMotionImportant: Bool = false,
        skippedAreas: [IgnoreRegion] = [],
        sensitivity: Double,
        contentSize: PixelSize,
        unit: MeasureUnit,
        formula: ColorFormula = .e76
    ) -> DifferenceReport {
        let found = items.filter { $0.isNote != true }.sorted(by: readingOrder)
        var differences: [Difference] = found.enumerated().map { index, item in
            var difference = DifferenceWriter.make(item: item, contentSize: contentSize, unit: unit, formula: formula)
            difference.note = item.note
            difference.isImportant = item.isImportant == true
            difference.number = index + 1
            if item.isIgnored == true {
                difference.state = .ignored
            } else if let strength = difference.colorStrength, strength < sensitivity {
                difference.state = .hidden
            }
            return difference
        }
        if let motion {
            var difference = DifferenceWriter.make(motion: motion, number: differences.count + 1)
            difference.state = isMotionIgnored ? .ignored : .shown
            difference.note = motionNote
            difference.isImportant = isMotionImportant
            differences.append(difference)
        }
        let notes = items.filter { $0.isNote == true }.sorted(by: readingOrder).enumerated().map { index, item in
            Note(id: item.id, number: differences.count + index + 1, text: item.note, rect: item.rect)
        }
        return DifferenceReport(all: differences, notes: notes, skippedAreas: skippedAreas, unit: unit)
    }

    /// Top to bottom, then left to right. Areas whose tops are close count as one line.
    static func readingOrder(_ a: AnnotationItem, _ b: AnnotationItem) -> Bool {
        let rowA = (a.rect.minY / 0.02).rounded(.down), rowB = (b.rect.minY / 0.02).rounded(.down)
        if rowA != rowB { return rowA < rowB }
        if a.rect.minX != b.rect.minX { return a.rect.minX < b.rect.minX }
        return a.id.uuidString < b.id.uuidString
    }

    // MARK: Words for the title

    public var headline: String {
        if all.isEmpty { return "Matches the design" }
        var parts: [String] = []
        switch shown.count {
        case 0: parts.append(hidden.isEmpty ? "Nothing left to fix" : "No strong differences")
        case 1: parts.append("1 difference")
        default: parts.append("\(shown.count) differences")
        }
        if !hidden.isEmpty { parts.append("\(hidden.count) hidden") }
        if !ignored.isEmpty { parts.append("\(ignored.count) ignored") }
        return parts.joined(separator: ", ")
    }

    public subscript(id id: UUID?) -> Difference? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// The difference to go to from `id`, stepping through the ones on screen.
    public func neighbor(of id: UUID?, step: Int) -> Difference? {
        let list = shown
        guard !list.isEmpty else { return nil }
        guard let id, let origin = all.first(where: { $0.id == id }) else {
            return step >= 0 ? list.first : list.last
        }
        if step >= 0 {
            return list.first { $0.number > origin.number } ?? list.first
        }
        return list.last { $0.number < origin.number } ?? list.last
    }
}

/// Whether the two pictures can be compared area by area at all.
public enum PictureRelation: Equatable, Sendable {
    case comparable
    case differentSizes
    case differentScreens

    public static func classify(summary: GlobalDiffSummary) -> PictureRelation {
        guard !summary.sizeA.isEmpty, !summary.sizeB.isEmpty else { return .comparable }
        let aspect = summary.sizeA.aspectRatio / max(summary.sizeB.aspectRatio, 0.01)
        if summary.diffPercentage >= 55 || (summary.diffPercentage >= 30 && !(0.75...1.33).contains(aspect)) {
            return .differentScreens
        }
        return summary.sizeMismatch ? .differentSizes : .comparable
    }
}

/// What a reload of the build changed.
public struct ReloadOutcome: Equatable, Sendable {
    public var fixed: [String]
    public var remaining: [String]
    public var new: [String]

    public init(fixed: [String], remaining: [String], new: [String]) {
        self.fixed = fixed
        self.remaining = remaining
        self.new = new
    }

    public static func compare(before: DifferenceReport, after: DifferenceReport) -> ReloadOutcome {
        var unmatched = after.all.filter { $0.state != .ignored }
        var fixed: [String] = [], remaining: [String] = []
        for old in before.all where old.state != .ignored {
            if let index = unmatched.firstIndex(where: { isSame(old, $0) }) {
                remaining.append(unmatched.remove(at: index).name)
            } else {
                fixed.append(old.name)
            }
        }
        return ReloadOutcome(fixed: fixed, remaining: remaining, new: unmatched.map(\.name))
    }

    public var sentence: String {
        var parts: [String] = []
        if !fixed.isEmpty { parts.append("\(fixed.count) fixed") }
        if !remaining.isEmpty { parts.append("\(remaining.count) left") }
        if !new.isEmpty { parts.append("\(new.count) new") }
        return parts.isEmpty ? "Reloaded. Nothing changed." : "Reloaded: " + parts.joined(separator: ", ") + "."
    }

    static func isSame(_ a: Difference, _ b: Difference) -> Bool {
        if a.isMotion || b.isMotion { return a.isMotion && b.isMotion }
        guard let ra = a.rect, let rb = b.rect else { return false }
        return overlap(ra, rb) >= 0.3
    }

    /// Shared area as a part of the smaller one, so an area that shrank is still the same area.
    public static func overlap(_ a: NormalizedRect, _ b: NormalizedRect) -> Double {
        let w = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let h = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        guard w > 0, h > 0 else { return 0 }
        let smaller = min(a.width * a.height, b.width * b.height)
        return smaller > 0 ? w * h / smaller : 0
    }
}

/// Finds differences and measures everything the interface needs about each one.
public enum DifferenceScanner {
    public static let maximumCount = 24
    /// Changes weaker than this are noise from rendering, not design changes.
    public static let noiseFloor = 2.5

    public static func scan(
        reference: PixelBuffer,
        build: PixelBuffer,
        transform: ViewportTransform,
        sensitivity: Double,
        ignoreAntialiasing: Bool = false,
        skippedAreas: [IgnoreRegion] = [],
        tokenMap: DesignTokenMap? = nil,
        frameIndex: Int? = nil
    ) -> [AnnotationItem] {
        let found = DefectDetector.detect(
            reference: reference, build: build, transform: transform,
            options: DefectDetector.Options(
                thresholdDeltaE: min(noiseFloor, max(0.5, sensitivity)),
                maxClusters: maximumCount,
                verticalMergeGapNormalized: 0.004,
                ignoreRegions: skippedAreas,
                ignoreAntialiasing: ignoreAntialiasing,
                tokenMap: tokenMap
            ),
            frameIndex: frameIndex
        )
        return found.map { item in
            var item = item
            if let bounds = ContentBoundsEstimator.estimate(reference: reference, build: build, rect: item.rect, transform: transform) {
                item.metrics?.contentBoundsA = bounds.design
                item.metrics?.contentBoundsB = bounds.build
            }
            ContentCheck.verify(&item, reference: reference, build: build, transform: transform)
            return item
        }
    }

    /// Carries identity, ignored state and recognised wording from the previous scan to the new
    /// one, and keeps everything a person drew.
    public static func merge(found: [AnnotationItem], previous: [AnnotationItem], keepText: Bool) -> [AnnotationItem] {
        var old = previous.filter { $0.isNote != true }
        var merged: [AnnotationItem] = found.map { item in
            guard let index = old.indices.max(by: { ReloadOutcome.overlap(old[$0].rect, item.rect) < ReloadOutcome.overlap(old[$1].rect, item.rect) }),
                  ReloadOutcome.overlap(old[index].rect, item.rect) >= 0.3 else { return item }
            let match = old.remove(at: index)
            var item = item
            item.id = match.id
            item.isIgnored = match.isIgnored
            item.note = match.note
            item.isNote = match.isNote
            item.isImportant = match.isImportant
            if keepText, isUnchanged(match, item) {
                item.textA = match.textA
                item.textB = match.textB
                item.metrics?.ocrDiffSummary = match.metrics?.ocrDiffSummary
            }
            return item
        }
        merged.append(contentsOf: previous.filter { $0.isNote == true })
        for index in merged.indices { merged[index].index = index + 1 }
        return merged
    }

    /// Found areas that are gone for now but carry something a person said: a note, a decision to ignore,
    /// importance. One scan of a half-finished build must not throw that away, so they wait and are
    /// offered to the next `merge` as earlier items.
    public static func waiting(before: [AnnotationItem], after: [AnnotationItem]) -> [AnnotationItem] {
        let present = Set(after.map(\.id))
        return before.filter { $0.isNote != true && !present.contains($0.id) && (!$0.note.isEmpty || $0.isIgnored == true || $0.isImportant == true) }
    }

    /// Same place and about as many changed pixels. Only then is wording read earlier still true.
    private static func isUnchanged(_ a: AnnotationItem, _ b: AnnotationItem) -> Bool {
        let edges = [a.rect.minX - b.rect.minX, a.rect.minY - b.rect.minY, a.rect.maxX - b.rect.maxX, a.rect.maxY - b.rect.maxY]
        guard edges.allSatisfy({ abs($0) < 0.01 }) else { return false }
        guard let ma = a.metrics, let mb = b.metrics else { return true }
        return Double(abs(ma.changedPixels - mb.changedPixels)) <= Double(max(ma.changedPixels, mb.changedPixels)) * 0.1
    }
}
