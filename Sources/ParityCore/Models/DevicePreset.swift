import Foundation

/// Standard target viewport sizes for loading HTML prototypes / localhost URLs
/// and tagging device-matrix visual QA passes.
public enum DevicePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case iphonePro
    case iphoneCompact
    case ipadPro11
    case desktop1440
    case desktopQHD
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .iphonePro: "iPhone Pro"
        case .iphoneCompact: "iPhone Compact"
        case .ipadPro11: "iPad Pro 11\""
        case .desktop1440: "Desktop 1440"
        case .desktopQHD: "Desktop QHD"
        case .custom: "Custom"
        }
    }

    public var logicalWidth: Int {
        switch self {
        case .iphonePro: 393
        case .iphoneCompact: 375
        case .ipadPro11: 834
        case .desktop1440: 1440
        case .desktopQHD: 2560
        case .custom: 1280
        }
    }

    public var logicalHeight: Int {
        switch self {
        case .iphonePro: 852
        case .iphoneCompact: 667
        case .ipadPro11: 1194
        case .desktop1440: 900
        case .desktopQHD: 1440
        case .custom: 800
        }
    }

    public var scaleFactor: Double {
        switch self {
        case .iphonePro: 3.0
        case .iphoneCompact: 2.0
        case .ipadPro11: 2.0
        case .desktop1440: 2.0
        case .desktopQHD: 1.0
        case .custom: 2.0
        }
    }

    public var pixelSize: PixelSize {
        PixelSize(
            width: Int((Double(logicalWidth) * scaleFactor).rounded()),
            height: Int((Double(logicalHeight) * scaleFactor).rounded())
        )
    }

    public var summary: String {
        "\(logicalWidth)×\(logicalHeight) @\(Int(scaleFactor))x"
    }
}

/// Normalized [0, 0.45] edge crop insets used to strip window titlebars or simulator bezels.
public struct TrimInsets: Equatable, Hashable, Codable, Sendable {
    public var top: Double
    public var left: Double
    public var bottom: Double
    public var right: Double

    public static let zero = TrimInsets(top: 0, left: 0, bottom: 0, right: 0)

    public init(top: Double = 0, left: Double = 0, bottom: Double = 0, right: Double = 0) {
        self.top = Self.clamp(top)
        self.left = Self.clamp(left)
        self.bottom = Self.clamp(bottom)
        self.right = Self.clamp(right)
    }

    public var isZero: Bool {
        top == 0 && left == 0 && bottom == 0 && right == 0
    }

    public var activeWidth: Double {
        max(0.05, 1.0 - left - right)
    }

    public var activeHeight: Double {
        max(0.05, 1.0 - top - bottom)
    }

    /// Maps normalized content UV [0, 1] into raw texture UV accounting for trimmed edges.
    public func mapUV(_ uv: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2<Double>(
            left + uv.x * activeWidth,
            top + uv.y * activeHeight
        )
    }

    private static func clamp(_ value: Double) -> Double {
        finiteClamp(value, 0.0, 0.45)
    }
}

public enum WindowTrimPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case macTitlebar
    case browserToolbar
    case iosSimulatorBezel

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: "Raw Window"
        case .macTitlebar: "Trim Titlebar"
        case .browserToolbar: "Trim Browser Chrome"
        case .iosSimulatorBezel: "iOS Simulator Screen"
        }
    }

    public var insets: TrimInsets {
        switch self {
        case .none:
            return .zero
        case .macTitlebar:
            return TrimInsets(top: 0.035, left: 0, bottom: 0, right: 0)
        case .browserToolbar:
            return TrimInsets(top: 0.095, left: 0, bottom: 0, right: 0)
        case .iosSimulatorBezel:
            return TrimInsets(top: 0.055, left: 0.055, bottom: 0.04, right: 0.055)
        }
    }
}
