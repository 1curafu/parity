import ParityCore
import SwiftUI

/// The one place for words: how it stands, what is going on, and everything that was found.
struct WordColumn: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Headline(model: model, size: 40)
            Subline(model: model).padding(.top, 12)
                .fixedSize(horizontal: false, vertical: true)
            if model.hasBoth, model.hasScanned, !model.isUnrelated {
                if model.guideStep != nil { Rule().padding(.top, 16) } else {
                    if model.isEngineer, !model.report.all.isEmpty { Measures(model: model).padding(.top, 14) }
                    ListTabs(model: model).padding(.top, 12)
                    Rule().padding(.top, 3)
                    if model.tab == .differences, model.report.all.count > 9 { TopicWords(model: model).padding(.top, 8) }
                }
                WordList(model: model)
                Foot(model: model).padding(.top, 14)
            } else if !model.hasAny, model.loading.isEmpty, model.loadErrors.isEmpty {
                RecentList(model: model).padding(.top, 30)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - The sentence at the top

struct Headline: View {
    let model: ParityViewModel
    let size: CGFloat

    var body: some View {
        let text = Self.text(model)
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .tracking(-size * 0.026)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(minHeight: size * 1.05, alignment: .topLeading)
            .contentTransition(Motion.isReduced ? .opacity : .numericText())
            .animation(Motion.panel, value: text)
            .accessibilityAddTraits(.isHeader)
    }

    static func text(_ model: ParityViewModel) -> String {
        if let step = model.guideStep, GuideSteps.steps.indices.contains(step) { return GuideSteps.steps[step].title }
        guard model.hasBoth else {
            if model.bufferA != nil { return "Now the build." }
            if model.bufferB != nil { return "Now the design." }
            return "Design and build."
        }
        guard model.hasScanned else { return "Comparing" }
        if model.isUnrelated { return "Different screens." }
        let shown = model.report.shown.count
        if shown == 0 { return model.report.ignored.isEmpty ? "They match." : "Nothing left." }
        return shown == 1 ? "1 difference" : "\(shown) differences"
    }
}

/// What the state is, what a tool wants, what went wrong. Nothing of this floats over the picture.
struct Subline: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let step = model.guideStep, GuideSteps.steps.indices.contains(step) { guide(step) } else { main }
        }
        .foregroundStyle(Palette.soft)
        // The numbers of the engineer take the place of an empty line.
        .frame(minHeight: model.isEngineer && !model.isNarrow ? 0 : 22, alignment: .topLeading)
        .animation(Motion.quick, value: model.stage)
        .animation(Motion.quick, value: model.tool)
        .animation(Motion.quick, value: model.isExporting)
        .animation(Motion.quick, value: model.isRecording)
    }

    /// Words with what can be done about them: behind them where that fits, otherwise below.
    private func message(_ text: String, @ViewBuilder _ actions: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                Text(text).fixedSize()
                actions()
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(text).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) { actions() }
            }
        }
    }

    // MARK: One message at a time

    /// What just happened comes first, then what is going on, then what there is to know.
    @ViewBuilder private var main: some View {
        if let status = model.status {
            message(status.text) { if let title = status.actionTitle { Button(title) { status.action?() } } }.transition(.opacity)
        } else if model.isExporting {
            HStack(spacing: 12) {
                TickProgress(count: 7, spacing: 5)
                Text("Saving")
            }
        } else if model.isRecording {
            message("Recording. Move something in both windows.") { Button("Stop") { model.toggleRecording() } }
        } else if !model.hasBoth {
            start
        } else if model.hasScanned, let slot = [SourceSlot.reference, .build].first(where: { model.loading[$0] != nil }) {
            HStack(spacing: 12) {
                TickProgress(count: 7, spacing: 5)
                Text(model.loading[slot] ?? "").lineLimit(1).truncationMode(.middle)
                Button("Cancel") { model.cancelLoading(slot) }
            }
            // Taken away at once: a wave that is still running keeps a fading line on screen.
            .transition(.identity)
        } else if model.hasScanned, let slot = [SourceSlot.reference, .build].first(where: { model.loadErrors[$0] != nil }) {
            message("The new \(slot == .reference ? "design" : "build") did not load. \(model.loadErrors[slot] ?? "")") { Button("OK") { model.loadErrors[slot] = nil } }
        } else if let tool = model.tool {
            message(Self.wants(tool, model: model)) { if tool == .measure, !model.measurements.isEmpty { Button("Clear") { model.clearMeasurements() } } }
        } else if !model.hasScanned {
            TickProgress().padding(.top, 2)
        } else if model.isUnrelated {
            message("They look like two different screens, so they are next to each other.") {
                Button("Compare them anyway") {
                    model.comparesAnyway = true
                    model.stage = .differences
                }
            }
        } else if let note = model.alignmentNote {
            message(note) {
                Button(model.transform.buildOffsetPixels == .zero ? "Compare all of it" : "Undo") { model.resetAlignment() }
                Button("OK") { withAnimation(Motion.quick) { model.alignmentNote = nil } }
            }
        } else if let outcome = model.reloadOutcome {
            message(outcome.sentence) { Button("OK") { withAnimation(Motion.quick) { model.reloadOutcome = nil } } }
                .hint(outcome.fixed.isEmpty ? nil : "Fixed: \(outcome.fixed.joined(separator: ", "))")
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if !sentence.isEmpty { Text(sentence).fixedSize(horizontal: false, vertical: true) }
                counts
            }
        }
    }

    private static func wants(_ tool: CanvasTool, model: ParityViewModel) -> String {
        switch tool {
        case .loupe: "Move over the picture."
        case .measure: "Drag between two points. Shift keeps the line straight."
        case .note: model.pendingNoteRect == nil ? "Drag a box around the place you mean." : "Press Return to keep it."
        case .skip: "Drag a box over something that changes by itself, like a clock."
        }
    }

    private var sentence: String {
        let report = model.report
        switch model.stage {
        case .differences:
            if model.showsDesign { return "This is the design." }
            if report.all.isEmpty { return "The build looks like the design." }
            if !report.shown.contains(where: { $0.rect != nil }) { return report.shown.isEmpty ? "" : "The build looks like the design. Only its movement differs." }
            let match = model.summary.matchPercentage
            if model.isEngineer { return model.isNarrow ? String(format: "%.1f%% match, \u{0394}E %.2f, SSIM %.3f", match, model.summary.meanDeltaE, model.summary.ssim) : "" }
            // Never "100%" while something differs.
            return "\(min(99, Int(match.rounded())))% matches and has faded."
        case .split: return model.transform.splitOrientation == .horizontal ? "Design above, build below. Drag the line." : "Design on the left, build on the right. Drag the line."
        case .overlay: return model.isBlinking ? "Whatever jumps is different." : "Both lie on top of each other."
        case .sideBySide: return model.transform.isStacked ? "Design above, build below." : "Design and build at the same size."
        case .motion:
            if model.timeline.framesA.count < 2 || model.timeline.framesB.count < 2 { return "Only one side moves. Add a video for the other one to compare the timing." }
            return model.motion == nil ? "Both start at the same moment." : "The blue outline is where the design is."
        }
    }

    @ViewBuilder private var counts: some View {
        if model.stage == .differences, !model.report.hidden.isEmpty || model.ignoredCount > 0 {
            HStack(spacing: 14) {
                if !model.report.hidden.isEmpty {
                    Button("\(model.report.hidden.count) hidden") {
                        let weakest = model.report.hidden.compactMap(\.colorStrength).min() ?? 1
                        withAnimation(Motion.panel) { model.sensitivity = max(1, weakest - 0.05) }
                    }
                    .buttonStyle(.quietWord)
                    .hint("Show weak color changes again")
                }
                if model.ignoredCount > 0 {
                    Button("\(model.ignoredCount) ignored") { model.bringBackAll() }.buttonStyle(.quietWord).hint("Bring all of them back")
                }
            }
        }
    }

    @ViewBuilder private var start: some View {
        if model.bufferA != nil {
            Text("A screenshot, a window, the Simulator or a web page.").fixedSize(horizontal: false, vertical: true)
        } else if model.bufferB != nil {
            Text("A Figma link, a file or a picture.").fixedSize(horizontal: false, vertical: true)
        } else {
            Text("What matches will fade away.\nWhat differs will stay.").fixedSize(horizontal: false, vertical: true)
            if model.loading.isEmpty { Button("Try an example") { Task { await model.startExample() } }.padding(.top, 7) }
        }
    }

    // MARK: Guide

    @ViewBuilder private func guide(_ index: Int) -> some View {
        let isLast = index == GuideSteps.steps.count - 1
        Text(GuideSteps.steps[index].text(isNarrow: model.isNarrow)).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 18) {
            Button(isLast ? "Start" : "Next") {
                if isLast {
                    GuideSteps.finish(model)
                    model.newComparison()
                } else { GuideSteps.advance(model, from: index) }
            }
            Button(isLast ? "Keep looking" : "Skip") { GuideSteps.finish(model) }.buttonStyle(.quietWord)
        }
        .padding(.top, 7)
    }
}

