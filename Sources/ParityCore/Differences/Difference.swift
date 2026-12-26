import Foundation

/// One line of the Design / Build table.
public struct DifferenceRow: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case text, position, width, height, color, contrast, apca, radius, start
    }

    public var kind: Kind
    public var label: String
    public var design: String
    public var build: String
    public var designColor: RGBAColor?
    public var buildColor: RGBAColor?
    public var designToken: String?
    public var buildToken: String?
    /// Read from pixels, not exact. Shown with "about".
    public var isEstimate: Bool

    public var id: Kind { kind }

    public init(
        kind: Kind, label: String, design: String, build: String,
        designColor: RGBAColor? = nil, buildColor: RGBAColor? = nil,
        designToken: String? = nil, buildToken: String? = nil,
        isEstimate: Bool = false
    ) {
        self.kind = kind
        self.label = label
        self.design = design
        self.build = build
        self.designColor = designColor
        self.buildColor = buildColor
        self.designToken = designToken
        self.buildToken = buildToken
        self.isEstimate = isEstimate
    }
}

public struct ColorDistance: Equatable, Sendable {
    public var e76: Double
    public var e2000: Double
}

/// The formula color distances are shown and filtered by.
public enum ColorFormula: String, CaseIterable, Codable, Sendable {
    case e76, e2000

    public var title: String { self == .e76 ? "\u{0394}E76" : "\u{0394}E00" }
}

/// One thing that differs, ready to be shown, listed, copied or reported.
public struct Difference: Identifiable, Equatable, Sendable {
    public enum State: Sendable { case shown, hidden, ignored }

    public var id: UUID
    public var number: Int
    public var state: State
    public var name: String
    /// True when the name is wording found in the picture.
    public var isNamedByText: Bool
    /// What happened, without the name: "Moved 6 px right. Darker, with sharper corners."
    public var summary: String
    public var rows: [DifferenceRow]
    public var rect: NormalizedRect?
    /// Both formulas for the changed color, when there is one.
    public var colorDistance: ColorDistance?
    /// Distance the sensitivity ruler filters by. Set only when color is all that changed.
    public var colorStrength: Double?
    /// Contrast of the design's own text color when it is below WCAG AA.
    public var designContrastBelowAA: Double?
    public var motion: MotionDifference?
    /// The one value that says most, for the end of a line: "+6, +4 pt", "\u{0394}E 5.6", "41, now 14".
    public var shortValue: String = ""
    /// Where the element is in the design and in the build. Known only when both outlines are.
    public var designRect: NormalizedRect?
    public var buildRect: NormalizedRect?
    /// What a person wrote about it.
    public var note: String = ""
    public var isImportant: Bool = false

    public enum Topic: String, CaseIterable, Sendable {
        case position, size, color, text, movement, other

        public var title: String {
            switch self {
            case .position: "Position"
            case .size: "Size"
            case .color: "Color"
            case .text: "Text"
            case .movement: "Movement"
            case .other: "Other"
            }
        }
    }

    /// What it is mostly about, to narrow a long list.
    public var topic: Topic {
        if isMotion { return .movement }
        let kinds = Set(rows.map(\.kind))
        if kinds.contains(.text) { return .text }
        if kinds.contains(.position) { return .position }
        if kinds.contains(.width) || kinds.contains(.height) || kinds.contains(.radius) { return .size }
        return kinds.contains(.color) ? .color : .other
    }

    public var isMotion: Bool { motion != nil }
    public var isColorOnly: Bool { colorStrength != nil }

    /// The same with its name, for VoiceOver, the report and the copied text:
    /// "\u{201C}Pay\u{201D} moved 6 px right. It is darker and has sharper corners."
    public var sentence: String = ""

    /// Stable id for the single motion difference.
    public static let motionID = UUID(uuidString: "4D4F5449-4F4E-4000-8000-000000000001")!
}

