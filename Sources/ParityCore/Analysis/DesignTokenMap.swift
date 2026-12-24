import Foundation

/// A single named color token parsed from a design-system JSON or CSS file
/// (W3C DTCG, Style Dictionary, Tailwind JSON, CSS custom properties with hex/rgb/hsl/oklch, or flat JSON).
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

/// Maps measured sRGB colors to semantic design-system tokens (e.g. `sky-400`, `brand.primary`, `--color-accent`).
/// Supports W3C Design Tokens (`$value`), Style Dictionary (`value`), Tailwind nested JSON,
/// flat `{ "name": "#HEX" }`, and CSS custom properties (`--var: #hex | rgb() | hsl() | oklch()`).
public struct DesignTokenMap: Equatable, Sendable {
    public let entries: [DesignTokenEntry]

    public init(entries: [DesignTokenEntry]) {
        self.entries = entries.sorted { $0.name < $1.name }
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    /// Loads and parses a `.json` or `.css` token file from disk.
    public static func load(from url: URL) throws -> DesignTokenMap {
        let data = try Data(contentsOf: url)
        if url.pathExtension.lowercased() == "css" {
            guard let text = String(data: data, encoding: .utf8) else {
                throw TokenMapError.noColorTokensFound
            }
            return try parseCSS(text: text)
        }
        return try parse(data: data)
    }

    /// Parses flat, nested Tailwind, Style Dictionary, W3C DTCG JSON, or CSS custom properties (`--var: color;`).
    public static func parse(data: Data) throws -> DesignTokenMap {
        if let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            var collected: [DesignTokenEntry] = []
            extractTokens(from: obj, path: [], into: &collected)
            guard !collected.isEmpty else {
                throw TokenMapError.noColorTokensFound
            }
            return deduplicated(collected)
        }
        if let text = String(data: data, encoding: .utf8), text.contains("--") {
            return try parseCSS(text: text)
        }
        // Re-run JSONSerialization to surface the exact JSON syntax error when input isn't CSS.
        _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        throw TokenMapError.noColorTokensFound
    }

