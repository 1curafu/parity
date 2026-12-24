import Foundation

public struct PixelSize: Equatable, Hashable, Codable, Sendable {
    public var width: Int
    public var height: Int

    public static let zero = PixelSize(width: 0, height: 0)

    public init(width: Int, height: Int) {
        self.width = max(0, width)
        self.height = max(0, height)
    }

    public var isEmpty: Bool { width == 0 || height == 0 }

    public var aspectRatio: Double {
        guard height > 0 else { return 1.0 }
        return Double(width) / Double(height)
    }

    public var formatted: String {
        "\(width)×\(height)"
    }
}

public enum SourceSlot: String, Identifiable, Codable, Sendable {
    case reference
    case build

    public var id: String { rawValue }

    public var badge: String {
        switch self {
        case .reference: "A"
        case .build: "B"
        }
    }

    public var label: String {
        switch self {
        case .reference: "Reference"
        case .build: "Build"
        }
    }
}

public enum SourceKind: Equatable, Hashable, Codable, Sendable {
    case empty
    case demo(name: String)
    case clipboard(label: String)
    case frozenCapture(appName: String, title: String)
    case imageFile(path: String)
    case videoFile(path: String)
    case webURL(url: String, preset: DevicePreset)
    case htmlFile(path: String, preset: DevicePreset)
    case figmaFrame(fileKey: String, nodeId: String, scale: Double, url: String)
    case liveWindow(windowID: UInt32, appName: String, title: String)

    public var shortTypeLabel: String {
        switch self {
        case .empty: "Empty"
        case .demo: "Demo"
        case .clipboard: "Clipboard"
        case .frozenCapture: "Frozen Window"
        case .imageFile: "Image"
        case .videoFile: "Video"
        case .webURL: "URL"
        case .htmlFile: "HTML"
        case .figmaFrame: "Figma"
        case .liveWindow: "Live Window"
        }
    }

    public var isLiveStream: Bool {
        if case .liveWindow = self { return true }
        return false
    }

    public var isDemo: Bool {
        if case .demo = self { return true }
        return false
    }
}

public struct SourceDescriptor: Equatable, Hashable, Codable, Sendable {
    public var slot: SourceSlot
    public var kind: SourceKind
    public var displayName: String
    public var subtitle: String
    public var pixelSize: PixelSize

    public init(
        slot: SourceSlot,
        kind: SourceKind,
        displayName: String,
        subtitle: String = "",
        pixelSize: PixelSize = .zero
    ) {
        self.slot = slot
        self.kind = kind
        self.displayName = displayName
        self.subtitle = subtitle
        self.pixelSize = pixelSize
    }

    public static func empty(slot: SourceSlot) -> SourceDescriptor {
        SourceDescriptor(
            slot: slot,
            kind: .empty,
            displayName: slot == .reference ? "Pick Reference…" : "Pick Build…",
            subtitle: "File, HTML, URL, or Window",
            pixelSize: .zero
        )
    }
}
