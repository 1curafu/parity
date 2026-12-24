import AppKit
import Foundation
import ParityCore
@preconcurrency import WebKit

enum CLICaptureError: LocalizedError {
    case simulatorFailed(String)
    case webCaptureFailed(String)

    var errorDescription: String? {
        switch self {
        case .simulatorFailed(let msg): msg
        case .webCaptureFailed(let msg): msg
        }
    }
}

enum CLISourceLoader {
    /// Captures a clean bezel-free screenshot from an iOS Simulator via `xcrun simctl io <device> screenshot`.
    static func captureSimulator(device: String = "booted", saveTo destinationPath: String? = nil) throws -> (buffer: PixelBuffer, path: String) {
        let outURL: URL
        let shouldRemoveTemp: Bool
        if let destinationPath, !destinationPath.isEmpty {
            outURL = URL(fileURLWithPath: destinationPath)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            shouldRemoveTemp = false
        } else {
            outURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("parity-sim-\(UUID().uuidString).png")
            shouldRemoveTemp = true
        }
        defer {
            if shouldRemoveTemp { try? FileManager.default.removeItem(at: outURL) }
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "io", device, "screenshot", "--type=png", outURL.path]
        let stderrPipe = Pipe()
        proc.standardError = stderrPipe
        proc.standardOutput = Pipe()
        try proc.run()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0 else {
            let errText = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown simctl error"
            throw CLICaptureError.simulatorFailed("iOS Simulator capture failed (\(device)): \(errText)")
        }
        guard let buf = PixelBuffer.loadImageFile(at: outURL) else {
            throw CLICaptureError.simulatorFailed("Captured simulator screenshot could not be decoded as PNG.")
        }
        return (buf, outURL.path)
    }

    /// Captures an `http://`, `https://`, or local `.html` URL offscreen via WebKit (`callAsyncJavaScript` awaits fonts + rAF).
    @MainActor
    static func captureWebURL(
        _ urlString: String,
        logicalWidth: Int = 1440,
        logicalHeight: Int = 900,
        scale: Double = 2.0
    ) throws -> PixelBuffer {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" || scheme == "file" else {
            throw CLICaptureError.webCaptureFailed("Invalid URL '\(urlString)'.")
        }

