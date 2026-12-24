#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Renders a crisp, compact animated studio showcase GIF (`docs/assets/parity-demo.gif`)
/// directly from real `parity demo` output PNGs (`full-reference.png`, `full-build.png`, `full-diff-heatmap.png`).
/// Usage: swift scripts/generate-demo-gif.swift <demo-bundle-dir> <output-gif-path> [preview-dir]

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: swift scripts/generate-demo-gif.swift <demo-bundle-dir> <output-gif-path> [preview-dir]\n", stderr)
    exit(1)
}

let bundleDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let previewDir = CommandLine.arguments.count >= 4 ? URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true) : nil

func loadCGImage(_ name: String) -> CGImage {
    let url = bundleDir.appendingPathComponent(name)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fputs("Error: failed to load \(url.path)\n", stderr)
        exit(1)
    }
    return img
}

let imgA = loadCGImage("full-reference.png")
let imgB = loadCGImage("full-build.png")
let imgHeat = loadCGImage("full-diff-heatmap.png")

let width = 840
let height = 560
let headerH: CGFloat = 44
let footerH: CGFloat = 34
let stageRect = CGRect(x: 24, y: footerH + 10, width: CGFloat(width) - 48, height: CGFloat(height) - headerH - footerH - 20)

// Aspect-fit rect for the 960x600 Retina demo inside stageRect
let imgAspect = CGFloat(imgA.width) / CGFloat(imgA.height)
let stageAspect = stageRect.width / stageRect.height
let fittedRect: CGRect = {
    if imgAspect > stageAspect {
        let w = stageRect.width
        let h = w / imgAspect
        return CGRect(x: stageRect.minX, y: stageRect.midY - h * 0.5, width: w, height: h).integral
    } else {
        let h = stageRect.height
        let w = h * imgAspect
        return CGRect(x: stageRect.midX - w * 0.5, y: stageRect.minY, width: w, height: h).integral
    }
}()

func smoothstep(_ t: Double) -> Double {
    let x = min(max(t, 0), 1)
    return x * x * (3.0 - 2.0 * x)
}

func makeTextAttr(size: CGFloat, weight: NSFont.Weight, color: NSColor, mono: Bool = false) -> [NSAttributedString.Key: Any] {
    let font: NSFont = mono
        ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        : NSFont.systemFont(ofSize: size, weight: weight)
    return [.font: font, .foregroundColor: color]
}

func drawRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, fill: CGColor?, stroke: CGColor? = nil, lineWidth: CGFloat = 1) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    if let fill {
        ctx.setFillColor(fill)
        ctx.addPath(path)
        ctx.fillPath()
    }
    if let stroke {
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(lineWidth)
        ctx.addPath(path)
        ctx.strokePath()
    }
}

func drawString(_ str: String, at point: CGPoint, attrs: [NSAttributedString.Key: Any], centeredIn rect: CGRect? = nil) {
    let attrStr = NSAttributedString(string: str, attributes: attrs)
    let sz = attrStr.size()
    let origin: CGPoint
    if let rect {
        origin = CGPoint(x: rect.midX - sz.width * 0.5, y: rect.midY - sz.height * 0.5)
    } else {
        origin = point
    }
    attrStr.draw(at: origin)
}