/// The four numbers of the whole picture.
private struct Measures: View {
    let model: ParityViewModel

    var body: some View {
        let s = model.summary
        HStack(alignment: .top, spacing: 0) {
            value(String(format: "%.1f%%", s.matchPercentage), "match", "Pixels that look the same")
            Spacer(minLength: 0)
            value(String(format: "%.2f", s.meanDeltaE), "\u{0394}E", "Average color distance")
            Spacer(minLength: 0)
            value(String(format: "%.3f", s.ssim), "SSIM", "Structural similarity")
            Spacer(minLength: 0)
            value(s.psnr.isFinite ? String(format: "%.1f", s.psnr) : "\u{221E}", "dB", "Signal to noise")
        }
    }

    private func value(_ number: String, _ name: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(number).font(.system(size: 17, weight: .semibold)).monospacedDigit()
            Text(name).font(.system(size: 13)).foregroundStyle(Palette.soft)
        }
        .hint(hint)
        .accessibilityElement(children: .combine)
    }
}

private struct ListTabs: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        let checked = model.checklist.count { $0.verdict != .unchecked }
        let notes = model.report.notes.count + model.report.all.count { !$0.note.isEmpty }
        Words(name: "List", selection: Binding { model.tab } set: { tab in
            if tab != .differences { model.selectedID = nil }
            model.tab = tab
            model.selectFirstIfNarrow()
        }, options: [
            .init(value: .differences, title: "Differences"),
            .init(value: .checklist, title: "Checklist", count: "\(checked)/\(model.checklist.count)", hint: "What you go through by eye"),
            .init(value: .notes, title: "Notes", count: "\(notes)"),
        ], spacing: 20, hasLine: true)
    }
}

