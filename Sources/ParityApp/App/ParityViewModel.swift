import AppKit
import CoreVideo
import Foundation
import Observation
import ParityCore
import QuartzCore
import SwiftUI

/// The five ways to look at a pair.
enum StageView: Int, CaseIterable, Identifiable {
    case differences, split, overlay, sideBySide, motion

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .differences: "Differences"
        case .split: "Split"
        case .overlay: "Overlay"
        case .sideBySide: "Side by side"
        case .motion: "Motion"
        }
    }

    var renderMode: ComparisonMode {
        switch self {
        case .differences, .motion: .diffHeatmap
        case .split: .split
        case .overlay: .onionSkin
        case .sideBySide: .sideBySide
        }
    }

    init(_ mode: ComparisonMode) {
        switch mode {
        case .diffHeatmap: self = .differences
        case .split: self = .split
        case .onionSkin: self = .overlay
        case .sideBySide: self = .sideBySide
        }
    }
}

enum CanvasTool: String, CaseIterable, Identifiable {
    case loupe, measure, note, skip
    var id: String { rawValue }
}

/// What the words on the left are about.
enum ListTab: Int, CaseIterable { case differences, checklist, notes }

/// The window whose comparison the menu bar works on. It stays the same while Settings is in front.
///
/// Menu commands do not notice changes inside an observable model by themselves, so the window says
/// when something that a menu shows has changed.
@MainActor
final class FrontWindow: ObservableObject {
    static let shared = FrontWindow()
    private(set) weak var model: ParityViewModel?

    func enter(_ model: ParityViewModel) {
        guard self.model !== model else { return }
        self.model = model
        refresh()
    }

    func leave(_ model: ParityViewModel) {
        guard self.model === model else { return }
        self.model = nil
        refresh()
    }

    private var isWaiting = false

    /// A moment later and once for many changes. Said in the middle of a layout, it would start the next one without end.
    func refresh() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.async {
            self.isWaiting = false
            self.objectWillChange.send()
            // SwiftUI writes a menu anew only when it is opened. Its shortcuts have to know earlier.
            DispatchQueue.main.async {
                for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] { menu.delegate?.menuNeedsUpdate?(menu) }
            }
        }
    }
}

enum ActiveSheet: String, Identifiable {
    case report, fixes, help
    var id: String { rawValue }
}

/// Commands for the place that was clicked with the other button.
struct CanvasMenu {
    var point: CGPoint
    var entries: [MenuEntry]
}

struct LoupeSample: Equatable {
    let pixelX: Int
    let pixelY: Int
    let colorA: RGBAColor
    let colorB: RGBAColor
    let deltaE: Double
    let patchSize: Int
    let patchA: [RGBAColor]
    let patchB: [RGBAColor]
}

/// A short line at the bottom of the window, with one optional action.
struct StatusMessage: Equatable {
    var id = UUID()
    var text: String
    var actionTitle: String?
    var action: (@MainActor () -> Void)?

    static func == (a: StatusMessage, b: StatusMessage) -> Bool { a.id == b.id }
}

/// State of one comparison window.
@Observable
@MainActor
final class ParityViewModel {
    // MARK: Parts

    @ObservationIgnored let renderer = MetalComparisonRenderer()
    @ObservationIgnored let captureManager = ScreenCaptureManager()
    @ObservationIgnored let undoManager = UndoManager()
    @ObservationIgnored let webLoaderA = WebPrototypeLoader()
    @ObservationIgnored let webLoaderB = WebPrototypeLoader()
    let settings = AppSettings.shared

    // MARK: Pictures

    var sourceA: SourceDescriptor = .empty(slot: .reference)
    var sourceB: SourceDescriptor = .empty(slot: .build)
    /// The pictures at rest: a still, or the last frame of a movement. Playing never changes them, so what
    /// is found, reported and saved is always about the same picture.
    var bufferA: PixelBuffer? { didSet { tellAgain(\.bufferA) } }
    var bufferB: PixelBuffer? { didSet { tellAgain(\.bufferB) } }
    /// The frames on screen while a movement is looked at.
    @ObservationIgnored var shownA: PixelBuffer?
    @ObservationIgnored var shownB: PixelBuffer?
    /// What a side is doing while it loads, and why it failed if it did.
    var loading: [SourceSlot: String] = [:] { didSet { tellAgain(\.loading); stayAwake() } }
    var loadErrors: [SourceSlot: String] = [:] { didSet { tellAgain(\.loadErrors) } }
    var trimPresetA: WindowTrimPreset = .none
    var trimPresetB: WindowTrimPreset = .none

    // MARK: Looking

