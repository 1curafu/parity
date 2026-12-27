import ParityCore
import SwiftUI

/// What is on screen first, the keys second. It fits on one small sheet.
struct HelpView: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What matches fades.\nWhat differs stays.").font(.system(size: 28, weight: .semibold)).tracking(-0.6).lineSpacing(1)
            Text(explanation).frame(maxWidth: 460, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 9) {
                ForEach(keys, id: \.0) { left, leftText, right, rightText in
                    GridRow {
                        Text(left).foregroundStyle(Palette.soft)
                        Text(leftText).frame(maxWidth: .infinity, alignment: .leading)
                        Text(right).foregroundStyle(Palette.soft)
                        Text(rightText).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .font(.system(size: 14))
            .padding(.top, 26)
            HStack(spacing: 20) {
                Button("Show me") {
                    model.sheet = nil
                    Task { await model.startExample(withGuide: true) }
                }
                .buttonStyle(.pill)
                Button("Close") { model.sheet = nil }.keyboardShortcut(.defaultAction)
            }
            .padding(.top, 32)
        }
        .padding(.horizontal, 48)
        .padding(.top, 46)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var explanation: String {
        guard model.hasBoth else {
            return "Put a picture of the design on the left sheet and one of the finished screen on the right. A screenshot, a video, a window, the Simulator, a web page or a Figma link will do."
        }
        return switch model.stage {
        case .differences: "You are looking at the build. Every line of the list belongs to one place in the picture. Hold the Space bar to see the design."
        case .split: "Design and build share one picture. Drag the line between them, or press H to turn it."
        case .overlay: "Both pictures lie on top of each other. The ruler mixes them, and Blink switches between them: whatever jumps is different."
        case .sideBySide: "Both pictures at the same size. Zooming and moving one takes the other along."
        case .motion: "The ruler is time. Longer ticks mean design and build are further apart at that moment."
        }
    }

    private var keys: [(String, String, String, String)] {
        [
            ("Space", "See the design", "1 to 5", "Change the view"),
            ("\u{2191} \u{2193}", "Previous, next", "\u{2190} \u{2192}", "One frame in Motion"),
            ("I", "Ignore", "\u{2318}Z", "Undo"),
            ("Z", "Loupe", "M", "Measure"),
            ("N", "Note", "G", "Skip an area"),
            ("X", "Swap both sides", "0", "Whole picture"),
            ("P", "Play", "\u{2325}\u{2318}E", "Visual or Engineer"),
            ("\u{2318}R", "Reload the build", "\u{2325} arrows", "Move the build"),
        ]
    }
}

// MARK: - Guide

/// Six small steps on the live example, told in the place for words. Each one moves on when it was done.
struct GuideSteps: ViewModifier {
    @Bindable var model: ParityViewModel
    @State private var hasHeld = false

    struct Step {
        var title: String
        var text: String
        var narrowText: String?
        func text(isNarrow: Bool) -> String { isNarrow ? narrowText ?? text : text }
    }

    static let steps = [
        Step(title: "This is the build.", text: "What matches the design has faded.\nWhat is left is different."),
        Step(title: "Ask about one.", text: "Click any line of the list, or a colored part of the picture.", narrowText: "Click a colored part of the picture."),
        Step(title: "See the design.", text: "Hold the Space bar, or press and hold the picture."),
        Step(title: "Hide small things.", text: "Drag the ruler under the picture to the right."),
        Step(title: "It moves, too.", text: "Open Motion under the picture and press play."),
        Step(title: "That is all.", text: "Now use your own two pictures."),
    ]

    func body(content: Content) -> some View {
        content
            .onChange(of: model.selectedID) { _, id in if model.guideStep == 1, id != nil { Self.advance(model, from: 1, after: 1.6) } }
            .onChange(of: model.showsDesign) { _, shows in
                if shows { hasHeld = true } else if model.guideStep == 2, hasHeld { Self.advance(model, from: 2, after: 0.5) }
            }
            .onChange(of: model.report.hidden.count) { _, count in if model.guideStep == 3, count > 0 { Self.advance(model, from: 3, after: 1.6) } }
            .onChange(of: model.isPlaying) { _, isPlaying in if model.guideStep == 4, !isPlaying { Self.advance(model, from: 4, after: 0.6) } }
            .onChange(of: model.guideStep) { _, step in if step == 0 { hasHeld = false } }
    }

    static func advance(_ model: ParityViewModel, from index: Int, after seconds: Double = 0) {
        Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard model.guideStep == index else { return }
            if index == 1 || index == 2 { model.select(nil) }
            if index == 3 { withAnimation(Motion.panel) { model.sensitivity = model.settings.startingSensitivity } }
            if index == 4, model.stage == .motion { model.stage = .differences }
            withAnimation(Motion.panel) { model.guideStep = index + 1 }
        }
    }

    static func finish(_ model: ParityViewModel) {
        withAnimation(Motion.panel) { model.guideStep = nil }
        model.settings.hasSeenGuide = true
        model.selectFirstIfNarrow()
    }
}

extension ParityViewModel {
    /// The first time the example is opened, the guide comes with it.
    func startExample(withGuide: Bool = false) async {
        await openExample()
        guard hasBoth, sourceA.kind.isDemo, withGuide || !settings.hasSeenGuide else { return }
        stage = .differences
        try? await Task.sleep(for: .milliseconds(Motion.isReduced ? 300 : 1800))
        guard sourceA.kind.isDemo else { return }
        withAnimation(Motion.panel) {
            selectedID = nil
            guideStep = 0
        }
    }
}
