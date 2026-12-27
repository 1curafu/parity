import ParityCore
import SwiftUI

/// Everything found, in the order of the screen, or the checklist, or the notes.
struct WordList: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch model.guideStep == nil ? model.tab : .differences {
                    case .differences: differences
                    case .checklist: ChecklistRows(model: model)
                    case .notes: NoteRows(model: model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
                .padding(.bottom, 18)
            }
            .scrollIndicators(.never)
            .mask { VStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18) } }
            .transformAnchorPreference(key: RowPlaces.self, value: .bounds) { $0.list = $1 }
            .onChange(of: model.selectedID) { _, id in
                guard let id, !model.isNarrow else { return }
                withAnimation(Motion.panel) { proxy.scrollTo(id) }
                // The opened row is taller than the one that was measured.
                Task {
                    try? await Task.sleep(for: .milliseconds(360))
                    if model.selectedID == id { withAnimation(Motion.panel) { proxy.scrollTo(id) } }
                }
            }
        }
        // Rows reach a little past the column, so that their text lines up with everything above.
        .padding(.horizontal, -12)
    }

    @ViewBuilder private var differences: some View {
        let listed = model.listed
        ForEach(listed) { DifferenceRow(model: model, difference: $0).id($0.id) }
        ForEach(model.report.skippedAreas) { area in
            PlainRow(title: "Area not checked", detail: "Check again", isQuiet: true) { model.checkAreaAgain(area.id) }
        }
        if listed.isEmpty, model.topic != nil || model.showsOnlyImportant { ListNote(text: "Nothing here.") }
    }
}

private struct ListNote: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 14)).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.vertical, 8)
    }
}

/// A line of the list with something quiet at its end.
private struct PlainRow: View {
    let title: String
    let detail: String
    var isQuiet = false
    var isDetailStrong = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 16)).foregroundStyle(isQuiet ? Palette.soft : Palette.ink).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text(detail).font(.system(size: 14)).foregroundStyle(isDetailStrong ? Palette.ink : Palette.soft).lineLimit(1).layoutPriority(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
        }
        .buttonStyle(HoverRowStyle())
    }
}

// MARK: - One difference

/// One line. The chosen one opens and shows what changed, both pictures and what can be done.
struct DifferenceRow: View {
    @Bindable var model: ParityViewModel
    let difference: Difference
    @State private var isHovering = false

    private var isOpen: Bool { model.selectedID == difference.id }
    private var isIgnored: Bool { difference.state == .ignored }
    private var isMarked: Bool { isOpen || model.hoveredID == difference.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { model.select(isOpen && !model.isNarrow ? nil : difference.id) } label: { head }
                .buttonStyle(.plain)
                .checkable("Row \(difference.number)")
                .accessibilityLabel("Difference \(difference.number). \(difference.sentence)\(isIgnored ? " Ignored." : "")")
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            if isOpen {
                details
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }
        }
        .background(isOpen ? Palette.paper : Palette.ink.opacity(isHovering ? 0.05 : 0), in: .rect(cornerRadius: 10))
        .clipShape(.rect(cornerRadius: 10))
        .padding(.vertical, isOpen && !model.isNarrow ? 4 : 0)
        .onHover { inside in
            isHovering = inside
            if inside { model.hoveredID = difference.id } else if model.hoveredID == difference.id { model.hoveredID = nil }
        }
        .accessibilityElement(children: .contain)
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(difference.number)")
                .font(.system(size: 14, weight: isOpen ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(isOpen ? Palette.accent : Palette.soft)
                .frame(width: 18, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if difference.isImportant { Circle().fill(Palette.ink).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }.accessibilityLabel("Important") }
                Text(difference.name)
                    .font(.system(size: isOpen ? 17 : 16, weight: isOpen ? .semibold : .regular))
                    .strikethrough(isIgnored)
                    .foregroundStyle(isIgnored ? Palette.soft : Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            // The line to the picture starts behind the words, or behind the value when there is one.
            .modifier(RowPlace(id: difference.id, isOn: isMarked && !showsValue))
            Spacer(minLength: 0)
            if showsValue {
                Text(isIgnored ? "Ignored" : difference.shortValue)
                    .font(.system(size: 14)).monospacedDigit().foregroundStyle(Palette.soft).lineLimit(1).layoutPriority(1)
                    .modifier(RowPlace(id: difference.id, isOn: isMarked))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, model.isNarrow ? 92 : 12)
        .padding(.top, isOpen ? 11 : 6)
        .padding(.bottom, 6)
        .frame(minHeight: 34)
        .contentShape(.rect)
    }

    private var showsValue: Bool { isIgnored || model.isEngineer && !difference.shortValue.isEmpty }

    @ViewBuilder private var details: some View {
        if isIgnored {
            Button("Bring back") { model.bringBack(difference) }.font(.system(size: 14))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(difference.summary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.bottom, 10)
                if !model.isNarrow {
                    if difference.rect != nil { Previews(pair: model.previews[difference.id]).padding(.bottom, 10) }
                    if model.isEngineer { exact }
                }
                if model.editingNoteID == difference.id {
                    NoteField(model: model, id: difference.id, prompt: "Note for this difference", size: 15).padding(.bottom, 12)
                } else if !difference.note.isEmpty {
                    Text("Note: \(difference.note)").fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.bottom, 10)
                }
                actions
            }
        }
    }

