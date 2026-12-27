import AppKit
import ParityCore
import SwiftUI

/// What will be sent, before it is sent: every sentence, and where it belongs in the build.
struct ReportSheet: View {
    let model: ParityViewModel
    @State private var file: URL?
    @State private var picture: CGImage?

    private var isWide: Bool { model.renderer.buildAspectRatio > 1.2 }

    var body: some View {
        let report = model.report
        HStack(alignment: .top, spacing: model.isNarrow ? 52 : 68) {
            VStack(alignment: .leading, spacing: 0) {
                Text(model.title).font(.system(size: 28, weight: .semibold)).tracking(-0.6).lineLimit(2)
                Text("\(report.headline), \(Date.now.formatted(.dateTime.day().month(.wide)))").font(.system(size: 14)).foregroundStyle(Palette.soft).padding(.top, 6)
                if !model.sessionNotes.isEmpty { Text(model.sessionNotes).lineLimit(4).padding(.top, 14) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(report.shown) { item($0.number, $0.sentence, note: $0.note) }
                        ForEach(report.notes) { item($0.number, $0.text, note: "") }
                        if report.shown.isEmpty, report.notes.isEmpty { Text("The build matches the design.").padding(.vertical, 10) }
                    }
                    .padding(.bottom, 20)
                }
                .mask { VStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 20) } }
                .padding(.top, 22)
                HStack(spacing: 20) {
                    ShareButton(file: file)
                    Button("Save as file") {
                        model.sheet = nil
                        model.saveReport()
                    }
                    Button("Cancel") { model.sheet = nil }.buttonStyle(.quietWord).keyboardShortcut(.cancelAction)
                }
                .padding(.top, 14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            numbered
                .frame(maxWidth: isWide ? (model.isNarrow ? 240 : 500) : model.isNarrow ? 220 : 340, maxHeight: .infinity, alignment: .top)
                .layoutPriority(1)
        }
        .padding(.horizontal, model.isNarrow ? 40 : 48)
        .padding(.top, 48)
        .padding(.bottom, 40)
        .task(id: model.report) {
            // A file of an earlier state must not be sent.
            file = nil
            let build = model.bufferB, size = model.bufferA?.size ?? .zero, transform = model.transform
            picture = await Task.detached(priority: .userInitiated) {
                build?.extractAlignedRegion(rect: NormalizedRect(x: 0, y: 0, width: 1, height: 1), slot: .build, referenceSize: size, transform: transform)?.downscaled(maxDimension: 1200).makeCGImage()
            }.value
            let ready = try? await model.reportFile()
            if !Task.isCancelled { file = ready }
        }
    }

    private func item(_ number: Int, _ text: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("\(number)").monospacedDigit().foregroundStyle(Palette.soft).frame(width: 30, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text).fixedSize(horizontal: false, vertical: true)
                    if !note.isEmpty { Text(note).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .padding(.vertical, 9)
        }
    }

    private var numbered: some View {
        Palette.fill
            .overlay { if let picture { Image(decorative: picture, scale: 1).resizable().interpolation(.high) } }
            .aspectRatio(max(0.05, model.contentSize.aspectRatio), contentMode: .fit)
            .overlay { Rectangle().strokeBorder(Palette.hair, lineWidth: 1) }
            .overlay {
                GeometryReader { geometry in
                    ForEach(marks(height: geometry.size.height)) { mark in label(mark) }
                }
            }
            .accessibilityHidden(true)
    }

    /// The number of each difference and note at its height. A tall area is numbered at its first row.
    private func marks(height: CGFloat) -> [NumberMark] {
        var places: [(number: Int, y: Double)] = []
        for difference in model.report.shown {
            guard let rect = difference.buildRect ?? difference.rect else { continue }
            places.append((difference.number, (rect.minY + min(rect.height / 2, 0.03)) * height))
        }
        for note in model.report.notes { places.append((note.number, (note.rect.minY + min(note.rect.height / 2, 0.03)) * height)) }
        return NumberMark.group(places, gap: 17)
    }

    @ViewBuilder private func label(_ mark: NumberMark) -> some View {
        Text(mark.label).font(.system(size: 14)).monospacedDigit().foregroundStyle(Palette.soft).fixedSize()
            .frame(width: 60, height: 18, alignment: .trailing)
            .offset(x: -72, y: mark.middle - 9)
        if mark.isRange {
            Rectangle().fill(Palette.ghost).frame(width: 1, height: mark.to - mark.from).offset(x: -6, y: mark.from)
        }
    }
}

/// Hands the finished file to the Mac's own list of people and apps.
private struct ShareButton: View {
    let file: URL?
    @State private var anchor = NSView()

    var body: some View {
        Button("Send\u{2026}") {
            guard let file else { return }
            NSSharingServicePicker(items: [file]).show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        }
        .buttonStyle(.pill)
        .disabled(file == nil)
        .background(AnchorView(view: anchor))
    }

    private struct AnchorView: NSViewRepresentable {
        let view: NSView
        func makeNSView(context: Context) -> NSView { view }
        func updateNSView(_ view: NSView, context: Context) {}
    }
}

/// The text for a coding agent, readable before it is copied.
struct FixesSheet: View {
    let model: ParityViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Fixes as text").font(.system(size: 28, weight: .semibold)).tracking(-0.6)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) { ForEach(Array(lines.enumerated()), id: \.offset) { paragraph($1) } }
                    .font(.system(size: 14)).monospacedDigit().textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 20)
            }
            .mask { VStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 20) } }
            .padding(.top, 20)
            HStack(spacing: 20) {
                Button("Copy") {
                    model.sheet = nil
                    model.copyFixes()
                }
                .buttonStyle(.pill)
                .keyboardShortcut(.defaultAction)
                Button("Cancel") { model.sheet = nil }.buttonStyle(.quietWord).keyboardShortcut(.cancelAction)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 48)
        .padding(.top, 48)
        .padding(.bottom, 40)
    }

    private var lines: [String] { model.fixText.components(separatedBy: "\n") }

    /// What belongs to a number stands below its words, not below the number.
    @ViewBuilder private func paragraph(_ line: String) -> some View {
        if line.isEmpty { Color.clear.frame(height: 6) } else if let mark = line.firstMatch(of: /^(\d+\.|-)\s/) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(mark.1).foregroundStyle(Palette.soft).frame(width: 26, alignment: .leading)
                Text(line[mark.range.upperBound...]).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            let text = line.trimmingCharacters(in: .whitespaces)
            Text(text).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.leading, line.hasPrefix(" ") ? 26 : 0)
        }
    }
}