enum DifferenceWriter {
    static func make(item: AnnotationItem, contentSize: PixelSize, unit: MeasureUnit, formula: ColorFormula = .e76) -> Difference {
        let area = item.rect.pixelRect(in: contentSize)
        let named = areaName(item: item, area: area, unit: unit)
        var words = DifferenceWords(subject: named.fromText ? "\u{201C}\(named.name)\u{201D}" : "The area" + named.name.dropFirst("Area".count))
        guard let m = item.metrics else {
            var difference = Difference(
                id: item.id, number: item.index, state: .shown, name: named.name, isNamedByText: named.fromText,
                summary: words.summary, rows: [], rect: item.rect
            )
            difference.sentence = words.sentence
            return difference
        }

        var rows: [DifferenceRow] = []
        var onlyColor = true

        // Wording
        if let a = item.textA, let b = item.textB, normalized(a) != normalized(b) {
            onlyColor = false
            if a.isEmpty {
                words.say("Not in the design.", "is not in the design.")
            } else if b.isEmpty {
                words.say("Missing from the build.", "is missing from the build.")
            } else {
                let design = "\u{201C}\(shortened(a, to: 40))\u{201D}"
                words.say("Says \u{201C}\(shortened(b, to: 40))\u{201D} instead of \(design).", "should say \(design).")
            }
            rows.append(DifferenceRow(kind: .text, label: "Text", design: a.isEmpty ? "None" : a, build: b.isEmpty ? "None" : b))
        }

        // Between two different things a shift, a size or a color means nothing.
        let isOther = m.showsOtherContent == true
        if isOther {
            onlyColor = false
            if words.isEmpty { words.say("Shows something else.", "shows something else than the design.") }
        }

        // Position
        let dx = isOther ? 0 : m.estimatedShiftX ?? 0, dy = isOther ? 0 : m.estimatedShiftY ?? 0
        if dx != 0 || dy != 0 {
            onlyColor = false
            words.say("Moved \(movement(dx: dx, dy: dy, unit: unit)).", "moved \(movement(dx: dx, dy: dy, unit: unit)).")
            let origin = m.contentBoundsA.map { ($0.x, $0.y) }
            if let origin {
                rows.append(DifferenceRow(
                    kind: .position, label: "Position",
                    design: "\(unit.number(Double(origin.0))), \(unit.number(Double(origin.1)))",
                    build: "\(unit.number(Double(origin.0 + dx))), \(unit.number(Double(origin.1 + dy)))"
                ))
            } else {
                // The element's own origin is unknown here, so only the offset is stated.
                rows.append(DifferenceRow(kind: .position, label: "Offset", design: "0, 0", build: signedShift(dx: dx, dy: dy, unit: unit)))
            }
        }

        // Size, only when both elements are fully visible in the area
        if !isOther, let a = m.contentBoundsA, let b = m.contentBoundsB {
            var sizes: [String] = []
            for (kind, label, from, to, more, less) in [
                (DifferenceRow.Kind.width, "Width", a.width, b.width, "wider", "narrower"),
                (DifferenceRow.Kind.height, "Height", a.height, b.height, "taller", "shorter"),
            ] {
                let change = to - from
                guard abs(change) >= max(3, Int((Double(from) * 0.03).rounded(.up))) else { continue }
                onlyColor = false
                sizes.append("\(unit.text(Double(abs(change)))) \(change > 0 ? more : less)")
                rows.append(DifferenceRow(
                    kind: kind, label: label,
                    design: unit.text(Double(from)), build: unit.text(Double(to)), isEstimate: true
                ))
            }
            if !sizes.isEmpty { words.say("About \(sizes.joined(separator: " and ")).", "is about \(sizes.joined(separator: " and ")).") }
        }

        // Color
        let colorA = m.displayColorA, colorB = m.displayColorB
        let drift = m.effectiveColorDriftDeltaE
        let textAppeared = item.textA?.isEmpty == true || item.textB?.isEmpty == true
        if !isOther, drift >= noticeableColor, colorA.displayHex != colorB.displayHex, !textAppeared {
            words.color(from: colorA, to: colorB, drift: drift)
            rows.append(DifferenceRow(
                kind: .color, label: "Color",
                design: colorA.displayHex, build: colorB.displayHex,
                designColor: colorA, buildColor: colorB,
                designToken: m.tokenNameA, buildToken: m.tokenNameB
            ))
        }

        // Corners
        if !isOther, let a = m.cornerRadiusA, let b = m.cornerRadiusB, abs(a - b) >= 2 {
            onlyColor = false
            words.parts.append(b < a ? "sharper corners" : "rounder corners")
            rows.append(DifferenceRow(
                kind: .radius, label: "Corner radius",
                design: unit.text(Double(a)), build: unit.text(Double(b)), isEstimate: true
            ))
        }

        // Contrast
        var belowAA: Double?
        if !isOther, let a = m.contrastRatioA, let b = m.contrastRatioB {
            if m.hasSignificantContrastChange, abs(a - b) >= 0.5 {
                words.traits.append(b < a ? "harder to read" : "easier to read")
            }
            rows.append(DifferenceRow(kind: .contrast, label: "Contrast", design: verdict(a), build: verdict(b)))
            if a < 4.5 { belowAA = a }
        }
        if !isOther, let a = m.apcaContrastA, let b = m.apcaContrastB {
            rows.append(DifferenceRow(kind: .apca, label: "APCA contrast", design: String(format: "Lc %.0f", abs(a)), build: String(format: "Lc %.0f", abs(b))))
        }
        let distance = rows.contains { $0.kind == .color }
            ? ColorDistance(e76: ColorMath.deltaE(colorA, colorB), e2000: ColorMath.deltaE2000(colorA, colorB))
            : nil

        // A changed picture has strong pixels but no single changed color. The ruler must not hide it.
        let isPictureChange = drift < noticeableColor && m.maxDeltaE >= 20
        let strength = onlyColor && !isPictureChange ? (formula == .e2000 ? ColorMath.deltaE2000(colorA, colorB) : max(drift, m.meanDeltaE)) : nil

        var difference = Difference(
            id: item.id, number: item.index, state: .shown,
            name: named.name, isNamedByText: named.fromText,
            summary: words.summary, rows: rows, rect: item.rect,
            colorDistance: distance, colorStrength: strength, designContrastBelowAA: belowAA
        )
        if !isOther, let a = m.contentBoundsA, let b = m.contentBoundsB, !contentSize.isEmpty {
            difference.designRect = normalized(a, in: contentSize)
            difference.buildRect = normalized(b, in: contentSize)
        }
        difference.sentence = words.sentence
        difference.shortValue = shortValue(rows: rows, shift: (dx, dy), distance: distance, strength: strength, unit: unit, formula: formula)
        return difference
    }