    @ViewBuilder private var exact: some View {
        ValueTable(difference: difference, showsAPCA: model.settings.showsAPCA).padding(.bottom, 8)
        Group {
            if let distance = difference.colorDistance {
                Text(String(format: "\u{0394}E76 %.1f, \u{0394}E00 %.1f", distance.e76, distance.e2000)).monospacedDigit()
            }
            if let contrast = difference.designContrastBelowAA {
                Text("The design\u{2019}s own color is hard to read: contrast \(contrast, format: .number.precision(.fractionLength(1))), WCAG AA asks for 4.5.").fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Palette.soft)
        .padding(.bottom, 8)
    }

    private var actions: some View {
        HStack(spacing: 18) {
            if difference.isMotion, model.stage != .motion { Button("Watch it") { model.stage = .motion } }
            CopyButton(title: model.isEngineer ? "Copy fix" : "Copy") { model.copyFix(difference) }
            if model.editingNoteID != difference.id {
                Button(difference.note.isEmpty ? "Note" : "Edit note") { model.beginEditing(difference.id) }.checkable("Note on \(difference.name)")
            }
            Button("Ignore") { model.ignore(difference, movesOn: model.isNarrow) }.hint("This one is fine (I)")
            MenuButton(id: "more-\(difference.id)", entries: more) { Text("More") }.checkable("More")
        }
        .font(.system(size: 14))
    }

    private func more() -> [MenuEntry] {
        var entries = [MenuEntry(title: difference.isImportant ? "Not important" : "Mark as important") { model.setImportant(!difference.isImportant, for: difference.id) }]
        if difference.rect != nil {
            entries += [
                MenuEntry(title: "Look closer") { model.lookCloser(at: difference) },
                MenuEntry(title: "Copy its picture", isEnabled: model.previews[difference.id] != nil) { model.copyPicture(of: difference) },
            ]
        }
        entries.append(MenuEntry(title: "Copy all fixes", key: "\u{2318}E") { model.copyFixes() })
        return entries
    }
}

private struct RowPlace: ViewModifier {
    let id: UUID
    let isOn: Bool

    func body(content: Content) -> some View {
        content.transformAnchorPreference(key: RowPlaces.self, value: .bounds) { value, anchor in
            if isOn { value.titles[id] = anchor }
        }
    }
}

private struct Previews: View {
    let pair: (design: CGImage, build: CGImage)?

    var body: some View {
        HStack(spacing: 10) {
            piece(pair?.design, "Design")
            piece(pair?.build, "Build")
        }
        .accessibilityHidden(true)
    }

    private func piece(_ image: CGImage?, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Palette.fill
                .overlay { if let image { Image(decorative: image, scale: 2).resizable().interpolation(.high).aspectRatio(contentMode: .fill) } }
                .frame(height: 66)
                .clipShape(.rect(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.hair, lineWidth: 1) }
            Text(name).font(.system(size: 13)).foregroundStyle(Palette.soft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Design and Build next to each other, one row for each measured value.
struct ValueTable: View {
    let difference: Difference
    let showsAPCA: Bool

    var body: some View {
        let rows = difference.rows.filter { $0.kind != .apca || showsAPCA }
        if !rows.isEmpty {
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 5) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text("Design")
                    Text("Build")
                }
                .foregroundStyle(Palette.soft)
                ForEach(rows) { row in
                    GridRow {
                        Text(row.kind == .radius ? "Corners" : row.label).foregroundStyle(Palette.soft).fixedSize()
                        cell(row.design, row.designColor, row.designToken, isEstimate: row.isEstimate)
                        cell(row.build, row.buildColor, row.buildToken, isEstimate: row.isEstimate)
                    }
                }
            }
            .font(.system(size: 14))
            .textSelection(.enabled)
        }
    }