    var stage: StageView = .differences { didSet { tellAgain(\.stage); if stage != oldValue { stageChanged(from: oldValue) } } }
    var transform: ViewportTransform = .identity { didSet { if transform != oldValue { syncRenderer() } } }
    var mix = 0.5 { didSet { syncRenderer() } }
    var blendStyle: OnionBlendStyle = .normal { didSet { syncRenderer() } }
    /// Differences as one color by strength, instead of the build's own colors.
    var showsHeatMap = false { didSet { tellAgain(\.showsHeatMap); syncRenderer() } }
    var isBlinking = false { didSet { tellAgain(\.isBlinking); syncRenderer(); updateRenderingCadence() } }
    var visionSimulation: ColorBlindnessMode = .none { didSet { syncRenderer() } }
    var sensitivity = 2.5 { didSet { if sensitivity != oldValue { sensitivityChanged() } } }
    var viewportSize = CGSize(width: 1000, height: 700)
    var isLightMode = true { didSet { syncRenderer() } }
    /// The person is holding Space or the picture, or switched the design on.
    var isHoldingDesign = false { didSet { tellAgain(\.isHoldingDesign); if isHoldingDesign != oldValue { startEasing() } } }
    var isDesignPinned = false { didSet { tellAgain(\.isDesignPinned); if isDesignPinned != oldValue { startEasing() } } }
    var showsDesign: Bool { isHoldingDesign || isDesignPinned }

    // MARK: Findings

    /// Found areas and the notes people drew. Everything shown is derived from it in `report`.
    var items: [AnnotationItem] = [] { didSet {
        surroundings = [:]
        if let build = bufferB, let design = bufferA {
            for item in items {
                surroundings[item.id] = AreaSurroundings.find(build: build, referenceSize: design.size, rect: item.rect, transform: transform)
            }
        }
        rebuildReport()
    } }
    /// Areas with a note or a decision that the last scan did not find. They come back with their area.
    var waiting: [AnnotationItem] = []
    @ObservationIgnored var surroundings: [UUID: AreaSurroundings] = [:]
    var skippedAreas: [IgnoreRegion] = [] { didSet { tellAgain(\.skippedAreas); rebuildReport() } }
    var motion: MotionDifference? { didSet { rebuildReport() } }
    // The motion difference is not an area, so what a person says about it is kept here.
    var isMotionIgnored = false { didSet { rebuildReport() } }
    var motionNote = "" { didSet { rebuildReport() } }
    var isMotionImportant = false { didSet { rebuildReport() } }
    private(set) var report = DifferenceReport.empty { didSet { tellAgain(\.report) } }
    var summary = GlobalDiffSummary.empty { didSet { tellAgain(\.summary) } }
    var relation = PictureRelation.comparable { didSet { tellAgain(\.relation) } }
    /// Set when the person asked to compare two screens that look unrelated.
    var comparesAnyway = false { didSet { tellAgain(\.comparesAnyway) } }
    var isScanning = false { didSet { stayAwake() } }
    /// The first scan of this pair has finished, so "Matches the design" may be said.
    var hasScanned = false { didSet { tellAgain(\.hasScanned) } }
    var reloadOutcome: ReloadOutcome? { didSet { tellAgain(\.reloadOutcome) } }
    /// Something Parity did to the pictures by itself, with a way to undo it.
    var alignmentNote: String? { didSet { tellAgain(\.alignmentNote) } }
    var selectedID: UUID? { didSet { tellAgain(\.selectedID); if selectedID != oldValue { selectionChanged() } } }
    /// The one under the pointer, in the list or in the picture.
    var hoveredID: UUID?
    /// Both sides of the selected area, cut out for the list.
    var previews: [UUID: (design: CGImage, build: CGImage)] = [:] { didSet { tellAgain(\.previews) } }

    // MARK: Tools

    var tool: CanvasTool? { didSet { tellAgain(\.tool); if tool != oldValue { toolChanged() } } }
    var measurements: [MeasurementItem] = [] { didSet { tellAgain(\.measurements) } }
    var draftMeasurement: MeasurementItem?
    var draftNoteRect: NormalizedRect?
    /// A finished box waiting for a note or "Stop checking this area".
    var pendingNoteRect: NormalizedRect? { didSet { tellAgain(\.pendingNoteRect) } }
    var noteDraft = ""
    /// A note on the picture, or a difference, whose text is being written, and that text.
    private(set) var editingNoteID: UUID? { didSet { tellAgain(\.editingNoteID) } }
    var editingText = "" { didSet { tellAgain(\.editingText) } }
    var hoverPoint: CGPoint?
    var hoverUV: SIMD2<Double>?
    var loupeSample: LoupeSample?
    /// What a person goes through by eye.
    var checklist: [ComponentCheckItem] = ComponentCheckItem.defaultChecklist
    /// About the whole screen, not one place.
    var sessionNotes = ""

    // MARK: Motion