private struct TopicWords: View {
    @Bindable var model: ParityViewModel

    private enum Choice: Hashable { case all, important, topic(Difference.Topic) }

    var body: some View {
        let topics = Difference.Topic.allCases.filter { topic in model.report.all.contains { $0.topic == topic } }
        let options = [Words<Choice>.Option(value: .all, title: "All")] + topics.map { .init(value: .topic($0), title: $0.title) }
            + (model.report.all.contains(where: \.isImportant) ? [.init(value: .important, title: "Important")] : [])
        ScrollView(.horizontal, showsIndicators: false) {
            Words(name: "Kind", selection: Binding {
                model.showsOnlyImportant ? .important : model.topic.map { .topic($0) } ?? .all
            } set: { choice in
                model.selectedID = nil
                model.showsOnlyImportant = choice == .important
                if case .topic(let topic) = choice { model.topic = topic } else { model.topic = nil }
            }, options: options, spacing: 15)
        }
    }
}

/// The one thing to do next, and what else can be done with everything.
struct Foot: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        HStack(spacing: 20) {
            if !model.hasBoth || !model.hasScanned || model.isUnrelated { EmptyView() } else if model.report.shown.isEmpty && model.report.notes.isEmpty {
                Button("Save") { model.save(asNew: false) }.hint("Save this comparison (\u{2318}S)")
            } else if model.isEngineer {
                CopyButton(title: "Copy fixes") { model.copyFixes(isQuiet: true) }.buttonStyle(.pill).hint("Every fix as text for a coding agent or a person (\u{2318}E)")
                Button("Read first") { model.sheet = .fixes }
                Button("Report") { model.sheet = .report }
            } else {
                Button("Send report") { model.sheet = .report }.buttonStyle(.pill)
                Button("Save") { model.save(asNew: false) }.hint("Save this comparison (\u{2318}S)")
            }
        }
        .font(.system(size: 14))
        .frame(minHeight: 38)
    }
}

