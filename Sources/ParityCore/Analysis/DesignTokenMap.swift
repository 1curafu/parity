import Foundation

/// A single named color token parsed from a design-system JSON file (W3C DTCG, Tailwind, or flat key-value).
public struct DesignTokenEntry: Equatable, Hashable, Codable, Sendable {
    public let name: String
    public let color: RGBAColor

    public init(name: String, color: RGBAColor) {
        self.name = name
        self.color = color
    }
}

/// Closest matching design token for a measured pixel color.
public struct DesignTokenMatch: Equatable, Hashable, Sendable {
    public let name: String
    public let color: RGBAColor
    public let deltaE: Double

    public var isExact: Bool { deltaE < 0.25 }
}

/// Maps measured sRGB colors to semantic design-system tokens (e.g. `sky-400`, `brand.primary`).
/// Supports W3C Design Tokens (`$value`), Style Dictionary (`value`), Tailwind nested JSON, and flat `{ "name": "#HEX" }`.
public struct DesignTokenMap: Equatable, Sendable {
    public let entries: [DesignTokenEntry]

    public init(entries: [DesignTokenEntry]) {
        self.entries = entries.sorted { $0.name < $1.name }
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    /// Loads and parses a token JSON file from disk.
    public static func load(from url: URL) throws -> DesignTokenMap {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    /// Parses flat, nested Tailwind, Style Dictionary, or W3C DTCG token JSON.
    public static func parse(data: Data) throws -> DesignTokenMap {
        let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var collected: [DesignTokenEntry] = []
        extractTokens(from: obj, path: [], into: &collected)
        guard !collected.isEmpty else {
            throw TokenMapError.noColorTokensFound
        }
        // Deduplicate by name, keeping the last declared value deterministically.
        var byName: [String: RGBAColor] = [:]
        for entry in collected {
            byName[entry.name] = entry.color
        }
        return DesignTokenMap(entries: byName.map { DesignTokenEntry(name: $0.key, color: $0.value) })
    }

    /// Finds the perceptually closest design token within `maxDeltaE` CIE76 ΔE (deterministic tie-breaker).
    public func match(color: RGBAColor, maxDeltaE: Double = 3.5) -> DesignTokenMatch? {
        guard !entries.isEmpty else { return nil }
        var best: DesignTokenMatch?
        for entry in entries {
            let dE = ColorMath.deltaE(color, entry.color)
            guard dE <= maxDeltaE else { continue }
            if let current = best {
                if dE + 1e-6 < current.deltaE || (abs(dE - current.deltaE) <= 1e-6 && entry.name < current.name) {
                    best = DesignTokenMatch(name: entry.name, color: entry.color, deltaE: dE)
                }
            } else {
                best = DesignTokenMatch(name: entry.name, color: entry.color, deltaE: dE)
            }
        }
        return best
    }

    /// Parses `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, `rgb(r,g,b)`, or `rgba(r,g,b,a)`.
    public static func parseColorString(_ raw: String) -> RGBAColor? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            switch hex.count {
            case 3:
                let chars = Array(hex)
                guard let r = UInt8(String([chars[0], chars[0]]), radix: 16),
                      let g = UInt8(String([chars[1], chars[1]]), radix: 16),
                      let b = UInt8(String([chars[2], chars[2]]), radix: 16) else { return nil }
                return RGBAColor(r: r, g: g, b: b, a: 255)
            case 4:
                let chars = Array(hex)
                guard let r = UInt8(String([chars[0], chars[0]]), radix: 16),
                      let g = UInt8(String([chars[1], chars[1]]), radix: 16),
                      let b = UInt8(String([chars[2], chars[2]]), radix: 16),
                      let a = UInt8(String([chars[3], chars[3]]), radix: 16) else { return nil }
                return RGBAColor(r: r, g: g, b: b, a: a)
            case 6:
                guard let val = UInt32(hex, radix: 16) else { return nil }
                return RGBAColor(
                    r: UInt8((val >> 16) & 0xFF),
                    g: UInt8((val >> 8) & 0xFF),
                    b: UInt8(val & 0xFF),
                    a: 255
                )
            case 8:
                guard let val = UInt32(hex, radix: 16) else { return nil }
                return RGBAColor(
                    r: UInt8((val >> 24) & 0xFF),
                    g: UInt8((val >> 16) & 0xFF),
                    b: UInt8((val >> 8) & 0xFF),
                    a: UInt8(val & 0xFF)
                )
            default:
                return nil
            }
        }

        let lower = s.lowercased()
        if (lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(")), lower.hasSuffix(")") {
            let start = lower.index(lower.startIndex, offsetBy: lower.hasPrefix("rgba(") ? 5 : 4)
            let inner = lower[start..<lower.index(before: lower.endIndex)]
            let parts = inner.split(whereSeparator: { $0 == "," || $0 == "/" || $0 == " " })
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard parts.count == 3 || parts.count == 4,
                  let r = Double(parts[0]), let g = Double(parts[1]), let b = Double(parts[2]),
                  r.isFinite, g.isFinite, b.isFinite else { return nil }
            var alpha = 255.0
            if parts.count == 4 {
                let aStr = parts[3]
                if aStr.hasSuffix("%"), let p = Double(aStr.dropLast()), p.isFinite {
                    alpha = (p / 100.0) * 255.0
                } else if let aVal = Double(aStr), aVal.isFinite {
                    alpha = aVal <= 1.0 ? aVal * 255.0 : aVal
                } else {
                    return nil
                }
            }
            return RGBAColor(
                r: UInt8(finiteClamp(r, 0, 255).rounded()),
                g: UInt8(finiteClamp(g, 0, 255).rounded()),
                b: UInt8(finiteClamp(b, 0, 255).rounded()),
                a: UInt8(finiteClamp(alpha, 0, 255).rounded())
            )
        }
        return nil
    }

