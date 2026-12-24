import ParityCore
import SwiftUI

/// Describes an active background operation shown in the studio loading HUD.
struct LoadingActivity: Equatable {
    let title: String
    let subtitle: String
}

/// Signature Parity dual-bar motion loader: pauses TimelineView automatically under Reduce Motion.
struct ParityDualBarLoader: View {
    var barWidth: CGFloat = 5
    var barHeight: CGFloat = 15
    var spacing: CGFloat = 3.5
    var amplitude: CGFloat = 3.0
    var monochrome: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let paused = reduceMotion || ParityMotion.reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: paused)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let phase = paused ? 0.0 : alignedWave(t: t, period: 1.25)
            let offset = CGFloat(phase) * amplitude

            HStack(spacing: spacing) {
                RoundedRectangle(cornerRadius: barWidth * 0.38, style: .continuous)
                    .fill(monochrome ? ParityTheme.textPrimary : ParityTheme.refAccent)
                    .frame(width: barWidth, height: barHeight)
                    .offset(y: -offset)

                RoundedRectangle(cornerRadius: barWidth * 0.38, style: .continuous)
                    .fill(monochrome ? ParityTheme.textSecondary.opacity(0.6) : ParityTheme.buildAccent)
                    .frame(width: barWidth, height: barHeight)
                    .offset(y: offset)
            }
            .frame(height: barHeight + amplitude * 2.2)
        }
    }

    private func alignedWave(t: Double, period: Double) -> Double {
        let raw = sin((t / period) * .pi * 2.0)
        return raw * raw * raw
    }
}

/// Crisp ~0.26s studio launch reveal: instantly dismissible on click, restrained optical depth.
struct StudioLaunchCurtainView: View {
    let aligned: Bool
    let progress: CGFloat
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        ZStack {
            ParityTheme.canvasBG
                .ignoresSafeArea()

            VStack(spacing: 20) {
                ParityBrandMark(size: 66, aligned: aligned, showReticle: true)
                    .scaleEffect(aligned ? 1.0 : 0.95)

                VStack(spacing: 4) {
                    Text("Parity")
                        .font(.system(size: 25, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(ParityTheme.textPrimary)

                    Text("120Hz Visual & Motion Diff Studio")
                        .font(.system(size: 12))
                        .foregroundStyle(ParityTheme.textSecondary)
                }
                .opacity(aligned ? 1.0 : 0.0)
                .offset(y: aligned ? 0 : 4)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(ParityTheme.hairline)
                        .frame(width: 116, height: 2)

                    Capsule()
                        .fill(ParityTheme.brandGradient)
                        .frame(width: max(10, 116 * min(max(progress, 0), 1)), height: 2)
                }
                .padding(.top, 2)
            }
            .animation(ParityMotion.panel, value: aligned)
            .animation(.easeOut(duration: ParityMotion.reduceMotion ? 0.08 : 0.22), value: progress)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onDismiss?()
        }
    }
}

/// Floating studio loading card with optional Cancel button (Esc) so slow network/video loads never trap the user.
struct StudioLoadingOverlay: View {
    let activity: LoadingActivity
    var onCancel: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            ParityTheme.canvasBG
                .opacity(colorScheme == .light ? 0.90 : 0.92)
                .ignoresSafeArea()

            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(ParityTheme.subtleFill)
                        .frame(width: 36, height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
                        )

                    ParityDualBarLoader(barWidth: 4.5, barHeight: 14, spacing: 3.5, amplitude: 2.8, monochrome: false)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(activity.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)

                    Text(activity.subtitle)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .lineLimit(1)
                }

                if let onCancel {
                    Button {
                        onCancel()
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ParityTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, scaleAmount: 0.94))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(ParityTheme.elevatedBG)
                    .shadow(color: .black.opacity(colorScheme == .light ? 0.14 : 0.48), radius: 20, y: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.75)
            )
        }
        .allowsHitTesting(true)
    }
}