    private static func normalized(_ r: PixelRect, in size: PixelSize) -> NormalizedRect {
        NormalizedRect(
            x: Double(r.x) / Double(size.width), y: Double(r.y) / Double(size.height),
            width: Double(r.width) / Double(size.width), height: Double(r.height) / Double(size.height)
        )
    }

    private static func shortValue(
        rows: [DifferenceRow], shift: (Int, Int), distance: ColorDistance?, strength: Double?, unit: MeasureUnit, formula: ColorFormula
    ) -> String {
        if let text = rows.first(where: { $0.kind == .text }) {
            let isShort = text.design.count <= 8 && text.build.count <= 8 && text.design != "None" && text.build != "None"
            return isShort ? "\(text.design), now \(text.build)" : "Text"
        }
        if shift != (0, 0) { return "\(signedShift(dx: shift.0, dy: shift.1, unit: unit)) \(unit.symbol)" }
        if let size = rows.first(where: { $0.kind == .width || $0.kind == .height }) { return size.label }
        if let distance { return String(format: "\u{0394}E %.1f", formula == .e2000 ? distance.e2000 : distance.e76) }
        if let strength { return String(format: "\u{0394}E %.1f", strength) }
        return rows.contains { $0.kind == .radius } ? "Corners" : ""
    }

    static func make(motion: MotionDifference, number: Int) -> Difference {
        let late = motion.delayMilliseconds > 0
        var difference = Difference(
            id: Difference.motionID, number: number, state: .shown,
            name: "Movement", isNamedByText: false,
            summary: "Starts \(abs(motion.delayMilliseconds)) ms \(late ? "later" : "earlier") than in the design.",
            rows: [DifferenceRow(
                kind: .start, label: "Starts at",
                design: "\(motion.milliseconds(atFrame: motion.designStart)) ms",
                build: "\(motion.milliseconds(atFrame: motion.buildStart)) ms"
            )],
            motion: motion
        )
        difference.sentence = "The movement starts \(abs(motion.delayMilliseconds)) ms \(late ? "later" : "earlier") than in the design."
        difference.shortValue = "\(late ? "+" : "\u{2212}")\(abs(motion.delayMilliseconds)) ms"
        return difference
    }

    /// Below this, two flat colors look the same to most people.
    static let noticeableColor = 2.3

    // MARK: Words

