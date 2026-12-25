import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import ParityCore
import QuartzCore
import SwiftUI

/// Automated E2E verification & Retina screenshot suite invoked only with `--qa-verify <dir>`.
/// Verifies BOTH Dark Mode and Light Mode, real Metal rendering, WKWebView HTML snapshots,
/// PNG/MP4 media loading, auto motion alignment, and AI diff bundle export.
@MainActor
enum AppVerificationRunner {
    static func runIfRequested(viewModel: ParityViewModel) {
        let args = CommandLine.arguments
        guard let flagIdx = args.firstIndex(of: "--qa-verify"), flagIdx + 1 < args.count else {
            return
        }
        let outDir = URL(fileURLWithPath: args[flagIdx + 1], isDirectory: true)
        Task { @MainActor in
            do {
                try await executeSuite(viewModel: viewModel, outputDir: outDir)
                print("QA_VERIFY_PASS")
                NSApp.terminate(nil)
            } catch {
                fputs("QA_VERIFY_FAIL: \(error)\n", stderr)
                exit(1)
            }
        }
    }

    private static func executeSuite(viewModel: ParityViewModel, outputDir: URL) async throws {
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        try await Task.sleep(for: .milliseconds(500))
        guard let window = NSApp.windows.first else {
            throw QAError.noWindow
        }
        window.setContentSize(NSSize(width: 1360, height: 840))
        window.layoutIfNeeded()

        // 0. Launch Curtain Screen (Dark & Light)
        viewModel.showLaunchScreen = true
        viewModel.launchBarsAligned = true
        viewModel.launchProgress = 0.72
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("00-launch-dark.png"))
        print("✓ Captured 00-launch-dark.png")

        viewModel.appearance = .light
        viewModel.resolvedIsLightMode = true
        window.appearance = NSAppearance(named: .aqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("00-launch-light.png"))
        print("✓ Captured 00-launch-light.png")

        viewModel.showLaunchScreen = false
        try await Task.sleep(for: .milliseconds(260))