        _ = NSApplication.shared
        let w = max(200, min(4096, logicalWidth))
        let h = max(200, min(4096, logicalHeight))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: w, height: h), configuration: config)
        webView.setValue(false, forKey: "drawsBackground")

        final class NavHelper: NSObject, WKNavigationDelegate {
            var finished = false
            var navError: Error?
            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
            func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { navError = error; finished = true }
            func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { navError = error; finished = true }
            func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
                let host = challenge.protectionSpace.host.lowercased()
                if (host == "localhost" || host == "127.0.0.1" || host == "::1"),
                   let trust = challenge.protectionSpace.serverTrust {
                    completionHandler(.useCredential, URLCredential(trust: trust))
                } else {
                    completionHandler(.performDefaultHandling, nil)
                }
            }
        }

        let helper = NavHelper()
        webView.navigationDelegate = helper
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
        }

        let deadline = Date().addingTimeInterval(20.0)
        while !helper.finished && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        if let err = helper.navError {
            throw CLICaptureError.webCaptureFailed("Failed to load '\(urlString)': \(err.localizedDescription)")
        }
        guard helper.finished else {
            throw CLICaptureError.webCaptureFailed("Timed out loading '\(urlString)' after 20s.")
        }

        // Wait for document.fonts.ready + 2x rAF (raced with 180ms fallback for offscreen WKWebView).
        var jsDone = false
        webView.callAsyncJavaScript(
            "if (document.fonts && document.fonts.ready) { await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 900))]); } await Promise.race([new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))), new Promise(r => setTimeout(r, 180))]); return true;",
            arguments: [:],
            in: nil,
            in: .page
        ) { _ in
            jsDone = true
        }
        let jsDeadline = Date().addingTimeInterval(4.0)
        while !jsDone && Date() < jsDeadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }

        let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
        let targetPixelW = Double(w) * max(1.0, min(4.0, scale))
        let snapConfig = WKSnapshotConfiguration()
        snapConfig.rect = CGRect(x: 0, y: 0, width: w, height: h)
        snapConfig.snapshotWidth = NSNumber(value: targetPixelW / Double(backingScale))
        snapConfig.afterScreenUpdates = true

        var capturedImage: NSImage?
        var snapErr: Error?
        var snapDone = false
        webView.takeSnapshot(with: snapConfig) { img, err in
            capturedImage = img
            snapErr = err
            snapDone = true
        }
        let snapDeadline = Date().addingTimeInterval(10.0)
        while !snapDone && Date() < snapDeadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }

        webView.stopLoading()
        webView.navigationDelegate = nil

        if let snapErr {
            throw CLICaptureError.webCaptureFailed("Snapshot failed for '\(urlString)': \(snapErr.localizedDescription)")
        }
        guard let nsImg = capturedImage else {
            throw CLICaptureError.webCaptureFailed("Could not decode WebView snapshot for '\(urlString)'.")
        }
        let extractedCG: CGImage?
        if let bestRep = nsImg.representations.compactMap({ $0 as? NSBitmapImageRep }).max(by: { $0.pixelsWide < $1.pixelsWide }) {
            extractedCG = bestRep.cgImage
        } else {
            extractedCG = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        guard let cg = extractedCG, let buf = PixelBuffer.from(cgImage: cg) else {
            throw CLICaptureError.webCaptureFailed("Could not decode WebView snapshot for '\(urlString)'.")
        }
        return buf
    }

    static func loadSource(
        _ spec: String,
        slot: SourceSlot,
        viewportWidth: Int = 1440,
        viewportHeight: Int = 900,
        scale: Double = 2.0
    ) throws -> (buffer: PixelBuffer, descriptor: SourceDescriptor) {
        let lower = spec.lowercased()
        if lower == "simulator" || lower.hasPrefix("simulator://") {
            let device = lower == "simulator"
                ? "booted"
                : String(spec.dropFirst("simulator://".count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let target = device.isEmpty ? "booted" : device
            let cap = try captureSimulator(device: target)
            let desc = SourceDescriptor(
                slot: slot,
                kind: .frozenCapture(appName: "iOS Simulator", title: target),
                displayName: "Simulator (\(target))",
                pixelSize: cap.buffer.size
            )
            return (cap.buffer, desc)
        }
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            let buf = try MainActor.assumeIsolated {
                try captureWebURL(spec, logicalWidth: viewportWidth, logicalHeight: viewportHeight, scale: scale)
            }
            let host = URL(string: spec)?.host ?? spec
            let desc = SourceDescriptor(
                slot: slot,
                kind: .webURL(url: spec, preset: .custom),
                displayName: host,
                pixelSize: buf.size
            )
            return (buf, desc)
        }
        let url = URL(fileURLWithPath: spec)
        let ext = url.pathExtension.lowercased()
        if ext == "html" || ext == "htm" {
            let buf = try MainActor.assumeIsolated {
                try captureWebURL(url.absoluteString, logicalWidth: viewportWidth, logicalHeight: viewportHeight, scale: scale)
            }
            let desc = SourceDescriptor(
                slot: slot,
                kind: .htmlFile(path: spec, preset: .custom),
                displayName: url.lastPathComponent,
                pixelSize: buf.size
            )
            return (buf, desc)
        }
        guard let loaded = PixelBuffer.loadImageFile(at: url) else {
            throw CLICaptureError.webCaptureFailed("Could not load image at '\(spec)'.")
        }
        let desc = SourceDescriptor(
            slot: slot,
            kind: .imageFile(path: spec),
            displayName: url.lastPathComponent,
            pixelSize: loaded.size
        )
        return (loaded, desc)
    }
}
