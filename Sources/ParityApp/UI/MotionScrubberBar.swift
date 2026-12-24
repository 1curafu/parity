import ParityCore
import SwiftUI

/// Minimalist bottom 120Hz Motion & Spring Scrubber dock with per-frame divergence sparkline,
/// Peak-overshoot jump, A-B loop markers, Track B offset sync, and Live Recording.
struct MotionScrubberBar: View {
    @Bindable var viewModel: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var speedNS
    @State private var recordPulse = false
    private let speeds: [Double] = [0.1, 0.25, 0.5, 1.0]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                // Transport
                HStack(spacing: 3) {
                    transportIcon("backward.frame.fill", accessibility: "Previous Frame", help: "Previous Frame (,)") {
                        viewModel.stepFrame(by: -1)
                    }
                    Button {
                        viewModel.togglePlayback()
                    } label: {
                        Image(systemName: viewModel.isPlayingTimeline ? "pause.fill" : "play.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(ParityTheme.primaryActionInk)
                            .frame(width: 26, height: 22)
                            .background(ParityTheme.primaryActionFill)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 5, scaleAmount: 0.92))
                    .disabled(viewModel.timeline.frameCount <= 1)
                    .opacity(viewModel.timeline.frameCount <= 1 ? 0.35 : 1)
                    .accessibilityLabel(viewModel.isPlayingTimeline ? "Pause Motion Playback" : "Play Motion Sequence")
                    .help("Play / Pause (Space)")

                    transportIcon("forward.frame.fill", accessibility: "Next Frame", help: "Next Frame (.)") {
                        viewModel.stepFrame(by: 1)
                    }
                }

                Text(String(
                    format: "%03d/%03d · %.0ffps",
                    viewModel.timeline.currentFrame,
                    max(0, viewModel.timeline.frameCount - 1),
                    viewModel.timeline.fps
                ))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(ParityTheme.textSecondary)
                .fixedSize()