    private func cell(_ text: String, _ color: RGBAColor?, _ token: String?, isEstimate: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                if let color { Swatch(color: color) }
                Text(isEstimate ? "about \(text)" : text).monospacedDigit().lineLimit(3)
            }
            if let token { Text(token).foregroundStyle(Palette.soft).lineLimit(1).truncationMode(.middle).hint(token) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Difference {
    var title: String { isNamedByText ? "\u{201C}\(name)\u{201D}" : name }
}

/// A click elsewhere keeps what was written, Escape does not. The text itself lives in the model, so
/// that nothing can close the field and lose it.
private struct NoteField: View {
    @Bindable var model: ParityViewModel
    let id: UUID
    let prompt: String
    let size: CGFloat

    var body: some View {
        Field(prompt: prompt, text: $model.editingText, size: size, isFocusedAtStart: true, onSubmit: keep, onLeave: { if model.editingNoteID == id { withAnimation(Motion.quick) { model.commitEditing() } } })
            .onExitCommand {
                model.cancelEditing()
                model.leaveField()
            }
    }

    private func keep() {
        withAnimation(Motion.quick) { model.commitEditing() }
        model.leaveField()
    }
}

// MARK: - Checklist

private struct ChecklistRows: View {
    @Bindable var model: ParityViewModel
    @State private var draft = ""

    var body: some View {
        // One column for the answers, also when only some rows can be removed.
        let hasOwn = model.checklist.contains(where: isOwn)
        ForEach(Array(model.checklist.enumerated()), id: \.element.id) { index, item in
            ZStack(alignment: .trailing) {
                PlainRow(title: item.name, detail: words(item.verdict), isDetailStrong: item.verdict != .unchecked) {
                    model.checklist[index].verdict.cycle()
                }
                .padding(.trailing, hasOwn ? 22 : 0)
                .accessibilityLabel("\(item.name), \(words(item.verdict))")
                if isOwn(item) {
                    IconButton(glyph: .close, name: "Remove \(item.name)", size: 24) { model.checklist.removeAll { $0.id == item.id } }
                        .scaleEffect(0.7)
                        .padding(.trailing, 4)
                        .hint("Remove")
                }
            }
        }
        Field(prompt: "Add something to check", text: $draft, onSubmit: add).padding(.horizontal, 12)
    }

    private func words(_ verdict: ComponentVerdict) -> String {
        switch verdict {
        case .unchecked: "Not checked"
        case .same: "Same"
        case .differs: "Differs"
        }
    }

    private func isOwn(_ item: ComponentCheckItem) -> Bool { !ComponentCheckItem.defaultChecklist.contains { $0.name == item.name } }

    private func add() {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        withAnimation(Motion.quick) { model.checklist.append(ComponentCheckItem(name: name)) }
        draft = ""
    }
}

// MARK: - Notes

private struct NoteRows: View {
    @Bindable var model: ParityViewModel
    @FocusState private var isWritingComment: Bool

    var body: some View {
        let onDifferences = model.report.all.filter { !$0.note.isEmpty }
        if model.pendingNoteRect != nil {
            Field(prompt: "What should change here?", text: $model.noteDraft, size: 17, isFocusedAtStart: true, onSubmit: {
                model.addNote(model.noteDraft)
                model.leaveField()
            })
            .onExitCommand {
                model.noteDraft = ""
                model.tool = nil
                model.leaveField()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        ForEach(model.report.notes) { note in
            if model.editingNoteID == note.id {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    number(note.number, isOn: true)
                    NoteField(model: model, id: note.id, prompt: "What should change here?", size: 16)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            } else {
                row(note.text, "Delete", number: note.number, open: { model.beginEditing(note.id) }, end: { model.deleteNote(note.id) }).hint("Click to change it")
            }
        }
        ForEach(onDifferences) { difference in
            row(difference.note, difference.name, number: difference.number, open: { model.select(difference.id) }, end: { model.select(difference.id) })
        }
        if model.pendingNoteRect == nil, model.report.notes.isEmpty, onDifferences.isEmpty {
            ListNote(text: "No notes yet. Take Note and drag a box on the picture.")
        }
        Text("About the whole screen").font(.system(size: 14)).foregroundStyle(Palette.soft).padding(.horizontal, 12).padding(.top, 18)
        TextField("About the whole screen", text: $model.sessionNotes, prompt: Text("Goes to the top of the report").foregroundStyle(Palette.soft), axis: .vertical)
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(.system(size: 16))
            .tint(Palette.accent)
            .lineLimit(1...6)
            .focused($isWritingComment)
            .onExitCommand { model.leaveField() }
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(isWritingComment ? Palette.accent : Palette.ghost).frame(height: 1) }
            .padding(.horizontal, 12)
        if !model.measurements.isEmpty {
            Text("Measured").font(.system(size: 14)).foregroundStyle(Palette.soft).padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 4)
            ForEach(model.measurements) { item in
                row(MeasureLabel.text(item, model: model), "Delete", open: { model.tool = .measure }, end: {
                    model.rememberForUndo("Delete Measurement")
                    model.measurements.removeAll { $0.id == item.id }
                })
            }
        }
    }

    private func number(_ number: Int, isOn: Bool) -> some View {
        Text("\(number)").font(.system(size: 14, weight: isOn ? .semibold : .regular)).monospacedDigit().foregroundStyle(isOn ? Palette.accent : Palette.soft).frame(width: 18, alignment: .leading)
    }

    private func row(_ text: String, _ end: String, number: Int? = nil, open: @escaping () -> Void, end action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let number { self.number(number, isOn: false) }
            Button(action: open) {
                Text(text).font(.system(size: 16)).monospacedDigit().fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            Button(action: action) { Text(end).truncationMode(.tail).frame(maxWidth: 110, alignment: .trailing).fixedSize(horizontal: true, vertical: false) }
                .buttonStyle(.quietWord).font(.system(size: 14))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }
}
