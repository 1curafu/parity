import AppKit
import CoreVideo
import Foundation
import ImageIO
import Observation
import ParityCore
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

enum InspectorTab: String, CaseIterable, Identifiable {
    case issues
    case controls

    var id: String { rawValue }
    var title: String {
        switch self {
        case .issues: "Inspect"
        case .controls: "Tune"
        }
    }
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

@Observable
@MainActor
final class ParityViewModel {
    // MARK: - Core subsystems
    let renderer = MetalComparisonRenderer()
    let captureManager = ScreenCaptureManager()
    let undoManager = UndoManager()
    private let webLoaderA = WebPrototypeLoader()
    private let webLoaderB = WebPrototypeLoader()

    // MARK: - Sources & CPU shadow buffers
    var sourceA: SourceDescriptor = .empty(slot: .reference)
    var sourceB: SourceDescriptor = .empty(slot: .build)
    var bufferA: PixelBuffer?
    var bufferB: PixelBuffer?

    // MARK: - Comparison & Shader state
    var mode: ComparisonMode = .split {
        didSet {
            if mode == .sideBySide && flickerEnabled {
                flickerEnabled = false
            }
            syncRendererUniforms()
        }
    }
    var transform: ViewportTransform = .identity {
        didSet { syncRendererUniforms() }
    }
    var onionOpacity: Double = 0.5 {
        didSet { syncRendererUniforms() }
    }
    var onionStyle: OnionBlendStyle = .normal {
        didSet { syncRendererUniforms() }
    }
    var diffThreshold: Double = 2.5 {
        didSet {
            syncRendererUniforms()
            scheduleDiffAnalysis(debounced: true)
        }
    }
    var diffAmplification: Double = 3.0 {
        didSet { syncRendererUniforms() }
    }
    var flickerEnabled: Bool = false {
        didSet {
            if flickerEnabled && mode == .sideBySide {
                mode = .split
            }
            syncRendererUniforms()
            updateRenderingCadence()
        }
    }
    var flickerHz: Double = 4.0 {
        didSet { syncRendererUniforms() }
    }
    var canvasBackdrop: CanvasBackdrop = .auto {
        didSet { syncRendererUniforms() }
    }
    var colorBlindnessMode: ColorBlindnessMode = .none {
        didSet { syncRendererUniforms() }
    }
    var ignoreAntialiasing: Bool = false {
        didSet { scheduleDiffAnalysis(debounced: true) }
    }
    var useCIEDE2000: Bool = false {
        didSet { scheduleDiffAnalysis(debounced: true) }
    }

    // MARK: - Presets, Design Tokens & Analysis
    var devicePreset: DevicePreset = .desktop1440 {
        didSet {
            guard oldValue != devicePreset, !isRestoringSession, !CommandLine.arguments.contains("--qa-verify") else { return }
            reloadWebSourcesForPresetChange()
        }
    }
    var customViewportWidth: Int = 1280
    var customViewportHeight: Int = 800
    var customViewportScale: Double = 2.0
    var figmaAccessToken: String = UserDefaults.standard.string(forKey: "parity.figmaToken") ?? "" {
        didSet {
            if !CommandLine.arguments.contains("--qa-verify") {
                UserDefaults.standard.set(figmaAccessToken, forKey: "parity.figmaToken")
            }
        }
    }
    var tokenMap: DesignTokenMap? = nil
    var tokenMapName: String? = nil
    var emulateReducedMotion: Bool = false {
        didSet {
            guard oldValue != emulateReducedMotion, !isRestoringSession, !CommandLine.arguments.contains("--qa-verify") else { return }
            reloadWebSourcesForPresetChange()
        }
    }
    var webFullPage: Bool = false
    var webDarkMode: Bool? = nil
    var watchLocalFiles: Bool = true
    var trimPresetA: WindowTrimPreset = .none
    var trimPresetB: WindowTrimPreset = .none
    var globalSummary: GlobalDiffSummary = .empty
    var isAnalyzing: Bool = false
    var isScanningDefects: Bool = false
    var isAutoAligning: Bool = false
    var isExportingMedia: Bool = false
    private var isRestoringSession: Bool = false

    // MARK: - Annotations, Ignore Masks, Caliper Measurements & Checklist
    var annotations: [AnnotationItem] = []
    var selectedAnnotationID: UUID?
    var draftAnnotationRect: NormalizedRect?
    var isAnnotating: Bool = false {
        didSet {
            if isAnnotating {
                isMeasuring = false
                isMasking = false
            }
        }
    }

    var ignoreRegions: [IgnoreRegion] = [] {
        didSet { syncRendererUniforms() }
    }
    var draftIgnoreRect: NormalizedRect?
    var isMasking: Bool = false {
        didSet {
            if isMasking {
                isAnnotating = false
                isMeasuring = false
            }
        }
    }

    var measurements: [MeasurementItem] = []
    var draftMeasurement: MeasurementItem?
    var isMeasuring: Bool = false {
        didSet {
            if isMeasuring {
                isAnnotating = false
                isMasking = false
            }
        }
    }

    var showOverlays: Bool = true
    var checklist: [ComponentCheckItem] = ComponentCheckItem.defaultChecklist
    var exportNotes: String = ""
    var defectSeverityFilter: AnnotationSeverity? = nil
    var defectSearchQuery: String = ""

    // MARK: - Undo / Redo state flags (observed by menu bar & toolbar)
    var canUndoAction: Bool = false
    var canRedoAction: Bool = false

    // MARK: - 8x Pixel Loupe & Viewport
    var loupeEnabled: Bool = false {
        didSet {
            if loupeEnabled { refreshHoverLoupe() } else { loupeSample = nil }
        }
    }
    var viewportSize: CGSize = CGSize(width: 1000, height: 700)
    var hoverViewportPoint: CGPoint?
    var hoverImageUV: SIMD2<Double>?
    var loupeSample: LoupeSample?

    // MARK: - 120Hz Motion Scrubber & Diff Curve
    var timeline: MotionTimeline = MotionTimeline()
    var timelineDiffCurve: [Double] = []
    var showMotionBar: Bool = false
    var isPlayingTimeline: Bool = false {
        didSet { updateRenderingCadence() }
    }
    var playbackSpeed: Double = 1.0
    var isRecordingLive: Bool = false

    // MARK: - UI Chrome, Workspace Experience Mode, Recent Sessions & Theme
    var workspaceMode: WorkspaceMode = {
        if CommandLine.arguments.contains("--qa-verify") {
            return .engineer
        }
        return WorkspaceMode(rawValue: UserDefaults.standard.string(forKey: "parity.workspaceMode") ?? "") ?? .visual
    }() {
        didSet {
            if !suppressWorkspaceModePersistence && !CommandLine.arguments.contains("--qa-verify") {
                UserDefaults.standard.set(workspaceMode.rawValue, forKey: "parity.workspaceMode")
            }
            if !workspaceMode.isEngineer {
                if isMasking { isMasking = false }
                if flickerEnabled { flickerEnabled = false }
                if defectSeverityFilter != nil { defectSeverityFilter = nil }
                // Snap custom Engineer ΔE threshold to nearest Visual sensitivity preset so UI & engine stay 1:1.
                let snapped = SensitivityPreset.nearest(for: diffThreshold).thresholdDeltaE
                if abs(diffThreshold - snapped) > 0.01 {
                    diffThreshold = snapped
                }
                // Clear Engineer-only timeline offset & A-B loop range when entering Visual mode.
                if timeline.frameOffsetB != 0 || timeline.loopStart != nil || timeline.loopEnd != nil {
                    timeline.frameOffsetB = 0
                    timeline.loopStart = nil
                    timeline.loopEnd = nil
                    if timeline.hasFrames {
                        applyCurrentTimelineFrame()
                    }
                }
            }
        }
    }
    var isEngineerMode: Bool { workspaceMode.isEngineer }
    private var suppressWorkspaceModePersistence: Bool = false

    func toggleWorkspaceMode() {
        let next: WorkspaceMode = (workspaceMode == .visual) ? .engineer : .visual
        withAnimation(ParityMotion.panel) {
            workspaceMode = next
        }
        ParityHaptics.tap()
        showToast(next == .engineer
            ? "Engineer Mode · ΔE optics, tokens & AI prompts"
            : "Visual Mode · Plain-language comparison")
    }

    func setWorkspaceMode(_ mode: WorkspaceMode, persist: Bool = true) {
        suppressWorkspaceModePersistence = !persist
        workspaceMode = mode
        suppressWorkspaceModePersistence = false
    }

    var appearance: AppearanceMode = AppearanceMode(rawValue: UserDefaults.standard.string(forKey: "parity.appearance") ?? "") ?? .system {
        didSet {
            if !CommandLine.arguments.contains("--qa-verify") {
                UserDefaults.standard.set(appearance.rawValue, forKey: "parity.appearance")
            }
        }
    }
    var resolvedIsLightMode: Bool = false {
        didSet { syncRendererUniforms() }
    }
    var showInspector: Bool = false
    var inspectorWidth: CGFloat = 312
    var showGuide: Bool = false
    var inspectorTab: InspectorTab = .issues
    var pickingSlot: SourceSlot?
    var preferredPickerTab: Int? = nil
    var availableWindows: [CapturableWindowInfo] = []
    var windowThumbnails: [CGWindowID: CGImage] = [:]
    var isRefreshingWindows: Bool = false
    var pickerErrorMessage: String? = nil
    var loadingActivity: LoadingActivity?
    var showLaunchScreen: Bool = false
    var launchBarsAligned: Bool = true
    var launchProgress: CGFloat = 1.0
    var toastMessage: String?
    var errorMessage: String?
    var recentSessionPaths: [String] = UserDefaults.standard.stringArray(forKey: "parity.recentSessions") ?? []

    // MARK: - Private tasks, watchers & 120Hz display-synced animators
    private struct CameraGlide {
        let startTime: CFTimeInterval
        let duration: CFTimeInterval
        let startZoom: Double
        let targetZoom: Double
        let startPan: SIMD2<Double>
        let targetPan: SIMD2<Double>
        let startOffset: SIMD2<Double>
        let targetOffset: SIMD2<Double>
    }

    private struct StudioEditSnapshot: Sendable {
        let annotations: [AnnotationItem]
        let selectedAnnotationID: UUID?
        let measurements: [MeasurementItem]
        let ignoreRegions: [IgnoreRegion]
        let buildOffset: SIMD2<Double>
        let buildScale: Double
        let trimA: TrimInsets
        let trimB: TrimInsets
        let trimPresetA: WindowTrimPreset
        let trimPresetB: WindowTrimPreset
        let checklist: [ComponentCheckItem]
    }

    private var activeCameraGlide: CameraGlide? {
        didSet { updateRenderingCadence() }
    }
    private var playbackAccumulator: Double = 0
    private var lastPlaybackTickTime: CFTimeInterval = 0
    private var lastPlaybackAnalysisTime: CFTimeInterval = 0
    private var analysisTask: Task<Void, Never>?
    private var curveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var fileWatcherTask: Task<Void, Never>?
    private var watchedModDates: [SourceSlot: Date] = [:]
    private var lastLiveCPUExtractA: CFAbsoluteTime = 0
    private var lastLiveCPUExtractB: CFAbsoluteTime = 0
    private var isExtractingLiveA = false
    private var isExtractingLiveB = false
    private var recordingStartTime: CFAbsoluteTime = 0
    private var recordedFramesA: [CapturedFrame] = []
    private var recordedFramesB: [CapturedFrame] = []
    private var bufferRevision: UInt64 = 0
    private var loadGenerationA: UInt64 = 0
    private var loadGenerationB: UInt64 = 0
    private var loadingDepth: Int = 0
    private var cropThumbCache: [CropThumbKey: CGImage] = [:]

    private struct CropThumbKey: Hashable {
        let revision: UInt64
        let slot: SourceSlot
        let rect: NormalizedRect
        let offsetX: Int
        let offsetY: Int
        let scaleMilli: Int
        let trimA: TrimInsets
        let trimB: TrimInsets
    }

    init() {
        undoManager.levelsOfUndo = 40
        renderer.onBeforeDraw = { [weak self] now in
            self?.tickDisplaySyncedMotion(at: now)
        }
        startFileWatcherLoop()
    }

    func shutdown() {
        analysisTask?.cancel()
        curveTask?.cancel()
        toastTask?.cancel()
        fileWatcherTask?.cancel()
        webLoaderA.cancel()
        webLoaderB.cancel()
        captureManager.stopAll()
    }

    // MARK: - Undo / Redo Engine

    private func captureEditSnapshot() -> StudioEditSnapshot {
        StudioEditSnapshot(
            annotations: annotations,
            selectedAnnotationID: selectedAnnotationID,
            measurements: measurements,
            ignoreRegions: ignoreRegions,
            buildOffset: transform.buildOffsetPixels,
            buildScale: transform.buildScale,
            trimA: transform.trimA,
            trimB: transform.trimB,
            trimPresetA: trimPresetA,
            trimPresetB: trimPresetB,
            checklist: checklist
        )
    }

    private func applyEditSnapshot(_ snap: StudioEditSnapshot, actionName: String) {
        let current = captureEditSnapshot()
        undoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.applyEditSnapshot(current, actionName: actionName)
            }
        }
        undoManager.setActionName(actionName)

