import ParityCore
import SwiftUI

/// The one strip of controls under the picture. The view decides what it is about.
struct ViewStrip: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        Group {
            switch model.stage {
            case .differences: SensitivityStrip(model: model)
            case .split: SplitStrip(model: model)
            case .overlay: MixStrip(model: model)
            case .sideBySide: if !model.transform.isStacked { Text("Zooming and moving affect both.") }
            case .motion: TimeStrip(model: model)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Palette.soft)
        .transition(.opacity)
    }
}

/// Ticks with one thumb. Position is 0 to 1 from left to right.
struct TickRuler: View {
    struct Tick: Equatable {
        var at: Double
        var height: Double
        var isStrong = false
    }

    @Binding var position: Double
    var ticks: [Tick]
    /// A part with a line below it, such as a loop.
    var span: ClosedRange<Double>?
    var step = 0.04
    var name: String
    var value: String
    var onEnd: () -> Void = {}
    @State private var isDragging = false
    @FocusState private var isFocused: Bool

    static let plain = (0..<33).map { Tick(at: Double($0) / 32, height: 7) }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            ZStack(alignment: .bottomLeading) {
                Canvas { context, size in
                    for tick in ticks {
                        let rect = CGRect(x: tick.at * (size.width - 1), y: size.height - tick.height, width: 1, height: tick.height)
                        context.fill(Path(rect), with: .color(tick.isStrong ? Palette.ink : Palette.ghost))
                    }
                }
                if let span {
                    Capsule().fill(Palette.accent).frame(width: max(3, (span.upperBound - span.lowerBound) * width), height: 3)
                        .offset(x: span.lowerBound * width, y: 5)
                }
                Capsule()
                    .fill(Palette.accent)
                    .frame(width: isDragging ? 5 : 3, height: height)
                    .overlay {
                        if isFocused { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.accent, lineWidth: 2).padding(-4) }
                    }
                    .offset(x: min(max(position, 0), 1) * width - (isDragging ? 2.5 : 1.5))
            }
            .contentShape(.rect.inset(by: -8))
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                withAnimation(Motion.quick) { isDragging = true }
                position = min(max(drag.location.x / max(width, 1), 0), 1)
            }.onEnded { _ in
                withAnimation(Motion.quick) { isDragging = false }
                onEnd()
            })
        }
        .frame(height: 26)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onMoveCommand { direction in
            if direction == .left { position = max(0, position - step) }
            if direction == .right { position = min(1, position + step) }
        }
        .pointerStyle(.columnResize)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            position = min(max(position + (direction == .increment ? step : -step), 0), 1)
        }
    }
}

/// Even steps for the eye: 1 at the left end, 40 at the right.
enum SensitivityScale {
    private static let top = log(40.0)
    static func position(of strength: Double) -> Double { min(max(log(max(strength, 1)) / top, 0), 1) }
    static func strength(at position: Double) -> Double { position <= 0.001 ? 1 : exp(position * top) }
}

private struct SensitivityStrip: View {
    @Bindable var model: ParityViewModel

    private var ticks: [TickRuler.Tick] {
        TickRuler.plain + model.report.all.compactMap { difference in
            guard difference.state != .ignored, let strength = difference.colorStrength else { return nil }
            return TickRuler.Tick(at: SensitivityScale.position(of: strength), height: 17, isStrong: true)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 7) {
                TickRuler(
                    position: Binding { SensitivityScale.position(of: model.sensitivity) } set: { model.sensitivity = SensitivityScale.strength(at: $0) },
                    ticks: ticks, name: "Color sensitivity", value: String(format: "Hides color changes weaker than %.0f. %@", model.sensitivity, model.report.headline)
                )
                HStack(spacing: 8) {
                    Text("Everything")
                    Spacer(minLength: 0)
                    if model.isEngineer {
                        Text("\(model.settings.colorFormula.title) \(model.sensitivity, format: .number.precision(.fractionLength(1)))").monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    Text("Only strong")
                }
                .lineLimit(1)
            }
            .hint("Hides weak color changes. Longer ticks show where one drops out.")
            Words(name: "Look", selection: $model.showsHeatMap, options: [
                .init(value: false, title: "Faded", hint: "Differences keep the colors of the build"), .init(value: true, title: "Heat map", hint: "The further apart, the stronger"),
            ], size: 13, spacing: 13)
        }
    }
}

private struct SplitStrip: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        HStack(spacing: 18) {
            Words(name: "Split", selection: $model.transform.splitOrientation, options: [
                .init(value: .vertical, title: "Left and right"), .init(value: .horizontal, title: "Top and bottom", hint: "Turn the line (H)"),
            ], size: 13)
            Button("Center") { withAnimation(Motion.quick) { model.transform.splitPosition = middle } }
                .buttonStyle(.plain)
                .disabled(abs(model.transform.splitPosition - middle) < 0.004)
        }
    }

    /// The middle of the picture, which is not the middle of the paper.
    private var middle: Double {
        guard let rest = model.restingRects.first, model.viewportSize.width > 0, model.viewportSize.height > 0 else { return 0.5 }
        return model.transform.splitOrientation == .horizontal ? rest.midY / model.viewportSize.height : rest.midX / model.viewportSize.width
    }
}

private struct MixStrip: View {
    @Bindable var model: ParityViewModel

    private enum Way: Hashable { case blend, subtract, blink }

