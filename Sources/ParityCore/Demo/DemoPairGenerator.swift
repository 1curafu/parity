import CoreGraphics
import CoreText
import Foundation

public struct DemoPairBundle: Sendable {
    public let referenceFrames: [CapturedFrame]
    public let buildFrames: [CapturedFrame]
    public let suggestedAnnotations: [AnnotationItem]
    public let fps: Double
}

/// Procedurally renders a crisp Retina UI prototype (Reference A) and a subtly buggy
/// live build (Build B) — including a 36-frame spring entrance sequence where Build B
/// starts 3 frames late and overshoots — so users can test every Parity feature instantly.
public enum DemoPairGenerator {
    public static func generate(
        width: Int = 960,
        height: Int = 680,
        frameCount: Int = 36,
        fps: Double = 60.0
    ) -> DemoPairBundle {
        let safeW = max(160, width)
        let safeH = max(120, height)
        let safeFrames = max(1, frameCount)
        let safeFPS = fps.isFinite ? max(1.0, fps) : 60.0

        var framesA: [CapturedFrame] = []
        var framesB: [CapturedFrame] = []
        framesA.reserveCapacity(safeFrames)
        framesB.reserveCapacity(safeFrames)

        let lagScale = max(1, Int((safeFPS / 60.0).rounded()))
        let startA = 4 * lagScale
        let startB = 7 * lagScale
        let settleMargin = 4 * lagScale
        let blendFrames = 5 * lagScale

        for i in 0..<safeFrames {
            let t = Double(i) / safeFPS
            let settleEnd = max(0, safeFrames - settleMargin)
            let settleStart = max(0, settleEnd - blendFrames)
            let rawA = springCriticallyDamped(time: max(0, Double(i - startA) / safeFPS), stiffness: 210)
            let rawB = springUnderdamped(time: max(0, Double(i - startB) / safeFPS), stiffness: 240, dampingRatio: 0.56)

            let progA: Double
            let progB: Double
            if safeFrames == 1 || i >= settleEnd {
                progA = 1.0
                progB = 1.0
            } else if i > settleStart {
                let u = Double(i - settleStart) / Double(max(1, settleEnd - settleStart))
                let smooth = u * u * (3.0 - 2.0 * u)
                progA = rawA + (1.0 - rawA) * smooth
                progB = rawB + (1.0 - rawB) * smooth
            } else {
                progA = rawA
                progB = rawB
            }

            let bufA = renderCardFrame(width: safeW, height: safeH, progress: progA, isBuggyBuild: false)
            let bufB = renderCardFrame(width: safeW, height: safeH, progress: progB, isBuggyBuild: true)

            framesA.append(CapturedFrame(id: i, timestampSeconds: t, buffer: bufA))
            framesB.append(CapturedFrame(id: i, timestampSeconds: t, buffer: bufB))
        }

        // Compute pixel-exact annotation boxes directly from the card layout constants.
        let finalA = framesA.last!.buffer
        let finalB = framesB.last!.buffer
        let cardW = 520.0
        let cardH = 430.0
        let cardX = (Double(safeW) - cardW) * 0.5
        let cardY = (Double(safeH) - cardH) * 0.5
        let invW = 1.0 / Double(safeW)
        let invH = 1.0 / Double(safeH)

        let ctaRect = NormalizedRect(
            x: (cardX + 26) * invW,
            y: (cardY + 316) * invH,
            width: (cardW - 46) * invW,
            height: 70 * invH
        ).clampedToUnit()
        let badgeRect = NormalizedRect(
            x: (cardX + cardW - 160) * invW,
            y: (cardY + 30) * invH,
            width: 134 * invW,
            height: 44 * invH
        ).clampedToUnit()

        let ctaMetrics = DiffAnalyzer.analyzeRegion(reference: finalA, build: finalB, rect: ctaRect)
        let badgeMetrics = DiffAnalyzer.analyzeRegion(reference: finalA, build: finalB, rect: badgeRect)

        let annotations = [
            AnnotationItem(
                index: 1,
                title: "CTA shifted & wrong token",
                note: "Button is shifted +6px right / +4px down, radius is 10px instead of 16px, and accent fill drifted from sky cyan to royal blue.",
                severity: .critical,
                rect: ctaRect,
                metrics: ctaMetrics,
                frameIndex: safeFrames - 1
            ),
            AnnotationItem(
                index: 2,
                title: "Status badge tint & offset",
                note: "Live badge dot is misaligned vertically by 3px and uses amber instead of emerald.",
                severity: .visual,
                rect: badgeRect,
                metrics: badgeMetrics,
                frameIndex: safeFrames - 1
            ),
        ]

        return DemoPairBundle(
            referenceFrames: framesA,
            buildFrames: framesB,
            suggestedAnnotations: annotations,
            fps: safeFPS
        )
    }

    /// Fast 2-frame static demo pair for headless CLI `parity demo` (avoids 70 unnecessary CG renders).
    public static func generateStaticPair(width: Int = 960, height: Int = 680) -> DemoPairBundle {
        generate(width: width, height: height, frameCount: 1, fps: 60.0)
    }

