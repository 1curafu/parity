import ParityCore
import SwiftUI

/// Floating frosted-glass Final Cut Pro / QuickTime motion divergence scrubber dock.
/// Strips away 14 cluttered micro-buttons into 6 calm macOS controls (transport, frame readout,
/// speed menu, Track B frame offset, Sync/Loop menu, Rec) over the live divergence sparkline.
struct MotionScrubberBar: View {
    @Bindable var viewModel: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var recordPulse = false
    @State private var isScrubbing = false
    private let speeds: [Double] = [0.1, 0.25, 0.5, 1.0]

    private var speedLabel: String {
        viewModel.playbackSpeed == 1.0 ? "1×" : String(format: "%g×", viewModel.playbackSpeed)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                // Calm Apple transport cluster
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
                            .frame(width: 28, height: 22)
                            .background(ParityTheme.primaryActionFill)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 6, scaleAmount: 0.92, allowOuterRecoil: false))
                    .disabled(viewModel.timeline.frameCount <= 1)
                    .opacity(viewModel.timeline.frameCount <= 1 ? 0.35 : 1)
                    .accessibilityLabel(viewModel.isPlayingTimeline ? "Pause Motion Playback" : "Play Motion Sequence")
                    .help("Play / Pause (Space)")

                    transportIcon("forward.frame.fill", accessibility: "Next Frame", help: "Next Frame (.)") {
                        viewModel.stepFrame(by: 1)
                    }
                }

                Text(viewModel.isEngineerMode
                     ? String(
                        format: "%03d/%03d · %.0ffps",
                        viewModel.timeline.currentFrame,
                        max(0, viewModel.timeline.frameCount - 1),
                        viewModel.timeline.fps
                     )
                     : HumanTelemetryFormatter.formattedTimecode(
                        currentFrame: viewModel.timeline.currentFrame,
                        frameCount: viewModel.timeline.frameCount,
                        fps: viewModel.timeline.fps
                     ))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(ParityTheme.textSecondary)
                .fixedSize()

                // Compact macOS Speed Menu (replaces 4 always-visible micro-pills)
                Menu {
                    ForEach(speeds, id: \.self) { speed in
                        Button {
                            viewModel.playbackSpeed = speed
                        } label: {
                            let label = speed == 1.0 ? "1× Normal" : String(format: "%g× Slow Motion", speed)
                            if abs(viewModel.playbackSpeed - speed) < 0.01 {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                } label: {
                    Text(speedLabel)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(viewModel.timeline.frameCount <= 1)
                .opacity(viewModel.timeline.frameCount <= 1 ? 0.4 : 1)
                .help("Playback Speed")

                Spacer(minLength: 4)

                if viewModel.isEngineerMode {
                    // Track B frame offset stepper
                    HStack(spacing: 3) {
                        Text("B")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ParityTheme.buildAccent)

                        Button { viewModel.nudgeTrackBOffset(by: -1) } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(ParityTheme.textPrimary)
                                .frame(width: 20, height: 20)
                                .background(ParityTheme.subtleFill)
                                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 4.5, accent: ParityTheme.buildAccent, scaleAmount: 0.90, allowOuterRecoil: false))
                        .accessibilityLabel("Shift Track B Back 1 Frame")

                        Text("\(viewModel.timeline.frameOffsetB >= 0 ? "+" : "")\(viewModel.timeline.frameOffsetB)f")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(ParityTheme.textPrimary)
                            .frame(minWidth: 26)

                        Button { viewModel.nudgeTrackBOffset(by: 1) } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(ParityTheme.textPrimary)
                                .frame(width: 20, height: 20)
                                .background(ParityTheme.subtleFill)
                                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 4.5, accent: ParityTheme.buildAccent, scaleAmount: 0.90, allowOuterRecoil: false))
                        .accessibilityLabel("Shift Track B Forward 1 Frame")
                    }

                    // Clean Sync & Loop menu (replaces In / Out / Peak / Sync Start clutter)
                    Menu {
                        Button("Auto-Align Motion Start (⇧⌘M)") {
                            viewModel.autoAlignMotionStart()
                        }
                        .disabled(viewModel.timeline.framesA.count < 2 || viewModel.timeline.framesB.count < 2)

                        Button("Jump to Peak Divergence Frame") {
                            viewModel.jumpToPeakDivergenceFrame()
                        }
                        Divider()
                        Button("Set Loop In (I)") { viewModel.setLoopIn() }
                        Button("Set Loop Out (O)") { viewModel.setLoopOut() }
                        if viewModel.timeline.loopStart != nil || viewModel.timeline.loopEnd != nil {
                            Button("Clear Loop Range (L)") { viewModel.clearLoopRange() }
                        }
                    } label: {
                        Text("Sync")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(ParityTheme.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(ParityTheme.subtleFill)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(viewModel.timeline.frameCount <= 1)
                    .opacity(viewModel.timeline.frameCount <= 1 ? 0.4 : 1)
                    .help("Motion Sync, Peak Jump & A-B Loop")
                }

                // Live record toggle
                let hasLiveSource = viewModel.sourceA.kind.isLiveStream || viewModel.sourceB.kind.isLiveStream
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
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 4)
                    .background(viewModel.isRecordingLive ? ParityTheme.statusBad : ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5.5).strokeBorder(ParityTheme.hairline, lineWidth: viewModel.isRecordingLive ? 0 : 0.5))
                    .opacity((hasLiveSource || viewModel.isRecordingLive) ? 1.0 : 0.45)
                    .animation(ParityMotion.micro, value: viewModel.isRecordingLive)
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5.5, accent: ParityTheme.statusBad, scaleAmount: 0.95, allowOuterRecoil: false))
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
                .help((hasLiveSource || viewModel.isRecordingLive)
                    ? "Record Live Motion Buffer (R)"
                    : "Connect a live window first to record motion")
            }

            if !viewModel.timeline.hasFrames && !viewModel.isRecordingLive {
                HStack(spacing: 7) {
                    Image(systemName: "film")
                        .font(.system(size: 10.5))
                        .foregroundStyle(ParityTheme.textTertiary)
                    Text(viewModel.isEngineerMode
                         ? "Drop MP4, MOV, or animated GIF — or attach a Live Window and press Rec to capture a motion buffer."
                         : "Drop MP4, MOV, or animated GIF — or choose a live window and press Rec to capture motion.")
                        .font(.system(size: 11))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                dualTrackWithSparkline
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            ZStack {
                ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                ParityTheme.hudGlassBG
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(colorScheme == .light ? 0.10 : 0.45), radius: colorScheme == .light ? 8 : 16, y: colorScheme == .light ? 2 : 4)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6)
        )
    }

    private var dualTrackWithSparkline: some View {
        let count = max(1, viewModel.timeline.frameCount)
        let maxIdx = max(1, count - 1)
        let curve = viewModel.timelineDiffCurve

        return GeometryReader { geo in
            let w = max(1, geo.size.width)
            let progress = CGFloat(viewModel.timeline.currentFrame) / CGFloat(maxIdx)
            let playheadX = progress * w
            let shiftFraction = viewModel.isEngineerMode
                ? CGFloat(-viewModel.timeline.frameOffsetB) / CGFloat(maxIdx)
                : 0

            ZStack(alignment: .leading) {
                if viewModel.isEngineerMode && (viewModel.timeline.loopStart != nil || viewModel.timeline.loopEnd != nil) {
                    let s = CGFloat(viewModel.timeline.loopStart ?? 0) / CGFloat(maxIdx)
                    let e = CGFloat(viewModel.timeline.loopEnd ?? maxIdx) / CGFloat(maxIdx)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(ParityTheme.refAccent.opacity(0.14))
                        .frame(width: max(4, (e - s) * w), height: 34)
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
                            ParityTheme.statusBad.opacity(0.28),
                            ParityTheme.buildAccent.opacity(0.08),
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
                        ctx.stroke(linePath, with: .color(ParityTheme.statusBad.opacity(0.88)), lineWidth: 1.4)

                        if let pt = peakPoint, peakScore > 0.002 {
                            let halo = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                            ctx.fill(Path(ellipseIn: halo), with: .color(ParityTheme.statusBad.opacity(0.24)))
                            let dot = CGRect(x: pt.x - 2.2, y: pt.y - 2.2, width: 4.4, height: 4.4)
                            ctx.fill(Path(ellipseIn: dot), with: .color(ParityTheme.statusBad))
                        }
                    }
                    .frame(height: 17)

                    Capsule()
                        .fill(ParityTheme.subtleFill)
                        .overlay(alignment: .leading) {
                            if !viewModel.timeline.framesA.isEmpty {
                                Capsule().fill(ParityTheme.refAccent.opacity(0.85))
                            }
                        }
                        .frame(height: 3.5)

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

                // Calibrated Apple Blue Playhead needle + live optical vernier capsule while scrubbing/playing
                VStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(ParityTheme.refAccent)
                        .frame(width: 7, height: 4.5)
                    Rectangle()
                        .fill(ParityTheme.refAccent)
                        .frame(width: 1.6, height: 28)
                }
                .offset(x: min(max(0, playheadX - 3.5), w - 7))
                .transaction { $0.animation = nil }

                if isScrubbing || viewModel.isPlayingTimeline {
                    let frameIdx = viewModel.timeline.currentFrame
                    let deltaVal = curve.indices.contains(frameIdx) ? curve[frameIdx] : 0.0
                    let offsetTag = viewModel.timeline.frameOffsetB != 0
                        ? String(format: " · %+df", viewModel.timeline.frameOffsetB)
                        : ""
                    let vernierLabel: String = viewModel.isEngineerMode
                        ? String(format: "F%03d%@ · Δ %.1f%%", frameIdx, offsetTag, deltaVal * 100.0)
                        : String(format: "%.2fs", Double(frameIdx) / max(1.0, viewModel.timeline.fps))
                    let clampedVernierX = min(max(playheadX, 64), max(64, w - 64))
                    Text(vernierLabel)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background {
                            ZStack {
                                ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                                ParityTheme.hudGlassBG
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .shadow(color: .black.opacity(colorScheme == .light ? 0.10 : 0.45), radius: 6, y: 2)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6)
                        )
                        .position(x: clampedVernierX, y: -44)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isScrubbing { isScrubbing = true }
                        viewModel.stopPlayback()
                        let frac = min(max(value.location.x / w, 0), 1)
                        viewModel.seekFrame(to: Int((frac * CGFloat(maxIdx)).rounded()))
                    }
                    .onEnded { _ in
                        withAnimation(ParityMotion.micro) {
                            isScrubbing = false
                        }
                    }
            )
        }
        .frame(height: 34)
    }

    private func transportIcon(_ symbol: String, accessibility: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(ParityTheme.textSecondary)
                .frame(width: 24, height: 22)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5.5, scaleAmount: 0.91, allowOuterRecoil: false))
        .disabled(viewModel.timeline.frameCount <= 1)
        .opacity(viewModel.timeline.frameCount <= 1 ? 0.35 : 1)
        .accessibilityLabel(accessibility)
        .help(help)
    }
}