func renderFrame(splitFrac: Double, heatAlpha: Double, showDefectBox: Bool) -> CGImage {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: width * 4,
        bitsPerPixel: 32
    )!
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let bg = CGColor(srgbRed: 0.051, green: 0.054, blue: 0.060, alpha: 1)
    let chrome = CGColor(srgbRed: 0.072, green: 0.076, blue: 0.084, alpha: 1)
    let elev = CGColor(srgbRed: 0.105, green: 0.111, blue: 0.125, alpha: 1)
    let hairline = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10)
    let refBlue = CGColor(srgbRed: 0.376, green: 0.647, blue: 0.980, alpha: 1)
    let buildAmber = CGColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 1)
    let badRed = CGColor(srgbRed: 0.973, green: 0.443, blue: 0.443, alpha: 1)
    let whiteCol = NSColor(srgbRed: 0.95, green: 0.96, blue: 0.97, alpha: 1)
    let secCol = NSColor(srgbRed: 0.59, green: 0.62, blue: 0.67, alpha: 1)
    let refNS = NSColor(srgbRed: 0.376, green: 0.647, blue: 0.980, alpha: 1)
    let buildNS = NSColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 1)
    let badNS = NSColor(srgbRed: 0.973, green: 0.443, blue: 0.443, alpha: 1)

    // Studio canvas background
    ctx.setFillColor(bg)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    // Top chrome header (macOS CoreGraphics origin is bottom-left)
    let headerRect = CGRect(x: 0, y: CGFloat(height) - headerH, width: CGFloat(width), height: headerH)
    ctx.setFillColor(chrome)
    ctx.fill(headerRect)
    ctx.setFillColor(hairline)
    ctx.fill(CGRect(x: 0, y: headerRect.minY, width: CGFloat(width), height: 1))

    // Traffic lights
    let dotColors = [
        CGColor(srgbRed: 1.0, green: 0.37, blue: 0.34, alpha: 0.85),
        CGColor(srgbRed: 1.0, green: 0.74, blue: 0.18, alpha: 0.85),
        CGColor(srgbRed: 0.15, green: 0.79, blue: 0.25, alpha: 0.85)
    ]
    for (idx, col) in dotColors.enumerated() {
        ctx.setFillColor(col)
        ctx.fillEllipse(in: CGRect(x: 16 + CGFloat(idx) * 18, y: headerRect.midY - 5.5, width: 11, height: 11))
    }

    // Source A / B breadcrumbs
    let chipA = CGRect(x: 82, y: headerRect.midY - 12, width: 92, height: 24)
    drawRoundedRect(ctx, rect: chipA, radius: 6, fill: elev, stroke: CGColor(srgbRed: 0.376, green: 0.647, blue: 0.980, alpha: 0.32), lineWidth: 0.8)
    drawString("A  Proto", at: .zero, attrs: makeTextAttr(size: 11, weight: .semibold, color: refNS, mono: true), centeredIn: chipA)

    let chipB = CGRect(x: 184, y: headerRect.midY - 12, width: 92, height: 24)
    drawRoundedRect(ctx, rect: chipB, radius: 6, fill: elev, stroke: CGColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 0.32), lineWidth: 0.8)
    drawString("B  Build", at: .zero, attrs: makeTextAttr(size: 11, weight: .semibold, color: buildNS, mono: true), centeredIn: chipB)

    // Mode pill switcher (Split / Heatmap)
    let segRect = CGRect(x: CGFloat(width) * 0.5 - 88, y: headerRect.midY - 13, width: 176, height: 26)
    drawRoundedRect(ctx, rect: segRect, radius: 7, fill: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.04), stroke: hairline, lineWidth: 0.8)
    let isHeat = heatAlpha > 0.5
    let activePill = CGRect(x: isHeat ? segRect.midX + 2 : segRect.minX + 2, y: segRect.minY + 2, width: segRect.width * 0.5 - 4, height: segRect.height - 4)
    drawRoundedRect(ctx, rect: activePill, radius: 5.5, fill: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.13), stroke: hairline, lineWidth: 0.6)
    drawString("Split", at: .zero, attrs: makeTextAttr(size: 11.5, weight: isHeat ? .regular : .semibold, color: isHeat ? secCol : whiteCol), centeredIn: CGRect(x: segRect.minX, y: segRect.minY, width: segRect.width * 0.5, height: segRect.height))
    drawString("Heatmap", at: .zero, attrs: makeTextAttr(size: 11.5, weight: isHeat ? .semibold : .regular, color: isHeat ? whiteCol : secCol), centeredIn: CGRect(x: segRect.midX, y: segRect.minY, width: segRect.width * 0.5, height: segRect.height))

    // Match badge on right
    let matchPill = CGRect(x: CGFloat(width) - 104, y: headerRect.midY - 12, width: 88, height: 24)
    drawRoundedRect(ctx, rect: matchPill, radius: 12, fill: CGColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 0.13), stroke: CGColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 0.32), lineWidth: 0.8)
    ctx.setFillColor(buildAmber)
    ctx.fillEllipse(in: CGRect(x: matchPill.minX + 10, y: matchPill.midY - 3, width: 6, height: 6))
    drawString("95.1%", at: CGPoint(x: matchPill.minX + 23, y: matchPill.midY - 7), attrs: makeTextAttr(size: 11.5, weight: .semibold, color: whiteCol, mono: true))

    // Draw comparison viewport frame
    ctx.saveGState()
    let frameClip = CGPath(roundedRect: fittedRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
    ctx.addPath(frameClip)
    ctx.clip()

    // Base Build B
    ctx.draw(imgB, in: fittedRect)

    // Left Split Reference A
    let splitX = fittedRect.minX + fittedRect.width * CGFloat(splitFrac)
    ctx.saveGState()
    ctx.clip(to: CGRect(x: fittedRect.minX, y: fittedRect.minY, width: max(0, splitX - fittedRect.minX), height: fittedRect.height))
    ctx.draw(imgA, in: fittedRect)
    ctx.restoreGState()

    // Heatmap crossfade
    if heatAlpha > 0.001 {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(heatAlpha))
        ctx.draw(imgHeat, in: fittedRect)
        ctx.restoreGState()
    }

    // Split curtain divider + A ⇄ B pill (fades out during Heatmap)
    if heatAlpha < 0.98 {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(1.0 - heatAlpha))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42))
        ctx.fill(CGRect(x: splitX - 1.5, y: fittedRect.minY, width: 3.0, height: fittedRect.height))
        ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 0.96))
        ctx.fill(CGRect(x: splitX - 0.75, y: fittedRect.minY, width: 1.5, height: fittedRect.height))

        let pillW: CGFloat = 62
        let pillH: CGFloat = 22
        let clampedX = min(max(splitX, fittedRect.minX + pillW * 0.5 + 8), fittedRect.maxX - pillW * 0.5 - 8)
        let pillRect = CGRect(x: clampedX - pillW * 0.5, y: fittedRect.midY - pillH * 0.5, width: pillW, height: pillH)
        drawRoundedRect(ctx, rect: pillRect, radius: 11, fill: elev, stroke: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.24), lineWidth: 0.9)
        drawString("A", at: .zero, attrs: makeTextAttr(size: 10, weight: .bold, color: refNS, mono: true), centeredIn: CGRect(x: pillRect.minX + 6, y: pillRect.minY, width: 14, height: pillH))
        drawString("↔", at: .zero, attrs: makeTextAttr(size: 10, weight: .semibold, color: secCol, mono: true), centeredIn: CGRect(x: pillRect.midX - 9, y: pillRect.minY, width: 18, height: pillH))
        drawString("B", at: .zero, attrs: makeTextAttr(size: 10, weight: .bold, color: buildNS, mono: true), centeredIn: CGRect(x: pillRect.maxX - 20, y: pillRect.minY, width: 14, height: pillH))
        ctx.restoreGState()
    }

    // Auto-Scan defect callout at exact DemoPairGenerator Defect #1 rect (x:25.2% y:64.2% w:50.6% h:11.4%)
    if showDefectBox {
        let bx = fittedRect.minX + fittedRect.width * 0.248
        let bw = fittedRect.width * 0.514
        let bh = fittedRect.height * 0.122
        let by = fittedRect.maxY - fittedRect.height * (0.638 + 0.122)
        let boxRect = CGRect(x: bx, y: by, width: bw, height: bh)
        drawRoundedRect(ctx, rect: boxRect, radius: 7, fill: CGColor(srgbRed: 0.973, green: 0.443, blue: 0.443, alpha: 0.08), stroke: badRed, lineWidth: 1.8)

        // Put telemetry pill cleanly below the button (in the dark card bottom margin) so zero UI elements are covered
        let tagW: CGFloat = 336
        let tagRect = CGRect(x: boxRect.midX - tagW * 0.5, y: boxRect.minY - 28, width: tagW, height: 22)
        drawRoundedRect(ctx, rect: tagRect, radius: 5, fill: CGColor(srgbRed: 0.085, green: 0.090, blue: 0.105, alpha: 0.96), stroke: CGColor(srgbRed: 0.973, green: 0.443, blue: 0.443, alpha: 0.55), lineWidth: 0.9)
        drawString("#1  +6,+4px · sky-400 → blue-600 · R ~14→~10px", at: .zero, attrs: makeTextAttr(size: 10, weight: .semibold, color: badNS, mono: true), centeredIn: tagRect)
    }

    ctx.restoreGState()

    // Subtle crisp frame border
    drawRoundedRect(ctx, rect: fittedRect, radius: 8, fill: nil, stroke: hairline, lineWidth: 1.0)

    // Bottom status bar (exact measured DemoPairGenerator telemetry)
    let statusText = isHeat
        ? "CIE Lab Diff Heatmap  ·  ΔE ≥ 2.5  ·  SSIM 0.879  ·  WCAG 8.9→5.1  ·  APCA Lc +61→-79"
        : String(format: "120Hz Metal Split Curtain (%d%%)  ·  Reference A vs Build B  ·  Zero Telemetry", Int((splitFrac * 100).rounded()))
    drawString(
        statusText,
        at: .zero,
        attrs: makeTextAttr(size: 10.5, weight: .medium, color: secCol, mono: true),
        centeredIn: CGRect(x: 0, y: 6, width: CGFloat(width), height: footerH - 6)
    )

    // Subtle top accent bar matching Parity's dual-bar identity
    ctx.setFillColor(refBlue)
    ctx.fill(CGRect(x: 0, y: CGFloat(height) - 1.5, width: CGFloat(width) * 0.5, height: 1.5))
    ctx.setFillColor(buildAmber)
    ctx.fill(CGRect(x: CGFloat(width) * 0.5, y: CGFloat(height) - 1.5, width: CGFloat(width) * 0.5, height: 1.5))

    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

