#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

func cgColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

/// Renders the official Parity macOS AppIcon matching ParityBrandMark 1:1:
/// Anodized dark obsidian squircle, precision optical center reticle,
/// Reference A (luminous sky blue #60A5FA -> #2563EB) and Build B (warm amber #FBBF24 -> #D97706).
func renderIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset = s * 0.095
    let tileRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = tileRect.width * 0.225
    let tilePath = CGPath(roundedRect: tileRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Soft ambient shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.045, color: cgColor(0x000000, alpha: 0.45))
    ctx.addPath(tilePath)
    ctx.setFillColor(cgColor(0x111318))
    ctx.fillPath()
    ctx.restoreGState()

    // Anodized dark studio squircle
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0x1D2028), cgColor(0x101218), cgColor(0x0A0B0F)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: s * 0.5, y: tileRect.maxY),
        end: CGPoint(x: s * 0.5, y: tileRect.minY),
        options: []
    )

    // Subtle top specular falloff
    let glowGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0xFFFFFF, alpha: 0.075), cgColor(0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: s * 0.5, y: tileRect.maxY),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.5, y: tileRect.maxY),
        endRadius: tileRect.width * 0.70,
        options: []
    )

    // Precision horizontal parity calibration hairline
    let centerX = s * 0.5
    let centerY = s * 0.5
    ctx.setFillColor(cgColor(0xFFFFFF, alpha: 0.14))
    ctx.fill(CGRect(
        x: tileRect.minX + tileRect.width * 0.16,
        y: centerY - max(0.75, s * 0.003),
        width: tileRect.width * 0.68,
        height: max(1.0, s * 0.006)
    ))

    // Dual-tone aligned parity bars matching ParityBrandMark
    let barW = tileRect.width * 0.18
    let barH = tileRect.height * 0.48
    let gap = tileRect.width * 0.092
    let barY = (s - barH) * 0.5
    let barRadius = barW * 0.34

    // Left bar: Reference A (Sky Blue)
    let leftRect = CGRect(x: centerX - gap * 0.5 - barW, y: barY, width: barW, height: barH)
    let leftPath = CGPath(roundedRect: leftRect, cornerWidth: barRadius, cornerHeight: barRadius, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.032, color: cgColor(0x2563EB, alpha: 0.35))
    ctx.addPath(leftPath)
    ctx.setFillColor(cgColor(0x3B82F6))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(leftPath)
    ctx.clip()
    let leftGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0x60A5FA), cgColor(0x3B82F6), cgColor(0x2563EB)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        leftGrad,
        start: CGPoint(x: leftRect.midX, y: leftRect.maxY),
        end: CGPoint(x: leftRect.midX, y: leftRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Right bar: Build B (Warm Amber)
    let rightRect = CGRect(x: centerX + gap * 0.5, y: barY, width: barW, height: barH)
    let rightPath = CGPath(roundedRect: rightRect, cornerWidth: barRadius, cornerHeight: barRadius, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.032, color: cgColor(0xD97706, alpha: 0.35))
    ctx.addPath(rightPath)
    ctx.setFillColor(cgColor(0xF59E0B))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(rightPath)
    ctx.clip()
    let rightGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0xFCD34D), cgColor(0xF59E0B), cgColor(0xD97706)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        rightGrad,
        start: CGPoint(x: rightRect.midX, y: rightRect.maxY),
        end: CGPoint(x: rightRect.midX, y: rightRect.minY),
        options: []
    )
    ctx.restoreGState()

    ctx.restoreGState()

    // Crisp outer specular rim
    ctx.addPath(tilePath)
    ctx.setStrokeColor(cgColor(0xFFFFFF, alpha: 0.16))
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()

    return ctx.makeImage()!
}

func pngData(_ image: CGImage) throws -> Data {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    return data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let outResources = root.appendingPathComponent("Sources/ParityApp/Resources", isDirectory: true)
let buildDir = root.appendingPathComponent(".build", isDirectory: true)
try FileManager.default.createDirectory(at: outResources, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)

let icnsEntries: [(String, Int)] = [
    ("icp4", 16), ("icp5", 32), ("icp6", 64),
    ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024),
    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512),
]

var chunks = Data()
for (fourCC, px) in icnsEntries {
    let img = renderIcon(size: px)
    let png = try pngData(img)
    chunks.append(fourCC.data(using: .ascii)!)
    appendUInt32BE(UInt32(8 + png.count), to: &chunks)
    chunks.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
appendUInt32BE(UInt32(8 + chunks.count), to: &icns)
icns.append(chunks)

let icnsURL = outResources.appendingPathComponent("AppIcon.icns")
try icns.write(to: icnsURL, options: .atomic)

let preview = try pngData(renderIcon(size: 512))
try preview.write(to: buildDir.appendingPathComponent("AppIcon-preview.png"), options: .atomic)
print("Generated \(icnsURL.path) (\(icns.count) bytes)")