    var timeline = MotionTimeline() { didSet {
        // Kept apart, because the timeline changes with every frame and these do not.
        if hasMotion != (timeline.frameCount > 1) { hasMotion = timeline.frameCount > 1 }
        if isShifted != (timeline.frameOffsetB != 0) { isShifted = timeline.frameOffsetB != 0 }
    } }
    private(set) var hasMotion = false { didSet { tellAgain(\.hasMotion) } }
    private(set) var isShifted = false
    /// Where the moving part is on each frame, in the design and in the build.
    var movingA: [NormalizedRect?] = []
    var movingB: [NormalizedRect?] = []
    var divergence: [Double] = []
    var isPlaying = false { didSet { tellAgain(\.isPlaying); updateRenderingCadence() } }
    var playbackSpeed = 1.0
    var isRecording = false { didSet { tellAgain(\.isRecording); stayAwake() } }

    // MARK: Window

    var mode: WorkspaceMode { didSet { tellAgain(\.mode) } }
    var isEngineer: Bool { mode.isEngineer }
    var tab = ListTab.differences { didSet { tellAgain(\.tab); if tab != oldValue { commitEditing() } } }
    /// Narrows a long list. Nothing means everything.
    var topic: Difference.Topic? { didSet { tellAgain(\.topic) } }
    var showsOnlyImportant = false { didSet { tellAgain(\.showsOnlyImportant) } }
    var isAdjusting = false { didSet { tellAgain(\.isAdjusting) } }
    /// The window has no room for columns.
    var isNarrow = false { didSet { tellAgain(\.isNarrow); if isNarrow != oldValue { updateStacking() } } }
    var sheet: ActiveSheet? { didSet { tellAgain(\.sheet); if sheet != nil { commitTexts() } } }
    var canvasMenu: CanvasMenu?
    var pickingSlot: SourceSlot? { didSet { tellAgain(\.pickingSlot) } }
    var pickerError: String?
    var windows: [CapturableWindowInfo] = []
    var windowThumbnails: [CGWindowID: CGImage] = [:]
    var isRefreshingWindows = false
    var status: StatusMessage? { didSet { tellAgain(\.status) } }
    var guideStep: Int? { didSet { tellAgain(\.guideStep) } }
    var isExporting = false { didSet { tellAgain(\.isExporting); stayAwake() } }
    var canUndo = false
    var canRedo = false
    var recents: [RecentComparison] = RecentComparison.load()
    /// Where the open comparison was saved, so a change can go back to the same file.
    var sessionURL: URL?
    var titleOverride: String?
    /// Its entry among the recent comparisons, once it has one.
    @ObservationIgnored var recentID: UUID?
    /// Another number means that this window went on to something else in the meantime.
    @ObservationIgnored var sessionTicket = 0

    // MARK: Private to the model and its extensions

    struct CameraGlide {
        let start: CFTimeInterval, duration: CFTimeInterval
        let fromZoom: Double, toZoom: Double
        let fromPan: SIMD2<Double>, toPan: SIMD2<Double>
    }

    struct EditSnapshot {
        let items: [AnnotationItem], waiting: [AnnotationItem]
        let measurements: [MeasurementItem]
        let skippedAreas: [IgnoreRegion]
        let isMotionIgnored: Bool, motionNote: String, isMotionImportant: Bool
        let offset: SIMD2<Double>, scale: Double
        let trimA: TrimInsets, trimB: TrimInsets
        let trimPresetA: WindowTrimPreset, trimPresetB: WindowTrimPreset
    }

    @ObservationIgnored var glide: CameraGlide? { didSet { updateRenderingCadence() } }
    @ObservationIgnored var isEasing = false { didSet { if isEasing != oldValue { updateRenderingCadence() } } }
    @ObservationIgnored var lastEaseTime: CFTimeInterval = 0
    @ObservationIgnored var fadeHoldUntil: CFTimeInterval = 0
    @ObservationIgnored var targetMargins: ViewportMargins?
    @ObservationIgnored var areaWeights: [UUID: Double] = [:]
    @ObservationIgnored var playbackAccumulator = 0.0
    @ObservationIgnored var lastPlaybackTick: CFTimeInterval = 0
    @ObservationIgnored var scanTask: Task<Void, Never>?
    @ObservationIgnored var motionTask: Task<Void, Never>?
    @ObservationIgnored var statusTask: Task<Void, Never>?
    @ObservationIgnored var watcherTask: Task<Void, Never>?
    @ObservationIgnored var loadTasks: [SourceSlot: Task<Void, Never>] = [:]
    @ObservationIgnored var generation: [SourceSlot: Int] = [.reference: 0, .build: 0]
    @ObservationIgnored var watchedDates: [SourceSlot: Date] = [:]
    @ObservationIgnored var reportBeforeReload: DifferenceReport?
    @ObservationIgnored var lastExtraction: [SourceSlot: CFAbsoluteTime] = [:]
    @ObservationIgnored var extracting: Set<SourceSlot> = []
    @ObservationIgnored var recordingStart: CFAbsoluteTime = 0
    @ObservationIgnored var recorded: [SourceSlot: [CapturedFrame]] = [:]
    @ObservationIgnored var pictureRevision = 0
    @ObservationIgnored var hasCheckedAlignment = false
    @ObservationIgnored var wordsAreStale = false
    @ObservationIgnored var readingAttempts = 0
    /// From a link of the command line. Otherwise the size in Settings counts.
    @ObservationIgnored var linkWebSize: (width: Int, height: Int, scale: Double)?
    @ObservationIgnored var isReady = false