    private static func extractTokens(from node: Any, path: [String], into out: inout [DesignTokenEntry]) {
        if let str = node as? String {
            if let color = parseColorString(str), !path.isEmpty {
                out.append(DesignTokenEntry(name: formatTokenName(path), color: color))
            }
            return
        }
        guard let dict = node as? [String: Any] else { return }

        // W3C DTCG (`$value`) or Style Dictionary (`value`) leaf node
        if let rawVal = (dict["$value"] ?? dict["value"]) as? String,
           let color = parseColorString(rawVal),
           !path.isEmpty {
            let explicitType = ((dict["$type"] ?? dict["type"]) as? String)?.lowercased()
            if explicitType == nil || explicitType == "color" {
                out.append(DesignTokenEntry(name: formatTokenName(path), color: color))
                return
            }
        }

        // Recurse into children in deterministic key order
        for key in dict.keys.sorted() {
            if key.hasPrefix("$") || key == "description" || key == "type" { continue }
            guard let child = dict[key] else { continue }
            extractTokens(from: child, path: path + [key], into: &out)
        }
    }

    private static func formatTokenName(_ rawPath: [String]) -> String {
        var segments = rawPath
        if segments.count >= 2 && (segments[0].lowercased() == "colors" || segments[0].lowercased() == "color") {
            segments.removeFirst()
        }
        if segments.count == 2 && segments[1].allSatisfy(\.isNumber) {
            return "\(segments[0])-\(segments[1])"
        }
        return segments.joined(separator: ".")
    }

    /// Built-in core Tailwind palette preset for zero-config semantic token mapping.
    public static let tailwindPreset = DesignTokenMap(entries: [
        .init(name: "slate-950", color: RGBAColor(r: 2, g: 6, b: 23)),
        .init(name: "slate-900", color: RGBAColor(r: 15, g: 23, b: 42)),
        .init(name: "slate-800", color: RGBAColor(r: 30, g: 41, b: 59)),
        .init(name: "slate-600", color: RGBAColor(r: 71, g: 85, b: 105)),
        .init(name: "slate-500", color: RGBAColor(r: 100, g: 116, b: 139)),
        .init(name: "slate-400", color: RGBAColor(r: 148, g: 163, b: 184)),
        .init(name: "slate-200", color: RGBAColor(r: 226, g: 232, b: 240)),
        .init(name: "gray-950", color: RGBAColor(r: 3, g: 7, b: 18)),
        .init(name: "gray-900", color: RGBAColor(r: 17, g: 24, b: 39)),
        .init(name: "gray-600", color: RGBAColor(r: 75, g: 85, b: 99)),
        .init(name: "gray-400", color: RGBAColor(r: 156, g: 163, b: 175)),
        .init(name: "white", color: RGBAColor(r: 255, g: 255, b: 255)),
        .init(name: "black", color: RGBAColor(r: 0, g: 0, b: 0)),
        .init(name: "sky-400", color: RGBAColor(r: 56, g: 189, b: 248)),
        .init(name: "sky-500", color: RGBAColor(r: 14, g: 165, b: 233)),
        .init(name: "blue-400", color: RGBAColor(r: 96, g: 165, b: 250)),
        .init(name: "blue-500", color: RGBAColor(r: 59, g: 130, b: 246)),
        .init(name: "blue-600", color: RGBAColor(r: 37, g: 99, b: 235)),
        .init(name: "indigo-500", color: RGBAColor(r: 99, g: 102, b: 241)),
        .init(name: "indigo-600", color: RGBAColor(r: 79, g: 70, b: 229)),
        .init(name: "violet-500", color: RGBAColor(r: 139, g: 92, b: 246)),
        .init(name: "emerald-400", color: RGBAColor(r: 52, g: 211, b: 153)),
        .init(name: "emerald-500", color: RGBAColor(r: 16, g: 185, b: 129)),
        .init(name: "emerald-600", color: RGBAColor(r: 5, g: 150, b: 105)),
        .init(name: "amber-400", color: RGBAColor(r: 251, g: 191, b: 36)),
        .init(name: "amber-500", color: RGBAColor(r: 245, g: 158, b: 11)),
        .init(name: "amber-600", color: RGBAColor(r: 217, g: 119, b: 6)),
        .init(name: "red-400", color: RGBAColor(r: 248, g: 113, b: 113)),
        .init(name: "red-500", color: RGBAColor(r: 239, g: 68, b: 68)),
        .init(name: "red-600", color: RGBAColor(r: 220, g: 38, b: 38)),
        .init(name: "rose-500", color: RGBAColor(r: 244, g: 63, b: 94)),
    ])

    public enum TokenMapError: LocalizedError {
        case noColorTokensFound

        public var errorDescription: String? {
            switch self {
            case .noColorTokensFound:
                "No valid hex or rgb() color tokens were found in the JSON file."
            }
        }
    }
}