    /// Parses CSS custom properties (`--name: #hex | rgb() | hsl() | oklch();`) from `globals.css` / Tailwind v4 `@theme` files.
    public static func parseCSS(text: String) throws -> DesignTokenMap {
        // Strip /* ... */ comments
        var cleaned = text
        while let start = cleaned.range(of: "/*"),
              let end = cleaned.range(of: "*/", range: start.upperBound..<cleaned.endIndex) {
            cleaned.removeSubrange(start.lowerBound..<end.upperBound)
        }

        let pattern = #"(--[A-Za-z0-9_-]+)\s*:\s*([^;{}]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            throw TokenMapError.noColorTokensFound
        }
        let nsText = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: nsText.length))
        var collected: [DesignTokenEntry] = []
        for m in matches where m.numberOfRanges == 3 {
            let rawName = nsText.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            var rawVal = nsText.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            if let bangRange = rawVal.range(of: "!important", options: .caseInsensitive) {
                rawVal = String(rawVal[..<bangRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let color = parseColorString(rawVal) {
                let displayName = rawName.hasPrefix("--color-")
                    ? String(rawName.dropFirst("--color-".count))
                    : rawName
                collected.append(DesignTokenEntry(name: displayName, color: color))
            }
        }
        guard !collected.isEmpty else {
            throw TokenMapError.noColorTokensFound
        }
        return deduplicated(collected)
    }

    private static func deduplicated(_ collected: [DesignTokenEntry]) -> DesignTokenMap {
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

    /// Parses `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, `rgb()`, `rgba()`, `hsl()`, `hsla()`, or `oklch()`.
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
            let parts = splitColorArgs(inner)
            guard parts.count == 3 || parts.count == 4,
                  let r = parseByteChannel(parts[0]),
                  let g = parseByteChannel(parts[1]),
                  let b = parseByteChannel(parts[2]) else { return nil }
            var alpha = 255.0
            if parts.count == 4 {
                guard let parsedA = parseAlphaChannel(parts[3], allowByteRange: true) else { return nil }
                alpha = parsedA
            }
            return RGBAColor(
                r: UInt8(finiteClamp(r, 0, 255).rounded()),
                g: UInt8(finiteClamp(g, 0, 255).rounded()),
                b: UInt8(finiteClamp(b, 0, 255).rounded()),
                a: UInt8(finiteClamp(alpha, 0, 255).rounded())
            )
        }

        if (lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(")), lower.hasSuffix(")") {
            let start = lower.index(lower.startIndex, offsetBy: lower.hasPrefix("hsla(") ? 5 : 4)
            let inner = lower[start..<lower.index(before: lower.endIndex)]
            let parts = splitColorArgs(inner)
            guard parts.count == 3 || parts.count == 4,
                  let hDeg = parseAngleDegrees(parts[0]),
                  let sat = parsePercentOrUnit(parts[1]),
                  let light = parsePercentOrUnit(parts[2]) else { return nil }
            var alpha = 255.0
            if parts.count == 4 {
                guard let parsedA = parseAlphaChannel(parts[3], allowByteRange: false) else { return nil }
                alpha = parsedA
            }
            return hslToRGBA(hDeg: hDeg, s: finiteClamp(sat, 0, 1), l: finiteClamp(light, 0, 1), alpha: alpha)
        }

        if lower.hasPrefix("oklch("), lower.hasSuffix(")") {
            let start = lower.index(lower.startIndex, offsetBy: 6)
            let inner = lower[start..<lower.index(before: lower.endIndex)]
            let parts = splitColorArgs(inner)
            guard parts.count == 3 || parts.count == 4,
                  let lightness = parsePercentOrUnit(parts[0]),
                  let chroma = parseChroma(parts[1]),
                  let hDeg = parseAngleDegrees(parts[2]) else { return nil }
            var alpha = 255.0
            if parts.count == 4 {
                guard let parsedA = parseAlphaChannel(parts[3], allowByteRange: false) else { return nil }
                alpha = parsedA
            }
            return oklchToRGBA(L: finiteClamp(lightness, 0, 1), C: max(0, chroma), hDeg: hDeg, alpha: alpha)
        }

        return nil
    }

    private static func splitColorArgs(_ inner: Substring) -> [String] {
        inner.split(whereSeparator: { $0 == "," || $0 == "/" || $0 == " " || $0 == "\t" })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func parseByteChannel(_ s: String) -> Double? {
        if s.hasSuffix("%"), let p = Double(s.dropLast()), p.isFinite {
            return (p / 100.0) * 255.0
        }
        guard let v = Double(s), v.isFinite else { return nil }
        return v
    }

    private static func parseAlphaChannel(_ s: String, allowByteRange: Bool) -> Double? {
        if s.hasSuffix("%"), let p = Double(s.dropLast()), p.isFinite {
            return (p / 100.0) * 255.0
        }
        guard let v = Double(s), v.isFinite else { return nil }
        if v <= 1.0 { return v * 255.0 }
        return allowByteRange ? v : (v * 255.0)
    }

    private static func parsePercentOrUnit(_ s: String) -> Double? {
        if s.hasSuffix("%"), let p = Double(s.dropLast()), p.isFinite {
            return p / 100.0
        }
        guard let v = Double(s), v.isFinite else { return nil }
        return v > 1.0 ? (v / 100.0) : v
    }

    private static func parseChroma(_ s: String) -> Double? {
        if s.hasSuffix("%"), let p = Double(s.dropLast()), p.isFinite {
            return (p / 100.0) * 0.4
        }
        guard let v = Double(s), v.isFinite else { return nil }
        return v
    }

    private static func parseAngleDegrees(_ s: String) -> Double? {
        if s == "none" { return 0.0 }
        if s.hasSuffix("deg"), let v = Double(s.dropLast(3)), v.isFinite { return v }
        if s.hasSuffix("rad"), let v = Double(s.dropLast(3)), v.isFinite { return v * 180.0 / .pi }
        if s.hasSuffix("turn"), let v = Double(s.dropLast(4)), v.isFinite { return v * 360.0 }
        if s.hasSuffix("grad"), let v = Double(s.dropLast(4)), v.isFinite { return v * 0.9 }
        guard let v = Double(s), v.isFinite else { return nil }
        return v
    }

    private static func hslToRGBA(hDeg: Double, s: Double, l: Double, alpha: Double) -> RGBAColor {
        let h = ((hDeg.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c * 0.5
        let (r1, g1, b1): (Double, Double, Double) = switch h {
        case 0..<60: (c, x, 0)
        case 60..<120: (x, c, 0)
        case 120..<180: (0, c, x)
        case 180..<240: (0, x, c)
        case 240..<300: (x, 0, c)
        default: (c, 0, x)
        }
        return RGBAColor(
            r: UInt8(finiteClamp((r1 + m) * 255.0, 0, 255).rounded()),
            g: UInt8(finiteClamp((g1 + m) * 255.0, 0, 255).rounded()),
            b: UInt8(finiteClamp((b1 + m) * 255.0, 0, 255).rounded()),
            a: UInt8(finiteClamp(alpha, 0, 255).rounded())
        )
    }

    /// Exact Bjorn Ottosson OKLCH -> OKLab -> linear sRGB -> sRGB conversion (CSS Color Level 4 / Tailwind v4).
    private static func oklchToRGBA(L: Double, C: Double, hDeg: Double, alpha: Double) -> RGBAColor {
        let hRad = hDeg * .pi / 180.0
        let a = C * cos(hRad)
        let b = C * sin(hRad)

        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b

        let l3 = l_ * l_ * l_
        let m3 = m_ * m_ * m_
        let s3 = s_ * s_ * s_

        let rLin = +4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
        let gLin = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
        let bLin = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3

        @inline(__always)
        func linearToSRGB(_ v: Double) -> UInt8 {
            let clamped = finiteClamp(v, 0.0, 1.0)
            let srgb = clamped <= 0.0031308
                ? (12.92 * clamped)
                : (1.055 * pow(clamped, 1.0 / 2.4) - 0.055)
            return UInt8(finiteClamp(srgb * 255.0, 0, 255).rounded())
        }

        return RGBAColor(
            r: linearToSRGB(rLin),
            g: linearToSRGB(gLin),
            b: linearToSRGB(bLin),
            a: UInt8(finiteClamp(alpha, 0, 255).rounded())
        )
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

    /// Complete official 244-color Tailwind CSS palette (all 22 families × 11 shades 50–950 + black/white).
    public static let tailwindPreset: DesignTokenMap = {
        let shades = [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950]
        let families: [(String, [String])] = [
            ("slate",   ["#F8FAFC","#F1F5F9","#E2E8F0","#CBD5E1","#94A3B8","#64748B","#475569","#334155","#1E293B","#0F172A","#020617"]),
            ("gray",    ["#F9FAFB","#F3F4F6","#E5E7EB","#D1D5DB","#9CA3AF","#6B7280","#4B5563","#374151","#1F2937","#111827","#030712"]),
            ("zinc",    ["#FAFAFA","#F4F4F5","#E4E4E7","#D4D4D8","#A1A1AA","#71717A","#52525B","#3F3F46","#27272A","#18181B","#09090B"]),
            ("neutral", ["#FAFAFA","#F5F5F5","#E5E5E5","#D4D4D4","#A3A3A3","#737373","#525252","#404040","#262626","#171717","#0A0A0A"]),
            ("stone",   ["#FAFAF9","#F5F5F4","#E7E5E4","#D6D3D1","#A8A29E","#78716C","#57534E","#44403C","#292524","#1C1917","#0C0A09"]),
            ("red",     ["#FEF2F2","#FEE2E2","#FECACA","#FCA5A5","#F87171","#EF4444","#DC2626","#B91C1C","#991B1B","#7F1D1D","#450A0A"]),
            ("orange",  ["#FFF7ED","#FFEDD5","#FED7AA","#FDBA74","#FB923C","#F97316","#EA580C","#C2410C","#9A3412","#7C2D12","#431407"]),
            ("amber",   ["#FFFBEB","#FEF3C7","#FDE68A","#FCD34D","#FBBF24","#F59E0B","#D97706","#B45309","#92400E","#78350F","#451A03"]),
            ("yellow",  ["#FEFCE8","#FEF9C3","#FEF08A","#FDE047","#FACC15","#EAB308","#CA8A04","#A16207","#854D0E","#713F12","#422006"]),
            ("lime",    ["#F7FEE7","#ECFCCB","#D9F99D","#BEF264","#A3E635","#84CC16","#65A30D","#4D7C0F","#3F6212","#365314","#1A2E05"]),
            ("green",   ["#F0FDF4","#DCFCE7","#BBF7D0","#86EFAC","#4ADE80","#22C55E","#16A34A","#15803D","#166534","#14532D","#052E16"]),
            ("emerald", ["#ECFDF5","#D1FAE5","#A7F3D0","#6EE7B7","#34D399","#10B981","#059669","#047857","#065F46","#064E3B","#022C22"]),
            ("teal",    ["#F0FDFA","#CCFBF1","#99F6E4","#5EEAD4","#2DD4BF","#14B8A6","#0D9488","#0F766E","#115E59","#134E4A","#042F2E"]),
            ("cyan",    ["#ECFEFF","#CFFAFE","#A5F3FC","#67E8F9","#22D3EE","#06B6D4","#0891B2","#0E7490","#155E75","#164E63","#083344"]),
            ("sky",     ["#F0F9FF","#E0F2FE","#BAE6FD","#7DD3FC","#38BDF8","#0EA5E9","#0284C7","#0369A1","#075985","#0C4A6E","#082F49"]),
            ("blue",    ["#EFF6FF","#DBEAFE","#BFDBFE","#93C5FD","#60A5FA","#3B82F6","#2563EB","#1D4ED8","#1E40AF","#1E3A8A","#172554"]),
            ("indigo",  ["#EEF2FF","#E0E7FF","#C7D2FE","#A5B4FC","#818CF8","#6366F1","#4F46E5","#4338CA","#3730A3","#312E81","#1E1B4B"]),
            ("violet",  ["#F5F3FF","#EDE9FE","#DDD6FE","#C4B5FD","#A78BFA","#8B5CF6","#7C3AED","#6D28D9","#5B21B6","#4C1D95","#2E1065"]),
            ("purple",  ["#FAF5FF","#F3E8FF","#E9D5FF","#D8B4FE","#C084FC","#A855F7","#9333EA","#7E22CE","#6B21A8","#581C87","#3B0764"]),
            ("fuchsia", ["#FDF4FF","#FAE8FF","#F5D0FE","#F0ABFC","#E879F9","#D946EF","#C026D3","#A21CAF","#86198F","#701A75","#4A044E"]),
            ("pink",    ["#FDF2F8","#FCE7F3","#FBCFE8","#F9A8D4","#F472B6","#EC4899","#DB2777","#BE185D","#9D174D","#831843","#500724"]),
            ("rose",    ["#FFF1F2","#FFE4E6","#FECDD3","#FDA4AF","#FB7185","#F43F5E","#E11D48","#BE123C","#9F1239","#881337","#4C0519"]),
        ]
        var items: [DesignTokenEntry] = [
            .init(name: "white", color: .white),
            .init(name: "black", color: .black)
        ]
        items.reserveCapacity(244)
        for (family, hexes) in families {
            for (idx, hex) in hexes.enumerated() {
                if let c = parseColorString(hex) {
                    items.append(DesignTokenEntry(name: "\(family)-\(shades[idx])", color: c))
                }
            }
        }
        return DesignTokenMap(entries: items)
    }()

    public enum TokenMapError: LocalizedError {
        case noColorTokensFound

        public var errorDescription: String? {
            switch self {
            case .noColorTokensFound:
                "No valid hex, rgb(), hsl(), or oklch() color tokens were found in the file."
            }
        }
    }
}