    // MARK: Working in the background

    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    /// People switch to Figma or the Simulator while a comparison is running. macOS slows down an app
    /// whose window is covered, and seconds would become minutes. So it is told while there is work.
    private func stayAwake() {
        let isWorking = isScanning || !loading.isEmpty || isExporting || isRecording
        if isWorking, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Comparing pictures")
        } else if !isWorking, let running = activity {
            ProcessInfo.processInfo.endActivity(running)
            activity = nil
        }
    }

    // MARK: Telling views

    @ObservationIgnored private var untold: [PartialKeyPath<ParityViewModel>: @MainActor (ParityViewModel) -> Void] = [:]

    /// When two values change in one step, SwiftUI may draw a view while the second one is being written.
    /// The view then reads the old value and is never told about the new one. So whoever reads a value
    /// that changes with others is told once more, when everything has been written.
    private func tellAgain<Value>(_ path: KeyPath<ParityViewModel, Value>) {
        if untold.isEmpty {
            Task { [weak self] in
                guard let self else { return }
                let paths = self.untold.values
                self.untold = [:]
                for tell in paths { tell(self) }
            }
        }
        untold[path] = { $0.withMutation(keyPath: path) {} }
    }

    init() {
        mode = AppSettings.shared.workspaceMode
        sensitivity = AppSettings.shared.startingSensitivity
        undoManager.levelsOfUndo = 60
        renderer.onBeforeDraw = { [weak self] now in self?.tick(at: now) }
        isReady = true
        startWatchingFiles()
    }

    func shutdown() {
        scanTask?.cancel()
        motionTask?.cancel()
        statusTask?.cancel()
        watcherTask?.cancel()
        loadTasks.values.forEach { $0.cancel() }
        webLoaderA.cancel()
        webLoaderB.cancel()
        captureManager.stopAll()
        rememberInRecents()
    }

    // MARK: What is on screen

    var hasAny: Bool { sourceA.kind != .empty || sourceB.kind != .empty }
    var hasBoth: Bool { bufferA != nil && bufferB != nil }
    var isLive: Bool { sourceA.kind.isLiveStream || sourceB.kind.isLiveStream }
    var isUnrelated: Bool { relation == .differentScreens && !comparesAnyway }

    var contentSize: PixelSize {
        guard let size = bufferA?.size ?? bufferB?.size else { return .zero }
        return transform.contentPixelSize(referenceSize: size)
    }

    func source(_ slot: SourceSlot) -> SourceDescriptor { slot == .reference ? sourceA : sourceB }

    var title: String {
        if let titleOverride { return titleOverride }
        guard hasAny else { return "New Comparison" }
        let main = sourceA.kind == .empty ? sourceB : sourceA
        return Self.titleName(for: main)
    }

    static func titleName(for source: SourceDescriptor) -> String {
        switch source.kind {
        case .imageFile(let path), .videoFile(let path), .htmlFile(let path, _):
            URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        default: source.displayName
        }
    }

    var subtitle: String {
        guard hasBoth else { return hasAny ? "Waiting for the \(sourceA.kind == .empty ? "design" : "build")" : "" }
        if isUnrelated { return "Different screens" }
        guard hasScanned else { return "Comparing\u{2026}" }
        return report.headline
    }

    /// Everything the menu bar shows about this comparison, as one value.
    var menuState: [AnyHashable] {
        [hasAny, hasBoth, hasMotion, isUnrelated, stage, mode, showsHeatMap, isDesignPinned, visionSimulation, selectedID, ignoredCount, tool, isAdjusting,
         blendStyle, isPlaying, isShifted, isRecording, isLive, isExporting, recents.map(\.id), canReload(.reference), canReload(.build)]
    }

    // MARK: Undo

    private func snapshot() -> EditSnapshot {
        EditSnapshot(
            items: items, waiting: waiting, measurements: measurements, skippedAreas: skippedAreas,
            isMotionIgnored: isMotionIgnored, motionNote: motionNote, isMotionImportant: isMotionImportant,
            offset: transform.buildOffsetPixels, scale: transform.buildScale,
            trimA: transform.trimA, trimB: transform.trimB, trimPresetA: trimPresetA, trimPresetB: trimPresetB
        )
    }

    private func apply(_ s: EditSnapshot, name: String) {
        registerUndo(snapshot(), name: name)
        let moved = s.offset != transform.buildOffsetPixels || s.scale != transform.buildScale || s.trimA != transform.trimA || s.trimB != transform.trimB
        let areasChanged = s.skippedAreas != skippedAreas
        withAnimation(Motion.panel) {
            waiting = s.waiting
            items = s.items
            measurements = s.measurements
            skippedAreas = s.skippedAreas
            isMotionIgnored = s.isMotionIgnored
            motionNote = s.motionNote
            isMotionImportant = s.isMotionImportant
        }
        var next = transform
        next.buildOffsetPixels = s.offset
        next.buildScale = s.scale
        next.trimA = s.trimA
        next.trimB = s.trimB
        transform = next
        trimPresetA = s.trimPresetA
        trimPresetB = s.trimPresetB
        if moved { alignmentNote = nil }
        if moved || areasChanged { scan() }
    }

    private func registerUndo(_ s: EditSnapshot, name: String) {
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.apply(s, name: name) }
        }
        undoManager.setActionName(name)
        updateUndoState()
    }

    func rememberForUndo(_ name: String) { registerUndo(snapshot(), name: name) }

    func updateUndoState() {
        canUndo = undoManager.canUndo
        canRedo = undoManager.canRedo
    }

    func undo() {
        guard undoManager.canUndo else { return }
        undoManager.undo()
        updateUndoState()
        status = nil
    }

    func redo() {
        guard undoManager.canRedo else { return }
        undoManager.redo()
        updateUndoState()
    }

    // MARK: Report

    func rebuildReport() {
        let next = DifferenceReport.build(
            items: items, motion: motion, isMotionIgnored: isMotionIgnored, motionNote: motionNote, isMotionImportant: isMotionImportant, skippedAreas: skippedAreas,
            sensitivity: sensitivity, contentSize: contentSize,
            unit: MeasureUnit.resolve(design: sourceA, build: sourceB), formula: settings.colorFormula
        )
        if next != report { report = next }
        if let topic, !report.all.contains(where: { $0.topic == topic }) { self.topic = nil }
        if showsOnlyImportant, !report.all.contains(where: \.isImportant) { showsOnlyImportant = false }
        if let selectedID, report[id: selectedID].map({ $0.state == .hidden }) ?? !report.notes.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
        syncRenderer()
        startEasing()
    }

    private func sensitivityChanged() {
        rebuildReport()
        // Below the usual floor, weaker changes have to be looked for first.
        if sensitivity < DifferenceScanner.noiseFloor || lastScanFloor < DifferenceScanner.noiseFloor { scan(delay: .milliseconds(180)) }
    }

    @ObservationIgnored private var lastScanFloor = DifferenceScanner.noiseFloor

    private var pairToScan: (PixelBuffer, PixelBuffer)? {
        guard let bufferA, let bufferB else { return nil }
        return (bufferA, bufferB)
    }

    func scan(delay: Duration = .zero) {
        scanTask?.cancel()
        guard isReady, let (a, b) = pairToScan else {
            isScanning = false
            return
        }
        isScanning = true
        let transform = transform, sensitivity = sensitivity, skipped = skippedAreas
        let antialiasing = settings.ignoresAntialiasing, tokens = settings.tokenMap ?? (sourceA.kind.isDemo ? DesignTokenMap.tailwindPreset : nil)
        let revision = pictureRevision

        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            if Task.isCancelled { return }
            async let summary = DiffAnalyzer.analyze(
                reference: a, build: b, thresholdDeltaE: min(DifferenceScanner.noiseFloor, sensitivity),
                transform: transform, ignoreRegions: skipped, ignoreAntialiasing: antialiasing
            )
            let found = DifferenceScanner.scan(
                reference: a, build: b, transform: transform, sensitivity: sensitivity,
                ignoreAntialiasing: antialiasing, skippedAreas: skipped, tokenMap: tokens
            )
            let result = await summary
            if Task.isCancelled { return }
            await self?.publish(found, summary: result, sensitivity: sensitivity)

            // Names come from the wording in each area. They arrive after the marks.
            guard let unnamed = await self?.items.filter({ $0.isNote != true && $0.textA == nil }), !unnamed.isEmpty else {
                await self?.finishScan(revision: revision)
                return
            }
            var words: [UUID: (String, String)] = [:]
            for item in unnamed {
                if Task.isCancelled { return }
                // A little room around the area, or letters at its edge are cut and misread.
                let r = item.rect
                let area = NormalizedRect(x: r.x - 0.01, y: r.y - 0.006, width: r.width + 0.02, height: r.height + 0.012).clampedToUnit()
                let cropA = a.extractAlignedRegion(rect: area, slot: .reference, referenceSize: a.size, transform: transform)?.makeCGImage()
                let cropB = b.extractAlignedRegion(rect: area, slot: .build, referenceSize: a.size, transform: transform)?.makeCGImage()
                words[item.id] = VisionOCRDiff.readPair(cropA: cropA, cropB: cropB)
            }
            if Task.isCancelled { return }
            await self?.publish(words: words, revision: revision)
            // Right after a restart the Mac may not be ready to read. The names come a little later then.
            if words.count < unnamed.count { await self?.readAgainLater(revision: revision) }
        }
    }

    private func readAgainLater(revision: Int) {
        guard readingAttempts < 12 else { return }
        readingAttempts += 1
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, self.pictureRevision == revision, !self.isScanning else { return }
            self.scan()
        }
    }

    private func publish(_ found: [AnnotationItem], summary: GlobalDiffSummary, sensitivity: Double) {
        self.summary = summary
        lastScanFloor = min(DifferenceScanner.noiseFloor, sensitivity)
        relation = PictureRelation.classify(summary: summary)
        if relation == .differentScreens, !comparesAnyway, !hasScanned { stage = .sideBySide }
        let isFirst = !hasScanned
        hasScanned = true
        if isFirst { fadeHoldUntil = max(fadeHoldUntil, CACurrentMediaTime() + (Motion.isReduced ? 0 : 0.45)) }
        // Wording is kept for areas that did not change, so names do not flicker during a scan.
        let before = items + waiting, after = DifferenceScanner.merge(found: found, previous: before, keepText: !wordsAreStale)
        waiting = DifferenceScanner.waiting(before: before, after: after)
        items = after
        wordsAreStale = false
        cutPreviews(again: true)
        selectFirstIfNarrow()
        if !hasCheckedAlignment { checkAlignment() }
    }

    private func publish(words: [UUID: (String, String)], revision: Int) async {
        guard revision == pictureRevision else { return }
        items = items.map { item in
            guard let pair = words[item.id] else { return item }
            var item = item
            item.textA = pair.0
            item.textB = pair.1
            if !pair.0.isEmpty || !pair.1.isEmpty, pair.0 != pair.1 {
                item.metrics?.ocrDiffSummary = "\(pair.0.isEmpty ? "(missing)" : "\"\(pair.0)\"") \u{2192} \(pair.1.isEmpty ? "(missing)" : "\"\(pair.1)\"")"
            }
            return item
        }
        await finishScan(revision: revision)
    }

    private func finishScan(revision: Int) async {
        guard revision == pictureRevision else { return }
        isScanning = false
        if reportBeforeReload != nil { await motionTask?.value }
        guard revision == pictureRevision else { return }
        if let before = reportBeforeReload {
            reportBeforeReload = nil
            guard !isUnrelated else { return }
            withAnimation(Motion.panel) { reloadOutcome = ReloadOutcome.compare(before: before, after: report) }
        }
    }

    // MARK: Lining up

    /// Runs once per pair: a longer picture is cut at the bottom, and a build that is shifted as a
    /// whole is moved back. Both are said out loud and can be undone.
    private func checkAlignment() {
        hasCheckedAlignment = true
        guard settings.linesUpPictures, !isLive, !isUnrelated, let (a, b) = pairToScan,
              transform.buildOffsetPixels == .zero, summary.diffPercentage >= 8 else { return }
        let transform = transform, before = summary.diffPercentage, revision = pictureRevision
        Task.detached(priority: .userInitiated) { [weak self] in
            let offset = SpatialAligner.estimateOffset(reference: a, build: b, transform: transform, maxSearchPixels: 48).offsetPixels
            guard offset != .zero else { return }
            var moved = transform
            moved.buildOffsetPixels = offset
            let after = DiffAnalyzer.analyze(reference: a, build: b, transform: moved).diffPercentage
            guard after < before * 0.5 else { return }
            await self?.applyLiningUp(offset, revision: revision)
        }
    }

    private func applyLiningUp(_ offset: SIMD2<Double>, revision: Int) {
        guard revision == pictureRevision else { return }
        rememberForUndo("Line Up")
        transform.buildOffsetPixels = offset
        let unit = report.unit
        alignmentNote = "The build was shifted by \(unit.number(-offset.x)), \(unit.text(-offset.y)). It is lined up now."
        scan()
    }

    func fitToWidth() {
        guard let a = bufferA?.size, let b = bufferB?.size, transform.trimA.isZero, transform.trimB.isZero,
              let fit = FitToWidth.trims(design: a, build: b) else { return }
        transform.trimA = fit.design
        transform.trimB = fit.build
        alignmentNote = "The \(fit.longer == .design ? "design" : "build") is taller. Its lower part is not compared."
    }

    func resetAlignment() {
        rememberForUndo("Reset Alignment")
        transform.resetAlignment()
        trimPresetA = .none
        trimPresetB = .none
        alignmentNote = nil
        scan()
    }

    func nudgeBuild(dx: Double, dy: Double) {
        transform.buildOffsetPixels += SIMD2(dx, dy)
        scan(delay: .milliseconds(150))
    }

    /// One edge by hand, as a part of the picture.
    func setTrim(_ edge: WritableKeyPath<TrimInsets, Double>, to part: Double, for slot: SourceSlot) {
        let part = min(max(part, 0), 0.45)
        if slot == .reference { transform.trimA[keyPath: edge] = part } else { transform.trimB[keyPath: edge] = part }
        scan(delay: .milliseconds(200))
    }

    func setTrim(_ preset: WindowTrimPreset, for slot: SourceSlot) {
        rememberForUndo("Crop")
        if slot == .reference {
            trimPresetA = preset
            transform.trimA = preset.insets
        } else {
            trimPresetB = preset
            transform.trimB = preset.insets
        }
        scan()
    }

    // MARK: Mode

    /// Changes how much is told, never what was found.
    func setMode(_ next: WorkspaceMode, remember: Bool = true) {
        guard next != mode else { return }
        withAnimation(Motion.panel) { mode = next }
        if remember { settings.workspaceMode = next }
    }

    func toggleMode() { setMode(isEngineer ? .visual : .engineer) }

    // MARK: Changes that follow a change

    private func stageChanged(from old: StageView) {
        isBlinking = false
        isDesignPinned = false
        updateStacking()
        if old == .motion {
            stopPlaying()
            timeline.seek(to: timeline.maxFrameIndex)
            showRestingPictures()
        }
        if stage == .motion {
            seek(to: 0)
            if motion != nil { selectedID = Difference.motionID }
        } else if selectedID == Difference.motionID {
            selectedID = nil
        }
        syncRenderer()
        startEasing()
    }

    private func selectionChanged() {
        commitEditing()
        startEasing()
        cutPreviews()
        guard let rect = report[id: selectedID]?.rect, transform.zoom > 1.05 else { return }
        center(on: rect)
    }

    private func toolChanged() {
        commitPendingNote()
        if tool != nil {
            selectedID = nil
            isDesignPinned = false
        }
        draftMeasurement = nil
        draftNoteRect = nil
        pendingNoteRect = nil
        noteDraft = ""
        if tool == .loupe { refreshLoupe() } else { loupeSample = nil }
        if tool == nil { selectFirstIfNarrow() }
    }

    func say(_ text: String, action title: String? = nil, _ action: (@MainActor () -> Void)? = nil) {
        let text = text.last.map { ".!?\u{2026}".contains($0) } == true ? text : text + "."
        withAnimation(Motion.quick) { status = StatusMessage(text: text, actionTitle: title, action: action) }
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(title == nil ? 3 : 6))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { self?.status = nil }
        }
        if let window = renderer.attachedView?.window {
            NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
                .announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
        }
    }

    // MARK: Steps between differences

    func step(_ direction: Int) {
        guard hasBoth, !isUnrelated else { return }
        guard let next = report.neighbor(of: selectedID, step: direction) else { return }
        select(next.id)
    }

    func select(_ id: UUID?) {
        withAnimation(Motion.panel) {
            selectedID = id
            guard let id else { return }
            tab = .differences
            if !listed.contains(where: { $0.id == id }) {
                topic = nil
                showsOnlyImportant = false
            }
        }
    }

    /// What the list shows: everything that is not hidden by the ruler or by a filter.
    var listed: [Difference] {
        report.all.filter { $0.state != .hidden && (topic == nil || $0.topic == topic) && (!showsOnlyImportant || $0.isImportant) }
    }

    /// A narrow window has room for one difference, so there is always one.
    func selectFirstIfNarrow() {
        guard isNarrow, hasScanned, !isUnrelated, selectedID == nil, tool == nil, guideStep == nil, tab == .differences else { return }
        selectedID = report.shown.first?.id
    }

    /// Wide pictures are easier to compare above each other.
    func updateStacking() {
        let stacks = stage == .sideBySide && !isNarrow && !isUnrelated && renderer.referenceAspectRatio > 1.25
        if transform.isStacked != stacks { transform.isStacked = stacks }
    }

    /// - Parameter again: the pictures may have changed. The old pieces stay until the new ones are there.
    private func cutPreviews(again: Bool = false) {
        guard let id = selectedID, again || previews[id] == nil, let rect = report[id: id]?.rect, let a = bufferA, let b = bufferB, !contentSize.isEmpty else { return }
        // A piece in the shape of the place it is shown in, with a little room around the area.
        let content = contentSize, shape = 1.9
        var width = max(rect.width * Double(content.width) * 1.12, rect.height * Double(content.height) * 1.35 * shape)
        // Not wider than a phone, or nothing can be read in it.
        let unit = report.unit.value(1000) / 1000
        width = min(max(width, 60), Double(content.width), 480 / max(unit, 0.01))
        let height = width / shape
        let middle = (x: (rect.minX + rect.width / 2) * Double(content.width), y: (rect.minY + rect.height / 2) * Double(content.height))
        // Of a long row the beginning says more than the middle.
        let x = rect.width * Double(content.width) > width ? rect.minX * Double(content.width) - width * 0.03 : middle.x - width / 2
        let left = min(max(x, 0), max(0, Double(content.width) - width)), top = min(max(middle.y - height / 2, 0), max(0, Double(content.height) - height))
        let piece = NormalizedRect(x: left / Double(content.width), y: top / Double(content.height), width: width / Double(content.width), height: height / Double(content.height))
        let transform = transform, revision = pictureRevision
        Task { [weak self] in
            let pair = await Task.detached(priority: .userInitiated) { () -> (CGImage, CGImage)? in
                guard let design = a.extractAlignedRegion(rect: piece, slot: .reference, referenceSize: a.size, transform: transform)?.makeCGImage(),
                      let build = b.extractAlignedRegion(rect: piece, slot: .build, referenceSize: a.size, transform: transform)?.makeCGImage() else { return nil }
                return (design, build)
            }.value
            guard let self, let pair, revision == self.pictureRevision else { return }
            if again { self.previews = [:] }
            self.previews[id] = (pair.0, pair.1)
        }
    }

    /// - Parameter movesOn: from the keyboard the next difference opens; from the mouse nothing does.
    func ignoreSelected(movesOn: Bool) {
        guard let current = report[id: selectedID], current.state == .shown else { return }
        ignore(current, movesOn: movesOn)
    }

    func ignore(_ difference: Difference, movesOn: Bool) {
        rememberForUndo("Ignore")
        setIgnored(true, id: difference.id)
        let next = movesOn ? report.shown.first { $0.number > difference.number } : nil
        select(next?.id)
        say("\(difference.isNamedByText ? "\u{201C}\(difference.name)\u{201D}" : difference.name) is ignored", action: "Undo") { [weak self] in self?.undo() }
    }

    func bringBack(_ difference: Difference) {
        rememberForUndo("Bring Back")
        setIgnored(false, id: difference.id)
        select(difference.id)
    }

    func bringBackAll() {
        rememberForUndo("Bring Back")
        let hadAreas = !skippedAreas.isEmpty
        withAnimation(Motion.panel) {
            for index in items.indices where items[index].isIgnored == true { items[index].isIgnored = nil }
            isMotionIgnored = false
            skippedAreas = []
        }
        if hadAreas { scan() }
    }

    // MARK: Texts being written

    /// Opens the text of a note, or of the note on a difference. One that is open is kept first.
    func beginEditing(_ id: UUID) {
        commitTexts()
        editingText = report[id: id]?.note ?? report.notes.first { $0.id == id }?.text ?? ""
        withAnimation(Motion.quick) { editingNoteID = id }
    }

    func commitEditing() {
        guard let id = editingNoteID else { return }
        editingNoteID = nil
        if report[id: id] != nil { setNote(editingText, for: id) } else { editNote(id, text: editingText) }
    }

    func cancelEditing() { withAnimation(Motion.quick) { editingNoteID = nil } }

    /// A new note with a text is a note, whatever is pressed next. Only Escape means no.
    func commitPendingNote() {
        guard let rect = pendingNoteRect, !noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        keepNote(noteDraft, at: rect)
    }

    /// Before anything leaves the window: a file, a report, the copied text.
    func commitTexts() {
        commitEditing()
        commitPendingNote()
    }

    func setNote(_ text: String, for id: UUID) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard report[id: id]?.note != text else { return }
        rememberForUndo("Edit Note")
        if id == Difference.motionID { motionNote = text } else if let index = items.firstIndex(where: { $0.id == id }) {
            // Said outright, because the text alone used to make an item a note of its own.
            items[index].isNote = false
            items[index].note = text
        }
    }

    func setImportant(_ isImportant: Bool, for id: UUID) {
        rememberForUndo(isImportant ? "Mark as Important" : "Not Important")
        withAnimation(Motion.quick) {
            if id == Difference.motionID { isMotionImportant = isImportant } else if let index = items.firstIndex(where: { $0.id == id }) {
                items[index].isImportant = isImportant ? true : nil
            }
        }
    }

    /// Gives single keys back to the picture after something was typed.
    func leaveField() {
        guard let view = renderer.attachedView else { return }
        view.window?.makeFirstResponder(view)
    }

    private func setIgnored(_ ignored: Bool, id: UUID) {
        withAnimation(Motion.panel) {
            if id == Difference.motionID {
                isMotionIgnored = ignored
            } else if let index = items.firstIndex(where: { $0.id == id }) {
                items[index].isIgnored = ignored ? true : nil
            }
        }
    }

    var ignoredCount: Int { report.ignored.count + skippedAreas.count }
}