// Build 52-frame seamless loop (~3.2s total):
// 0..15: Split sweep 0.18 -> 0.84
// 16..27: Split sweep 0.84 -> 0.42
// 28..33: Smooth transition to CIE Lab Heatmap
// 34..45: Hold Heatmap with #1 Auto-Scan telemetry badge
// 46..51: Smooth fade back to Split (0.18)
struct FrameSpec {
    let split: Double
    let heat: Double
    let box: Bool
    let delay: Double
}

var specs: [FrameSpec] = []
for i in 0..<16 {
    let t = smoothstep(Double(i) / 15.0)
    specs.append(FrameSpec(split: 0.18 + 0.66 * t, heat: 0.0, box: false, delay: 0.055))
}
for i in 0..<14 {
    let t = smoothstep(Double(i) / 13.0)
    specs.append(FrameSpec(split: 0.84 - 0.42 * t, heat: 0.0, box: false, delay: 0.055))
}
for i in 0..<6 {
    let t = smoothstep(Double(i) / 5.0)
    specs.append(FrameSpec(split: 0.42, heat: t, box: t > 0.7, delay: 0.06))
}
for _ in 0..<10 {
    specs.append(FrameSpec(split: 0.42, heat: 1.0, box: true, delay: 0.11))
}
for i in 0..<6 {
    let t = smoothstep(Double(i) / 5.0)
    specs.append(FrameSpec(split: 0.42 - 0.24 * t, heat: 1.0 - t, box: false, delay: 0.06))
}

