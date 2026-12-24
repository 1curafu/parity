import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import os
import ParityCore
import ScreenCaptureKit

struct SendablePixelBufferBox: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
}

private final class SendableShareableContentBox: @unchecked Sendable {
    let content: SCShareableContent
    init(_ content: SCShareableContent) { self.content = content }
}

struct CapturableWindowInfo: Identifiable, Hashable, Sendable {
    let id: CGWindowID
    let processID: pid_t
    let appName: String
    let bundleIdentifier: String
    let title: String
    let size: PixelSize
    let isDeveloperPriority: Bool
    let suggestedTrim: WindowTrimPreset

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : "\(appName) — \(trimmed)"
    }
}

/// Manages ScreenCaptureKit window discovery and high-refresh live capture streams
/// with shadow-free single-window capture, exact sRGB color space, per-screen Retina DPI,
/// live window-resize/rotation reconfiguration, and race-free stream shutdown.
@MainActor
final class ScreenCaptureManager {
    private var activeStreams: [SourceSlot: LiveWindowStream] = [:]
    private var cachedWindows: [CGWindowID: SCWindow] = [:]

    static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private nonisolated static func fetchShareableContent() async throws -> SendableShareableContentBox {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        return SendableShareableContentBox(content)
    }

    func refreshWindows() async throws -> [CapturableWindowInfo] {
        let content = try await Self.fetchShareableContent().content
        let ownPID = ProcessInfo.processInfo.processIdentifier

        var lookup: [CGWindowID: SCWindow] = [:]
        var results: [CapturableWindowInfo] = []

        for window in content.windows {
            guard let app = window.owningApplication else { continue }
            if app.processID == ownPID { continue }
            guard window.frame.width >= 160, window.frame.height >= 120 else { continue }
            guard window.windowLayer == 0 else { continue }

            let appName = app.applicationName.isEmpty ? "Unknown App" : app.applicationName
            let bundleID = app.bundleIdentifier
            let title = window.title ?? ""
            let lowerBundle = bundleID.lowercased()
            let lowerApp = appName.lowercased()

            let isSimulator = lowerBundle.contains("iphonesimulator") || lowerApp == "simulator"
            let isAndroidEmu = lowerApp.contains("qemu") || lowerApp.contains("emulator") || lowerApp.contains("android")
            let isBrowser = lowerBundle.contains("safari") || lowerBundle.contains("chrome")
                || lowerBundle.contains("arc") || lowerBundle.contains("firefox") || lowerBundle.contains("brave")
            let isDevTool = isSimulator || isAndroidEmu || isBrowser
                || lowerApp.contains("blender") || lowerApp.contains("figma")
                || lowerApp.contains("xcode") || lowerApp.contains("zed") || lowerApp.contains("cursor")

            let suggestedTrim: WindowTrimPreset
            if isSimulator {
                suggestedTrim = .iosSimulatorBezel
            } else if isBrowser {
                suggestedTrim = .browserToolbar
            } else {
                suggestedTrim = .macTitlebar
            }

            lookup[window.windowID] = window
            results.append(CapturableWindowInfo(
                id: window.windowID,
                processID: app.processID,
                appName: appName,
                bundleIdentifier: bundleID,
                title: title,
                size: PixelSize(width: Int(window.frame.width), height: Int(window.frame.height)),
                isDeveloperPriority: isDevTool,
                suggestedTrim: suggestedTrim
            ))
        }

        cachedWindows = lookup
        return results.sorted { lhs, rhs in
            if lhs.isDeveloperPriority != rhs.isDeveloperPriority {
                return lhs.isDeveloperPriority && !rhs.isDeveloperPriority
            }
            if lhs.appName != rhs.appName {
                return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private nonisolated static func captureSingleThumbnail(windowBox: SendableWindowBox) async -> (CGWindowID, CGImage)? {
        let w = windowBox.window
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let cfg = SCStreamConfiguration()
        let aspect = max(0.3, min(3.0, w.frame.width / max(1, w.frame.height)))
        cfg.width = aspect >= 1.0 ? 220 : max(80, Int((140.0 * aspect).rounded()))
        cfg.height = aspect >= 1.0 ? max(80, Int((220.0 / aspect).rounded())) : 140
        cfg.ignoreShadowsSingleWindow = true
        cfg.showsCursor = false
        cfg.colorSpaceName = CGColorSpace.sRGB
        if let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) {
            return (w.windowID, cg)
        }
        return nil
    }

    /// Captures crisp live preview thumbnails for the Window Picker sheet so users never pick Chrome/Simulator windows blindly.
    func captureThumbnails(for windows: [CapturableWindowInfo], limit: Int = 14) async -> [CGWindowID: CGImage] {
        var boxes: [SendableWindowBox] = []
        for info in windows.prefix(limit) {
            if let scWin = cachedWindows[info.id] {
                boxes.append(SendableWindowBox(scWin))
            }
        }
        guard !boxes.isEmpty else { return [:] }
        return await withTaskGroup(of: (CGWindowID, CGImage)?.self, returning: [CGWindowID: CGImage].self) { group in
            for box in boxes {
                group.addTask {
                    await Self.captureSingleThumbnail(windowBox: box)
                }
            }
            var map: [CGWindowID: CGImage] = [:]
            for await item in group {
                if let (id, img) = item {
                    map[id] = img
                }
            }
            return map
        }
    }

    /// Captures a clean, bezel-free PNG straight from the currently booted Xcode iOS Simulator via `xcrun simctl`.
    nonisolated static func captureBootedSimulator() async throws -> PixelBuffer {
        try await Task.detached(priority: .userInitiated) {
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("parity-sim-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tmpURL) }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            proc.arguments = ["simctl", "io", "booted", "screenshot", "--type=png", tmpURL.path]
            let errPipe = Pipe()
            proc.standardError = errPipe
            proc.standardOutput = Pipe()
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "No booted iOS Simulator found."
                throw CaptureError.simulatorFailed(errStr)
            }
            guard let buf = PixelBuffer.loadImageFile(at: tmpURL) else {
                throw CaptureError.simulatorFailed("Could not decode iOS Simulator screenshot.")
            }
            return buf
        }.value
    }

    func startCapture(
        windowID: CGWindowID,
        slot: SourceSlot,
        onFrame: @escaping @MainActor (SourceSlot, CVPixelBuffer) -> Void,
        onStopped: @escaping @MainActor (SourceSlot) -> Void
    ) async throws -> CapturableWindowInfo {
        stopCapture(slot: slot)

        if cachedWindows[windowID] == nil {
            _ = try await refreshWindows()
        }
        guard let scWindow = cachedWindows[windowID] else {
            throw CaptureError.windowUnavailable
        }

        let stream = LiveWindowStream(
            window: scWindow,
            targetSlot: slot,
            onFrame: onFrame,
            onStopped: { [weak self] stoppedSlot, stoppedID in
                if self?.activeStreams[stoppedSlot]?.streamID == stoppedID {
                    self?.activeStreams.removeValue(forKey: stoppedSlot)
                }
                onStopped(stoppedSlot)
            }
        )
        try await stream.start()
        activeStreams[slot] = stream

        let appName = scWindow.owningApplication?.applicationName ?? "Window"
        let bundleID = scWindow.owningApplication?.bundleIdentifier ?? ""
        let lowerBundle = bundleID.lowercased()
        let lowerApp = appName.lowercased()
        let suggestedTrim: WindowTrimPreset
        if lowerBundle.contains("iphonesimulator") || lowerApp == "simulator" {
            suggestedTrim = .iosSimulatorBezel
        } else if lowerBundle.contains("safari") || lowerBundle.contains("chrome") || lowerBundle.contains("arc") || lowerBundle.contains("firefox") || lowerBundle.contains("brave") {
            suggestedTrim = .browserToolbar
        } else {
            suggestedTrim = .macTitlebar
        }

        return CapturableWindowInfo(
            id: scWindow.windowID,
            processID: scWindow.owningApplication?.processID ?? 0,
            appName: appName,
            bundleIdentifier: bundleID,
            title: scWindow.title ?? "",
            size: PixelSize(width: Int(scWindow.frame.width), height: Int(scWindow.frame.height)),
            isDeveloperPriority: true,
            suggestedTrim: suggestedTrim
        )
    }

    func swapSlots() {
        let streamA = activeStreams[.reference]
        let streamB = activeStreams[.build]
        activeStreams.removeAll()
        if let streamA {
            streamA.targetSlot = .build
            activeStreams[.build] = streamA
        }
        if let streamB {
            streamB.targetSlot = .reference
            activeStreams[.reference] = streamB
        }
    }

    func stopCapture(slot: SourceSlot) {
        if let existing = activeStreams.removeValue(forKey: slot) {
            existing.markStopped()
            Task {
                await existing.stop()
            }
        }
    }

    func stopAll() {
        for slot in Array(activeStreams.keys) {
            stopCapture(slot: slot)
        }
    }

    nonisolated static func convertToPixelBuffer(_ cvBuffer: CVPixelBuffer) -> PixelBuffer? {
        CVPixelBufferLockBaseAddress(cvBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(cvBuffer, .readOnly) }

        let width = CVPixelBufferGetWidth(cvBuffer)
        let height = CVPixelBufferGetHeight(cvBuffer)
        let srcBytesPerRow = CVPixelBufferGetBytesPerRow(cvBuffer)
        guard width > 0, height > 0, let baseAddress = CVPixelBufferGetBaseAddress(cvBuffer) else {
            return nil
        }

        let src = baseAddress.assumingMemoryBound(to: UInt8.self)
        var rgba = [UInt8](repeating: 0, count: width * height * 4)

        rgba.withUnsafeMutableBufferPointer { dstBuf in
            guard let dst = dstBuf.baseAddress else { return }
            for y in 0..<height {
                let srcRow = src.advanced(by: y * srcBytesPerRow)
                let dstRow = dst.advanced(by: y * width * 4)
                for x in 0..<width {
                    let i = x * 4
                    dstRow[i] = srcRow[i + 2]
                    dstRow[i + 1] = srcRow[i + 1]
                    dstRow[i + 2] = srcRow[i]
                    dstRow[i + 3] = srcRow[i + 3]
                }
            }
        }

        PixelBuffer.unpremultiplyInPlace(&rgba)
        return PixelBuffer(width: width, height: height, bytes: rgba)
    }

    enum CaptureError: LocalizedError {
        case windowUnavailable
        case simulatorFailed(String)

        var errorDescription: String? {
            switch self {
            case .windowUnavailable:
                return "Selected window is no longer available. Refresh the window list and try again."
            case .simulatorFailed(let msg):
                return "iOS Simulator capture failed: \(msg)"
            }
        }
    }
}

private final class SendableWindowBox: @unchecked Sendable {
    let window: SCWindow
    init(_ window: SCWindow) { self.window = window }
}

private final class LiveWindowStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let streamID = UUID()
    private let window: SCWindow
    private let queue = DispatchQueue(label: "app.parity.screencapture", qos: .userInteractive)
    private let onFrame: @MainActor (SourceSlot, CVPixelBuffer) -> Void
    private let onStopped: @MainActor (SourceSlot, UUID) -> Void

    private final class SendableStreamBox: @unchecked Sendable {
        let stream: SCStream
        init(_ stream: SCStream) { self.stream = stream }
    }

    private struct StreamState: Sendable {
        var streamBox: SendableStreamBox?
        var isStopped: Bool = false
        var configuredWidth: Int = 0
        var configuredHeight: Int = 0
        var isReconfiguring: Bool = false
        var frameInFlight: Bool = false
    }
    private let stateLock = OSAllocatedUnfairLock(initialState: StreamState())

    @MainActor var targetSlot: SourceSlot

    @MainActor
    init(
        window: SCWindow,
        targetSlot: SourceSlot,
        onFrame: @escaping @MainActor (SourceSlot, CVPixelBuffer) -> Void,
        onStopped: @escaping @MainActor (SourceSlot, UUID) -> Void
    ) {
        self.window = window
        self.targetSlot = targetSlot
        self.onFrame = onFrame
        self.onStopped = onStopped
        super.init()
    }

    func markStopped() {
        stateLock.withLock { $0.isStopped = true }
    }

    func start() async throws {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = max(1.0, CGFloat(filter.pointPixelScale))
        let width = max(1, Int((window.frame.width * scale).rounded()))
        let height = max(1, Int((window.frame.height * scale).rounded()))
        let config = Self.makeConfig(width: width, height: height)

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()

        let box = SendableStreamBox(stream)
        let alreadyCancelled = stateLock.withLock { state -> Bool in
            if state.isStopped { return true }
            state.streamBox = box
            state.configuredWidth = width
            state.configuredHeight = height
            return false
        }
        if alreadyCancelled {
            try? await stream.stopCapture()
        }
    }

    private static func makeConfig(width: Int, height: Int) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.capturesAudio = false
        config.queueDepth = 4
        config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
        return config
    }