    var body: some View {
        let isBlend = model.blendStyle == .normal && !model.isBlinking
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 7) {
                TickRuler(position: $model.mix, ticks: TickRuler.plain, name: "Mix", value: "\(Int(model.mix * 100)) percent build")
                HStack {
                    Text("Design")
                    Spacer()
                    Text("Build")
                }
            }
            .disabled(!isBlend)
            .opacity(isBlend ? 1 : 0.3)
            Words(name: "Overlay", selection: Binding {
                model.isBlinking ? Way.blink : model.blendStyle == .difference ? .subtract : .blend
            } set: { way in
                model.isBlinking = way == .blink
                model.blendStyle = way == .subtract ? .difference : .normal
            }, options: [
                .init(value: .blend, title: "Blend"), .init(value: .subtract, title: "Subtract", hint: "Black where both are the same"),
                .init(value: .blink, title: "Blink", hint: "Whatever jumps is different"),
            ], size: 13, spacing: 13)
        }
    }
}

private struct TimeStrip: View {
    @Bindable var model: ParityViewModel

    private var last: Double { Double(max(1, model.timeline.maxFrameIndex)) }

    private var ticks: [TickRuler.Tick] {
        // What differs all the time is not movement, so it does not count here.
        let still = model.divergence.min() ?? 0, curve = model.divergence.map { $0 - still }
        let peak = max(curve.max() ?? 0, 0.0001)
        let count = min(Int(last) + 1, 61)
        guard count > 1 else { return [] }
        return (0..<count).map { index in
            let at = Double(index) / Double(count - 1)
            let frame = Int((at * last).rounded())
            let apart = curve.indices.contains(frame) ? curve[frame] / peak : 0
            return TickRuler.Tick(at: at, height: 6 + 20 * apart, isStrong: apart > 0.04)
        }
    }

    private var isLooping: Bool { model.timeline.loopStart != nil || model.timeline.loopEnd != nil }

    private var span: ClosedRange<Double>? {
        guard isLooping else { return nil }
        let from = Double(model.timeline.loopStart ?? 0) / last, to = Double(model.timeline.loopEnd ?? Int(last)) / last
        return min(from, to)...max(from, to)
    }

    var body: some View {
        VStack(spacing: 9) {
            TickRuler(
                position: Binding { Double(model.timeline.currentFrame) / last } set: { position in
                    model.stopPlaying()
                    model.seek(to: Int((position * last).rounded()))
                },
                ticks: ticks, span: span, step: 1 / last, name: "Time", value: model.seconds(at: model.timeline.currentFrame)
            )
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    icon(.previous, "Previous frame", "Previous frame (\u{2190})") { model.stepFrame(-1) }
                    icon(model.isPlaying ? .pause : .play, model.isPlaying ? "Pause" : "Play", model.isPlaying ? "Pause (P)" : "Play (P)", isStrong: true) { model.togglePlaying() }
                    icon(.next, "Next frame", "Next frame (\u{2192})") { model.stepFrame(1) }
                }
                Text(time).monospacedDigit().fixedSize().frame(minWidth: model.isEngineer ? 88 : 44, alignment: .leading)
                Spacer(minLength: 0)
                word(model.playbackSpeed == 1 ? "1\u{00D7}" : "\u{00BC}\u{00D7}", "Speed") { model.playbackSpeed = model.playbackSpeed == 1 ? 0.25 : 1 }
                word("Worst", "Where both are furthest apart") { model.jumpToWorstFrame() }
                word("Loop", isLooping ? "Set the end here, then stop looping" : "Loop from here", isOn: isLooping, action: loop)
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    Text("Shift").fixedSize()
                    SignButton(text: "\u{2212}") { model.shiftBuildFrames(1) }.accessibilityLabel("Build one frame earlier")
                    Text("\(-model.timeline.frameOffsetB, format: .number.sign(strategy: .always(includingZero: false)))").monospacedDigit().foregroundStyle(Palette.ink).frame(minWidth: 22)
                    SignButton(text: "+") { model.shiftBuildFrames(-1) }.accessibilityLabel("Build one frame later")
                }
                .hint("Shift the build in time, in frames")
            }
            .lineLimit(1)
        }
    }

    private var time: String {
        let now = model.seconds(at: model.timeline.currentFrame)
        return model.isEngineer ? "\(now), \(model.timeline.currentFrame + 1)/\(model.timeline.frameCount)" : now
    }

    /// From here, to here, not any more.
    private func loop() {
        if model.timeline.loopStart != nil, model.timeline.loopEnd == nil, model.timeline.currentFrame > (model.timeline.loopStart ?? 0) { model.setLoopEnd() } else if isLooping { model.clearLoop() } else { model.setLoopStart() }
    }

    private func icon(_ glyph: Glyph, _ name: String, _ hint: String, isStrong: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Icon(glyph, size: 15).foregroundStyle(isStrong ? Palette.ink : Palette.soft).frame(width: 27, height: 27).contentShape(.rect) }
            .buttonStyle(PressStyle())
            .focusable(false)
            .hint(hint)
            .accessibilityLabel(name)
    }

    private func word(_ text: String, _ hint: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).fontWeight(isOn ? .semibold : .regular).foregroundStyle(isOn ? Palette.ink : Palette.soft).frame(height: 27).padding(.horizontal, 4).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .focusable(false)
        .hint(hint)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