        // 1. Dark Mode Welcome (Engineer & Visual)
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("01-welcome-dark.png"))
        viewModel.setWorkspaceMode(.visual, persist: false)
        try await Task.sleep(for: .milliseconds(180))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("01b-welcome-visual-dark.png"))
        viewModel.setWorkspaceMode(.engineer, persist: false)
        print("✓ Captured 01-welcome-dark.png & 01b-welcome-visual-dark.png")

        // 2. Light Mode Welcome
        viewModel.appearance = .light
        viewModel.resolvedIsLightMode = true
        window.appearance = NSAppearance(named: .aqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("02-welcome-light.png"))
        print("✓ Captured 02-welcome-light.png")

        // 2b. Floating Async Loading HUD (Dark & Light)
        viewModel.loadingActivity = LoadingActivity(
            title: "Preparing Demo Sequence",
            subtitle: "72 frames · 960×680 @ 120fps"
        )
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("02b-loading-dark.png"))
        print("✓ Captured 02b-loading-dark.png")

        viewModel.appearance = .light
        viewModel.resolvedIsLightMode = true
        window.appearance = NSAppearance(named: .aqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("02c-loading-light.png"))
        print("✓ Captured 02c-loading-light.png")

        viewModel.loadingActivity = nil
        try await Task.sleep(for: .milliseconds(250))

        // 3. Demo Split Curtain (Dark Mode) — verify settled resting frame match % > 94%
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        await viewModel.loadDemoPairAsync()
        viewModel.toastMessage = nil
        for _ in 0..<80 where viewModel.isAnalyzing {
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(150))
        guard viewModel.hasBothSources,
              viewModel.globalSummary.matchPercentage > 94.0,
              viewModel.globalSummary.matchPercentage < 99.5,
              viewModel.annotations.count == 2 else {
            throw QAError.assertionFailed("Settled demo match out of expected range: \(viewModel.globalSummary.matchPercentage)")
        }
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("03-demo-split-dark.png"))
        print("✓ Captured 03-demo-split-dark.png (match=\(String(format: "%.2f%%", viewModel.globalSummary.matchPercentage)))")

        // 3b. Active 120Hz Motion Playback / Playhead Optical Vernier proof shot
        viewModel.seekFrame(to: 24)
        viewModel.isPlayingTimeline = true
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(120))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("03b-motion-vernier-dark.png"))
        viewModel.isPlayingTimeline = false
        viewModel.seekFrame(to: max(0, viewModel.timeline.frameCount - 1))
        print("✓ Captured 03b-motion-vernier-dark.png")

        // 4. Demo Split Curtain (Light Mode)
        viewModel.appearance = .light
        viewModel.resolvedIsLightMode = true
        window.appearance = NSAppearance(named: .aqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("04-demo-split-light.png"))
        print("✓ Captured 04-demo-split-light.png")

        // 5. CIE Lab Diff Heatmap + Inspector Inspect Tab (Dark Mode)
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        viewModel.mode = .diffHeatmap
        viewModel.showInspector = true
        viewModel.inspectorTab = .issues
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(450))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("05-demo-heatmap-dark.png"))
        print("✓ Captured 05-demo-heatmap-dark.png")

        // 6. CIE Lab Diff Heatmap + Inspector Inspect Tab (Light Mode)
        viewModel.appearance = .light
        viewModel.resolvedIsLightMode = true
        window.appearance = NSAppearance(named: .aqua)
        try await Task.sleep(for: .milliseconds(250))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("06-demo-heatmap-light.png"))
        print("✓ Captured 06-demo-heatmap-light.png")

        // 7. 8x Pixel Loupe + Caliper Measurement + Tune Tab (Light Mode)
        viewModel.mode = .onionSkin
        viewModel.onionOpacity = 0.5
        viewModel.inspectorTab = .controls
        viewModel.loupeEnabled = true
        viewModel.autoAlignMotionStart()
        viewModel.seekFrame(to: max(0, viewModel.timeline.frameCount - 1))
        viewModel.commitMeasurement(MeasurementItem(startUV: SIMD2<Double>(0.26, 0.45), endUV: SIMD2<Double>(0.74, 0.45), label: "Card inner width"))
        viewModel.toastMessage = nil
        try await Task.sleep(for: .milliseconds(350))
        let vpSize = viewModel.viewportSize
        let ctaVP = viewModel.transform.imageUVToViewport(
            imageUV: SIMD2<Double>(0.50, 0.70),
            viewportSize: SIMD2<Double>(Double(vpSize.width), Double(vpSize.height)),
            imageAspect: viewModel.renderer.referenceAspectRatio
        )
        viewModel.updateHover(
            viewportPoint: CGPoint(x: ctaVP.x * vpSize.width, y: ctaVP.y * vpSize.height),
            viewportUV: ctaVP,
            viewportSize: vpSize
        )
        try await Task.sleep(for: .milliseconds(200))
        guard let sample = viewModel.loupeSample, sample.deltaE > 15.0 else {
            throw QAError.assertionFailed("Loupe failed to detect CTA color delta")
        }
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("07-demo-loupe-tune-light.png"))
        print("✓ Captured 07-demo-loupe-tune-light.png (A=\(sample.colorA.hexString) B=\(sample.colorB.hexString) ΔE=\(String(format: "%.1f", sample.deltaE)))")

        // 7b. Auto-Scan Defects + Design Tokens + Corner Radius + WCAG/APCA Contrast (clean shot without stray caliper)
        viewModel.loupeEnabled = false
        viewModel.clearHover()
        let savedMeasurements = viewModel.measurements
        viewModel.measurements = []
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        viewModel.mode = .diffHeatmap
        viewModel.inspectorTab = .issues
        viewModel.enableTailwindTokenPreset()
        viewModel.autoDetectDefects()
        for _ in 0..<80 where viewModel.isScanningDefects {
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(150))
        guard viewModel.annotations.count == 3,
              let firstMetrics = viewModel.annotations.first?.metrics,
              firstMetrics.estimatedShiftX == 6,
              firstMetrics.estimatedShiftY == 4,
              firstMetrics.displayColorA.hexString == "#38BDF8",
              firstMetrics.displayColorB.hexString == "#2563EB",
              firstMetrics.tokenNameA == "sky-400",
              firstMetrics.tokenNameB == "blue-600",
              firstMetrics.formattedCornerRadiusDiff != nil,
              !viewModel.timelineDiffCurve.isEmpty else {
            throw QAError.assertionFailed("Auto-Scan accuracy check failed: defects=\(viewModel.annotations.count)")
        }
        viewModel.toastMessage = nil
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(240))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("08-autoscan-dark.png"))
        viewModel.measurements = savedMeasurements
        print("✓ Captured 08-autoscan-dark.png (auto-detected 3 defects + +6,+4px shift, sky-400→blue-600, radius, WCAG & APCA)")

        // 7b2. Render Interactive Parity Playbook Sheet across all 3 tabs (Dark & Light Mode)
        try captureSwiftUIView(
            StudioGuideSheet(viewModel: viewModel, initialTab: .tour).preferredColorScheme(.dark),
            size: CGSize(width: 760, height: 600),
            appearance: NSAppearance(named: .darkAqua),
            to: outputDir.appendingPathComponent("09-guide-dark.png")
        )
        try captureSwiftUIView(
            StudioGuideSheet(viewModel: viewModel, initialTab: .opticalLab).preferredColorScheme(.dark),
            size: CGSize(width: 760, height: 600),
            appearance: NSAppearance(named: .darkAqua),
            to: outputDir.appendingPathComponent("09b-guide-lab-dark.png")
        )
        try captureSwiftUIView(
            StudioGuideSheet(viewModel: viewModel, initialTab: .commandDeck).preferredColorScheme(.light),
            size: CGSize(width: 760, height: 600),
            appearance: NSAppearance(named: .aqua),
            to: outputDir.appendingPathComponent("10-guide-light.png")
        )
        print("✓ Captured 09-guide-dark.png, 09b-guide-lab-dark.png & 10-guide-light.png")

        // 7b3. Stress Test A: Exact minWidth 1080×680 + Inspector + Zoomed 2.2x Side-by-Side + Loop + Stacked Top Banners
        window.setContentSize(NSSize(width: 1080, height: 680))
        window.layoutIfNeeded()
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        viewModel.mode = .sideBySide
        viewModel.showInspector = true
        viewModel.inspectorTab = .issues
        viewModel.setZoom(2.2)
        viewModel.timeline.loopStart = 10
        viewModel.timeline.loopEnd = 56
        viewModel.isMeasuring = true
        viewModel.errorMessage = "Sample capture notice — checking top banner stack"
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(450))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("11-stress-narrow-1080-sbs.png"))
        print("✓ Captured 11-stress-narrow-1080-sbs.png")

        // 7b4. Stress Test B: Horizontal Split at extreme top edge (4%) + defect at y=0 (navbar edge) + Size Mismatch banner (Light)
        window.setContentSize(NSSize(width: 1360, height: 840))
        window.layoutIfNeeded()
        viewModel.errorMessage = nil
        viewModel.isMeasuring = false
        viewModel.resetView(animated: false)
        viewModel.toastMessage = nil
        viewModel.appearance = .light
        viewModel.resolvedIsLightMode = true
        window.appearance = NSAppearance(named: .aqua)
        viewModel.mode = .split
        viewModel.transform.splitOrientation = .horizontal
        viewModel.transform.splitPosition = 0.04
        viewModel.syncRendererUniforms()
        viewModel.annotations.append(AnnotationItem(
            index: viewModel.annotations.count + 1,
            title: "Top edge navbar check",
            note: "Verifies badge flips inside box when defect touches y = 0.",
            severity: .spacing,
            rect: NormalizedRect(x: 0.25, y: 0.0, width: 0.50, height: 0.08)
        ))
        viewModel.globalSummary.sizeMismatch = true
        viewModel.globalSummary.sizeB = PixelSize(width: 920, height: 660)
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(450))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("12-stress-hsplit-edge-defect.png"))
        print("✓ Captured 12-stress-hsplit-edge-defect.png")

        // 7b5. Stress Test C: Exact 740×680 MacBook 50/50 Split View (Dark Mode) + SourcePickerSheet (Dark & Light)
        viewModel.annotations.removeLast()
        viewModel.transform.splitOrientation = .vertical
        viewModel.transform.splitPosition = 0.5
        viewModel.globalSummary.sizeMismatch = false
        viewModel.globalSummary.sizeB = PixelSize(width: 960, height: 680)
        viewModel.showInspector = false
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.setContentSize(NSSize(width: 740, height: 680))
        window.layoutIfNeeded()
        viewModel.syncRendererUniforms()
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(350))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("13-stress-splitview-740-dark.png"))
        print("✓ Captured 13-stress-splitview-740-dark.png")

        try captureSwiftUIView(
            SourcePickerSheet(viewModel: viewModel, slot: .reference).preferredColorScheme(.dark),
            size: CGSize(width: 560, height: 480),
            appearance: NSAppearance(named: .darkAqua),
            to: outputDir.appendingPathComponent("14-source-picker-dark.png")
        )
        try captureSwiftUIView(
            SourcePickerSheet(viewModel: viewModel, slot: .build).preferredColorScheme(.light),
            size: CGSize(width: 560, height: 480),
            appearance: NSAppearance(named: .aqua),
            to: outputDir.appendingPathComponent("15-source-picker-light.png")
        )
        print("✓ Captured 14-source-picker-dark.png & 15-source-picker-light.png")

        // 7b6. Visual Mode Verification (Dark & Light — plain-language Inspector, 4-tool HUD, calm Welcome & Adjust)
        window.setContentSize(NSSize(width: 1360, height: 840))
        window.layoutIfNeeded()
        viewModel.setWorkspaceMode(.visual, persist: false)
        viewModel.showInspector = true
        viewModel.inspectorTab = .issues
        viewModel.mode = .diffHeatmap
        viewModel.appearance = .dark
        viewModel.resolvedIsLightMode = false
        window.appearance = NSAppearance(named: .darkAqua)
        viewModel.syncRendererUniforms()
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(300))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("16-visual-mode-dark.png"))

        viewModel.appearance = .light
        viewModel.resolvedIsLightMode = true
        window.appearance = NSAppearance(named: .aqua)
        viewModel.inspectorTab = .controls
        viewModel.mode = .split
        viewModel.syncRendererUniforms()
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(300))
        try captureCompositeScreenshot(window: window, viewModel: viewModel, to: outputDir.appendingPathComponent("17-visual-adjust-light.png"))

        try captureSwiftUIView(
            SourcePickerSheet(viewModel: viewModel, slot: .build).preferredColorScheme(.dark),
            size: CGSize(width: 580, height: 500),
            appearance: NSAppearance(named: .darkAqua),
            to: outputDir.appendingPathComponent("14b-source-picker-visual-dark.png")
        )
        try captureSwiftUIView(
            StudioGuideSheet(viewModel: viewModel, initialTab: .tour).preferredColorScheme(.dark),
            size: CGSize(width: 780, height: 590),
            appearance: NSAppearance(named: .darkAqua),
            to: outputDir.appendingPathComponent("17b-guide-visual-dark.png")
        )
        print("✓ Captured 16-visual-mode-dark.png, 17-visual-adjust-light.png, 14b-source-picker-visual-dark.png & 17b-guide-visual-dark.png")

        // Restore Engineer full studio window for remaining verification steps
        viewModel.setWorkspaceMode(.engineer, persist: false)
        viewModel.inspectorTab = .issues
        viewModel.timeline.loopStart = nil
        viewModel.timeline.loopEnd = nil
        viewModel.syncRendererUniforms()

        // 7c. Verify 120Hz display-synced camera glide (no overshoot, exact rest) & monotonic playback
        let t0 = CACurrentMediaTime()
        viewModel.toggleDoubleClickZoom(at: SIMD2<Double>(0.5, 0.5), viewportSize: viewModel.viewportSize)
        viewModel.tickDisplaySyncedMotion(at: t0 + 0.10)
        let midZoom = viewModel.transform.zoom
        viewModel.tickDisplaySyncedMotion(at: t0 + 0.25)
        let endZoom = viewModel.transform.zoom
        guard (ParityMotion.reduceMotion ? midZoom == 2.5 : (midZoom > 1.2 && midZoom < 2.5)) && abs(endZoom - 2.5) < 0.001 else {
            throw QAError.assertionFailed("Camera zoom glide unexpected: mid=\(midZoom), end=\(endZoom)")
        }
        viewModel.resetView(animated: false)
        viewModel.seekFrame(to: 0)
        viewModel.togglePlayback()
        let p0 = CACurrentMediaTime()
        viewModel.tickDisplaySyncedMotion(at: p0 + 0.05) // 6 frames at 120fps
        let advancedFrame = viewModel.timeline.currentFrame
        viewModel.stopPlayback()
        guard advancedFrame >= 5 && advancedFrame <= 7 else {
            throw QAError.assertionFailed("Monotonic 120fps playback pacing off: frame=\(advancedFrame) after 50ms")
        }
        viewModel.seekFrame(to: max(0, viewModel.timeline.frameCount - 1))
        print("✓ Verified 120Hz camera glide (1.0×→\(String(format: "%.2f×", midZoom))→2.50×) & 120fps monotonic playback (+\(advancedFrame)f / 50ms)")

        // 8. Export AI Diff Bundle & validate outputs (including caliper measurements)
        let bundleDir = outputDir.appendingPathComponent("exported-bundle", isDirectory: true)
        let bundleRes = try AIPromptExporter.writeBundle(
            to: bundleDir,
            context: viewModel.makeExportContext(),
            reference: viewModel.bufferA,
            build: viewModel.bufferB
        )
        let mdText = try String(contentsOf: bundleRes.markdownURL, encoding: .utf8)
        guard let reportHTMLURL = bundleRes.htmlURL,
              let htmlText = try? String(contentsOf: reportHTMLURL, encoding: .utf8),
              mdText.contains("# Parity Visual Diff Report"),
              mdText.contains("## Caliper Measurements"),
              htmlText.contains("Parity"),
              bundleRes.exportedFiles.count >= 12 else {
            throw QAError.assertionFailed("Bundle export incomplete")
        }
        print("✓ Verified AI Diff Bundle + interactive report.html (\(bundleRes.exportedFiles.count) files + caliper metrics)")

        // 9. Real WKWebView HTML prototype snapshot
        let htmlURL = outputDir.appendingPathComponent("test-proto.html")
        let html = """
        <!doctype html>
        <html><body style="margin:0;background:#111318;display:flex;align-items:center;justify-content:center;height:100vh;font-family:-apple-system;">
        <div style="width:280px;height:140px;border-radius:20px;background:#38BDF8;color:#061018;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:22px;">HTML Prototype</div>
        </body></html>
        """
        try html.write(to: htmlURL, atomically: true, encoding: .utf8)
        viewModel.devicePreset = .iphoneCompact
        await viewModel.loadFile(url: htmlURL, for: .reference)
        guard let htmlBuf = viewModel.bufferA, htmlBuf.width >= 375 else {
            throw QAError.assertionFailed("WKWebView HTML snapshot failed")
        }
        print("✓ Verified real WKWebView HTML snapshot (\(htmlBuf.size.formatted))")

        // 10. Real PNG + MP4 media decode
        let loadedPNG = try MediaAssetLoader.loadImage(from: bundleDir.appendingPathComponent("full-reference.png"))
        guard loadedPNG.size == PixelSize(width: 960, height: 680) else {
            throw QAError.assertionFailed("PNG dimension mismatch")
        }
        let videoURL = outputDir.appendingPathComponent("test-motion.mp4")
        try await writeTestMP4(to: videoURL, frames: DemoPairGenerator.generate(width: 320, height: 240, frameCount: 10, fps: 30).referenceFrames)
        let (decodedFrames, decodedFPS) = try await MediaAssetLoader.loadVideoFrames(from: videoURL, maxFrames: 30)
        guard decodedFrames.count >= 5 else {
            throw QAError.assertionFailed("MP4 decode failed")
        }
        print("✓ Verified PNG (\(loadedPNG.size.formatted)) & MP4 (\(decodedFrames.count)f @ \(Int(decodedFPS))fps)")
    }

    private static func captureCompositeScreenshot(
        window: NSWindow,
        viewModel: ParityViewModel,
        to url: URL
    ) throws {
        guard let contentView = window.contentView else { throw QAError.captureFailed }
        contentView.layoutSubtreeIfNeeded()
        let bounds = contentView.bounds
        let scale: CGFloat = 2.0
        let pxW = Int(bounds.width * scale)
        let pxH = Int(bounds.height * scale)

        guard let rep = makeBitmapRep(pxW: pxW, pxH: pxH, size: bounds.size) else { throw QAError.captureFailed }
        contentView.cacheDisplay(in: bounds, to: rep)
        guard let uiCG = rep.cgImage else { throw QAError.captureFailed }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: pxW * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw QAError.captureFailed
        }

        ctx.draw(uiCG, in: CGRect(x: 0, y: 0, width: pxW, height: pxH))

        if !viewModel.showLaunchScreen, let mtkView = findMTKView(in: contentView) {
            let rectInContent = mtkView.convert(mtkView.bounds, to: contentView)
            let metalW = max(1, Int((rectInContent.width * scale).rounded()))
            let metalH = max(1, Int((rectInContent.height * scale).rounded()))
            if let metalCG = viewModel.renderer.renderOffscreenCGImage(pixelWidth: metalW, pixelHeight: metalH) {
                let targetRect = CGRect(
                    x: rectInContent.minX * scale,
                    y: rectInContent.minY * scale,
                    width: CGFloat(metalW),
                    height: CGFloat(metalH)
                )
                ctx.draw(metalCG, in: targetRect)

                mtkView.isHidden = true
                if let overlayRep = makeBitmapRep(pxW: pxW, pxH: pxH, size: bounds.size) {
                    contentView.cacheDisplay(in: bounds, to: overlayRep)
                    if let overlayCG = overlayRep.cgImage {
                        let keyRGB: (Int, Int, Int) = viewModel.resolvedIsLightMode ? (232, 235, 240) : (17, 18, 20)
                        drawTransparentOverlays(
                            from: overlayCG,
                            in: targetRect,
                            canvasHex: keyRGB,
                            into: ctx,
                            fullWidth: pxW,
                            fullHeight: pxH
                        )
                    }
                }
                mtkView.isHidden = false
            }
        }

        guard let finalImage = ctx.makeImage(),
              let finalBuf = PixelBuffer.from(cgImage: finalImage),
              let pngData = finalBuf.encodePNG() else {
            throw QAError.captureFailed
        }
        try pngData.write(to: url, options: .atomic)
    }

    private static func captureSwiftUIView<V: View>(
        _ view: V,
        size: CGSize,
        appearance: NSAppearance?,
        to url: URL
    ) throws {
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let scale: CGFloat = 2.0
        guard let rep = makeBitmapRep(pxW: Int(size.width * scale), pxH: Int(size.height * scale), size: size) else {
            throw QAError.captureFailed
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let cg = rep.cgImage,
              let buf = PixelBuffer.from(cgImage: cg),
              let pngData = buf.encodePNG() else {
            throw QAError.captureFailed
        }
        try pngData.write(to: url, options: .atomic)
    }

    private static func makeBitmapRep(pxW: Int, pxH: Int, size: CGSize) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: pxW * 4,
            bitsPerPixel: 32
        ) else { return nil }
        rep.size = size
        return rep
    }

    private static func drawTransparentOverlays(
        from overlayCG: CGImage,
        in targetRect: CGRect,
        canvasHex: (Int, Int, Int),
        into ctx: CGContext,
        fullWidth: Int,
        fullHeight: Int
    ) {
        guard let buf = PixelBuffer.from(cgImage: overlayCG) else { return }
        var overlayBytes = buf.bytes
        let x0 = max(0, Int(targetRect.minX))
        let x1 = min(fullWidth, Int(targetRect.maxX))
        let yTop = max(0, fullHeight - Int(targetRect.maxY))
        let yBot = min(fullHeight, fullHeight - Int(targetRect.minY))
        let rw = x1 - x0
        let rh = yBot - yTop
        guard rw > 0, rh > 0 else { return }

        // Seed from uniform canvas background pixels (4 cardinal neighbors within ±2 of canvasHex)
        // so both exterior canvas AND hollow annotation interiors are keyed cleanly, while 1px
        // anti-aliased dark text fringes inside white HUD cards are never punched out.
        var visited = [Bool](repeating: false, count: rw * rh)
        var queue: [Int] = []
        queue.reserveCapacity(rw * 4)

        func matchesCanvas(_ lx: Int, _ ly: Int, tol: Int) -> Bool {
            let idx = ((yTop + ly) * fullWidth + (x0 + lx)) * 4
            let r = Int(overlayBytes[idx])
            let g = Int(overlayBytes[idx + 1])
            let b = Int(overlayBytes[idx + 2])
            return abs(r - canvasHex.0) <= tol && abs(g - canvasHex.1) <= tol && abs(b - canvasHex.2) <= tol
        }

        for ly in 1..<(rh - 1) {
            for lx in 1..<(rw - 1) {
                if matchesCanvas(lx, ly, tol: 2),
                   matchesCanvas(lx - 1, ly, tol: 2),
                   matchesCanvas(lx + 1, ly, tol: 2),
                   matchesCanvas(lx, ly - 1, tol: 2),
                   matchesCanvas(lx, ly + 1, tol: 2) {
                    let flat = ly * rw + lx
                    visited[flat] = true
                    queue.append(flat)
                }
            }
        }
        // Also seed border edges directly.
        for lx in 0..<rw {
            for ly in [0, rh - 1] {
                let flat = ly * rw + lx
                if !visited[flat], matchesCanvas(lx, ly, tol: 2) {
                    visited[flat] = true
                    queue.append(flat)
                }
            }
        }

        var head = 0
        while head < queue.count {
            let flat = queue[head]
            head += 1
            let lx = flat % rw
            let ly = flat / rw
            let idx = ((yTop + ly) * fullWidth + (x0 + lx)) * 4
            overlayBytes[idx + 3] = 0
            if lx > 0 {
                let nFlat = flat - 1
                if !visited[nFlat], matchesCanvas(lx - 1, ly, tol: 4) { visited[nFlat] = true; queue.append(nFlat) }
            }
            if lx + 1 < rw {
                let nFlat = flat + 1
                if !visited[nFlat], matchesCanvas(lx + 1, ly, tol: 4) { visited[nFlat] = true; queue.append(nFlat) }
            }
            if ly > 0 {
                let nFlat = flat - rw
                if !visited[nFlat], matchesCanvas(lx, ly - 1, tol: 4) { visited[nFlat] = true; queue.append(nFlat) }
            }
            if ly + 1 < rh {
                let nFlat = flat + rw
                if !visited[nFlat], matchesCanvas(lx, ly + 1, tol: 4) { visited[nFlat] = true; queue.append(nFlat) }
            }
        }

        if let masked = PixelBuffer(width: fullWidth, height: fullHeight, bytes: overlayBytes).makeCGImage() {
            ctx.draw(masked, in: CGRect(x: 0, y: 0, width: fullWidth, height: fullHeight))
        }
    }

    private static func findMTKView(in view: NSView) -> InteractiveParityMTKView? {
        if let mtk = view as? InteractiveParityMTKView { return mtk }
        for sub in view.subviews {
            if let found = findMTKView(in: sub) { return found }
        }
        return nil
    }

    private static func writeTestMP4(to url: URL, frames: [CapturedFrame]) async throws {
        try? FileManager.default.removeItem(at: url)
        guard let first = frames.first else { return }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: first.buffer.width,
            AVVideoHeightKey: first.buffer.height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: first.buffer.width,
                kCVPixelBufferHeightKey as String: first.buffer.height,
            ]
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        for (i, frame) in frames.enumerated() {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            var pbOut: CVPixelBuffer?
            CVPixelBufferCreate(kCFAllocatorDefault, frame.buffer.width, frame.buffer.height, kCVPixelFormatType_32BGRA, nil, &pbOut)
            if let pb = pbOut {
                CVPixelBufferLockBaseAddress(pb, [])
                if let dst = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) {
                    let bpr = CVPixelBufferGetBytesPerRow(pb)
                    for y in 0..<frame.buffer.height {
                        for x in 0..<frame.buffer.width {
                            let c = frame.buffer.pixel(x: x, y: y)
                            let dIdx = y * bpr + x * 4
                            dst[dIdx] = c.b; dst[dIdx + 1] = c.g; dst[dIdx + 2] = c.r; dst[dIdx + 3] = c.a
                        }
                    }
                }
                CVPixelBufferUnlockBaseAddress(pb, [])
                adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
    }

    enum QAError: LocalizedError {
        case noWindow
        case captureFailed
        case assertionFailed(String)

        var errorDescription: String? {
            switch self {
            case .noWindow: "Parity main window did not appear."
            case .captureFailed: "Failed to capture window bitmap."
            case .assertionFailed(let msg): msg
            }
        }
    }
}
