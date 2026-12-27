import CoreGraphics
import Foundation

/// The example in the app: a made-up ticket screen and a build of it with ordinary mistakes.
/// Everything the app says about it is measured from these pixels like in any other picture.
public enum ExamplePair {
    public static let name = "Example"
    public static let scale = 2.0
    public static let fps = 60.0
    static let frameCount = 48
    /// The build starts this many frames late: 50 ms.
    static let delay = 3

    public static func make() -> (design: [CapturedFrame], build: [CapturedFrame]) {
        (frames(isBuild: false), frames(isBuild: true))
    }

    private static func frames(isBuild: Bool) -> [CapturedFrame] {
        let start = 6 + (isBuild ? delay : 0), duration = 26.0
        // Frames before and after the movement are the same picture and share its memory.
        var cache: [Double: PixelBuffer] = [:]
        return (0..<frameCount).map { frame in
            let t = min(max(Double(frame - start) / duration, 0), 1)
            let progress = 1 - pow(1 - t, 4)
            let buffer = cache[progress] ?? render(isBuild: isBuild, progress: progress)
            cache[progress] = buffer
            return CapturedFrame(id: frame, timestampSeconds: Double(frame) / fps, buffer: buffer)
        }
    }

    private static func render(isBuild: Bool, progress: Double) -> PixelBuffer {
        let width = 780, height = 1240
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { raw in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let ctx = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            // Points, from the top left.
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: scale, y: -scale)
            draw(ctx, isBuild: isBuild, progress: CGFloat(progress))
        }
        return PixelBuffer(width: width, height: height, bytes: bytes)
    }

    private static func draw(_ ctx: CGContext, isBuild: Bool, progress: CGFloat) {
        typealias Draw = DemoPairGenerator
        let ink = Draw.cgColor(0x1F1B16), soft = Draw.cgColor(0x6E675E)
        func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: Draw.FontWeight = .regular, _ color: CGColor) {
            Draw.drawText(ctx, text: string, at: CGPoint(x: x, y: y), fontSize: size, weight: weight, color: color)
        }

        ctx.setFillColor(Draw.cgColor(0xF7F3EC))
        ctx.fill(CGRect(x: 0, y: 0, width: 390, height: 620))
        text("Your ticket", 24, 40, 30, .bold, ink)
        text("Friday, 14 August", 24, 80, 16, .regular, soft)

        // The ticket comes up from below while it appears.
        ctx.saveGState()
        ctx.setAlpha(progress)
        ctx.translateBy(x: 0, y: (1 - progress) * 64)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        Draw.fillRoundedRect(ctx, rect: CGRect(x: 24, y: 124, width: 342, height: 284), radius: 20, color: Draw.cgColor(0xFFFFFF))
        text("08:33", 48, 150, 34, .bold, ink)
        text("Harbour", 48, 194, 17, .medium, ink)
        text("11:50", 256, 150, 34, .bold, ink)
        text("Old Town", 256, 194, 17, .medium, ink)
        ctx.setStrokeColor(Draw.cgColor(0xCFC7BB))
        ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: 158, y: 168))
        ctx.addLine(to: CGPoint(x: 236, y: 168))
        ctx.strokePath()

        // A slightly weaker green: easy to miss, and the ruler can hide it.
        Draw.fillRoundedRect(ctx, rect: CGRect(x: 48, y: 236, width: 92, height: 32), radius: 16, color: Draw.cgColor(isBuild ? 0xDCEBDD : 0xD3EBD6))
        text("On time", 65, 243, 16, .medium, Draw.cgColor(0x1D5B33))

        ctx.setStrokeColor(Draw.cgColor(0xE4DDD2))
        ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: 48, y: 292))
        ctx.addLine(to: CGPoint(x: 342, y: 292))
        ctx.strokePath()
        for (index, item) in [("Platform", "9"), ("Car", "3"), ("Seat", isBuild ? "14" : "41")].enumerated() {
            let x = 48 + CGFloat(index) * 112
            text(item.0, x, 314, 15, .regular, soft)
            text(item.1, x, 338, 28, .bold, ink)
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()

        // Moved, darker and with sharper corners.
        let button = isBuild ? CGRect(x: 30, y: 440, width: 342, height: 56) : CGRect(x: 24, y: 436, width: 342, height: 56)
        Draw.fillRoundedRect(ctx, rect: button, radius: isBuild ? 8 : 16, color: Draw.cgColor(isBuild ? 0xA8381B : 0xC2481F))
        text("Show ticket", button.minX + 122, button.minY + 18, 18, .medium, Draw.cgColor(0xFFFFFF))

        // Paler and harder to read.
        text("Free to change until 08:00", 100, 524, 16, .regular, isBuild ? Draw.cgColor(0xB3ABA0) : soft)
    }
}
