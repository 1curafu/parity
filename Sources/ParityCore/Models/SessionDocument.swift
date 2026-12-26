import Foundation

/// Serializable `.parity` QA session document (v2, backward-compatible with v1) so teams can
/// save, reopen, or commit full visual review sessions alongside pull requests — including
/// embedded PNG payloads for clipboard / frozen live-window captures and motion timeline state.
public struct ParitySessionDocument: Equatable, Codable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var savedAt: Date
    public var sourceA: SourceDescriptor
    public var sourceB: SourceDescriptor
    public var mode: ComparisonMode
    public var transform: ViewportTransform
    public var devicePreset: DevicePreset
    public var trimPresetA: WindowTrimPreset
    public var trimPresetB: WindowTrimPreset
    public var onionOpacity: Double
    public var onionStyle: OnionBlendStyle
    public var diffThreshold: Double
    public var diffAmplification: Double
    public var flickerHz: Double
    public var flickerEnabled: Bool
    public var emulateReducedMotion: Bool
    public var ignoreAntialiasing: Bool
    public var canvasBackdrop: CanvasBackdrop
    public var colorBlindnessMode: ColorBlindnessMode
    public var annotations: [AnnotationItem]
    public var measurements: [MeasurementItem]
    public var ignoreRegions: [IgnoreRegion]
    public var checklist: [ComponentCheckItem]
    public var notes: String
    public var timelineCurrentFrame: Int?
    public var timelineFrameOffsetB: Int?
    public var timelineLoopStart: Int?
    public var timelineLoopEnd: Int?
    public var embeddedPNGDataA: Data?
    public var embeddedPNGDataB: Data?
    /// The motion difference is not an area, so its ignored state is kept separately.
    public var isMotionIgnored: Bool
    public var motionNote: String
    public var isMotionImportant: Bool

    public init(
        schemaVersion: Int = currentSchemaVersion,
        savedAt: Date = Date(),
        sourceA: SourceDescriptor,
        sourceB: SourceDescriptor,
        mode: ComparisonMode,
        transform: ViewportTransform,
        devicePreset: DevicePreset,
        trimPresetA: WindowTrimPreset,
        trimPresetB: WindowTrimPreset,
        onionOpacity: Double,
        onionStyle: OnionBlendStyle,
        diffThreshold: Double,
        diffAmplification: Double,
        flickerHz: Double,
        flickerEnabled: Bool = false,
        emulateReducedMotion: Bool,
        ignoreAntialiasing: Bool = false,
        canvasBackdrop: CanvasBackdrop = .auto,
        colorBlindnessMode: ColorBlindnessMode = .none,
        annotations: [AnnotationItem],
        measurements: [MeasurementItem],
        ignoreRegions: [IgnoreRegion] = [],
        checklist: [ComponentCheckItem],
        notes: String,
        timelineCurrentFrame: Int? = nil,
        timelineFrameOffsetB: Int? = nil,
        timelineLoopStart: Int? = nil,
        timelineLoopEnd: Int? = nil,
        embeddedPNGDataA: Data? = nil,
        embeddedPNGDataB: Data? = nil,
        isMotionIgnored: Bool = false,
        motionNote: String = "",
        isMotionImportant: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.sourceA = sourceA
        self.sourceB = sourceB
        self.mode = mode
        self.transform = transform
        self.devicePreset = devicePreset
        self.trimPresetA = trimPresetA
        self.trimPresetB = trimPresetB
        self.onionOpacity = finiteClamp(onionOpacity, 0, 1)
        self.onionStyle = onionStyle
        self.diffThreshold = finiteClamp(diffThreshold, 0, 100)
        self.diffAmplification = finiteClamp(diffAmplification, 0.5, 10)
        self.flickerHz = finiteClamp(flickerHz, 0.5, 20)
        self.flickerEnabled = flickerEnabled
        self.emulateReducedMotion = emulateReducedMotion
        self.ignoreAntialiasing = ignoreAntialiasing
        self.canvasBackdrop = canvasBackdrop
        self.colorBlindnessMode = colorBlindnessMode
        self.annotations = annotations
        self.measurements = measurements
        self.ignoreRegions = ignoreRegions
        self.checklist = checklist
        self.notes = notes
        self.timelineCurrentFrame = timelineCurrentFrame
        self.timelineFrameOffsetB = timelineFrameOffsetB
        self.timelineLoopStart = timelineLoopStart
        self.timelineLoopEnd = timelineLoopEnd
        self.embeddedPNGDataA = embeddedPNGDataA
        self.embeddedPNGDataB = embeddedPNGDataB
        self.isMotionIgnored = isMotionIgnored
        self.motionNote = motionNote
        self.isMotionImportant = isMotionImportant
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
        self.sourceA = try c.decode(SourceDescriptor.self, forKey: .sourceA)
        self.sourceB = try c.decode(SourceDescriptor.self, forKey: .sourceB)
        self.mode = try c.decodeIfPresent(ComparisonMode.self, forKey: .mode) ?? .split
        self.transform = try c.decodeIfPresent(ViewportTransform.self, forKey: .transform) ?? .identity
        self.devicePreset = try c.decodeIfPresent(DevicePreset.self, forKey: .devicePreset) ?? .iphonePro
        self.trimPresetA = try c.decodeIfPresent(WindowTrimPreset.self, forKey: .trimPresetA) ?? .none
        self.trimPresetB = try c.decodeIfPresent(WindowTrimPreset.self, forKey: .trimPresetB) ?? .none
        self.onionOpacity = finiteClamp(try c.decodeIfPresent(Double.self, forKey: .onionOpacity) ?? 0.5, 0, 1)
        self.onionStyle = try c.decodeIfPresent(OnionBlendStyle.self, forKey: .onionStyle) ?? .normal
        self.diffThreshold = finiteClamp(try c.decodeIfPresent(Double.self, forKey: .diffThreshold) ?? 2.5, 0, 100)
        self.diffAmplification = finiteClamp(try c.decodeIfPresent(Double.self, forKey: .diffAmplification) ?? 3.0, 0.5, 10)
        self.flickerHz = finiteClamp(try c.decodeIfPresent(Double.self, forKey: .flickerHz) ?? 4.0, 0.5, 20)
        self.flickerEnabled = try c.decodeIfPresent(Bool.self, forKey: .flickerEnabled) ?? false
        self.emulateReducedMotion = try c.decodeIfPresent(Bool.self, forKey: .emulateReducedMotion) ?? false
        self.ignoreAntialiasing = try c.decodeIfPresent(Bool.self, forKey: .ignoreAntialiasing) ?? false
        self.canvasBackdrop = try c.decodeIfPresent(CanvasBackdrop.self, forKey: .canvasBackdrop) ?? .auto
        self.colorBlindnessMode = try c.decodeIfPresent(ColorBlindnessMode.self, forKey: .colorBlindnessMode) ?? .none
        self.annotations = try c.decodeIfPresent([AnnotationItem].self, forKey: .annotations) ?? []
        self.measurements = try c.decodeIfPresent([MeasurementItem].self, forKey: .measurements) ?? []
        self.ignoreRegions = try c.decodeIfPresent([IgnoreRegion].self, forKey: .ignoreRegions) ?? []
        self.checklist = try c.decodeIfPresent([ComponentCheckItem].self, forKey: .checklist) ?? ComponentCheckItem.defaultChecklist
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        self.timelineCurrentFrame = try c.decodeIfPresent(Int.self, forKey: .timelineCurrentFrame)
        self.timelineFrameOffsetB = try c.decodeIfPresent(Int.self, forKey: .timelineFrameOffsetB)
        self.timelineLoopStart = try c.decodeIfPresent(Int.self, forKey: .timelineLoopStart)
        self.timelineLoopEnd = try c.decodeIfPresent(Int.self, forKey: .timelineLoopEnd)
        self.embeddedPNGDataA = try c.decodeIfPresent(Data.self, forKey: .embeddedPNGDataA)
        self.embeddedPNGDataB = try c.decodeIfPresent(Data.self, forKey: .embeddedPNGDataB)
        self.isMotionIgnored = try c.decodeIfPresent(Bool.self, forKey: .isMotionIgnored) ?? false
        self.motionNote = try c.decodeIfPresent(String.self, forKey: .motionNote) ?? ""
        self.isMotionImportant = try c.decodeIfPresent(Bool.self, forKey: .isMotionImportant) ?? false
    }

    public func encodeJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decodeJSON(_ data: Data) throws -> ParitySessionDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ParitySessionDocument.self, from: data)
    }
}
