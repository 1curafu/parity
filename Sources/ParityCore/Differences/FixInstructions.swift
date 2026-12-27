import Foundation

/// Plain text that tells a person or a coding agent what to change in the build. Every value
/// says which side it belongs to. Estimates and colors that would hurt legibility are never
/// written as instructions.
public enum FixInstructions {
    public struct Context: Sendable {
        public var designName: String
        public var buildName: String
        public init(designName: String, buildName: String) {
            self.designName = designName
            self.buildName = buildName
        }
    }

    public static func render(_ report: DifferenceReport, context: Context) -> String {
        let shown = report.shown
        guard !shown.isEmpty || !report.notes.isEmpty else {
            return header(report, context, title: "Nothing to change.") + leftovers(report)
        }
        var blocks = shown.map { block(for: $0, unit: report.unit) }
        blocks += report.notes.map { "\($0.number). Note \(position($0.rect)): \($0.text.isEmpty ? "No text" : $0.text)" }
        return header(report, context, title: "Change the build so it matches the design.")
            + "\n" + blocks.joined(separator: "\n\n") + "\n\nLeave everything else as it is." + leftovers(report)
    }

    public static func render(single difference: Difference, in report: DifferenceReport, context: Context) -> String {
        header(report, context, title: "Change the build so it matches the design.")
            + "\n" + block(for: difference, unit: report.unit) + "\n\nLeave everything else as it is."
    }

    private static func header(_ report: DifferenceReport, _ context: Context, title: String) -> String {
        """
        \(title)
        Design: \(context.designName). Build: \(context.buildName).
        Positions are x, y in \(report.unit.longName) from the top left.

        """
    }

    private static func block(for difference: Difference, unit: MeasureUnit) -> String {
        let title = difference.isNamedByText ? "\"\(difference.name)\"" : difference.name
        var lines = ["\(difference.number). \(title)"]
        for row in difference.rows {
            switch row.kind {
            case .text:
                lines.append("   Text: set to \(quoted(row.design)), now \(quoted(row.build))")
            case .position where row.label == "Offset":
                lines.append("   Position: moved by \(row.build) from the design, move it back")
            case .position:
                lines.append("   Position: set to \(row.design), now \(row.build)")
            case .color:
                lines.append(color(row, belowAA: difference.designContrastBelowAA))
            case .width, .height, .radius:
                lines.append("   \(row.label): about \(row.design) in the design, about \(row.build) now. Estimated from pixels, look up the exact value.")
            case .start:
                lines.append("   Start of movement: set to \(row.design), now \(row.build)")
            case .contrast, .apca:
                continue
            }
        }
        if lines.count == 1 {
            lines.append("   \(difference.summary) No exact values could be measured. Compare this area by eye.")
        }
        if !difference.note.isEmpty { lines.append("   Note: \(difference.note)") }
        return lines.joined(separator: "\n")
    }

    private static func color(_ row: DifferenceRow, belowAA: Double?) -> String {
        func value(_ hex: String, _ token: String?) -> String { token.map { "\(hex) (token \($0))" } ?? hex }
        let design = value(row.design, row.designToken), build = value(row.build, row.buildToken)
        guard let belowAA else { return "   Color: set to \(design), now \(build)" }
        return "   Color: do not change yet. Design \(design), build \(build). "
            + "The design's color has contrast \(String(format: "%.1f", belowAA)), below AA 4.5. Ask first."
    }

    private static func leftovers(_ report: DifferenceReport) -> String {
        var text = ""
        if !report.hidden.isEmpty { text += "\nWeaker color changes, not listed: \(names(report.hidden))." }
        if !report.ignored.isEmpty { text += "\nIgnored on purpose, do not change: \(names(report.ignored))." }
        if !report.skippedAreas.isEmpty {
            text += "\n\(report.skippedAreas.count == 1 ? "1 area was" : "\(report.skippedAreas.count) areas were") not checked."
        }
        return text
    }

    private static func names(_ differences: [Difference]) -> String {
        differences.map { $0.isNamedByText ? "\"\($0.name)\"" : $0.name }.joined(separator: ", ")
    }

    private static func quoted(_ text: String) -> String { text == "None" ? "nothing" : "\"\(text)\"" }

    private static func position(_ rect: NormalizedRect) -> String {
        "at \(Int((rect.minX * 100).rounded()))% across, \(Int((rect.minY * 100).rounded()))% down"
    }
}
