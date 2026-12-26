import Foundation

/// The unit positions and sizes are written in. Points are used only when the scale of the
/// picture is known; otherwise values stay in pixels rather than being guessed.
public enum MeasureUnit: Equatable, Sendable {
    case pixels
    case points(scale: Double)

    public var symbol: String {
        switch self {
        case .pixels: "px"
        case .points: "pt"
        }
    }

    public var longName: String {
        switch self {
        case .pixels: "pixels"
        case .points: "points"
        }
    }

    public func value(_ pixels: Double) -> Double {
        switch self {
        case .pixels: pixels
        case .points(let scale): pixels / max(scale, 0.1)
        }
    }

    /// Whole numbers stay whole. Points may end in .5 because Retina pixels do.
    public func number(_ pixels: Double) -> String {
        let converted = value(pixels)
        guard converted.isFinite else { return "0" }
        let halves = (converted * 2).rounded() / 2
        if halves == halves.rounded() { return String(Int(halves)) }
        return String(format: "%.1f", halves)
    }

    public func text(_ pixels: Double) -> String { "\(number(pixels)) \(symbol)" }

    /// Positions live in design content pixels, so the design's scale decides. The build's scale
    /// is used only when both pictures have the same pixel size.
    public static func resolve(design: SourceDescriptor, build: SourceDescriptor) -> MeasureUnit {
        if let scale = knownScale(of: design) { return .points(scale: scale) }
        if design.pixelSize == build.pixelSize, !design.pixelSize.isEmpty, let scale = knownScale(of: build) {
            return .points(scale: scale)
        }
        return .pixels
    }

    public static func knownScale(of source: SourceDescriptor) -> Double? {
        switch source.kind {
        case .figmaFrame(_, _, let scale, _):
            return scale > 0 ? scale : nil
        case .webURL(_, let preset), .htmlFile(_, let preset):
            guard preset != .custom else { return nil }
            return preset.scaleFactor
        case .demo(let name) where name == ExamplePair.name:
            return ExamplePair.scale
        case .frozenCapture(let appName, _) where appName == "iOS Simulator":
            return simulatorScale(for: source.pixelSize)
        default:
            return nil
        }
    }

    /// Native screen widths of iPhones and iPads that ship in the Simulator.
    static func simulatorScale(for size: PixelSize) -> Double? {
        switch min(size.width, size.height) {
        case 1080, 1125, 1170, 1179, 1206, 1242, 1260, 1284, 1290, 1320: 3.0
        case 640, 750, 828, 1488, 1536, 1620, 1640, 1668, 2048, 2064: 2.0
        default: nil
        }
    }
}
