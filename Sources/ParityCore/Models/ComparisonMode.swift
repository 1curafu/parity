import Foundation

/// Visual comparison modes rendered on GPU by Parity's Metal pipeline.
public enum ComparisonMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case split
    case onionSkin
    case diffHeatmap
    case sideBySide

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .split: "Split"
        case .onionSkin: "Onion"
        case .diffHeatmap: "Diff"
        case .sideBySide: "Side-by-Side"
        }
    }

    public var shortcutDigit: String {
        switch self {
        case .split: "1"
        case .onionSkin: "2"
        case .diffHeatmap: "3"
        case .sideBySide: "4"
        }
    }

    public var symbolName: String {
        switch self {
        case .split: "rectangle.split.2x1"
        case .onionSkin: "square.on.square"
        case .diffHeatmap: "flame"
        case .sideBySide: "square.split.2x1"
        }
    }

    public var shaderModeIndex: UInt32 {
        switch self {
        case .split: 0
        case .onionSkin: 1
        case .diffHeatmap: 2
        case .sideBySide: 3
        }
    }
}

public enum SplitOrientation: String, CaseIterable, Codable, Sendable {
    case vertical
    case horizontal

    public mutating func toggle() {
        self = (self == .vertical) ? .horizontal : .vertical
    }
}

public enum OnionBlendStyle: String, CaseIterable, Codable, Sendable {
    case normal
    case difference

    public var title: String {
        switch self {
        case .normal: "Alpha"
        case .difference: "Difference"
        }
    }
}

/// Studio canvas background outside image bounds (transparency checkerboard stays strictly inside image bounds).
public enum CanvasBackdrop: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case dark
    case light
    case checker

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: "Auto"
        case .dark: "Dark"
        case .light: "Light"
        case .checker: "Checker"
        }
    }

    public var shaderIndex: UInt32 {
        switch self {
        case .auto: 0
        case .dark: 1
        case .light: 2
        case .checker: 3
        }
    }
}

/// Color-vision deficiency simulation applied in the Metal shader for accessibility QA.
public enum ColorBlindnessMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case protanopia
    case deuteranopia
    case tritanopia
    case achromatopsia

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: "Normal Vision"
        case .protanopia: "Protanopia (No Red)"
        case .deuteranopia: "Deuteranopia (No Green)"
        case .tritanopia: "Tritanopia (No Blue)"
        case .achromatopsia: "Achromatopsia (Mono)"
        }
    }

    public var shortTitle: String {
        switch self {
        case .none: "Off"
        case .protanopia: "Protan"
        case .deuteranopia: "Deutan"
        case .tritanopia: "Tritan"
        case .achromatopsia: "Mono"
        }
    }

    public var shaderIndex: UInt32 {
        switch self {
        case .none: 0
        case .protanopia: 1
        case .deuteranopia: 2
        case .tritanopia: 3
        case .achromatopsia: 4
        }
    }
}