                // Speed pills
                HStack(spacing: 2) {
                    ForEach(speeds, id: \.self) { speed in
                        let selected = abs(viewModel.playbackSpeed - speed) < 0.01
                        Button {
                            withAnimation(ParityMotion.tab) {
                                viewModel.playbackSpeed = speed
                            }
                        } label: {
                            Text(speed == 1.0 ? "1×" : String(format: "%g×", speed))
                                .font(.system(size: 10, weight: selected ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(selected ? ParityTheme.textPrimary : ParityTheme.textTertiary)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 3)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(ParityTheme.activePillBG)
                                            .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                            .matchedGeometryEffect(id: "speedPill", in: speedNS)
                                    }
                                }
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 4, active: selected))
                    }
                }
                .animation(ParityMotion.tab, value: viewModel.playbackSpeed)

                // Loop In / Out / Peak
                HStack(spacing: 3) {
                    miniPillButton("In", active: viewModel.timeline.loopStart != nil, help: "Set Loop In (I)") {
                        viewModel.setLoopIn()
                    }
                    miniPillButton("Out", active: viewModel.timeline.loopEnd != nil, help: "Set Loop Out (O)") {
                        viewModel.setLoopOut()
                    }
                    if viewModel.timeline.loopStart != nil || viewModel.timeline.loopEnd != nil {
                        miniPillButton("×", active: false, help: "Clear Loop Range (L)") {
                            viewModel.clearLoopRange()
                        }
                    }
                    miniPillButton("Peak", active: false, help: "Jump to highest motion-divergence frame") {
                        viewModel.jumpToPeakDivergenceFrame()
                    }
                }
                .fixedSize()
                .disabled(viewModel.timeline.frameCount <= 1)
                .opacity(viewModel.timeline.frameCount <= 1 ? 0.35 : 1)

                Spacer(minLength: 4)

                // Track B offset + Sync Start
                HStack(spacing: 4) {
                    Text("B")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(ParityTheme.buildAccent)

                    Button { viewModel.nudgeTrackBOffset(by: -1) } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 19, height: 19)
                            .background(ParityTheme.hoverBG)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 4, accent: ParityTheme.buildAccent, scaleAmount: 0.89))
                    .accessibilityLabel("Shift Track B Back 1 Frame")

                    Text("\(viewModel.timeline.frameOffsetB >= 0 ? "+" : "")\(viewModel.timeline.frameOffsetB)f")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ParityTheme.textPrimary)
                        .frame(minWidth: 26)

                    Button { viewModel.nudgeTrackBOffset(by: 1) } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 19, height: 19)
                            .background(ParityTheme.hoverBG)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 4, accent: ParityTheme.buildAccent, scaleAmount: 0.89))
                    .accessibilityLabel("Shift Track B Forward 1 Frame")

                    Button {
                        viewModel.autoAlignMotionStart()
                    } label: {
                        Text("Sync Start")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(ParityTheme.textPrimary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(ParityTheme.hoverBG)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, accent: ParityTheme.buildAccent, scaleAmount: 0.955))
                    .fixedSize()
                    .disabled(viewModel.timeline.framesA.count < 2 || viewModel.timeline.framesB.count < 2)
                    .opacity(viewModel.timeline.framesA.count < 2 || viewModel.timeline.framesB.count < 2 ? 0.35 : 1)
                    .help("Auto-Align Motion Start (⇧⌘M)")
                }

                // Live record toggle
                Button {
                    viewModel.toggleLiveRecording()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(viewModel.isRecordingLive ? Color.white : ParityTheme.statusBad)
                            .frame(width: 6, height: 6)
                            .opacity(viewModel.isRecordingLive && recordPulse ? 0.38 : 1.0)
                        Text(viewModel.isRecordingLive ? "Stop" : "Rec")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(viewModel.isRecordingLive ? Color.white : ParityTheme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(viewModel.isRecordingLive ? ParityTheme.statusBad : ParityTheme.hoverBG)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .animation(ParityMotion.micro, value: viewModel.isRecordingLive)
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, accent: ParityTheme.statusBad, scaleAmount: 0.95))
                .fixedSize()
                .onChange(of: viewModel.isRecordingLive) { _, recording in
                    if recording && !ParityMotion.reduceMotion {
                        withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                            recordPulse = true
                        }
                    } else {
                        withAnimation(ParityMotion.micro) {
                            recordPulse = false
                        }
                    }
                }
                .accessibilityLabel(viewModel.isRecordingLive ? "Stop Live Recording" : "Record Live Motion Buffer")
                .help("Record Live Motion Buffer (R)")
            }

            if !viewModel.timeline.hasFrames && !viewModel.isRecordingLive {
                HStack(spacing: 7) {
                    Image(systemName: "film")
                        .font(.system(size: 10.5))
                        .foregroundStyle(ParityTheme.textTertiary)
                    Text("Drop MP4, MOV, or animated GIF — or attach a Live Window and press Rec to capture a frame-by-frame motion buffer.")
                        .font(.system(size: 11))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                dualTrackWithSparkline
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(ParityTheme.chromeBG)
    }

    private var dualTrackWithSparkline: some View {
        let count = max(1, viewModel.timeline.frameCount)
        let maxIdx = max(1, count - 1)
        let curve = viewModel.timelineDiffCurve

        return GeometryReader { geo in
            let w = max(1, geo.size.width)
            let progress = CGFloat(viewModel.timeline.currentFrame) / CGFloat(maxIdx)
            let playheadX = progress * w
            let shiftFraction = CGFloat(-viewModel.timeline.frameOffsetB) / CGFloat(maxIdx)

            ZStack(alignment: .leading) {
                if viewModel.timeline.loopStart != nil || viewModel.timeline.loopEnd != nil {
                    let s = CGFloat(viewModel.timeline.loopStart ?? 0) / CGFloat(maxIdx)
                    let e = CGFloat(viewModel.timeline.loopEnd ?? maxIdx) / CGFloat(maxIdx)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(ParityTheme.refAccent.opacity(0.12))
                        .frame(width: max(4, (e - s) * w), height: 36)
                        .offset(x: s * w)
                }

                VStack(spacing: 3) {
                    Canvas { ctx, size in
                        guard curve.count >= 2 else { return }
                        let maxVal = max(0.001, curve.max() ?? 0.001)
                        var fillPath = Path()
                        var linePath = Path()
                        var peakPoint: CGPoint?
                        var peakScore: Double = 0

                        for (i, val) in curve.enumerated() {
                            let x = CGFloat(i) / CGFloat(curve.count - 1) * size.width
                            let norm = CGFloat(val / maxVal)
                            let y = size.height - norm * (size.height - 3) - 1.5
                            if val > peakScore {
                                peakScore = val
                                peakPoint = CGPoint(x: x, y: y)
                            }
                            if i == 0 {
                                fillPath.move(to: CGPoint(x: x, y: size.height))
                                fillPath.addLine(to: CGPoint(x: x, y: y))
                                linePath.move(to: CGPoint(x: x, y: y))
                            } else {
                                fillPath.addLine(to: CGPoint(x: x, y: y))
                                linePath.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                        fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
                        fillPath.closeSubpath()

                        let grad = Gradient(colors: [
                            ParityTheme.statusBad.opacity(0.32),
                            ParityTheme.buildAccent.opacity(0.10),
                            Color.clear
                        ])
                        ctx.fill(
                            fillPath,
                            with: .linearGradient(
                                grad,
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: 0, y: size.height)
                            )
                        )
                        ctx.stroke(linePath, with: .color(ParityTheme.statusBad.opacity(0.85)), lineWidth: 1.35)

                        if let pt = peakPoint, peakScore > 0.002 {
                            let halo = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                            ctx.fill(Path(ellipseIn: halo), with: .color(ParityTheme.statusBad.opacity(0.24)))
                            let dot = CGRect(x: pt.x - 2, y: pt.y - 2, width: 4, height: 4)
                            ctx.fill(Path(ellipseIn: dot), with: .color(ParityTheme.statusBad))
                        }
                    }
                    .frame(height: 18)

                    // Track A
                    Capsule()
                        .fill(ParityTheme.subtleFill)
                        .overlay(alignment: .leading) {
                            if !viewModel.timeline.framesA.isEmpty {
                                Capsule().fill(ParityTheme.refAccent.opacity(0.85))
                            }
                        }
                        .frame(height: 3.5)

                    // Track B (glides smoothly when Sync Start or offset changes)
                    Capsule()
                        .fill(ParityTheme.subtleFill)
                        .overlay(alignment: .leading) {
                            if !viewModel.timeline.framesB.isEmpty {
                                Capsule()
                                    .fill(ParityTheme.buildAccent.opacity(0.85))
                                    .offset(x: shiftFraction * w)
                                    .animation(ParityMotion.tab, value: viewModel.timeline.frameOffsetB)
                            }
                        }
                        .frame(height: 3.5)
                        .clipped()
                }

                // Architectural Playhead needle + top cap (1:1 immediate frame tracking)
                VStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(ParityTheme.textPrimary)
                        .frame(width: 7, height: 4.5)
                    Rectangle()
                        .fill(ParityTheme.textPrimary)
                        .frame(width: 1.5, height: 30)
                }
                .offset(x: min(max(0, playheadX - 3.5), w - 7))
                .transaction { $0.animation = nil }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        viewModel.stopPlayback()
                        let frac = min(max(value.location.x / w, 0), 1)
                        viewModel.seekFrame(to: Int((frac * CGFloat(maxIdx)).rounded()))
                    }
            )
        }
        .frame(height: 36)
    }

    private func miniPillButton(_ title: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? ParityTheme.refAccent : ParityTheme.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background(active ? ParityTheme.refAccent.opacity(0.14) : ParityTheme.hoverBG)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .animation(ParityMotion.micro, value: active)
        }
        .buttonStyle(ParityTactileButtonStyle(
            kind: .surface,
            cornerRadius: 4,
            accent: active ? ParityTheme.refAccent : nil,
            scaleAmount: 0.93
        ))
        .help(help)
    }

    private func transportIcon(_ symbol: String, accessibility: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(ParityTheme.textSecondary)
                .frame(width: 24, height: 22)
                .background(ParityTheme.hoverBG)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, scaleAmount: 0.91))
        .disabled(viewModel.timeline.frameCount <= 1)
        .opacity(viewModel.timeline.frameCount <= 1 ? 0.35 : 1)
        .accessibilityLabel(accessibility)
        .help(help)
    }
}