struct RecentList: View {
    let model: ParityViewModel

    var body: some View {
        if !model.recents.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Recent").font(.system(size: 14)).foregroundStyle(Palette.soft).padding(.bottom, 6)
                ForEach(model.recents.prefix(6)) { recent in
                    Button { model.openRecent(recent) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(recent.title).font(.system(size: 16)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(Self.when(recent.date)).font(.system(size: 14)).foregroundStyle(Palette.soft).lineLimit(1).layoutPriority(1)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 35)
                    }
                    .buttonStyle(HoverRowStyle())
                    .hint(recent.detail)
                }
                .padding(.horizontal, -12)
            }
        }
    }

    /// "Yesterday", as at the beginning of a sentence.
    private static func when(_ date: Date) -> String {
        let text = date.formatted(.relative(presentation: .named))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

struct HoverRowStyle: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Palette.ink.opacity(configuration.isPressed ? 0.09 : isHovering ? 0.05 : 0), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
            .onHover { isHovering = $0 }
    }
}

// MARK: - A narrow window

struct NarrowHeader: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Headline(model: model, size: 28)
                Subline(model: model)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                Foot(model: model).fixedSize()
                if model.hasBoth, model.hasScanned, !model.isUnrelated, model.guideStep == nil { ListTabs(model: model) }
            }
            .padding(.top, -4)
        }
    }
}

/// One difference at a time, with steps to the next.
struct NarrowCard: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        if model.guideStep == 0 || !model.hasScanned || model.isUnrelated { Color.clear.frame(height: 1) } else if model.tab == .differences, model.pendingNoteRect == nil {
            if let difference = model.report[id: model.selectedID] {
                DifferenceRow(model: model, difference: difference)
                    .padding(.horizontal, 0)
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 4) {
                            step(.up, "Previous", -1)
                            step(.down, "Next", 1)
                        }
                        .padding(.top, 9)
                        .padding(.trailing, 10)
                    }
            } else { Color.clear.frame(height: 1) }
        } else {
            WordList(model: model).frame(height: 168).padding(.horizontal, 12)
        }
    }

    private func step(_ glyph: Glyph, _ name: String, _ direction: Int) -> some View {
        IconButton(glyph: glyph, name: name, size: 30) { model.step(direction) }
            .hint("\(name) (\(direction < 0 ? "\u{2191}" : "\u{2193}"))")
            .disabled(model.report.shown.count < 2)
    }
}

// MARK: - Views

struct ViewWords: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        Words(name: "View", selection: $model.stage, options: StageView.allCases.map { view in
            .init(value: view, title: view.title, hint: hint(view), isEnabled: isAvailable(view))
        }, hasLine: true)
    }

    private func isAvailable(_ view: StageView) -> Bool {
        view == .motion ? model.hasMotion : !model.isUnrelated || view == .sideBySide || view == .split
    }

    private func hint(_ view: StageView) -> String {
        switch view {
        case .differences: "Only what differs stays (1)"
        case .split: "Drag a line between both (2)"
        case .overlay: "Both on top of each other (3)"
        case .sideBySide: "Both next to each other (4)"
        case .motion: model.hasMotion ? "Compare the movement (5)" : "Nothing moves here. Use two videos, or record a window."
        }
    }
}
