import ParityCore
import SwiftUI

/// Compact precision 8× nearest-neighbor pixel loupe with A/B tags, luminance-adaptive pixel grid,
/// straight sRGB #HEX (with alpha when translucent), and live studio ΔE threshold comparison.
struct PixelLoupeHUD: View {
    let sample: LoupeSample
    let cursorPoint: CGPoint
    let viewportSize: CGSize
    let thresholdDeltaE: Double
    var isEngineerMode: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    private let hudWidth: CGFloat = 232
    private var hudHeight: CGFloat { isEngineerMode ? 152 : 132 }

    var body: some View {
        let isDiff = isEngineerMode
            ? (thresholdDeltaE <= 0 ? (sample.deltaE > 1e-4) : (sample.deltaE >= thresholdDeltaE))
            : HumanTelemetryFormatter.loupeIsDifferent(deltaE: sample.deltaE, thresholdDeltaE: thresholdDeltaE)

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                pixelPatchView(patch: sample.patchA, tag: "A", dot: ParityTheme.refAccent)
                pixelPatchView(patch: sample.patchB, tag: "B", dot: ParityTheme.buildAccent)
            }

            VStack(spacing: 3.5) {
                if isEngineerMode {
                    HStack {
                        Text("\(sample.pixelX), \(sample.pixelY) px")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(ParityTheme.textSecondary)
                        Spacer()
                        Text(String(format: "ΔE %.1f", sample.deltaE))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(isDiff ? ParityTheme.statusBad : ParityTheme.statusGood)
                    }

                    HStack {
                        colorReadout(color: sample.colorA)
                        Spacer()
                        colorReadout(color: sample.colorB)
                    }
                } else {
                    HStack {
                        Text(HumanTelemetryFormatter.loupeVerdict(deltaE: sample.deltaE, thresholdDeltaE: thresholdDeltaE))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(isDiff ? ParityTheme.statusBad : ParityTheme.statusGood)
                        Spacer()
                        HStack(spacing: 4) {
                            Circle()
                                .fill(ParityTheme.color(for: sample.colorA))
                                .frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(ParityTheme.textTertiary)
                            Circle()
                                .fill(ParityTheme.color(for: sample.colorB))
                                .frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))
                        }
                    }
                }
            }
        }
        .padding(8)
        .frame(width: hudWidth)
        .background {
            ZStack {
                ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                ParityTheme.hudGlassBG
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .shadow(color: .black.opacity(colorScheme == .light ? 0.12 : 0.50), radius: colorScheme == .light ? 7 : 12, y: colorScheme == .light ? 2 : 4)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.75)
        )
        .position(clampedPosition)
        .allowsHitTesting(false)
    }

    private var clampedPosition: CGPoint {
        let bottomClearance: CGFloat = 72
        let safeMaxY = max(hudHeight * 0.5 + 10, viewportSize.height - bottomClearance - hudHeight * 0.5)
        let offsetX: CGFloat = (cursorPoint.x + hudWidth + 24 > viewportSize.width)
            ? -(hudWidth * 0.5 + 18)
            : (hudWidth * 0.5 + 18)
        let offsetY: CGFloat = (cursorPoint.y + hudHeight + 22 > viewportSize.height - bottomClearance)
            ? -(hudHeight * 0.5 + 18)
            : (hudHeight * 0.5 + 14)

        let x = min(max(cursorPoint.x + offsetX, hudWidth * 0.5 + 10), max(hudWidth * 0.5 + 10, viewportSize.width - hudWidth * 0.5 - 10))
        let y = min(max(cursorPoint.y + offsetY, hudHeight * 0.5 + 10), safeMaxY)
        return CGPoint(x: x, y: y)
    }

    private func pixelPatchView(patch: [RGBAColor], tag: String, dot: Color) -> some View {
        let midIdx = (patch.count / 2)
        let centerLuma = patch.indices.contains(midIdx)
            ? ColorMath.relativeLuminance(patch[midIdx])
            : 0.2
        let gridColor = centerLuma > 0.45 ? Color.black.opacity(0.14) : Color.white.opacity(0.12)

        return ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                let n = sample.patchSize
                let cellW = size.width / CGFloat(n)
                let cellH = size.height / CGFloat(n)
                for row in 0..<n {
                    for col in 0..<n {
                        let c = patch[row * n + col]
                        let rect = CGRect(
                            x: CGFloat(col) * cellW,
                            y: CGFloat(row) * cellH,
                            width: ceil(cellW),
                            height: ceil(cellH)
                        )
                        ctx.fill(Path(rect), with: .color(ParityTheme.color(for: c)))
                    }
                }

                var grid = Path()
                for i in 1..<n {
                    let x = CGFloat(i) * cellW
                    let y = CGFloat(i) * cellH
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: size.height))
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                ctx.stroke(grid, with: .color(gridColor), lineWidth: 0.5)

                let mid = n / 2
                let centerRect = CGRect(x: CGFloat(mid) * cellW, y: CGFloat(mid) * cellH, width: cellW, height: cellH)
                ctx.stroke(Path(centerRect), with: .color(dot), lineWidth: 1.5)
            }

            Text(tag)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(dot)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(ParityTheme.elevatedBG.opacity(0.90))
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .padding(3.5)
        }
        .frame(width: 105, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(ParityTheme.hairline, lineWidth: 0.6)
        )
    }

    private func colorReadout(color: RGBAColor) -> some View {
        let swatchStroke = colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.24)
        return HStack(spacing: 4.5) {
            Circle()
                .fill(ParityTheme.color(for: color))
                .frame(width: 9, height: 9)
                .overlay(Circle().strokeBorder(swatchStroke, lineWidth: 0.75))
            Text(color.displayHex)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(ParityTheme.textPrimary)
        }
    }
}
