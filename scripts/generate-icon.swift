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

/// The Parity icon: an equals sign on white paper. The upper bar matches, so it has faded. The lower one
/// differs: it moved, and it kept its color. That is what the app does.
func renderIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: colorSpace,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    // The grid of macOS icons: a tile of 824 points on a field of 1024.
    let tile = CGRect(x: s * 100 / 1024, y: s * 100 / 1024, width: s * 824 / 1024, height: s * 824 / 1024)
    let radius = tile.width * 0.2237
    let path = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.010), blur: s * 0.026, color: cgColor(0x000000, alpha: 0.30))
    ctx.addPath(path)
    ctx.setFillColor(cgColor(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let paper = CGGradient(colorsSpace: colorSpace, colors: [cgColor(0xFFFFFF), cgColor(0xF3F3F3)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(paper, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

    let isSmall = size <= 32
    /// Small sizes are drawn on whole pixels, or the two bars become one grey spot.
    func place(_ value: CGFloat) -> CGFloat { isSmall ? (value * s / 1024).rounded() : value * s / 1024 }
    func bar(x: CGFloat, y: CGFloat, color: UInt32) {
        let left = place(x), bottom = place(y)
        let rect = CGRect(x: left, y: bottom, width: max(place(x + 432) - left, 1), height: max(place(y + 122) - bottom, isSmall ? 2 : 1))
        let corner = isSmall ? 0 : 20 * s / 1024
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.setFillColor(cgColor(color))
        ctx.fillPath()
    }
    bar(x: 264, y: 556, color: isSmall ? 0xBDBDBD : 0xCFCFCF)
    bar(x: 328, y: 346, color: 0x2457C5)

    // A quiet edge, so that the paper has a border on a white desktop.
    ctx.addPath(path)
    ctx.setStrokeColor(cgColor(0x000000, alpha: 0.10))
    ctx.setLineWidth(max(1, s * 0.004))
    ctx.strokePath()
    ctx.restoreGState()
    return ctx.makeImage()!
}

func pngData(_ image: CGImage) throws -> Data {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    return data
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let outResources = root.appendingPathComponent("Sources/ParityApp/Resources", isDirectory: true)
let buildDir = root.appendingPathComponent(".build", isDirectory: true)
try FileManager.default.createDirectory(at: outResources, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)

// Small sizes have a format of their own inside an icns file. Apple's tool knows it, a hand-made file
// shows noise in lists and in the menu bar.
let iconset = buildDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try pngData(renderIcon(size: points)).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try pngData(renderIcon(size: points * 2)).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let icnsURL = outResources.appendingPathComponent("AppIcon.icns")
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", "-o", icnsURL.path, iconset.path]
try tool.run()
tool.waitUntilExit()
guard tool.terminationStatus == 0 else { fatalError("iconutil failed") }

let preview = try pngData(renderIcon(size: 512))
try preview.write(to: buildDir.appendingPathComponent("AppIcon-preview.png"), options: .atomic)
let assets = root.appendingPathComponent("docs/assets", isDirectory: true)
if FileManager.default.fileExists(atPath: assets.path) {
    try pngData(renderIcon(size: 256)).write(to: assets.appendingPathComponent("parity-icon.png"), options: .atomic)
}
print("Generated \(icnsURL.path)")
