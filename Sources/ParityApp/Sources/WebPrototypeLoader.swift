import AppKit
import Foundation
import ParityCore
import WebKit

/// Renders local HTML prototypes or localhost/HTTPS URLs at an exact DevicePreset
/// viewport size and Retina scale using an ephemeral offscreen WKWebView
/// (zero background WebContent memory leak, supports self-signed localhost HTTPS,
/// prefers-color-scheme emulation, true matchMedia reduced-motion, font settlement, and full-page capture).
@MainActor
final class WebPrototypeLoader: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var pendingContinuation: CheckedContinuation<Void, Error>?
    private var timeoutTask: Task<Void, Never>?

    func cancel() {
        cancelPendingNavigation(with: CancellationError())
        teardownWebView()
    }

    func snapshot(
        url: URL,
        isLocalFile: Bool,
        preset: DevicePreset,
        customLogicalWidth: Int? = nil,
        customLogicalHeight: Int? = nil,
        customScale: Double? = nil,
        emulateReducedMotion: Bool = false,
        darkModeAppearance: Bool? = nil,
        fullPage: Bool = false
    ) async throws -> PixelBuffer {
        cancel()

        let logicalW = (preset == .custom ? customLogicalWidth : nil) ?? preset.logicalWidth
        let logicalH = (preset == .custom ? customLogicalHeight : nil) ?? preset.logicalHeight
        let targetScale = (preset == .custom ? customScale : nil) ?? preset.scaleFactor
        let clampedW = max(200, min(4096, logicalW))
        let clampedH = max(200, min(4096, logicalH))
        let clampedScale = max(1.0, min(3.0, targetScale))

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()

        if emulateReducedMotion {
            let scriptSource = """
            (function() {
                const origMatchMedia = window.matchMedia;
                window.matchMedia = function(query) {
                    if (typeof query === 'string' && query.includes('prefers-reduced-motion')) {
                        const reduced = query.includes('reduce');
                        return {
                            matches: reduced,
                            media: query,
                            onchange: null,
                            addListener: function(){},
                            removeListener: function(){},
                            addEventListener: function(){},
                            removeEventListener: function(){},
                            dispatchEvent: function(){ return false; }
                        };
                    }
                    return origMatchMedia ? origMatchMedia.call(window, query) : { matches: false, media: query };
                };
                document.addEventListener('DOMContentLoaded', function() {
                    const style = document.createElement('style');
                    style.textContent = '*, *::before, *::after { animation-duration: 0.001ms !important; animation-iteration-count: 1 !important; transition-duration: 0.001ms !important; scroll-behavior: auto !important; }';
                    (document.head || document.documentElement).appendChild(style);
                });
            })();
            """
            let userScript = WKUserScript(source: scriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            config.userContentController.addUserScript(userScript)
        }

        let frame = CGRect(x: 0, y: 0, width: clampedW, height: clampedH)
        let wv = WKWebView(frame: frame, configuration: config)
        wv.navigationDelegate = self

        if let darkModeAppearance {
            wv.appearance = NSAppearance(named: darkModeAppearance ? .darkAqua : .aqua)
        }
        if preset == .iphonePro || preset == .iphoneCompact {
            wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        }

        self.webView = wv
        defer { teardownWebView() }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.pendingContinuation = continuation
            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                self?.cancelPendingNavigation(with: WebLoadError.timedOut(url.absoluteString))
            }
            if isLocalFile {
                // Allow parent directory access so sibling ../assets or ../tokens.css resolve cleanly.
                let accessRoot = url.deletingLastPathComponent().deletingLastPathComponent()
                wv.loadFileURL(url, allowingReadAccessTo: accessRoot)
            } else {
                wv.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
            }
        }
        timeoutTask?.cancel()
        timeoutTask = nil

        // True Promise await for web fonts + 2x rAF (raced with a 180ms fallback because offscreen unattached WKWebViews throttle rAF).
        _ = try? await wv.callAsyncJavaScript(
            """
            if (document.fonts && document.fonts.ready) {
                await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 900))]);
            }
            await Promise.race([
                new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))),
                new Promise(r => setTimeout(r, 180))
            ]);
            return true;
            """,
            arguments: [:],
            in: nil,
            contentWorld: .page
        )

        var captureSize = frame.size
        if fullPage {
            if let scrollH = try? await wv.evaluateJavaScript("Math.max(document.documentElement.scrollHeight || 0, document.body ? document.body.scrollHeight : 0)") as? Double,
               scrollH.isFinite, scrollH > Double(frame.height) {
                let cappedH = min(scrollH, 6400.0)
                captureSize = CGSize(width: frame.width, height: cappedH)
                wv.frame = CGRect(origin: .zero, size: captureSize)
                try? await Task.sleep(for: .milliseconds(90))
            }
        }

        let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
        let targetPixelW = Double(clampedW) * clampedScale
        let snapConfig = WKSnapshotConfiguration()
        snapConfig.rect = CGRect(origin: .zero, size: captureSize)
        snapConfig.snapshotWidth = NSNumber(value: targetPixelW / Double(backingScale))
        snapConfig.afterScreenUpdates = true

        let cg: CGImage = try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            let snapTimeout = Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled, !resumed else { return }
                resumed = true
                continuation.resume(throwing: WebLoadError.timedOut(url.absoluteString))
            }
            wv.takeSnapshot(with: snapConfig) { image, error in
                snapTimeout.cancel()
                guard !resumed else { return }
                resumed = true
                if let error {
                    continuation.resume(throwing: error)
                } else if let image {
                    // Prefer highest-resolution bitmap representation directly (avoids backing-scale ambiguity & NSImage Sendable warnings).
                    let extracted: CGImage?
                    if let bestRep = image.representations.compactMap({ $0 as? NSBitmapImageRep }).max(by: { $0.pixelsWide < $1.pixelsWide }) {
                        extracted = bestRep.cgImage
                    } else {
                        extracted = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    }
                    if let extracted {
                        continuation.resume(returning: extracted)
                    } else {
                        continuation.resume(throwing: WebLoadError.snapshotFailed)
                    }
                } else {
                    continuation.resume(throwing: WebLoadError.snapshotFailed)
                }
            }
        }

        guard let buffer = PixelBuffer.from(cgImage: cg) else {
            throw WebLoadError.snapshotFailed
        }
        return buffer
    }

    private func teardownWebView() {
        timeoutTask?.cancel()
        timeoutTask = nil
        if let wv = webView {
            wv.navigationDelegate = nil
            wv.stopLoading()
            webView = nil
        }
    }

    private func cancelPendingNavigation(with error: Error) {
        timeoutTask?.cancel()
        timeoutTask = nil
        if let pending = pendingContinuation {
            pendingContinuation = nil
            webView?.stopLoading()
            pending.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        timeoutTask?.cancel()
        timeoutTask = nil
        pendingContinuation?.resume()
        pendingContinuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        cancelPendingNavigation(with: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        cancelPendingNavigation(with: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        cancelPendingNavigation(with: WebLoadError.processTerminated)
    }

    /// Trust self-signed TLS certificates strictly for local dev servers (localhost / 127.0.0.1 / ::1).
    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host.lowercased()
        let isLocalhost = host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local")
        if isLocalhost,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    enum WebLoadError: LocalizedError {
        case snapshotFailed
        case timedOut(String)
        case processTerminated

        var errorDescription: String? {
            switch self {
            case .snapshotFailed: "Failed to rasterize web prototype snapshot."
            case .timedOut(let url): "Timed out loading \(url)."
            case .processTerminated: "WebKit renderer process terminated unexpectedly."
            }
        }
    }
}