    private static func springCriticallyDamped(time t: Double, stiffness: Double) -> Double {
        guard t > 0 else { return 0 }
        let omega = sqrt(stiffness)
        let value = 1.0 - (1.0 + omega * t) * exp(-omega * t)
        return min(1.0, max(0.0, value))
    }

    private static func springUnderdamped(time t: Double, stiffness: Double, dampingRatio zeta: Double) -> Double {
        guard t > 0 else { return 0 }
        let omega0 = sqrt(stiffness)
        let omegaD = omega0 * sqrt(max(0.01, 1.0 - zeta * zeta))
        let decay = exp(-zeta * omega0 * t)
        let value = 1.0 - decay * (cos(omegaD * t) + (zeta * omega0 / omegaD) * sin(omegaD * t))
        return value
    }

    private static func renderCardFrame(
        width: Int,
        height: Int,
        progress: Double,
        isBuggyBuild: Bool
    ) -> PixelBuffer {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: height * bytesPerRow)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return }

            // Flip to top-left origin for crisp UI coordinates.
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)

            // Studio canvas background
            ctx.setFillColor(cgColor(0x0B0D12))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

            // Subtle ambient grid lines
            ctx.setStrokeColor(cgColor(0x181C26, alpha: 0.7))
            ctx.setLineWidth(1)
            for x in stride(from: 40, to: width, by: 40) {
                ctx.move(to: CGPoint(x: x, y: 0))
                ctx.addLine(to: CGPoint(x: x, y: height))
            }
            for y in stride(from: 40, to: height, by: 40) {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: width, y: y))
            }
            ctx.strokePath()

            // Animated card Y offset (slides up 54px into resting position; buggy build overshoots!)
            let slideY = CGFloat((1.0 - progress) * 54.0)
            let cardW: CGFloat = 520
            let cardH: CGFloat = 430
            let cardX = (CGFloat(width) - cardW) * 0.5
            let cardY = (CGFloat(height) - cardH) * 0.5 + slideY

            let cardRect = CGRect(x: cardX, y: cardY, width: cardW, height: cardH)
            let cardRadius: CGFloat = isBuggyBuild ? 22 : 26

            // Soft drop shadow
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 36, color: cgColor(0x000000, alpha: 0.55))
            fillRoundedRect(ctx, rect: cardRect, radius: cardRadius, color: cgColor(0x141720))
            ctx.restoreGState()

            // Card hairline border
            strokeRoundedRect(ctx, rect: cardRect, radius: cardRadius, lineWidth: 1.5, color: cgColor(0x2A3040))

            // Header icon tile
            let iconRect = CGRect(x: cardX + 32, y: cardY + 32, width: 44, height: 44)
            fillRoundedRect(ctx, rect: iconRect, radius: 12, color: cgColor(0x1E2636))
            strokeRoundedRect(ctx, rect: iconRect, radius: 12, lineWidth: 1, color: cgColor(0x38BDF8, alpha: 0.35))
            // Geometric glyph inside icon
            let innerA = CGRect(x: iconRect.minX + 11, y: iconRect.minY + 12, width: 9, height: 20)
            let innerB = CGRect(x: iconRect.minX + 24, y: iconRect.minY + 12, width: 9, height: 20)
            fillRoundedRect(ctx, rect: innerA, radius: 3, color: cgColor(0x38BDF8))
            fillRoundedRect(ctx, rect: innerB, radius: 3, color: cgColor(0xF59E0B))

            // Title & subtitle
            drawText(
                ctx,
                text: "Production Deploy",
                at: CGPoint(x: cardX + 92, y: cardY + 34),
                fontSize: 22,
                weight: .semibold,
                color: cgColor(0xF3F5F8)
            )
            drawText(
                ctx,
                text: "release/v2.4.0 · arm64-apple-macos",
                at: CGPoint(x: cardX + 92, y: cardY + 62),
                fontSize: 13.5,
                weight: .regular,
                color: isBuggyBuild ? cgColor(0x525866) : cgColor(0x8D97AB)
            )

            // Status pill (Bug #2: tint & dot vertical offset)
            let badgeRect = CGRect(x: cardX + cardW - 154, y: cardY + 36, width: 122, height: 32)
            fillRoundedRect(
                ctx,
                rect: badgeRect,
                radius: 16,
                color: isBuggyBuild ? cgColor(0x2B2114) : cgColor(0x122A22)
            )
            strokeRoundedRect(
                ctx,
                rect: badgeRect,
                radius: 16,
                lineWidth: 1,
                color: isBuggyBuild ? cgColor(0xF59E0B, alpha: 0.45) : cgColor(0x34D399, alpha: 0.45)
            )
            let dotY = badgeRect.minY + (isBuggyBuild ? 15 : 12)
            let dotRect = CGRect(x: badgeRect.minX + 14, y: dotY, width: 8, height: 8)
            ctx.setFillColor(isBuggyBuild ? cgColor(0xF59E0B) : cgColor(0x34D399))
            ctx.fillEllipse(in: dotRect)
            drawText(
                ctx,
                text: "120Hz Ready",
                at: CGPoint(x: badgeRect.minX + 29, y: badgeRect.minY + 9),
                fontSize: 12,
                weight: .medium,
                color: isBuggyBuild ? cgColor(0xFCD34D) : cgColor(0x6EE7B7)
            )

            // Divider
            ctx.setFillColor(cgColor(0x232836))
            ctx.fill(CGRect(x: cardX + 32, y: cardY + 102, width: cardW - 64, height: 1))

            // 3 Metrics cards
            let metrics: [(String, String)] = [
                ("MATCH RATE", "99.98%"),
                ("FRAME TIME", "8.3 ms"),
                ("REGRESSIONS", "0"),
            ]
            let tileW: CGFloat = 142
            let tileGap: CGFloat = 15
            for (idx, metric) in metrics.enumerated() {
                let tx = cardX + 32 + CGFloat(idx) * (tileW + tileGap)
                let ty = cardY + 126
                let tRect = CGRect(x: tx, y: ty, width: tileW, height: 88)
                fillRoundedRect(ctx, rect: tRect, radius: 14, color: cgColor(0x1A1E2A))
                strokeRoundedRect(ctx, rect: tRect, radius: 14, lineWidth: 1, color: cgColor(0x282E3F))
                drawText(ctx, text: metric.0, at: CGPoint(x: tx + 14, y: ty + 15), fontSize: 10.5, weight: .semibold, color: cgColor(0x7C869B))
                drawText(ctx, text: metric.1, at: CGPoint(x: tx + 14, y: ty + 42), fontSize: 22, weight: .bold, color: cgColor(0xF3F5F8))
            }

            // Progress bar section
            let barLabelY = cardY + 244
            drawText(ctx, text: "Shader Pipeline & Verification", at: CGPoint(x: cardX + 32, y: barLabelY), fontSize: 13, weight: .medium, color: cgColor(0xC2CAD9))
            drawText(ctx, text: "100%", at: CGPoint(x: cardX + cardW - 68, y: barLabelY), fontSize: 13, weight: .semibold, color: cgColor(0x38BDF8))

            let trackRect = CGRect(x: cardX + 32, y: barLabelY + 26, width: cardW - 64, height: 10)
            fillRoundedRect(ctx, rect: trackRect, radius: 5, color: cgColor(0x1E2330))
            let fillProgress = min(1.0, max(0.05, progress))
            let fillRect = CGRect(x: trackRect.minX, y: trackRect.minY, width: trackRect.width * CGFloat(fillProgress), height: 10)
            fillRoundedRect(ctx, rect: fillRect, radius: 5, color: cgColor(0x38BDF8))

            // Primary CTA Button (Bug #1: shifted +6px X, +4px Y, wrong corner radius & color token!)
            let ctaShiftX: CGFloat = isBuggyBuild ? 6 : 0
            let ctaShiftY: CGFloat = isBuggyBuild ? 4 : 0
            let ctaRect = CGRect(
                x: cardX + 32 + ctaShiftX,
                y: cardY + 322 + ctaShiftY,
                width: cardW - 64,
                height: 54
            )
            let ctaRadius: CGFloat = isBuggyBuild ? 10 : 16
            let ctaFill = isBuggyBuild ? cgColor(0x2563EB) : cgColor(0x38BDF8)
            let ctaTextColor = isBuggyBuild ? cgColor(0xFFFFFF) : cgColor(0x061018)
            fillRoundedRect(ctx, rect: ctaRect, radius: ctaRadius, color: ctaFill)
            drawText(
                ctx,
                text: "Ship Release to Production",
                at: CGPoint(x: ctaRect.minX + 128, y: ctaRect.minY + 18),
                fontSize: 16,
                weight: .semibold,
                color: ctaTextColor
            )
        }

        PixelBuffer.unpremultiplyInPlace(&bytes)
        return PixelBuffer(width: width, height: height, bytes: bytes)
    }

    private static func cgColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    private static func fillRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, color: CGColor) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    private static func strokeRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, lineWidth: CGFloat, color: CGColor) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
    }

    private enum FontWeight { case regular, medium, semibold, bold }

    private static func drawText(
        _ ctx: CGContext,
        text: String,
        at origin: CGPoint,
        fontSize: CGFloat,
        weight: FontWeight,
        color: CGColor
    ) {
        let fontName: CFString = switch weight {
        case .regular: "HelveticaNeue" as CFString
        case .medium: "HelveticaNeue-Medium" as CFString
        case .semibold: "HelveticaNeue-Medium" as CFString
        case .bold: "HelveticaNeue-Bold" as CFString
        }
        let font = CTFontCreateWithName(fontName, fontSize, nil)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color,
        ]
        let attributed = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attributed)

        ctx.saveGState()
        // Un-flip locally for CoreText baseline rendering
        ctx.translateBy(x: origin.x, y: origin.y + fontSize * 0.85)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