    static func areaName(item: AnnotationItem, area: PixelRect, unit: MeasureUnit) -> (name: String, fromText: Bool) {
        // The build is what is on screen, so its wording is the easiest to find.
        for candidate in [item.textB, item.textA] {
            if let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return (shortened(text, to: 28), true)
            }
        }
        let origin = item.metrics?.contentBoundsA ?? area
        return ("Area at \(unit.number(Double(origin.x))), \(unit.number(Double(origin.y)))", false)
    }

    static func shortened(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = text.prefix(limit)
        let atWord = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        let kept = atWord.count >= limit / 2 ? atWord : cut
        return kept.trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    static func normalized(_ text: String) -> String {
        String(String.UnicodeScalarView(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    static func movement(dx: Int, dy: Int, unit: MeasureUnit) -> String {
        var parts: [String] = []
        if dx != 0 { parts.append("\(unit.text(Double(abs(dx)))) \(dx > 0 ? "right" : "left")") }
        if dy != 0 { parts.append("\(unit.text(Double(abs(dy)))) \(dy > 0 ? "down" : "up")") }
        return parts.joined(separator: " and ")
    }

    static func signedShift(dx: Int, dy: Int, unit: MeasureUnit) -> String {
        [dx, dy].map { ($0 > 0 ? "+" : $0 < 0 ? "\u{2212}" : "") + unit.number(Double(abs($0))) }.joined(separator: ", ")
    }

    /// Contrast with its meaning, or a number that only a few people can read.
    static func verdict(_ contrast: Double) -> String { String(format: contrast >= 4.5 ? "%.1f AA" : "%.1f, too low", contrast) }
}

/// Builds the two ways one difference is told: short beside the picture, and as a sentence of its own.
struct DifferenceWords {
    var subject: String
    /// Things that need a sentence, such as a move.
    private var leads: [(short: String, full: String)] = []
    /// "darker", "harder to read"
    var traits: [String] = []
    /// "sharper corners"
    var parts: [String] = []
    /// A change of hue has no single word.
    private var hue: (short: String, full: String)?

    init(subject: String) { self.subject = subject }

    var isEmpty: Bool { leads.isEmpty && traits.isEmpty && parts.isEmpty && hue == nil }

    /// - Parameter full: goes on after the name, "moved 6 px right."
    mutating func say(_ short: String, _ full: String) { leads.append((short, full)) }

    mutating func color(from a: RGBAColor, to b: RGBAColor, drift: Double) {
        let labA = ColorMath.toLab(a), labB = ColorMath.toLab(b), lightness = labB.l - labA.l
        let slightly = drift < 8 ? "slightly " : ""
        // Say lighter or darker only when that is most of the change.
        if abs(lightness) >= drift * 0.6 {
            traits.insert("\(slightly)\(lightness > 0 ? "lighter" : "darker")", at: 0)
            return
        }
        let before = Self.name(of: a), after = Self.name(of: b)
        if before == after {
            hue = ("The \(before) is \(slightly)different.", "The \(before) of \(subject) is \(slightly)different.")
        } else {
            traits.insert("\(after) instead of \(before)", at: 0)
        }
    }

    var summary: String {
        var sentences = leads.map(\.short)
        if let hue { sentences.append(hue.short) }
        let look = traits.joined(separator: " and "), with = parts.joined(separator: " and ")
        if !look.isEmpty || !with.isEmpty {
            let text = look.isEmpty ? with : with.isEmpty ? look : "\(look), with \(with)"
            sentences.append(text.prefix(1).uppercased() + text.dropFirst() + ".")
        }
        return sentences.isEmpty ? "Looks different." : sentences.joined(separator: " ")
    }

    var sentence: String {
        var sentences: [String] = []
        for lead in leads { sentences.append("\(sentences.isEmpty ? subject : "It") \(lead.full)") }
        if let hue { sentences.append(sentences.isEmpty ? hue.full : hue.short) }
        let looks = (traits.isEmpty ? [] : ["is " + traits.joined(separator: " and ")]) + (parts.isEmpty ? [] : ["has " + parts.joined(separator: " and ")])
        if !looks.isEmpty { sentences.append("\(sentences.isEmpty ? subject : "It") \(looks.joined(separator: " and ")).") }
        return sentences.isEmpty ? "\(subject) looks different." : sentences.joined(separator: " ")
    }

    /// The word most people would use for a color.
    static func name(of color: RGBAColor) -> String {
        let lab = ColorMath.toLab(color), chroma = (lab.a * lab.a + lab.b * lab.b).squareRoot()
        if chroma < 6 { return lab.l > 95 ? "white" : lab.l < 12 ? "black" : "grey" }
        var angle = atan2(lab.b, lab.a) * 180 / .pi
        if angle < 0 { angle += 360 }
        switch angle {
        case 18..<52: return "red"
        case 52..<82: return lab.l < 45 ? "brown" : "orange"
        case 82..<108: return "yellow"
        case 108..<178: return "green"
        case 178..<228: return "teal"
        case 228..<308: return "blue"
        case 308..<338: return "purple"
        default: return "pink"
        }
    }
}