try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.gif.identifier as CFString, specs.count, nil) else {
    fputs("Error: could not create GIF destination at \(outputURL.path)\n", stderr)
    exit(1)
}
let gifProps: [CFString: Any] = [
    kCGImagePropertyGIFDictionary: [
        kCGImagePropertyGIFLoopCount: 0
    ]
]
CGImageDestinationSetProperties(dest, gifProps as CFDictionary)

if let previewDir {
    try FileManager.default.createDirectory(at: previewDir, withIntermediateDirectories: true)
}

for (idx, spec) in specs.enumerated() {
    let frame = renderFrame(splitFrac: spec.split, heatAlpha: spec.heat, showDefectBox: spec.box)
    let frameProps: [CFString: Any] = [
        kCGImagePropertyGIFDictionary: [
            kCGImagePropertyGIFDelayTime: spec.delay,
            kCGImagePropertyGIFUnclampedDelayTime: spec.delay
        ]
    ]
    CGImageDestinationAddImage(dest, frame, frameProps as CFDictionary)

    if let previewDir, idx == 7 || idx == 38 {
        let pngURL = previewDir.appendingPathComponent("gif-frame-\(idx).png")
        if let pngDest = CGImageDestinationCreateWithURL(pngURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(pngDest, frame, nil)
            CGImageDestinationFinalize(pngDest)
        }
    }
}

guard CGImageDestinationFinalize(dest) else {
    fputs("Error: failed to finalize GIF\n", stderr)
    exit(1)
}

let sizeBytes = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int) ?? 0
print(String(format: "✓ Wrote %@ (%d frames, %.1f KB)", outputURL.path, specs.count, Double(sizeBytes) / 1024.0))