        annotations = snap.annotations
        selectedAnnotationID = snap.selectedAnnotationID
        measurements = snap.measurements
        ignoreRegions = snap.ignoreRegions
        transform.buildOffsetPixels = snap.buildOffset
        transform.buildScale = snap.buildScale
        transform.trimA = snap.trimA
        transform.trimB = snap.trimB
        trimPresetA = snap.trimPresetA
        trimPresetB = snap.trimPresetB
        checklist = snap.checklist
        syncRendererUniforms()
        scheduleDiffAnalysis()
        syncUndoFlags()
    }

    private func recordUndoState(actionName: String) {
        let prev = captureEditSnapshot()
        undoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.applyEditSnapshot(prev, actionName: actionName)
            }
        }
        undoManager.setActionName(actionName)
        syncUndoFlags()
    }

    private func syncUndoFlags() {
        canUndoAction = undoManager.canUndo
        canRedoAction = undoManager.canRedo
    }

    func performUndo() {
        guard undoManager.canUndo else { return }
        let name = undoManager.undoActionName
        undoManager.undo()
        syncUndoFlags()
        showToast(name.isEmpty ? "Undone" : "Undid \(name)")
    }

    func performRedo() {
        guard undoManager.canRedo else { return }
        let name = undoManager.redoActionName
        undoManager.redo()
        syncUndoFlags()
        showToast(name.isEmpty ? "Redone" : "Redid \(name)")
    }

    // MARK: - Launch Reveal & Adaptive 120Hz Cadence

    /// Concise ~0.24s optical reveal on startup — immediately dismissible on any click or keypress.
    func runLaunchRevealIfNeeded() {
        guard showLaunchScreen else { return }
        if CommandLine.arguments.contains("--qa-verify") {
            return
        }
        if ParityMotion.reduceMotion {
            launchBarsAligned = true
            launchProgress = 1.0
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                self?.showLaunchScreen = false
            }
            return
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(45))
            guard let self, self.showLaunchScreen else { return }
            self.launchBarsAligned = true
            self.launchProgress = 1.0
            try? await Task.sleep(for: .milliseconds(220))
            self.showLaunchScreen = false
        }
    }

    func dismissLaunchScreenImmediately() {
        guard showLaunchScreen else { return }
        launchBarsAligned = true
        launchProgress = 1.0
        showLaunchScreen = false
    }

    func updateRenderingCadence() {
        let needs120Hz = (activeCameraGlide != nil)
            || isPlayingTimeline
            || isRecordingLive
            || (flickerEnabled && hasBothSources)
            || sourceA.kind.isLiveStream
            || sourceB.kind.isLiveStream
        renderer.setContinuousRendering(needs120Hz)
    }

    /// Runs once per VSync (up to 120Hz ProMotion) right before Metal encodes uniforms.
    func tickDisplaySyncedMotion(at now: CFTimeInterval) {
        if let glide = activeCameraGlide {
            let rawT = (now - glide.startTime) / max(0.001, glide.duration)
            if rawT >= 1.0 {
                var next = transform
                next.zoom = glide.targetZoom
                next.pan = glide.targetPan
                next.buildOffsetPixels = glide.targetOffset
                transform = next
                activeCameraGlide = nil
            } else {
                let inv = 1.0 - max(0.0, rawT)
                let eased = 1.0 - inv * inv * inv * inv
                var next = transform
                next.zoom = glide.startZoom + (glide.targetZoom - glide.startZoom) * eased
                next.pan = SIMD2<Double>(
                    glide.startPan.x + (glide.targetPan.x - glide.startPan.x) * eased,
                    glide.startPan.y + (glide.targetPan.y - glide.startPan.y) * eased
                )
                next.buildOffsetPixels = SIMD2<Double>(
                    glide.startOffset.x + (glide.targetOffset.x - glide.startOffset.x) * eased,
                    glide.startOffset.y + (glide.targetOffset.y - glide.startOffset.y) * eased
                )
                transform = next
            }
        }

        if isPlayingTimeline && timeline.frameCount > 1 {
            if lastPlaybackTickTime == 0 {
                lastPlaybackTickTime = now
                return
            }
            let dt = min(0.1, max(0.0, now - lastPlaybackTickTime))
            lastPlaybackTickTime = now

            let frameDuration = 1.0 / max(1.0, timeline.fps * playbackSpeed)
            playbackAccumulator += dt
            var steps = 0
            while playbackAccumulator >= frameDuration && steps < 12 {
                playbackAccumulator -= frameDuration
                steps += 1
            }
            if steps > 0 {
                timeline.step(by: steps)
                applyCurrentTimelineFrame(throttleAnalysis: true, now: now)
            }
        }
    }

    func cancelCameraAnimation() {
        activeCameraGlide = nil
    }

    private func animateCamera(
        zoom: Double? = nil,
        pan: SIMD2<Double>? = nil,
        buildOffset: SIMD2<Double>? = nil,
        duration: CFTimeInterval = 0.20
    ) {
        let targetZoom = zoom ?? transform.zoom
        let targetPan = pan ?? transform.pan
        let targetOffset = buildOffset ?? transform.buildOffsetPixels

        if ParityMotion.reduceMotion || duration <= 0 {
            activeCameraGlide = nil
            var next = transform
            next.zoom = targetZoom
            next.pan = targetPan
            next.buildOffsetPixels = targetOffset
            transform = next
            return
        }

        activeCameraGlide = CameraGlide(
            startTime: CACurrentMediaTime(),
            duration: duration,
            startZoom: transform.zoom,
            targetZoom: targetZoom,
            startPan: transform.pan,
            targetPan: targetPan,
            startOffset: transform.buildOffsetPixels,
            targetOffset: targetOffset
        )
    }

    var hasAnySource: Bool {
        sourceA.kind != .empty || sourceB.kind != .empty
    }

    var hasBothSources: Bool {
        bufferA != nil && bufferB != nil
    }

    var activeReferencePixelSize: PixelSize {
        if !sourceA.pixelSize.isEmpty { return sourceA.pixelSize }
        if !sourceB.pixelSize.isEmpty { return sourceB.pixelSize }
        return bufferA?.size ?? bufferB?.size ?? .zero
    }

    var filteredAnnotations: [AnnotationItem] {
        let q = defectSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return annotations.filter { item in
            if let filter = defectSeverityFilter, item.severity != filter {
                return false
            }
            if q.isEmpty { return true }
            return item.title.lowercased().contains(q)
                || item.note.lowercased().contains(q)
                || (item.metrics?.ocrDiffSummary?.lowercased().contains(q) ?? false)
        }
    }

    // MARK: - Loading Stack Helper (prevents nested calls from prematurely clearing overlay)

    private func pushLoading(_ activity: LoadingActivity) {
        loadingDepth += 1
        loadingActivity = activity
    }

    private func popLoading() {
        loadingDepth = max(0, loadingDepth - 1)
        if loadingDepth == 0 {
            loadingActivity = nil
        }
    }

    func cancelActiveLoads() {
        loadGenerationA &+= 1
        loadGenerationB &+= 1
        webLoaderA.cancel()
        webLoaderB.cancel()
        loadingDepth = 0
        loadingActivity = nil
        showToast("Cancelled loading")
    }

    // MARK: - Renderer synchronization & Theme

    func syncRendererUniforms() {
        renderer.mode = mode
        renderer.transform = transform
        renderer.onionOpacity = onionOpacity
        renderer.onionStyle = onionStyle
        renderer.diffThreshold = diffThreshold
        renderer.diffAmplification = diffAmplification
        renderer.flickerEnabled = flickerEnabled
        renderer.flickerHz = flickerHz
        renderer.isLightMode = resolvedIsLightMode
        renderer.backdropMode = canvasBackdrop
        renderer.colorBlindMode = colorBlindnessMode
        renderer.ignoreRegions = ignoreRegions
        renderer.requestRedraw()
    }

    func toggleLightDarkMode() {
        appearance = resolvedIsLightMode ? .dark : .light
        showToast(appearance == .light ? "Light Mode" : "Dark Mode")
    }

    func setZoom(_ newZoom: Double) {
        cancelCameraAnimation()
        let clamped = min(max(newZoom, 0.25), 16.0)
        // Zoom anchored around viewport center so ⌘= / ⌘- stays smooth even when panned.
        var next = transform
        next.zoomAround(
            newZoom: clamped,
            anchorViewportUV: SIMD2<Double>(0.5, 0.5),
            viewportSize: SIMD2<Double>(Double(max(1, viewportSize.width)), Double(max(1, viewportSize.height))),
            imageAspect: renderer.referenceAspectRatio,
            sideBySide: mode == .sideBySide
        )
        transform = next
    }

    func zoom(to newZoom: Double, aroundViewportUV anchorUV: SIMD2<Double>, viewportSize: CGSize) {
        cancelCameraAnimation()
        var next = transform
        next.zoomAround(
            newZoom: newZoom,
            anchorViewportUV: anchorUV,
            viewportSize: SIMD2<Double>(Double(viewportSize.width), Double(viewportSize.height)),
            imageAspect: renderer.referenceAspectRatio,
            sideBySide: mode == .sideBySide
        )
        transform = next
    }

    func toggleDoubleClickZoom(at viewportUV: SIMD2<Double>, viewportSize: CGSize) {
        if transform.zoom > 1.15 {
            resetView()
        } else {
            var target = transform
            target.zoomAround(
                newZoom: 2.5,
                anchorViewportUV: viewportUV,
                viewportSize: SIMD2<Double>(Double(viewportSize.width), Double(viewportSize.height)),
                imageAspect: renderer.referenceAspectRatio,
                sideBySide: mode == .sideBySide
            )
            animateCamera(zoom: target.zoom, pan: target.pan, duration: 0.20)
        }
    }

    func resetView(animated: Bool = true) {
        if animated {
            animateCamera(zoom: 1.0, pan: .zero, duration: 0.20)
        } else {
            cancelCameraAnimation()
            var next = transform
            next.resetView()
            transform = next
        }
        showToast("Fit to view")
    }

    func focusAnnotation(_ item: AnnotationItem) {
        selectedAnnotationID = item.id
        guard transform.zoom > 1.05 else { return }
        // Smoothly pan camera to center on selected defect when zoomed in.
        let centerU = item.rect.minX + item.rect.width * 0.5
        let centerV = item.rect.minY + item.rect.height * 0.5
        let rectZeroPan = ViewportTransform(zoom: transform.zoom, pan: .zero).fittedImageRect(
            viewportSize: SIMD2<Double>(Double(max(1, viewportSize.width)), Double(max(1, viewportSize.height))),
            imageAspect: renderer.referenceAspectRatio,
            sideBySide: mode == .sideBySide
        )
        var targetPan = SIMD2<Double>(
            0.5 - (rectZeroPan.x + centerU * rectZeroPan.width),
            0.5 - (rectZeroPan.y + centerV * rectZeroPan.height)
        )
        var tmp = transform
        tmp.pan = targetPan
        tmp.clampPan()
        targetPan = tmp.pan
        animateCamera(pan: targetPan, duration: 0.20)
    }

    func nudgeBuildOffset(dx: Double, dy: Double) {
        cancelCameraAnimation()
        transform.buildOffsetPixels.x += dx
        transform.buildOffsetPixels.y += dy
        scheduleDiffAnalysis(debounced: true)
        refreshHoverLoupe()
    }

    func resetSpatialAlignmentOnly() {
        recordUndoState(actionName: "Reset Alignment")
        cancelCameraAnimation()
        var next = transform
        next.resetSpatialAlignment()
        transform = next
        scheduleDiffAnalysis()
        showToast("Reset Build B offset & scale")
    }

    func applyTrimPreset(_ preset: WindowTrimPreset, to slot: SourceSlot) {
        recordUndoState(actionName: "Window Trim")
        switch slot {
        case .reference:
            trimPresetA = preset
            transform.trimA = preset.insets
        case .build:
            trimPresetB = preset
            transform.trimB = preset.insets
        }
        scheduleDiffAnalysis()
    }

    func toggleSplitOrientation() {
        transform.splitOrientation.toggle()
        showToast(transform.splitOrientation == .vertical ? "Vertical split" : "Horizontal split")
    }

    /// Swaps Reference A and Build B atomically (sources, buffers, trims, watchers, scale, streams).
    func swapSources() {
        guard hasAnySource else { return }
        recordUndoState(actionName: "Swap A ↔ B")
        cancelCameraAnimation()
        stopPlayback()
        if isRecordingLive {
            isRecordingLive = false
            recordedFramesA.removeAll()
            recordedFramesB.removeAll()
        }

        var newA = sourceB
        newA.slot = .reference
        var newB = sourceA
        newB.slot = .build
        sourceA = newA
        sourceB = newB

        let oldBufA = bufferA
        bufferA = bufferB
        bufferB = oldBufA
        bufferRevision &+= 1
        cropThumbCache.removeAll()

        let oldTrimA = trimPresetA
        trimPresetA = trimPresetB
        trimPresetB = oldTrimA

        let oldWatchA = watchedModDates[.reference]
        let oldWatchB = watchedModDates[.build]
        watchedModDates[.reference] = oldWatchB
        watchedModDates[.build] = oldWatchA

        let oldExtractA = lastLiveCPUExtractA
        lastLiveCPUExtractA = lastLiveCPUExtractB
        lastLiveCPUExtractB = oldExtractA

        var next = transform
        let oldInsetsA = next.trimA
        next.trimA = next.trimB
        next.trimB = oldInsetsA
        next.buildOffsetPixels = SIMD2<Double>(-next.buildOffsetPixels.x, -next.buildOffsetPixels.y)
        if abs(next.buildScale - 1.0) > 1e-4 {
            next.buildScale = min(max(1.0 / next.buildScale, 0.25), 4.0)
        }
        transform = next

        let oldFramesA = timeline.framesA
        timeline.framesA = timeline.framesB
        timeline.framesB = oldFramesA
        timeline.frameOffsetB = -timeline.frameOffsetB
        captureManager.swapSlots()

        if let a = bufferA { renderer.upload(pixelBuffer: a, to: .reference) } else { renderer.clear(slot: .reference) }
        if let b = bufferB { renderer.upload(pixelBuffer: b, to: .build) } else { renderer.clear(slot: .build) }
        syncRendererUniforms()
        updateRenderingCadence()
        scheduleDiffAnalysis()
        scheduleTimelineCurveUpdate()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        showToast("Swapped A ↔ B")
    }

    /// Clears a single source slot cleanly.
    func clearSlot(_ slot: SourceSlot) {
        stopPlayback()
        captureManager.stopCapture(slot: slot)
        watchedModDates.removeValue(forKey: slot)
        if slot == .reference {
            loadGenerationA &+= 1
            webLoaderA.cancel()
            sourceA = .empty(slot: .reference)
            bufferA = nil
            trimPresetA = .none
            transform.trimA = .zero
            timeline.framesA.removeAll()
        } else {
            loadGenerationB &+= 1
            webLoaderB.cancel()
            sourceB = .empty(slot: .build)
            bufferB = nil
            trimPresetB = .none
            transform.trimB = .zero
            timeline.framesB.removeAll()
        }
        renderer.clear(slot: slot)
        bufferRevision &+= 1
        cropThumbCache.removeAll()
        if !timeline.hasFrames {
            showMotionBar = false
            timelineDiffCurve = []
        }
        if !hasAnySource {
            closeSession(showNotification: false)
        } else {
            globalSummary = .empty
            updateRenderingCadence()
            showToast("Cleared \(slot.label) (\(slot.badge))")
        }
    }

    /// Resets the entire workspace back to a clean Welcome stage.
    func closeSession(showNotification: Bool = true) {
        cancelCameraAnimation()
        stopPlayback()
        captureManager.stopAll()
        webLoaderA.cancel()
        webLoaderB.cancel()
        loadGenerationA &+= 1
        loadGenerationB &+= 1
        watchedModDates.removeAll()
        isRecordingLive = false
        recordedFramesA.removeAll()
        recordedFramesB.removeAll()

        sourceA = .empty(slot: .reference)
        sourceB = .empty(slot: .build)
        bufferA = nil
        bufferB = nil
        renderer.clear(slot: .reference)
        renderer.clear(slot: .build)
        bufferRevision &+= 1
        cropThumbCache.removeAll()

        timeline = MotionTimeline()
        timelineDiffCurve = []
        showMotionBar = false
        flickerEnabled = false
        loupeEnabled = false
        isAnnotating = false
        isMeasuring = false
        isMasking = false
        draftAnnotationRect = nil
        draftMeasurement = nil
        draftIgnoreRect = nil
        annotations.removeAll()
        selectedAnnotationID = nil
        measurements.removeAll()
        ignoreRegions.removeAll()
        checklist = ComponentCheckItem.defaultChecklist
        exportNotes = ""
        trimPresetA = .none
        trimPresetB = .none
        transform = .identity
        globalSummary = .empty
        errorMessage = nil
        undoManager.removeAllActions()
        syncUndoFlags()
        updateRenderingCadence()
        if showNotification {
            showToast("Closed session")
        }
    }

    // MARK: - Coordinate helpers

    func viewportToImageUV(_ vpUV: SIMD2<Double>, viewportSize: CGSize) -> SIMD2<Double> {
        transform.viewportToImageUV(
            viewportUV: vpUV,
            viewportSize: SIMD2<Double>(Double(viewportSize.width), Double(viewportSize.height)),
            imageAspect: renderer.referenceAspectRatio,
            sideBySide: mode == .sideBySide
        )
    }

    func imageUVToViewportPoint(_ uv: SIMD2<Double>, in size: CGSize, sideBySideHalf: Int? = nil) -> CGPoint {
        let pt = transform.imageUVToViewport(
            imageUV: uv,
            viewportSize: SIMD2<Double>(Double(size.width), Double(size.height)),
            imageAspect: renderer.referenceAspectRatio,
            sideBySideHalf: sideBySideHalf
        )
        return CGPoint(x: pt.x * size.width, y: pt.y * size.height)
    }

    func imageRectToViewportRect(_ rect: NormalizedRect, in size: CGSize, sideBySideHalf: Int? = nil) -> CGRect {
        let topLeft = imageUVToViewportPoint(SIMD2<Double>(rect.minX, rect.minY), in: size, sideBySideHalf: sideBySideHalf)
        let bottomRight = imageUVToViewportPoint(SIMD2<Double>(rect.maxX, rect.maxY), in: size, sideBySideHalf: sideBySideHalf)
        return CGRect(
            x: topLeft.x,
            y: topLeft.y,
            width: max(0, bottomRight.x - topLeft.x),
            height: max(0, bottomRight.y - topLeft.y)
        )
    }

    // MARK: - Hover & 8x Pixel Loupe

    func updateHover(viewportPoint: CGPoint, viewportUV: SIMD2<Double>, viewportSize: CGSize) {
        self.hoverViewportPoint = viewportPoint
        let imageUV = viewportToImageUV(viewportUV, viewportSize: viewportSize)
        self.hoverImageUV = imageUV
        refreshHoverLoupe()
    }

    func refreshHoverLoupe() {
        guard loupeEnabled,
              let imageUV = hoverImageUV,
              imageUV.x >= 0, imageUV.x <= 1,
              imageUV.y >= 0, imageUV.y <= 1,
              let baseBuf = bufferA ?? bufferB else {
            loupeSample = nil
            return
        }

        let contentSize = transform.contentPixelSize(referenceSize: baseBuf.size)
        guard !contentSize.isEmpty else { loupeSample = nil; return }
        let px = min(max(Int((imageUV.x * Double(contentSize.width)).rounded(.down)), 0), max(0, contentSize.width - 1))
        let py = min(max(Int((imageUV.y * Double(contentSize.height)).rounded(.down)), 0), max(0, contentSize.height - 1))

        let centerContentUV = SIMD2<Double>(
            (Double(px) + 0.5) / Double(max(1, contentSize.width)),
            (Double(py) + 0.5) / Double(max(1, contentSize.height))
        )
        let rawUVA = transform.rawUVForA(contentUV: centerContentUV)
        let rawUVB = transform.rawUVForB(contentUV: centerContentUV, referenceSize: baseBuf.size)
        let colorA = bufferA?.sampleNormalized(u: rawUVA.x, v: rawUVA.y) ?? .clear
        let colorB = bufferB?.sampleNormalized(u: rawUVB.x, v: rawUVB.y) ?? .clear
        let deltaE = ColorMath.deltaE(colorA, colorB)

        let patchRadius = 5
        let patchSize = patchRadius * 2 + 1
        var patchA: [RGBAColor] = []
        var patchB: [RGBAColor] = []
        patchA.reserveCapacity(patchSize * patchSize)
        patchB.reserveCapacity(patchSize * patchSize)

        let invW = 1.0 / Double(max(1, contentSize.width))
        let invH = 1.0 / Double(max(1, contentSize.height))

        for dy in -patchRadius...patchRadius {
            for dx in -patchRadius...patchRadius {
                let sampleU = (Double(px + dx) + 0.5) * invW
                let sampleV = (Double(py + dy) + 0.5) * invH
                let uvA = transform.rawUVForA(contentUV: SIMD2<Double>(sampleU, sampleV))
                let uvB = transform.rawUVForB(contentUV: SIMD2<Double>(sampleU, sampleV), referenceSize: baseBuf.size)
                patchA.append(bufferA?.sampleNormalized(u: uvA.x, v: uvA.y) ?? .clear)
                patchB.append(bufferB?.sampleNormalized(u: uvB.x, v: uvB.y) ?? .clear)
            }
        }

        loupeSample = LoupeSample(
            pixelX: px,
            pixelY: py,
            colorA: colorA,
            colorB: colorB,
            deltaE: deltaE,
            patchSize: patchSize,
            patchA: patchA,
            patchB: patchB
        )
    }

    func clearHover() {
        hoverViewportPoint = nil
        hoverImageUV = nil
        loupeSample = nil
    }

    // MARK: - Pro AI Analysis: Auto-Scan Defects (with Vision OCR!) & Spatial Auto-Align

    func autoDetectDefects() {
        guard let a = bufferA, let b = bufferB, !isScanningDefects else { return }
        isScanningDefects = true
        let currentTransform = transform
        let threshold = diffThreshold
        let ignores = ignoreRegions
        let ignoreAA = ignoreAntialiasing
        let use2000 = useCIEDE2000
        let activeTokenMap = tokenMap
        let frameIdx = timeline.hasFrames ? timeline.currentFrame : nil
        let startRevision = bufferRevision

        Task.detached(priority: .userInitiated) {
            let found = DefectDetector.detect(
                reference: a,
                build: b,
                transform: currentTransform,
                options: DefectDetector.Options(
                    thresholdDeltaE: threshold,
                    maxClusters: 8,
                    ignoreRegions: ignores,
                    ignoreAntialiasing: ignoreAA,
                    useCIEDE2000: use2000,
                    tokenMap: activeTokenMap
                ),
                frameIndex: frameIdx
            )

            // Publish geometric & color defects immediately (~45ms) without blocking on OCR.
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isScanningDefects = false
                guard self.bufferRevision == startRevision else { return }
                self.recordUndoState(actionName: "Auto-Scan")
                self.annotations = found
                self.selectedAnnotationID = found.first?.id
                self.showOverlays = true
                self.showInspector = true
                self.inspectorTab = .issues
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                if found.isEmpty {
                    self.showToast(self.isEngineerMode
                        ? "Auto-Scan: 0 defects above ΔE \(String(format: "%.1f", threshold))"
                        : "No visible differences found")
                } else {
                    self.showToast(self.isEngineerMode
                        ? "Auto-Scan found \(found.count) defect cluster\(found.count == 1 ? "" : "s")"
                        : "Found \(found.count) visual difference\(found.count == 1 ? "" : "s")")
                }
            }

            // Enrich defects with offline Apple Vision OCR text diffs asynchronously in background.
            guard !found.isEmpty else { return }
            var ocrUpdates: [(UUID, String)] = []
            for item in found {
                let cropA = a.extractAlignedRegion(rect: item.rect, slot: .reference, referenceSize: a.size, transform: currentTransform)?.makeCGImage()
                let cropB = b.extractAlignedRegion(rect: item.rect, slot: .build, referenceSize: a.size, transform: currentTransform)?.makeCGImage()
                if let ocrSummary = VisionOCRDiff.compareText(cropA: cropA, cropB: cropB) {
                    ocrUpdates.append((item.id, ocrSummary))
                }
            }
            guard !ocrUpdates.isEmpty else { return }
            let updates = ocrUpdates
            await MainActor.run { [weak self] in
                guard let self, self.bufferRevision == startRevision else { return }
                for (id, ocrSummary) in updates {
                    guard let idx = self.annotations.firstIndex(where: { $0.id == id }) else { continue }
                    self.annotations[idx].metrics?.ocrDiffSummary = ocrSummary
                    if self.annotations[idx].severity == .visual && self.annotations[idx].metrics?.formattedShift == nil {
                        self.annotations[idx].severity = .copy
                        self.annotations[idx].title = "Copy / text mismatch"
                    }
                    if !self.annotations[idx].note.contains("Text:") {
                        self.annotations[idx].note = "Text: \(ocrSummary) · " + self.annotations[idx].note
                    }
                }
            }
        }
    }

    func autoAlignSpatialOffset() {
        Task { @MainActor in
            await autoAlignSpatialOffsetAsync()
        }
    }

    func autoAlignSpatialOffsetAsync() async {
        guard let a = bufferA, let b = bufferB, !isAutoAligning else { return }
        isAutoAligning = true
        let currentTransform = transform
        let startRevision = bufferRevision

        let result = await Task.detached(priority: .userInitiated) {
            SpatialAligner.estimateOffset(
                reference: a,
                build: b,
                transform: currentTransform,
                maxSearchPixels: 48
            )
        }.value

        isAutoAligning = false
        guard bufferRevision == startRevision else { return }
        recordUndoState(actionName: "Auto-Align")
        animateCamera(buildOffset: result.offsetPixels, duration: 0.18)
        transform.buildOffsetPixels = result.offsetPixels
        scheduleDiffAnalysis(overrideBuildOffset: result.offsetPixels)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        if isEngineerMode {
            showToast(String(
                format: "Auto-aligned Build B (%+.0f, %+.0f) px",
                result.offsetPixels.x,
                result.offsetPixels.y
            ))
        } else if let shift = HumanTelemetryFormatter.shiftDescription(dx: Int(result.offsetPixels.x.rounded()), dy: Int(result.offsetPixels.y.rounded())) {
            showToast("Aligned layers (\(shift.lowercased()))")
        } else {
            showToast("Layers are already aligned")
        }
    }

    /// One-click Visual Mode helper scaling Updated (B) to match Original (A) dimensions cleanly.
    func fitBuildToOriginalSize() {
        guard let a = bufferA, let b = bufferB, a.width > 0, b.width > 0 else { return }
        let ratioW = Double(a.width) / Double(b.width)
        let ratioH = Double(a.height) / Double(b.height)
        let targetScale = min(max((ratioW + ratioH) * 0.5, 0.5), 1.5)
        recordUndoState(actionName: "Fit Size")
        animateCamera(buildOffset: .zero, duration: 0.18)
        transform.buildOffsetPixels = .zero
        transform.buildScale = targetScale
        syncRendererUniforms()
        scheduleDiffAnalysis()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        showToast("Fitted Updated (B) to Original (A) size")
    }

    // MARK: - Built-in Interactive Demo & Guided Tour

    enum GuidedFeature {
        case splitCurtain
        case autoScan
        case pixelLoupe
        case motionPeak
    }

    func launchGuidedFeature(_ feature: GuidedFeature) {
        showGuide = false
        Task { @MainActor in
            if !hasBothSources {
                await loadDemoPairAsync()
            }
            switch feature {
            case .splitCurtain:
                flickerEnabled = false
                loupeEnabled = false
                isAnnotating = false
                isMeasuring = false
                isMasking = false
                mode = .split
                transform.splitPosition = 0.5
                syncRendererUniforms()
                showToast("Split Curtain active · Drag handle or press H for horizontal")

            case .autoScan:
                flickerEnabled = false
                loupeEnabled = false
                mode = .diffHeatmap
                showInspector = true
                inspectorTab = .issues
                autoDetectDefects()

            case .pixelLoupe:
                flickerEnabled = false
                isAnnotating = false
                isMeasuring = false
                isMasking = false
                mode = .split
                loupeEnabled = true
                showToast(isEngineerMode
                    ? "8× Pixel Loupe active · Move cursor over canvas (Z to toggle)"
                    : "Zoom Loupe active · Hover over the image to inspect details (Z to toggle)")

            case .motionPeak:
                flickerEnabled = false
                loupeEnabled = false
                showMotionBar = true
                if timeline.frameCount <= 1 {
                    await loadDemoPairAsync()
                }
                if timelineDiffCurve.isEmpty {
                    scheduleTimelineCurveUpdate()
                }
                jumpToPeakDivergenceFrame()
            }
        }
    }

    private var demoLoadTask: Task<Void, Never>?

    func loadDemoPair() {
        demoLoadTask?.cancel()
        demoLoadTask = Task { @MainActor in
            await loadDemoPairAsync()
        }
    }

    func loadDemoPairAsync() async {
        cancelCameraAnimation()
        stopPlayback()
        captureManager.stopAll()
        webLoaderA.cancel()
        webLoaderB.cancel()
        loadGenerationA &+= 1
        loadGenerationB &+= 1
        let genA = loadGenerationA
        let genB = loadGenerationB
        watchedModDates.removeAll()
        transform.resetView()
        transform.resetAlignment()
        trimPresetA = .none
        trimPresetB = .none
        flickerEnabled = false
        measurements.removeAll()
        ignoreRegions.removeAll()

        pushLoading(LoadingActivity(
            title: "Preparing Demo Sequence",
            subtitle: "72 frames · 960×680 · 120Hz spring & token diff"
        ))
        defer { popLoading() }

        let bundle = await Task.detached(priority: .userInitiated) {
            DemoPairGenerator.generate(width: 960, height: 680, frameCount: 72, fps: 120)
        }.value

        guard genA == loadGenerationA, genB == loadGenerationB else { return }

        timeline = MotionTimeline(
            framesA: bundle.referenceFrames,
            framesB: bundle.buildFrames,
            fps: bundle.fps,
            frameOffsetB: 0,
            currentFrame: bundle.referenceFrames.count - 1
        )
        showMotionBar = true

        let finalA = bundle.referenceFrames.last!.buffer
        let finalB = bundle.buildFrames.last!.buffer

        sourceA = SourceDescriptor(
            slot: .reference,
            kind: .demo(name: "Deploy Card Prototype"),
            displayName: "Deploy Card · Proto",
            subtitle: "Critically damped 120Hz spring · 960×680",
            pixelSize: finalA.size
        )
        sourceB = SourceDescriptor(
            slot: .build,
            kind: .demo(name: "Deploy Card Build"),
            displayName: "Deploy Card · Live Build",
            subtitle: "Underdamped +6f (50ms) lag · 960×680",
            pixelSize: finalB.size
        )
        devicePreset = .desktop1440

        setStaticBuffer(finalA, for: .reference, reanalyze: false)
        setStaticBuffer(finalB, for: .build, reanalyze: false)
        if isEngineerMode && tokenMap == nil {
            tokenMap = DesignTokenMap.tailwindPreset
            tokenMapName = "Tailwind Preset"
        }
        annotations = bundle.suggestedAnnotations
        selectedAnnotationID = annotations.first?.id
        if !CommandLine.arguments.contains("--qa-verify") {
            showInspector = true
            inspectorTab = .issues
        }
        checklist = [
            ComponentCheckItem(name: "Card Shell & Metrics Row", verdict: .same),
            ComponentCheckItem(name: "Primary CTA Token & Alignment", verdict: .differs, note: "+6px X, +4px Y, wrong fill & radius"),
            ComponentCheckItem(name: "Status Badge Dot & Tint", verdict: .differs, note: "Amber tint, 3px vertical offset"),
            ComponentCheckItem(name: "Subtitle Contrast", verdict: .differs, note: "#525866 vs #8D97AB"),
            ComponentCheckItem(name: "Spring Entrance Motion", verdict: .differs, note: "Starts 3 frames late and overshoots"),
        ]
        undoManager.removeAllActions()
        syncUndoFlags()

        scheduleDiffAnalysis()
        scheduleTimelineCurveUpdate()
        showToast(isEngineerMode
            ? "Loaded demo · Space for motion · ⌘E to copy AI diff"
            : "Demo ready · Drag the divider or press Space for motion")
    }

    // MARK: - Smart Source Loading (Clipboard, Files, URLs, Live Windows)

    func openPicker(for slot: SourceSlot, tab: Int? = nil) {
        pickerErrorMessage = nil
        preferredPickerTab = tab
        pickingSlot = slot
    }

    func pasteFromClipboard(to slot: SourceSlot) {
        let pb = NSPasteboard.general

        // 1. Check for copied Finder file URLs first (avoids decoding 32x32 Finder icons!)
        if let fileURLs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let firstFile = fileURLs.first {
            Task { await loadFile(url: firstFile, for: slot) }
            return
        }

        // 2. Prefer raw PNG/TIFF pasteboard data so Retina screenshots stay 100% pixel-exact.
        var decodedCG: CGImage?
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pb.data(forType: type),
               let src = CGImageSourceCreateWithData(data as CFData, nil),
               let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                decodedCG = cg
                break
            }
        }
        if decodedCG == nil,
           let nsImage = NSImage(pasteboard: pb) {
            decodedCG = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }

        if let cgImage = decodedCG, let buffer = PixelBuffer.from(cgImage: cgImage) {
            prepareSlotForStaticSource(slot)
            let desc = SourceDescriptor(
                slot: slot,
                kind: .clipboard(label: "Clipboard \(slot.badge)"),
                displayName: "Clipboard \(slot.badge)",
                subtitle: "\(buffer.size.formatted) · Pasted",
                pixelSize: buffer.size
            )
            assignDescriptor(desc, for: slot)
            setStaticBuffer(buffer, for: slot)
            pickingSlot = nil
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            showToast("Pasted \(buffer.size.formatted) into \(slot.badge) · \(slot.label)")
            return
        }

        // 3. Smart URL paste (auto-routes Figma frame links to FigmaClient, other URLs to WKWebView)
        if let text = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           (text.hasPrefix("http://") || text.hasPrefix("https://") || text.hasPrefix("localhost:")),
           URL(string: text.contains("://") ? text : "http://\(text)") != nil {
            if FigmaClient.isFigmaFrameURL(text) {
                Task { await loadFigmaFrame(urlString: text, scale: 2.0, for: slot) }
            } else {
                Task { await loadWebURL(text, for: slot, preset: devicePreset) }
            }
            return
        }

        showToast("No image, file, or URL in clipboard")
    }

    func refreshWindows() async {
        isRefreshingWindows = true
        defer { isRefreshingWindows = false }
        do {
            let found = try await captureManager.refreshWindows()
            availableWindows = found
            pickerErrorMessage = nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                let thumbs = await self.captureManager.captureThumbnails(for: found)
                self.windowThumbnails = thumbs
            }
        } catch {
            pickerErrorMessage = "Screen Recording permission required in System Settings → Privacy & Security → Screen Recording."
        }
    }

    func captureBootedSimulator(for slot: SourceSlot) async {
        stopPlayback()
        captureManager.stopCapture(slot: slot)
        watchedModDates.removeValue(forKey: slot)
        let gen = bumpGeneration(for: slot)
        clearDemoStaleStateIfNeeded()
        pickingSlot = nil
        pickerErrorMessage = nil

        pushLoading(LoadingActivity(
            title: "Capturing iOS Simulator",
            subtitle: "Clean screen via xcrun simctl"
        ))
        defer { popLoading() }

        do {
            let buf = try await ScreenCaptureManager.captureBootedSimulator()
            guard currentGeneration(for: slot) == gen else { return }
            clearTimelineTrack(for: slot)
            let desc = SourceDescriptor(
                slot: slot,
                kind: .frozenCapture(appName: "iOS Simulator", title: "Booted"),
                displayName: "iOS Simulator",
                subtitle: "Clean screen · \(buf.size.formatted)",
                pixelSize: buf.size
            )
            assignDescriptor(desc, for: slot)
            if slot == .reference {
                trimPresetA = .none
                transform.trimA = .zero
            } else {
                trimPresetB = .none
                transform.trimB = .zero
            }
            setStaticBuffer(buf, for: slot)
            showToast("Captured clean iOS Simulator screen (\(buf.size.formatted))")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadFigmaFrame(urlString: String, scale: Double = 2.0, for slot: SourceSlot) async {
        do {
            let parsed = try FigmaClient.parseURL(urlString)
            let token = figmaAccessToken
            guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                let msg = FigmaClient.FigmaError.missingToken.localizedDescription
                if pickingSlot != nil { pickerErrorMessage = msg } else { errorMessage = msg }
                return
            }

            stopPlayback()
            captureManager.stopCapture(slot: slot)
            watchedModDates.removeValue(forKey: slot)
            let gen = bumpGeneration(for: slot)
            clearDemoStaleStateIfNeeded()
            pickingSlot = nil
            pickerErrorMessage = nil

            pushLoading(LoadingActivity(
                title: "Fetching Figma Frame",
                subtitle: "node \(parsed.nodeId) · @\(Int(scale))x PNG"
            ))
            defer { popLoading() }

            let fetched = try await FigmaClient.fetchFrame(
                fileKey: parsed.fileKey,
                nodeId: parsed.nodeId,
                scale: scale,
                token: token
            )
            guard currentGeneration(for: slot) == gen else { return }

            clearTimelineTrack(for: slot)
            let desc = SourceDescriptor(
                slot: slot,
                kind: .figmaFrame(fileKey: parsed.fileKey, nodeId: parsed.nodeId, scale: scale, url: parsed.canonicalURL),
                displayName: fetched.label,
                subtitle: "\(fetched.buffer.size.formatted) · ⌘R to refresh",
                pixelSize: fetched.buffer.size
            )
            assignDescriptor(desc, for: slot)
            setStaticBuffer(fetched.buffer, for: slot)
            showToast("Imported \(fetched.label) (\(fetched.buffer.size.formatted))")
        } catch {
            let msg = error.localizedDescription
            if pickingSlot != nil { pickerErrorMessage = msg } else { errorMessage = msg }
        }
    }

    func selectLiveWindow(_ window: CapturableWindowInfo, for slot: SourceSlot, autoTrim: Bool = true) async {
        stopPlayback()
        watchedModDates.removeValue(forKey: slot)
        clearDemoStaleStateIfNeeded()
        clearTimelineTrack(for: slot)
        let gen = bumpGeneration(for: slot)

        do {
            let info = try await captureManager.startCapture(
                windowID: window.id,
                slot: slot,
                onFrame: { [weak self] activeSlot, cvBuffer in
                    self?.handleIncomingLiveFrame(cvBuffer, for: activeSlot)
                },
                onStopped: { [weak self] stoppedSlot in
                    self?.handleLiveStreamStopped(for: stoppedSlot)
                }
            )
            guard currentGeneration(for: slot) == gen else {
                captureManager.stopCapture(slot: slot)
                return
            }

            let descriptor = SourceDescriptor(
                slot: slot,
                kind: .liveWindow(windowID: info.id, appName: info.appName, title: info.title),
                displayName: info.appName,
                subtitle: info.title.isEmpty ? "Live Stream" : info.title,
                pixelSize: info.size
            )
            assignDescriptor(descriptor, for: slot)
            if autoTrim {
                applyTrimPreset(window.suggestedTrim, to: slot)
            }
            pickingSlot = nil
            pickerErrorMessage = nil
            errorMessage = nil
            updateRenderingCadence()
            showToast("Streaming \(info.appName) into \(slot.badge)")
        } catch {
            pickerErrorMessage = error.localizedDescription
            if pickingSlot == nil { errorMessage = error.localizedDescription }
        }
    }

    func loadFile(url: URL, for slot: SourceSlot, silent: Bool = false) async {
        let ext = url.pathExtension.lowercased()
        if ext == "parity" {
            openSession(from: url)
            return
        }

        stopPlayback()
        captureManager.stopCapture(slot: slot)
        let gen = bumpGeneration(for: slot)
        clearDemoStaleStateIfNeeded()

        do {
            if MediaAssetLoader.supportedHTMLExtensions.contains(ext) {
                if !silent {
                    pushLoading(LoadingActivity(
                        title: "Rendering HTML Prototype",
                        subtitle: "\(url.lastPathComponent) · \(devicePreset.summary)"
                    ))
                }
                defer { if !silent { popLoading() } }

                let presetToUse: DevicePreset = {
                    let currentDesc = (slot == .reference) ? sourceA : sourceB
                    if case .htmlFile(_, let storedPreset) = currentDesc.kind, silent {
                        return storedPreset
                    }
                    return devicePreset
                }()
                let loader = (slot == .reference) ? webLoaderA : webLoaderB
                let buf = try await loader.snapshot(
                    url: url,
                    isLocalFile: true,
                    preset: presetToUse,
                    customLogicalWidth: customViewportWidth,
                    customLogicalHeight: customViewportHeight,
                    customScale: customViewportScale,
                    emulateReducedMotion: emulateReducedMotion,
                    darkModeAppearance: webDarkMode,
                    fullPage: webFullPage
                )
                guard currentGeneration(for: slot) == gen else { return }

                clearTimelineTrack(for: slot)
                let desc = SourceDescriptor(
                    slot: slot,
                    kind: .htmlFile(path: url.path, preset: presetToUse),
                    displayName: url.lastPathComponent,
                    subtitle: "\(presetToUse.summary) · HTML",
                    pixelSize: buf.size
                )
                assignDescriptor(desc, for: slot)
                setStaticBuffer(buf, for: slot)
                recordModDate(for: url, slot: slot)
                if !silent { showToast("Loaded \(url.lastPathComponent) into \(slot.badge)") }
            } else if MediaAssetLoader.supportedVideoExtensions.contains(ext) {
                if !silent {
                    pushLoading(LoadingActivity(
                        title: "Decoding Video Frames",
                        subtitle: "\(url.lastPathComponent) · Fast hardware track reader"
                    ))
                }
                defer { if !silent { popLoading() } }

                let (frames, fps) = try await Task.detached(priority: .userInitiated) {
                    try await MediaAssetLoader.loadVideoFrames(from: url)
                }.value
                guard currentGeneration(for: slot) == gen else { return }

                let first = frames[0].buffer
                let desc = SourceDescriptor(
                    slot: slot,
                    kind: .videoFile(path: url.path),
                    displayName: url.lastPathComponent,
                    subtitle: "\(frames.count) frames @ \(Int(fps.rounded()))fps",
                    pixelSize: first.size
                )
                assignDescriptor(desc, for: slot)
                if slot == .reference {
                    timeline.framesA = frames
                } else {
                    timeline.framesB = frames
                }
                timeline.fps = fps
                timeline.frameOffsetB = 0
                timeline.loopStart = nil
                timeline.loopEnd = nil
                timeline.seek(to: 0)
                showMotionBar = true
                applyCurrentTimelineFrame()
                scheduleTimelineCurveUpdate()
                watchedModDates.removeValue(forKey: slot)
                if !silent { showToast("Loaded \(frames.count) video frames @ \(Int(fps.rounded()))fps into \(slot.badge)") }
            } else {
                // Check for animated GIF / WebP first!
                if let animated = await Task.detached(priority: .userInitiated, operation: {
                    MediaAssetLoader.loadAnimatedImageFramesIfMultiFrame(from: url)
                }).value {
                    guard currentGeneration(for: slot) == gen else { return }
                    let first = animated.frames[0].buffer
                    let desc = SourceDescriptor(
                        slot: slot,
                        kind: .imageFile(path: url.path),
                        displayName: url.lastPathComponent,
                        subtitle: "\(animated.frames.count)f · Animated \(ext.uppercased())",
                        pixelSize: first.size
                    )
                    assignDescriptor(desc, for: slot)
                    if slot == .reference { timeline.framesA = animated.frames } else { timeline.framesB = animated.frames }
                    timeline.fps = animated.fps
                    timeline.frameOffsetB = 0
                    timeline.loopStart = nil
                    timeline.loopEnd = nil
                    timeline.seek(to: 0)
                    showMotionBar = true
                    applyCurrentTimelineFrame()
                    scheduleTimelineCurveUpdate()
                    recordModDate(for: url, slot: slot)
                    if !silent { showToast("Loaded animated \(url.lastPathComponent) (\(animated.frames.count) frames)") }
                } else {
                    let buf = try await Task.detached(priority: .userInitiated) {
                        try MediaAssetLoader.loadImage(from: url)
                    }.value
                    guard currentGeneration(for: slot) == gen else { return }
                    clearTimelineTrack(for: slot)
                    let desc = SourceDescriptor(
                        slot: slot,
                        kind: .imageFile(path: url.path),
                        displayName: url.lastPathComponent,
                        subtitle: "\(buf.size.formatted) · \(ext.uppercased())",
                        pixelSize: buf.size
                    )
                    assignDescriptor(desc, for: slot)
                    setStaticBuffer(buf, for: slot)
                    recordModDate(for: url, slot: slot)
                    if !silent { showToast("Loaded \(url.lastPathComponent) into \(slot.badge)") }
                }
            }
            pickingSlot = nil
            pickerErrorMessage = nil
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            if pickingSlot != nil {
                pickerErrorMessage = error.localizedDescription
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    func loadWebURL(
        _ rawURL: String,
        for slot: SourceSlot,
        preset: DevicePreset,
        fullPage: Bool? = nil,
        darkMode: Bool? = nil
    ) async {
        stopPlayback()
        captureManager.stopCapture(slot: slot)
        watchedModDates.removeValue(forKey: slot)
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard !trimmed.isEmpty, let url = URL(string: normalized), url.host != nil else {
            let msg = "Invalid URL: \(rawURL)"
            if pickingSlot != nil { pickerErrorMessage = msg } else { errorMessage = msg }
            return
        }

        let gen = bumpGeneration(for: slot)
        clearDemoStaleStateIfNeeded()
        if let fullPage { webFullPage = fullPage }
        if let darkMode { webDarkMode = darkMode }
        devicePreset = preset
        pickingSlot = nil
        pickerErrorMessage = nil

        pushLoading(LoadingActivity(
            title: "Capturing Webpage",
            subtitle: "\(url.host ?? normalized) · \(preset.summary)"
        ))
        defer { popLoading() }

        do {
            let loader = (slot == .reference) ? webLoaderA : webLoaderB
            let buf = try await loader.snapshot(
                url: url,
                isLocalFile: false,
                preset: preset,
                customLogicalWidth: customViewportWidth,
                customLogicalHeight: customViewportHeight,
                customScale: customViewportScale,
                emulateReducedMotion: emulateReducedMotion,
                darkModeAppearance: webDarkMode,
                fullPage: webFullPage
            )
            guard currentGeneration(for: slot) == gen else { return }

            clearTimelineTrack(for: slot)
            let desc = SourceDescriptor(
                slot: slot,
                kind: .webURL(url: normalized, preset: preset),
                displayName: url.host ?? normalized,
                subtitle: "\(preset.summary) · Web",
                pixelSize: buf.size
            )
            assignDescriptor(desc, for: slot)
            setStaticBuffer(buf, for: slot)
            errorMessage = nil
            showToast("Captured \(url.host ?? normalized) @ \(preset.summary)")
        } catch is CancellationError {
            return
        } catch {
            errorMessage = "Failed to load \(normalized): \(error.localizedDescription)"
        }
    }

    func reloadAllSources() async {
        var reloaded = false
        var errors: [String] = []
        for (slot, desc) in [(SourceSlot.reference, sourceA), (SourceSlot.build, sourceB)] {
            switch desc.kind {
            case .webURL(let url, _):
                await loadWebURL(url, for: slot, preset: devicePreset)
                if let e = errorMessage { errors.append(e) }
                reloaded = true
            case .htmlFile(let path, _):
                await loadFile(url: URL(fileURLWithPath: path), for: slot, silent: true)
                if let e = errorMessage { errors.append(e) }
                reloaded = true
            case .imageFile(let path):
                await loadFile(url: URL(fileURLWithPath: path), for: slot, silent: true)
                if let e = errorMessage { errors.append(e) }
                reloaded = true
            case .figmaFrame(_, _, let scale, let url):
                await loadFigmaFrame(urlString: url, scale: scale, for: slot)
                if let e = errorMessage { errors.append(e) }
                reloaded = true
            default:
                break
            }
        }
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: " · ")
        if reloaded && errors.isEmpty {
            showToast("Reloaded sources")
        }
    }

    private func reloadWebSourcesForPresetChange() {
        let hasWebA: Bool = {
            if case .webURL = sourceA.kind { return true }
            if case .htmlFile = sourceA.kind { return true }
            return false
        }()
        let hasWebB: Bool = {
            if case .webURL = sourceB.kind { return true }
            if case .htmlFile = sourceB.kind { return true }
            return false
        }()
        guard hasWebA || hasWebB else { return }
        let targetPreset = devicePreset
        Task { @MainActor in
            if case .webURL(let url, _) = sourceA.kind {
                await loadWebURL(url, for: .reference, preset: targetPreset)
            } else if case .htmlFile(let path, _) = sourceA.kind {
                await loadFile(url: URL(fileURLWithPath: path), for: .reference, silent: true)
            }
            if case .webURL(let url, _) = sourceB.kind {
                await loadWebURL(url, for: .build, preset: targetPreset)
            } else if case .htmlFile(let path, _) = sourceB.kind {
                await loadFile(url: URL(fileURLWithPath: path), for: .build, silent: true)
            }
        }
    }

    // MARK: - Design Token Mapper, CLI Installer & parity:// Deep Links

    func loadTokenMapWithPanel() {
        let panel = NSOpenPanel()
        panel.title = "Load Design Tokens (JSON or CSS custom properties)"
        var types: [UTType] = [.json]
        if let css = UTType(filenameExtension: "css") {
            types.append(css)
        }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadTokenMap(from: url)
        }
    }

    func loadTokenMap(from url: URL) {
        do {
            let map = try DesignTokenMap.load(from: url)
            tokenMap = map
            tokenMapName = url.lastPathComponent
            reapplyTokenMapToAnnotations()
            showToast("Loaded \(map.count) design tokens from \(url.lastPathComponent)")
        } catch {
            errorMessage = "Could not load tokens: \(error.localizedDescription)"
        }
    }

    func enableTailwindTokenPreset() {
        tokenMap = DesignTokenMap.tailwindPreset
        tokenMapName = "Tailwind Preset"
        reapplyTokenMapToAnnotations()
        showToast("Enabled Tailwind token preset (\(DesignTokenMap.tailwindPreset.count) colors)")
    }

    func clearTokenMap() {
        tokenMap = nil
        tokenMapName = nil
        for idx in annotations.indices {
            annotations[idx].metrics?.tokenNameA = nil
            annotations[idx].metrics?.tokenNameB = nil
        }
        showToast("Cleared design token map")
    }

    private func reapplyTokenMapToAnnotations() {
        for idx in annotations.indices {
            guard let m = annotations[idx].metrics else { continue }
            annotations[idx].metrics?.tokenNameA = tokenMap?.match(color: m.displayColorA)?.name
            annotations[idx].metrics?.tokenNameB = tokenMap?.match(color: m.displayColorB)?.name
        }
    }

    /// Locates the bundled or built `parity` CLI binary and installs a symlink onto the user's PATH.
    func installCLI() {
        let fm = FileManager.default
        let candidateBinaries: [URL] = [
            Bundle.main.url(forResource: "parity", withExtension: nil),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("release/parity"),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("debug/parity"),
        ].compactMap { $0 }

        guard let sourceBinary = candidateBinaries.first(where: { fm.isExecutableFile(atPath: $0.path) }) else {
            errorMessage = "Built 'parity' CLI binary not found inside app bundle. Run ./scripts/build-app.sh to bundle it."
            return
        }

        let targetDirs = [
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin", isDirectory: true)
        ]

        for dir in targetDirs {
            do {
                if !fm.fileExists(atPath: dir.path) {
                    if dir.path.hasPrefix(fm.homeDirectoryForCurrentUser.path) {
                        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    } else {
                        continue
                    }
                }
                guard fm.isWritableFile(atPath: dir.path) else { continue }
                let dest = dir.appendingPathComponent("parity")
                if fm.fileExists(atPath: dest.path) || (try? fm.attributesOfItem(atPath: dest.path)) != nil {
                    try fm.removeItem(at: dest)
                }
                try fm.createSymbolicLink(at: dest, withDestinationURL: sourceBinary)
                showToast("Installed CLI at \(dest.path)")
                return
            } catch {
                continue
            }
        }

        errorMessage = "Could not write symlink to /opt/homebrew/bin, /usr/local/bin, or ~/.local/bin."
    }

    /// Handles `parity://demo` and `parity://compare?a=<path-or-url>&b=<path-or-url>&mode=split|onion|diff|sbs&autoAlign=1&autoScan=1&tokens=tailwind`.
    func handleDeepLink(_ url: URL) async {
        dismissLaunchScreenImmediately()
        let host = (url.host ?? "").lowercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = Dictionary(
            (comps?.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let v = item.value, !v.isEmpty else { return nil }
                return (item.name.lowercased(), v)
            },
            uniquingKeysWith: { _, latest in latest }
        )

        // CLI / MCP deep links (`parity open`, `parity_open`) auto-activate Engineer Mode
        // without overwriting a user's saved Visual default unless `view=visual` is explicitly passed.
        if query["view"]?.lowercased() == "visual" {
            setWorkspaceMode(.visual, persist: false)
        } else {
            let wasVisual = !isEngineerMode
            setWorkspaceMode(.engineer, persist: false)
            if wasVisual {
                showToast("Opened in Engineer Mode (CLI)")
            }
        }

        if let tokensParam = query["tokens"] {
            if tokensParam.lowercased() == "tailwind" {
                enableTailwindTokenPreset()
            } else {
                loadTokenMap(from: URL(fileURLWithPath: tokensParam))
            }
        }

        if host == "demo" {
            await loadDemoPairAsync()
            return
        }

        guard host == "compare" || query["a"] != nil || query["b"] != nil else { return }

        if let fullPageParam = query["fullpage"] {
            webFullPage = (fullPageParam == "1" || fullPageParam.lowercased() == "true")
        }
        if let scaleParam = query["scale"], let parsedScale = Double(scaleParam) {
            customViewportScale = max(1.0, min(3.0, parsedScale))
        }
        if let vp = query["viewport"] {
            let parts = vp.lowercased().split(separator: "x")
            if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) {
                customViewportWidth = max(200, min(4096, w))
                customViewportHeight = max(200, min(4096, h))
                isRestoringSession = true
                devicePreset = .custom
                isRestoringSession = false
            }
        }

        if let rawA = query["a"] {
            await loadDeepLinkTarget(rawA, slot: .reference)
        }
        if let rawB = query["b"] {
            await loadDeepLinkTarget(rawB, slot: .build)
        }

        if let modeStr = query["mode"]?.lowercased() {
            switch modeStr {
            case "split": mode = .split
            case "onion": mode = .onionSkin
            case "diff", "heatmap": mode = .diffHeatmap
            case "sbs", "sidebyside", "side-by-side": mode = .sideBySide
            default: break
            }
        }

        if query["autoalign"] == "1" || query["autoalign"]?.lowercased() == "true" {
            await autoAlignSpatialOffsetAsync()
        }
        if query["autoscan"] == "1" || query["autoscan"]?.lowercased() == "true" {
            autoDetectDefects()
            showInspector = true
            inspectorTab = .issues
        }
    }

    private func loadDeepLinkTarget(_ raw: String, slot: SourceSlot) async {
        let lower = raw.lowercased()
        if lower == "simulator" || lower.hasPrefix("simulator://") {
            await captureBootedSimulator(for: slot)
        } else if FigmaClient.isFigmaFrameURL(raw) {
            await loadFigmaFrame(urlString: raw, scale: customViewportScale, for: slot)
        } else if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            await loadWebURL(raw, for: slot, preset: devicePreset)
        } else {
            let fileURL = raw.hasPrefix("file://") ? (URL(string: raw) ?? URL(fileURLWithPath: raw)) : URL(fileURLWithPath: raw)
            await loadFile(url: fileURL, for: slot)
        }
    }

    func presentFilePanel(for slot: SourceSlot) {
        let panel = NSOpenPanel()
        panel.title = "Choose \(slot.label) Asset"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.image, .movie, .html]
        if let parityType = UTType(filenameExtension: "parity") {
            types.append(parityType)
        }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK, let url = panel.url {
            Task { await loadFile(url: url, for: slot) }
        }
    }

    func handleDroppedURLs(_ urls: [URL], preferredSlot: SourceSlot) {
        guard !urls.isEmpty else { return }
        if urls.count == 1 && urls[0].pathExtension.lowercased() == "parity" {
            openSession(from: urls[0])
            return
        }
        if urls.count >= 2 {
            Task {
                await loadFile(url: urls[0], for: .reference)
                await loadFile(url: urls[1], for: .build)
            }
        } else {
            let url = urls[0]
            if url.isFileURL {
                Task { await loadFile(url: url, for: preferredSlot) }
            } else if FigmaClient.isFigmaFrameURL(url.absoluteString) {
                Task { await loadFigmaFrame(urlString: url.absoluteString, scale: 2.0, for: preferredSlot) }
            } else {
                Task { await loadWebURL(url.absoluteString, for: preferredSlot, preset: devicePreset) }
            }
        }
    }

    func handleDroppedImage(_ image: NSImage, preferredSlot: SourceSlot) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let buf = PixelBuffer.from(cgImage: cg) else { return }
        prepareSlotForStaticSource(preferredSlot)
        let desc = SourceDescriptor(
            slot: preferredSlot,
            kind: .clipboard(label: "Dropped \(preferredSlot.badge)"),
            displayName: "Dropped Image \(preferredSlot.badge)",
            subtitle: "\(buf.size.formatted) · Dropped",
            pixelSize: buf.size
        )
        assignDescriptor(desc, for: preferredSlot)
        setStaticBuffer(buf, for: preferredSlot)
        showToast("Dropped \(buf.size.formatted) into \(preferredSlot.badge)")
    }

    private func prepareSlotForStaticSource(_ slot: SourceSlot) {
        stopPlayback()
        captureManager.stopCapture(slot: slot)
        watchedModDates.removeValue(forKey: slot)
        _ = bumpGeneration(for: slot)
        clearDemoStaleStateIfNeeded()
        clearTimelineTrack(for: slot)
    }

    private func clearDemoStaleStateIfNeeded() {
        if sourceA.kind.isDemo && sourceB.kind.isDemo {
            annotations.removeAll()
            selectedAnnotationID = nil
            measurements.removeAll()
            ignoreRegions.removeAll()
            checklist = ComponentCheckItem.defaultChecklist
            timeline = MotionTimeline()
            timelineDiffCurve = []
            showMotionBar = false
        }
    }

    private func clearTimelineTrack(for slot: SourceSlot) {
        if slot == .reference {
            timeline.framesA.removeAll()
        } else {
            timeline.framesB.removeAll()
        }
        if !timeline.hasFrames {
            showMotionBar = false
            timelineDiffCurve = []
        }
    }

    private func bumpGeneration(for slot: SourceSlot) -> UInt64 {
        if slot == .reference {
            loadGenerationA &+= 1
            return loadGenerationA
        } else {
            loadGenerationB &+= 1
            return loadGenerationB
        }
    }

    private func currentGeneration(for slot: SourceSlot) -> UInt64 {
        slot == .reference ? loadGenerationA : loadGenerationB
    }

    // MARK: - Live File Watcher (sleeps when no local files, debounces writes, watches HTML folders)

    private func recordModDate(for url: URL, slot: SourceSlot) {
        watchedModDates[slot] = latestModDate(for: url)
    }

    private func latestModDate(for url: URL) -> Date? {
        let fm = FileManager.default
        var newest = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
        let ext = url.pathExtension.lowercased()
        if MediaAssetLoader.supportedHTMLExtensions.contains(ext) {
            let dir = url.deletingLastPathComponent()
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for item in items.prefix(32) {
                    let e = item.pathExtension.lowercased()
                    if e == "css" || e == "js" || e == "svg" || e == "html" {
                        if let d = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                            if newest == nil || d > newest! { newest = d }
                        }
                    }
                }
            }
        }
        return newest
    }

    private func startFileWatcherLoop() {
        fileWatcherTask?.cancel()
        fileWatcherTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let hasWatched = self?.hasWatchedLocalFiles ?? false
                try? await Task.sleep(for: .milliseconds(hasWatched ? 900 : 2500))
                guard let self, self.watchLocalFiles, self.hasWatchedLocalFiles else { continue }
                await self.checkWatchedFiles()
            }
        }
    }

    private var hasWatchedLocalFiles: Bool {
        for kind in [sourceA.kind, sourceB.kind] {
            switch kind {
            case .imageFile, .htmlFile: return true
            default: continue
            }
        }
        return false
    }

    private func checkWatchedFiles() async {
        for (slot, desc) in [(SourceSlot.reference, sourceA), (SourceSlot.build, sourceB)] {
            let path: String? = switch desc.kind {
            case .imageFile(let p): p
            case .htmlFile(let p, _): p
            default: nil
            }
            guard let path else { continue }
            let url = URL(fileURLWithPath: path)
            guard let modDate = latestModDate(for: url),
                  let prev = watchedModDates[slot],
                  modDate > prev else { continue }

            // Brief 200ms write-settle wait so mid-save PNG/HTML writes don't fail decode.
            try? await Task.sleep(for: .milliseconds(200))
            watchedModDates[slot] = latestModDate(for: url) ?? modDate
            await loadFile(url: url, for: slot, silent: true)
            showToast("Live-reloaded \(url.lastPathComponent)")
        }
    }

    private func handleLiveStreamStopped(for slot: SourceSlot) {
        let current = (slot == .reference) ? sourceA : sourceB
        guard case .liveWindow(_, let appName, let title) = current.kind else { return }
        var frozen = current
        frozen.kind = .frozenCapture(appName: appName, title: title)
        frozen.subtitle = "Window closed · Frozen last frame"
        assignDescriptor(frozen, for: slot)
        updateRenderingCadence()
        showToast("\(current.displayName) closed — keeping last captured frame")
    }

    // MARK: - Live frame ingestion (offloads CPU conversion off MainActor)

    private func handleIncomingLiveFrame(_ cvBuffer: CVPixelBuffer, for slot: SourceSlot) {
        let currentDesc = (slot == .reference) ? sourceA : sourceB
        guard currentDesc.kind.isLiveStream else { return }

        renderer.upload(cvPixelBuffer: cvBuffer, to: slot)

        let width = CVPixelBufferGetWidth(cvBuffer)
        let height = CVPixelBufferGetHeight(cvBuffer)
        let newSize = PixelSize(width: width, height: height)
        if slot == .reference && sourceA.pixelSize != newSize {
            sourceA.pixelSize = newSize
        } else if slot == .build && sourceB.pixelSize != newSize {
            sourceB.pixelSize = newSize
        }

        let now = CFAbsoluteTimeGetCurrent()
        let minInterval: Double = isRecordingLive ? (1.0 / 120.0) : 0.28
        let lastTime = (slot == .reference) ? lastLiveCPUExtractA : lastLiveCPUExtractB
        let busy = (slot == .reference) ? isExtractingLiveA : isExtractingLiveB
        guard !busy, now - lastTime >= minInterval else { return }

        if slot == .reference {
            lastLiveCPUExtractA = now
            isExtractingLiveA = true
        } else {
            lastLiveCPUExtractB = now
            isExtractingLiveB = true
        }

        let box = SendablePixelBufferBox(pixelBuffer: cvBuffer)
        let wasRecording = isRecordingLive
        let elapsed = now - recordingStartTime

        Task.detached(priority: wasRecording ? .userInitiated : .utility) {
            let rawBuf = ScreenCaptureManager.convertToPixelBuffer(box.pixelBuffer)
            // Bound 120Hz live-recording RAM (~380 MB for 240 frames) while preserving crisp UI edge accuracy.
            let cpuBuf = wasRecording ? rawBuf?.downscaled(maxDimension: 1280) : rawBuf
            await MainActor.run { [weak self] in
                guard let self else { return }
                if slot == .reference { self.isExtractingLiveA = false } else { self.isExtractingLiveB = false }
                let stillLive = (slot == .reference ? self.sourceA : self.sourceB).kind.isLiveStream
                guard stillLive, let cpuBuf else { return }

                if slot == .reference { self.bufferA = cpuBuf } else { self.bufferB = cpuBuf }
                self.bufferRevision &+= 1
                self.cropThumbCache.removeAll()

                if wasRecording && self.isRecordingLive {
                    let maxRecordedFrames = 240
                    if slot == .reference && self.recordedFramesA.count < maxRecordedFrames {
                        self.recordedFramesA.append(CapturedFrame(id: self.recordedFramesA.count, timestampSeconds: elapsed, buffer: cpuBuf))
                    } else if slot == .build && self.recordedFramesB.count < maxRecordedFrames {
                        self.recordedFramesB.append(CapturedFrame(id: self.recordedFramesB.count, timestampSeconds: elapsed, buffer: cpuBuf))
                    }
                    // Auto-stop once buffer cap is reached so the indicator never pulses misleadingly forever.
                    if self.recordedFramesA.count >= maxRecordedFrames || self.recordedFramesB.count >= maxRecordedFrames {
                        self.toggleLiveRecording()
                    }
                } else {
                    self.scheduleDiffAnalysis()
                    self.refreshHoverLoupe()
                }
            }
        }
    }

    // MARK: - Live Motion Buffer Recording, Loop Markers & Sparkline

    func toggleLiveRecording() {
        if isRecordingLive {
            isRecordingLive = false
            // Pause live streams onto frozen captures so scrubbing the recorded timeline isn't overwritten by live frames!
            for slot in [SourceSlot.reference, SourceSlot.build] {
                let desc = (slot == .reference) ? sourceA : sourceB
                if case .liveWindow(_, let appName, let title) = desc.kind {
                    captureManager.stopCapture(slot: slot)
                    var frozen = desc
                    frozen.kind = .frozenCapture(appName: appName, title: title)
                    frozen.subtitle = "Recorded motion buffer"
                    assignDescriptor(frozen, for: slot)
                }
            }
            if !recordedFramesA.isEmpty || !recordedFramesB.isEmpty {
                let framesA = recordedFramesA.isEmpty
                    ? (bufferA.map { [CapturedFrame(id: 0, timestampSeconds: 0, buffer: $0)] } ?? [])
                    : recordedFramesA
                let framesB = recordedFramesB.isEmpty
                    ? (bufferB.map { [CapturedFrame(id: 0, timestampSeconds: 0, buffer: $0)] } ?? [])
                    : recordedFramesB
                let span = max(
                    (framesA.last?.timestampSeconds ?? 0) - (framesA.first?.timestampSeconds ?? 0),
                    (framesB.last?.timestampSeconds ?? 0) - (framesB.first?.timestampSeconds ?? 0)
                )
                let count = max(framesA.count, framesB.count)
                let actualFPS = (count > 1 && span > 0.05) ? min(120.0, max(5.0, Double(count - 1) / span)) : 60.0
                timeline = MotionTimeline(framesA: framesA, framesB: framesB, fps: actualFPS)
                showMotionBar = true
                applyCurrentTimelineFrame()
                scheduleTimelineCurveUpdate()
                showToast("Captured \(count) frames @ \(Int(actualFPS.rounded()))fps (streams paused for scrubbing)")
            }
            recordedFramesA.removeAll()
            recordedFramesB.removeAll()
            updateRenderingCadence()
        } else {
            guard sourceA.kind.isLiveStream || sourceB.kind.isLiveStream else {
                showToast(isEngineerMode
                    ? "Attach a Live Window (⌘O / ⇧⌘O) to record a 120Hz motion buffer"
                    : "Connect a live window first to record motion")
                return
            }
            stopPlayback()
            recordedFramesA.removeAll()
            recordedFramesB.removeAll()
            recordingStartTime = CFAbsoluteTimeGetCurrent()
            isRecordingLive = true
            showMotionBar = true
            showToast(isEngineerMode
                ? "Recording 120Hz motion buffer (up to 240 frames)… Press R to stop"
                : "Recording live motion… Press R to stop")
        }
    }

    func togglePlayback() {
        guard timeline.frameCount > 1 else { return }
        if isPlayingTimeline {
            stopPlayback()
        } else {
            playbackAccumulator = 0
            lastPlaybackTickTime = CACurrentMediaTime()
            lastPlaybackAnalysisTime = 0
            isPlayingTimeline = true
        }
    }

    func stopPlayback() {
        let wasPlaying = isPlayingTimeline
        isPlayingTimeline = false
        playbackAccumulator = 0
        lastPlaybackTickTime = 0
        if wasPlaying {
            scheduleDiffAnalysis()
            refreshHoverLoupe()
        }
    }

    func stepFrame(by delta: Int) {
        guard timeline.frameCount > 1 else { return }
        stopPlayback()
        timeline.step(by: delta)
        applyCurrentTimelineFrame()
    }

    func seekFrame(to index: Int) {
        timeline.seek(to: index)
        applyCurrentTimelineFrame()
    }

    func nudgeTrackBOffset(by delta: Int) {
        timeline.frameOffsetB += delta
        applyCurrentTimelineFrame()
        scheduleTimelineCurveUpdate()
    }

    func setLoopIn() {
        guard timeline.frameCount > 1 else { return }
        timeline.loopStart = timeline.currentFrame
        if let end = timeline.loopEnd, end < timeline.currentFrame {
            timeline.loopEnd = timeline.maxFrameIndex
        }
        showToast("Loop In: f\(timeline.currentFrame)")
    }

    func setLoopOut() {
        guard timeline.frameCount > 1 else { return }
        timeline.loopEnd = timeline.currentFrame
        if let start = timeline.loopStart, start > timeline.currentFrame {
            timeline.loopStart = 0
        }
        showToast("Loop Out: f\(timeline.currentFrame)")
    }

    func clearLoopRange() {
        timeline.loopStart = nil
        timeline.loopEnd = nil
        showToast("Cleared loop range")
    }

    func jumpToPeakDivergenceFrame() {
        if let peak = timeline.peakDivergenceFrame() {
            stopPlayback()
            seekFrame(to: peak)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            showToast("Jumped to peak divergence · frame \(peak)")
        } else {
            showToast("Frames are visually identical across timeline")
        }
    }

    func autoAlignMotionStart() {
        guard let result = timeline.autoAlignMotionStart() else {
            showToast("Could not detect clear motion onset in both tracks")
            return
        }
        applyCurrentTimelineFrame()
        scheduleTimelineCurveUpdate()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        showToast("Aligned motion start · A: f\(result.motionStartA), B: f\(result.motionStartB) (\(result.computedOffsetB >= 0 ? "+" : "")\(result.computedOffsetB)f)")
    }

    func applyCurrentTimelineFrame(throttleAnalysis: Bool = false, now: CFTimeInterval = CACurrentMediaTime()) {
        let pair = timeline.currentPair()
        if let frameA = pair.a {
            setStaticBuffer(frameA.buffer, for: .reference, reanalyze: false, invalidateThumbs: !throttleAnalysis)
        }
        if let frameB = pair.b {
            setStaticBuffer(frameB.buffer, for: .build, reanalyze: false, invalidateThumbs: !throttleAnalysis)
        }
        if throttleAnalysis {
            if now - lastPlaybackAnalysisTime >= 0.14 {
                lastPlaybackAnalysisTime = now
                scheduleDiffAnalysis()
            }
        } else {
            scheduleDiffAnalysis()
            refreshHoverLoupe()
        }
    }

    func scheduleTimelineCurveUpdate() {
        curveTask?.cancel()
        guard timeline.frameCount > 1, !timeline.framesA.isEmpty, !timeline.framesB.isEmpty else {
            timelineDiffCurve = []
            return
        }
        let snapshot = timeline
        curveTask = Task.detached(priority: .utility) {
            let curve = snapshot.frameDivergenceCurve(sampleGrid: 32)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard !Task.isCancelled else { return }
                self?.timelineDiffCurve = curve
            }
        }
    }

    // MARK: - Annotations, Ignore Masks, Measurements & Checklist (with Undo)

    func commitAnnotation(rect: NormalizedRect) {
        recordUndoState(actionName: "Add Defect")
        let nextIndex = (annotations.map(\.index).max() ?? 0) + 1
        let item = AnnotationItem(
            index: nextIndex,
            title: "Visual defect #\(nextIndex)",
            note: "",
            severity: .visual,
            rect: rect,
            metrics: nil,
            frameIndex: timeline.hasFrames ? timeline.currentFrame : nil
        )
        let itemID = item.id
        annotations.append(item)
        selectedAnnotationID = itemID
        showOverlays = true
        showInspector = true
        inspectorTab = .issues
        isAnnotating = false

        // Compute region metrics + Vision OCR asynchronously off MainActor!
        guard let a = bufferA, let b = bufferB else { return }
        let threshold = diffThreshold
        let currentTransform = transform
        let ignores = ignoreRegions
        let activeTokenMap = tokenMap
        let startRev = bufferRevision

        Task.detached(priority: .userInitiated) {
            var metrics = DiffAnalyzer.analyzeRegion(
                reference: a,
                build: b,
                rect: rect,
                thresholdDeltaE: threshold,
                transform: currentTransform,
                ignoreRegions: ignores,
                tokenMap: activeTokenMap
            )
            let cropA = a.extractAlignedRegion(rect: rect, slot: .reference, referenceSize: a.size, transform: currentTransform)?.makeCGImage()
            let cropB = b.extractAlignedRegion(rect: rect, slot: .build, referenceSize: a.size, transform: currentTransform)?.makeCGImage()
            metrics.ocrDiffSummary = VisionOCRDiff.compareText(cropA: cropA, cropB: cropB)

            let finalMetrics = metrics
            await MainActor.run { [weak self] in
                guard let self, self.bufferRevision == startRev,
                      let idx = self.annotations.firstIndex(where: { $0.id == itemID }) else { return }
                self.annotations[idx].metrics = finalMetrics
                // Keep `note` strictly for user comments; only refine default auto-title from measured data.
                let colorDE = finalMetrics.effectiveColorDriftDeltaE
                if let shiftText = finalMetrics.formattedShift {
                    if colorDE >= 6.0 {
                        self.annotations[idx].title = self.isEngineerMode
                            ? "Shifted & recolored (\(finalMetrics.compactShiftBadge ?? shiftText))"
                            : "Shifted & recolored area"
                    } else {
                        self.annotations[idx].severity = .spacing
                        self.annotations[idx].title = self.isEngineerMode
                            ? "Offset (\(finalMetrics.compactShiftBadge ?? shiftText))"
                            : "Position shifted"
                    }
                } else if finalMetrics.ocrDiffSummary != nil {
                    self.annotations[idx].severity = .copy
                    self.annotations[idx].title = self.isEngineerMode ? "Copy mismatch" : "Text changed"
                } else if colorDE >= 6.0 {
                    self.annotations[idx].title = self.isEngineerMode
                        ? "Color / style drift #\(self.annotations[idx].index)"
                        : "Color changed #\(self.annotations[idx].index)"
                }
            }
        }
    }

    func deleteAnnotation(_ id: UUID) {
        guard annotations.contains(where: { $0.id == id }) else { return }
        recordUndoState(actionName: "Delete Defect")
        annotations.removeAll { $0.id == id }
        for idx in annotations.indices {
            annotations[idx].index = idx + 1
        }
        if selectedAnnotationID == id {
            selectedAnnotationID = annotations.first?.id
        }
    }

    func clearAllAnnotations() {
        guard !annotations.isEmpty else { return }
        recordUndoState(actionName: isEngineerMode ? "Clear Defects" : "Clear Differences")
        annotations.removeAll()
        selectedAnnotationID = nil
        showToast(isEngineerMode ? "Cleared all defects (⌘Z to undo)" : "Cleared all differences (⌘Z to undo)")
    }

    func commitIgnoreRegion(rect: NormalizedRect) {
        recordUndoState(actionName: "Add Ignore Mask")
        let label = "Ignore #\(ignoreRegions.count + 1)"
        ignoreRegions.append(IgnoreRegion(rect: rect, label: label))
        showOverlays = true
        isMasking = false
        scheduleDiffAnalysis()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        showToast("Added Ignore Mask (excluded from Match % & Auto-Scan)")
    }

    func deleteIgnoreRegion(_ id: UUID) {
        guard ignoreRegions.contains(where: { $0.id == id }) else { return }
        recordUndoState(actionName: "Remove Ignore Mask")
        ignoreRegions.removeAll { $0.id == id }
        scheduleDiffAnalysis()
    }

    func clearIgnoreRegions() {
        guard !ignoreRegions.isEmpty else { return }
        recordUndoState(actionName: "Clear Ignore Masks")
        ignoreRegions.removeAll()
        scheduleDiffAnalysis()
        showToast("Cleared Ignore Masks")
    }

    func commitMeasurement(_ item: MeasurementItem) {
        recordUndoState(actionName: "Add Caliper")
        measurements.append(item)
        showOverlays = true
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    func deleteMeasurement(_ id: UUID) {
        guard measurements.contains(where: { $0.id == id }) else { return }
        recordUndoState(actionName: "Delete Caliper")
        measurements.removeAll { $0.id == id }
    }

    func clearMeasurements() {
        guard !measurements.isEmpty else { return }
        recordUndoState(actionName: "Clear Measurements")
        measurements.removeAll()
        showToast("Cleared measurements")
    }

    func addChecklistItem(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recordUndoState(actionName: "Add Checklist Item")
        checklist.append(ComponentCheckItem(name: trimmed))
    }

    func deleteChecklistItem(_ id: UUID) {
        guard checklist.contains(where: { $0.id == id }) else { return }
        recordUndoState(actionName: "Delete Checklist Item")
        checklist.removeAll { $0.id == id }
    }

    // MARK: - AI Diff Prompt, Bundle + HTML Report, PNG, Animated GIF/MP4 & .parity Session Export

    func makeExportContext() -> DiffExportContext {
        let timelineInfo: TimelineExportInfo? = timeline.hasFrames
            ? TimelineExportInfo(
                frameCountA: timeline.framesA.count,
                frameCountB: timeline.framesB.count,
                currentFrame: timeline.currentFrame,
                fps: timeline.fps,
                frameOffsetB: timeline.frameOffsetB
            )
            : nil

        return DiffExportContext(
            sourceA: sourceA,
            sourceB: sourceB,
            devicePreset: devicePreset,
            globalSummary: globalSummary,
            annotations: annotations,
            measurements: measurements,
            ignoreRegions: ignoreRegions,
            checklist: checklist,
            transform: transform,
            timeline: timelineInfo,
            thresholdDeltaE: diffThreshold,
            diffAmplification: diffAmplification,
            useCIEDE2000: useCIEDE2000,
            ignoreAntialiasing: ignoreAntialiasing,
            notes: exportNotes
        )
    }

    func copyAIPromptToClipboard() {
        let markdown = AIPromptExporter.renderMarkdown(makeExportContext(), includeRelativeCropPaths: false)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        showToast("Copied AI Visual Diff Prompt (\(annotations.count) defects)")
    }

    func copySingleDefectPrompt(_ item: AnnotationItem) {
        var ctx = makeExportContext()
        ctx.annotations = [item]
        let markdown = AIPromptExporter.renderMarkdown(ctx, includeRelativeCropPaths: false)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        showToast("Copied Fix Prompt for #\(item.index) \(item.title)")
    }

    /// Exports a single self-contained Visual Comparison HTML file for non-technical sharing
    /// (zero developer bundle folder, zero clipboard overwrite, zero AI/ΔE jargon).
    func exportVisualReportWithSavePanel() {
        let panel = NSSavePanel()
        panel.title = "Export Visual Comparison Report"
        panel.prompt = "Export Report"
        panel.allowedContentTypes = [.html]
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "parity-visual-report-\(stamp).html"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let ctx = makeExportContext()
        let ref = bufferA
        let build = bufferB

        Task { @MainActor in
            pushLoading(LoadingActivity(title: "Creating Visual Report", subtitle: "Self-contained interactive HTML"))
            defer { popLoading() }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try AIPromptExporter.writeStandaloneHTMLReport(
                        to: url,
                        context: ctx,
                        reference: ref,
                        build: build,
                        workspaceMode: .visual
                    )
                }.value
                NSWorkspace.shared.activateFileViewerSelecting([url])
                showToast("Saved \(url.lastPathComponent)")
            } catch {
                errorMessage = "Could not export report: \(error.localizedDescription)"
            }
        }
    }

    func exportBundleWithSavePanel() {
        let panel = NSSavePanel()
        panel.title = "Export Parity AI Diff Bundle + Interactive HTML Report"
        panel.prompt = "Export Bundle"
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "parity-diff-\(stamp)"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let ctx = makeExportContext()
        let ref = bufferA
        let build = bufferB

        Task { @MainActor in
            pushLoading(LoadingActivity(title: "Exporting AI Bundle", subtitle: "Markdown, interactive report.html, JSON & PNG crops"))
            defer { popLoading() }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try AIPromptExporter.writeBundle(
                        to: url,
                        context: ctx,
                        reference: ref,
                        build: build,
                        includeInteractiveHTML: true
                    )
                }.value
                let md = try String(contentsOf: result.markdownURL, encoding: .utf8)
                let promptWithPath = "Diff bundle exported to: `\(result.directoryURL.path)`\n\n" + md
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(promptWithPath, forType: .string)
                NSWorkspace.shared.activateFileViewerSelecting([result.htmlURL ?? result.markdownURL])
                showToast("Exported \(result.exportedFiles.count) files (incl. report.html) + copied prompt")
            } catch {
                errorMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    func copyRenderedViewToClipboard() {
        let scale = Int(renderer.attachedView?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0)
        let w = max(320, Int(viewportSize.width) * scale)
        let h = max(240, Int(viewportSize.height) * scale)
        guard let cg = renderer.renderOffscreenCGImage(pixelWidth: w, pixelHeight: h, backingScale: Float(scale)),
              let buf = PixelBuffer.from(cgImage: cg),
              let pngData = buf.encodePNG() else {
            showToast("Nothing to copy yet")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(pngData, forType: .png)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        showToast("Copied crisp PNG (\(w)×\(h))")
    }

    func saveRenderedViewPNG() {
        let scale = Int(renderer.attachedView?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0)
        let w = max(320, Int(viewportSize.width) * scale)
        let h = max(240, Int(viewportSize.height) * scale)
        guard let cg = renderer.renderOffscreenCGImage(pixelWidth: w, pixelHeight: h, backingScale: Float(scale)),
              let buf = PixelBuffer.from(cgImage: cg),
              let data = buf.encodePNG() else {
            showToast("Nothing to export yet")
            return
        }
        let panel = NSSavePanel()
        panel.title = "Save Rendered Comparison PNG"
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "parity-\(mode.rawValue).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            showToast("Saved \(url.lastPathComponent)")
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    /// Exports an animated GIF or H.264 MP4 of the timeline (or a smooth 36-frame Split Curtain sweep for static pairs!).
    func exportAnimatedComparison(asGIF: Bool) {
        guard hasAnySource, !isExportingMedia else { return }
        let panel = NSSavePanel()
        panel.title = asGIF ? "Export Animated Diff GIF (PR / Slack)" : "Export Animated Diff MP4 Video"
        panel.allowedContentTypes = [asGIF ? .gif : .mpeg4Movie]
        panel.nameFieldStringValue = asGIF ? "parity-diff.gif" : "parity-diff.mp4"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        isExportingMedia = true
        stopPlayback()
        let savedSplit = transform.splitPosition
        let savedMode = mode
        let savedFrame = timeline.currentFrame

        Task { @MainActor in
            pushLoading(LoadingActivity(
                title: asGIF ? "Rendering Animated GIF" : "Encoding H.264 MP4",
                subtitle: timeline.frameCount > 1 ? "\(timeline.frameCount) motion frames" : "36-frame Split Curtain sweep"
            ))
            defer {
                transform.splitPosition = savedSplit
                mode = savedMode
                if timeline.frameCount > 1 { seekFrame(to: savedFrame) }
                syncRendererUniforms()
                isExportingMedia = false
                popLoading()
            }

            let outW = asGIF ? 800 : 1280
            let aspect = max(0.35, min(3.0, renderer.referenceAspectRatio))
            let outH = max(240, Int((Double(outW) / aspect).rounded()) / 2 * 2)
            var renderedFrames: [CGImage] = []
            let exportFPS: Double

            if timeline.frameCount > 1 {
                let total = timeline.frameCount
                let maxExportFrames = asGIF ? 48 : 240
                let step = max(1, (total + maxExportFrames - 1) / maxExportFrames)
                exportFPS = min(asGIF ? 24.0 : 120.0, max(6.0, timeline.fps / Double(step)))
                for idx in stride(from: 0, to: total, by: step) {
                    timeline.seek(to: idx)
                    let pair = timeline.currentPair()
                    if let fa = pair.a { renderer.upload(pixelBuffer: fa.buffer, to: .reference) }
                    if let fb = pair.b { renderer.upload(pixelBuffer: fb.buffer, to: .build) }
                    syncRendererUniforms()
                    if let cg = renderer.renderOffscreenCGImage(pixelWidth: outW, pixelHeight: outH, backingScale: 1.0) {
                        renderedFrames.append(cg)
                    }
                }
            } else {
                // Static pair: render a silky A ⇄ B curtain sweep!
                mode = .split
                exportFPS = asGIF ? 18.0 : 60.0
                let sweepFrames = asGIF ? 36 : 72
                for i in 0..<sweepFrames {
                    let phase = Double(i) / Double(sweepFrames)
                    let pos = 0.08 + 0.84 * (0.5 - 0.5 * cos(phase * .pi * 2.0))
                    transform.splitPosition = pos
                    syncRendererUniforms()
                    if let cg = renderer.renderOffscreenCGImage(pixelWidth: outW, pixelHeight: outH, backingScale: 1.0) {
                        renderedFrames.append(cg)
                    }
                }
            }

            do {
                if asGIF {
                    try await Task.detached(priority: .userInitiated) {
                        try MediaAssetLoader.exportAnimatedGIF(frames: renderedFrames, fps: exportFPS, to: url)
                    }.value
                } else {
                    try await MediaAssetLoader.exportMP4(frames: renderedFrames, fps: exportFPS, to: url)
                }
                NSWorkspace.shared.activateFileViewerSelecting([url])
                showToast("Exported \(url.lastPathComponent) (\(renderedFrames.count) frames)")
            } catch {
                errorMessage = "Animation export failed: \(error.localizedDescription)"
            }
        }
    }

    func saveSessionWithPanel() {
        // Embed PNGs for ephemeral sources (clipboard / frozen captures) so .parity files open on any Mac!
        let embedA: Data? = {
            switch sourceA.kind {
            case .clipboard, .frozenCapture, .liveWindow: return bufferA?.encodePNG()
            default: return nil
            }
        }()
        let embedB: Data? = {
            switch sourceB.kind {
            case .clipboard, .frozenCapture, .liveWindow: return bufferB?.encodePNG()
            default: return nil
            }
        }()

        let doc = ParitySessionDocument(
            sourceA: sourceA,
            sourceB: sourceB,
            mode: mode,
            transform: transform,
            devicePreset: devicePreset,
            trimPresetA: trimPresetA,
            trimPresetB: trimPresetB,
            onionOpacity: onionOpacity,
            onionStyle: onionStyle,
            diffThreshold: diffThreshold,
            diffAmplification: diffAmplification,
            flickerHz: flickerHz,
            flickerEnabled: flickerEnabled,
            emulateReducedMotion: emulateReducedMotion,
            ignoreAntialiasing: ignoreAntialiasing,
            canvasBackdrop: canvasBackdrop,
            colorBlindnessMode: colorBlindnessMode,
            annotations: annotations,
            measurements: measurements,
            ignoreRegions: ignoreRegions,
            checklist: checklist,
            notes: exportNotes,
            timelineCurrentFrame: timeline.hasFrames ? timeline.currentFrame : nil,
            timelineFrameOffsetB: timeline.hasFrames ? timeline.frameOffsetB : nil,
            timelineLoopStart: timeline.loopStart,
            timelineLoopEnd: timeline.loopEnd,
            embeddedPNGDataA: embedA,
            embeddedPNGDataB: embedB
        )

        let panel = NSSavePanel()
        panel.title = "Save Parity QA Session"
        if let parityType = UTType(filenameExtension: "parity") {
            panel.allowedContentTypes = [parityType]
        }
        panel.nameFieldStringValue = "review.parity"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try doc.encodeJSON()
            try data.write(to: url, options: .atomic)
            recordRecentSession(url)
            showToast("Saved session \(url.lastPathComponent)")
        } catch {
            errorMessage = "Could not save session: \(error.localizedDescription)"
        }
    }

    func openSessionWithPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Parity QA Session"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let parityType = UTType(filenameExtension: "parity") {
            panel.allowedContentTypes = [parityType, .json]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openSession(from: url)
    }

    func openSession(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let doc = try ParitySessionDocument.decodeJSON(data)

            Task {
                pushLoading(LoadingActivity(
                    title: "Opening Session",
                    subtitle: url.lastPathComponent
                ))
                defer { popLoading() }

                // Set preset & reduced motion BEFORE restoring HTML/Web sources without triggering stale reloads.
                isRestoringSession = true
                devicePreset = doc.devicePreset
                emulateReducedMotion = doc.emulateReducedMotion
                isRestoringSession = false

                var missingFiles: [String] = []
                if doc.sourceA.kind.isDemo && doc.sourceB.kind.isDemo {
                    await loadDemoBuffersOnly()
                } else {
                    if let missA = await restoreSource(doc.sourceA, embeddedPNG: doc.embeddedPNGDataA, slot: .reference) {
                        missingFiles.append(missA)
                    }
                    if let missB = await restoreSource(doc.sourceB, embeddedPNG: doc.embeddedPNGDataB, slot: .build) {
                        missingFiles.append(missB)
                    }
                }

                mode = doc.mode
                transform = doc.transform
                trimPresetA = doc.trimPresetA
                trimPresetB = doc.trimPresetB
                onionOpacity = doc.onionOpacity
                onionStyle = doc.onionStyle
                diffThreshold = doc.diffThreshold
                diffAmplification = doc.diffAmplification
                flickerHz = doc.flickerHz
                flickerEnabled = isEngineerMode ? doc.flickerEnabled : false
                ignoreAntialiasing = doc.ignoreAntialiasing
                canvasBackdrop = doc.canvasBackdrop
                colorBlindnessMode = isEngineerMode ? doc.colorBlindnessMode : .none
                annotations = doc.annotations
                selectedAnnotationID = doc.annotations.first?.id
                measurements = doc.measurements
                ignoreRegions = doc.ignoreRegions
                checklist = doc.checklist
                exportNotes = doc.notes

                if timeline.hasFrames {
                    if isEngineerMode {
                        if let offset = doc.timelineFrameOffsetB { timeline.frameOffsetB = offset }
                        timeline.loopStart = doc.timelineLoopStart
                        timeline.loopEnd = doc.timelineLoopEnd
                    } else {
                        timeline.frameOffsetB = 0
                        timeline.loopStart = nil
                        timeline.loopEnd = nil
                    }
                    if let frame = doc.timelineCurrentFrame {
                        timeline.seek(to: frame)
                        applyCurrentTimelineFrame()
                    }
                }

                recordRecentSession(url)
                syncRendererUniforms()
                updateRenderingCadence()
                scheduleDiffAnalysis()

                if !missingFiles.isEmpty {
                    errorMessage = "Session opened, but missing file(s): \(missingFiles.joined(separator: ", "))"
                } else {
                    showToast("Opened session \(url.lastPathComponent)")
                }
            }
        } catch {
            errorMessage = "Could not open session: \(error.localizedDescription)"
        }
    }

    private func recordRecentSession(_ url: URL) {
        var list = recentSessionPaths.filter { $0 != url.path }
        list.insert(url.path, at: 0)
        if list.count > 8 { list = Array(list.prefix(8)) }
        recentSessionPaths = list
        UserDefaults.standard.set(list, forKey: "parity.recentSessions")
    }

    private func loadDemoBuffersOnly() async {
        cancelCameraAnimation()
        stopPlayback()
        captureManager.stopAll()
        let bundle = await Task.detached(priority: .userInitiated) {
            DemoPairGenerator.generate(width: 960, height: 680, frameCount: 72, fps: 120)
        }.value
        timeline = MotionTimeline(
            framesA: bundle.referenceFrames,
            framesB: bundle.buildFrames,
            fps: bundle.fps,
            frameOffsetB: 0,
            currentFrame: bundle.referenceFrames.count - 1
        )
        showMotionBar = true
        let finalA = bundle.referenceFrames.last!.buffer
        let finalB = bundle.buildFrames.last!.buffer
        sourceA = SourceDescriptor(slot: .reference, kind: .demo(name: "Deploy Card Prototype"), displayName: "Deploy Card · Proto", subtitle: "Critically damped 120Hz spring · 960×680", pixelSize: finalA.size)
        sourceB = SourceDescriptor(slot: .build, kind: .demo(name: "Deploy Card Build"), displayName: "Deploy Card · Live Build", subtitle: "Underdamped +6f (50ms) lag · 960×680", pixelSize: finalB.size)
        setStaticBuffer(finalA, for: .reference, reanalyze: false)
        setStaticBuffer(finalB, for: .build, reanalyze: false)
        scheduleTimelineCurveUpdate()
    }

    private func restoreSource(_ desc: SourceDescriptor, embeddedPNG: Data?, slot: SourceSlot) async -> String? {
        if let png = embeddedPNG,
           let src = CGImageSourceCreateWithData(png as CFData, nil),
           let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
           let buf = PixelBuffer.from(cgImage: cg) {
            var restoredDesc = desc
            // Convert saved liveWindow snapshots to static frozenCapture so no phantom 120Hz LIVE badge spins on restore.
            if case .liveWindow(_, let appName, let title) = desc.kind {
                restoredDesc.kind = .frozenCapture(appName: appName, title: title)
            }
            assignDescriptor(restoredDesc, for: slot)
            setStaticBuffer(buf, for: slot, reanalyze: false)
            return nil
        }

        switch desc.kind {
        case .empty:
            clearSlot(slot)
            return nil
        case .imageFile(let path), .htmlFile(let path, _), .videoFile(let path):
            if FileManager.default.fileExists(atPath: path) {
                await loadFile(url: URL(fileURLWithPath: path), for: slot, silent: true)
                return nil
            } else {
                clearSlot(slot)
                return URL(fileURLWithPath: path).lastPathComponent
            }
        case .webURL(let url, let preset):
            await loadWebURL(url, for: slot, preset: preset)
            return nil
        case .figmaFrame(_, _, let scale, let url):
            await loadFigmaFrame(urlString: url, scale: scale, for: slot)
            return nil
        default:
            clearSlot(slot)
            return nil
        }
    }

    // MARK: - Internal helpers

    private func assignDescriptor(_ desc: SourceDescriptor, for slot: SourceSlot) {
        if slot == .reference { sourceA = desc } else { sourceB = desc }
    }

    private func setStaticBuffer(_ buffer: PixelBuffer, for slot: SourceSlot, reanalyze: Bool = true, invalidateThumbs: Bool = true) {
        if slot == .reference { bufferA = buffer } else { bufferB = buffer }
        if invalidateThumbs {
            bufferRevision &+= 1
            cropThumbCache.removeAll()
        }
        renderer.upload(pixelBuffer: buffer, to: slot)
        syncRendererUniforms()
        if reanalyze { scheduleDiffAnalysis() }
    }

    func alignedCropCGImage(for rect: NormalizedRect, slot: SourceSlot) -> CGImage? {
        guard let refSize = bufferA?.size, !refSize.isEmpty else { return nil }
        let key = CropThumbKey(
            revision: bufferRevision,
            slot: slot,
            rect: rect,
            offsetX: Int(transform.buildOffsetPixels.x.rounded()),
            offsetY: Int(transform.buildOffsetPixels.y.rounded()),
            scaleMilli: Int((transform.buildScale * 1000.0).rounded()),
            trimA: transform.trimA,
            trimB: transform.trimB
        )
        if let cached = cropThumbCache[key] {
            return cached
        }
        let source = (slot == .reference) ? bufferA : bufferB
        guard let cg = source?
            .extractAlignedRegion(rect: rect, slot: slot, referenceSize: refSize, transform: transform)?
            .makeCGImage() else {
            return nil
        }
        if cropThumbCache.count > 64 {
            cropThumbCache.removeAll()
        }
        cropThumbCache[key] = cg
        return cg
    }

    func scheduleDiffAnalysis(overrideBuildOffset: SIMD2<Double>? = nil, debounced: Bool = false) {
        analysisTask?.cancel()
        guard let a = bufferA, let b = bufferB else {
            globalSummary = .empty
            isAnalyzing = false
            return
        }
        let threshold = diffThreshold
        var currentTransform = transform
        if let overrideBuildOffset {
            currentTransform.buildOffsetPixels = overrideBuildOffset
        }
        let currentAnnotations = annotations
        let ignores = ignoreRegions
        let ignoreAA = ignoreAntialiasing
        let use2000 = useCIEDE2000
        let activeTokenMap = tokenMap

        isAnalyzing = true
        analysisTask = Task.detached(priority: .userInitiated) {
            if debounced {
                try? await Task.sleep(for: .milliseconds(75))
                if Task.isCancelled { return }
            }
            if Task.isCancelled { return }

            let summary = DiffAnalyzer.analyze(
                reference: a,
                build: b,
                thresholdDeltaE: threshold,
                transform: currentTransform,
                ignoreRegions: ignores,
                ignoreAntialiasing: ignoreAA,
                useCIEDE2000: use2000
            )
            if Task.isCancelled { return }

            var updatedMetrics: [UUID: RegionDiffMetrics] = [:]
            updatedMetrics.reserveCapacity(currentAnnotations.count)
            for item in currentAnnotations {
                if Task.isCancelled { return }
                var m = DiffAnalyzer.analyzeRegion(
                    reference: a,
                    build: b,
                    rect: item.rect,
                    thresholdDeltaE: threshold,
                    transform: currentTransform,
                    ignoreRegions: ignores,
                    ignoreAntialiasing: ignoreAA,
                    useCIEDE2000: use2000,
                    tokenMap: activeTokenMap
                )
                // Preserve previously computed Vision OCR summary across threshold tweaks
                m.ocrDiffSummary = item.metrics?.ocrDiffSummary
                updatedMetrics[item.id] = m
            }
            if Task.isCancelled { return }
            let metricsSnapshot = updatedMetrics

            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.globalSummary = summary
                for idx in self.annotations.indices {
                    if let m = metricsSnapshot[self.annotations[idx].id] {
                        self.annotations[idx].metrics = m
                    }
                }
                self.isAnalyzing = false
            }
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