    func stop() async {
        let existing = stateLock.withLock { state -> SendableStreamBox? in
            state.isStopped = true
            let s = state.streamBox
            state.streamBox = nil
            return s
        }
        guard let existing else { return }
        try? await existing.stream.stopCapture()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let shouldNotify = stateLock.withLock { state -> Bool in
            if state.isStopped { return false }
            state.isStopped = true
            state.streamBox = nil
            return true
        }
        guard shouldNotify else { return }
        let stoppedCallback = onStopped
        let id = streamID
        Task { @MainActor [weak self] in
            guard let self else { return }
            stoppedCallback(self.targetSlot, id)
        }
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen, sampleBuffer.isValid else { return }
        let isStopped = stateLock.withLock { $0.isStopped }
        guard !isStopped else { return }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let first = attachments.first {
            if let statusRaw = first[.status] as? Int,
               let status = SCFrameStatus(rawValue: statusRaw),
               status != .complete {
                return
            }

            // Live window resize / iOS Simulator rotation detection -> auto-reconfigure stream resolution.
            if let rectDict = first[.contentRect] as? NSDictionary,
               let contentRect = CGRect(dictionaryRepresentation: rectDict as CFDictionary) {
                let scaleFactor = (first[.scaleFactor] as? CGFloat) ?? 2.0
                let targetW = max(1, Int((contentRect.width * scaleFactor).rounded()))
                let targetH = max(1, Int((contentRect.height * scaleFactor).rounded()))
                let shouldReconfig = stateLock.withLock { state -> SendableStreamBox? in
                    guard !state.isStopped, !state.isReconfiguring,
                          let active = state.streamBox,
                          abs(targetW - state.configuredWidth) >= 2 || abs(targetH - state.configuredHeight) >= 2 else {
                        return nil
                    }
                    state.isReconfiguring = true
                    state.configuredWidth = targetW
                    state.configuredHeight = targetH
                    return active
                }
                if let active = shouldReconfig {
                    let updated = Self.makeConfig(width: targetW, height: targetH)
                    Task { [weak self] in
                        try? await active.stream.updateConfiguration(updated)
                        self?.stateLock.withLock { $0.isReconfiguring = false }
                    }
                }
            }
        }

        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // Drop-oldest backpressure: never pile up queued CVPixelBuffers on MainActor if UI lags at 120Hz.
        let acquired = stateLock.withLock { state -> Bool in
            if state.isStopped || state.frameInFlight { return false }
            state.frameInFlight = true
            return true
        }
        guard acquired else { return }

        let box = SendablePixelBufferBox(pixelBuffer: imageBuffer)
        let callback = onFrame
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.stateLock.withLock { $0.frameInFlight = false } }
            guard !self.stateLock.withLock({ $0.isStopped }) else { return }
            callback(self.targetSlot, box.pixelBuffer)
        }
    }
}
