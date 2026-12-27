import ParityCore
import SwiftUI

/// The sheet of paper with the picture on it, and what belongs to the picture itself: whose it is,
/// numbers beside the differences, notes, measuring, and the one strip of controls of the view.
struct CanvasStage: View {
    @Bindable var model: ParityViewModel
    let plan: WindowPlan

    private var isZoomed: Bool { model.transform.zoom > 1.01 }

    var body: some View {
        let size = plan.paper.size, bands = Self.bands(model, plan)
        ZStack(alignment: .topLeading) {
            ComparisonCanvasView(model: model)
                .accessibilityElement()
                .accessibilityLabel(model.showsDesign ? "Design" : "Build")
                .accessibilityValue(model.report.headline)
            if model.hasBoth, model.pictureRect.width > 1 {
                if model.stage == .split, !isZoomed, let rest = rests.first { SplitEnds(transform: model.transform, rest: rest, size: size) }
                if !isZoomed {
                    ForEach(Array(rests.enumerated()), id: \.offset) { CropMarks().frame(width: $1.width + 18, height: $1.height + 18).offset(x: $1.minX - 9, y: $1.minY - 9) }
                }
                AreaOverlays(model: model)
                if isZoomed {
                    // The picture is larger than its place. Paper keeps the controls readable.
                    Palette.paper.frame(width: size.width, height: bands.top - 8)
                    Palette.paper.frame(width: size.width, height: bands.bottom - 8).offset(y: size.height - bands.bottom + 8)
                }
                Captions(model: model, rests: rests, plan: plan)
                if model.stage == .differences, model.hasScanned, !model.isUnrelated, !model.showsDesign {
                    if isZoomed { ChosenNumber(model: model, sight: CGRect(origin: .zero, size: size).inset(by: bands)) } else {
                        if model.isEngineer, !plan.isNarrow { PointRulers(model: model) }
                        Numbers(model: model)
                    }
                }
                strip(size, bands)
                if !plan.isNarrow {
                    ViewWords(model: model).frame(width: size.width).position(x: size.width / 2, y: size.height - 37)
                }
                LoupePanel(model: model)
                if let menu = model.canvasMenu {
                    Color.clear.frame(width: 1, height: 1)
                        .popup("canvas", isPresented: Binding { model.canvasMenu != nil } set: { if !$0 { model.canvasMenu = nil } }) { MenuList(entries: menu.entries) }
                        .offset(x: menu.point.x, y: menu.point.y)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Palette.paper)
        .onChange(of: size, initial: true) { _, size in
            model.viewportSize = size
            model.setMargins(bands, animated: false)
        }
        .onChange(of: [bands.top, bands.left, bands.bottom, bands.right]) { model.setMargins(Self.bands(model, plan), animated: true) }
    }

    // MARK: Room

    /// Space around the picture for what is written there.
    static func bands(_ model: ParityViewModel, _ plan: WindowPlan) -> NSEdgeInsets {
        if plan.isNarrow {
            return switch model.stage {
            case .sideBySide: NSEdgeInsets(top: 46, left: 36, bottom: 54, right: 36)
            case .split: NSEdgeInsets(top: 46, left: 44, bottom: 62, right: 44)
            default: NSEdgeInsets(top: 46, left: 44, bottom: 94, right: 44)
            }
        }
        // The same in every view, so that the picture stays where it is when the view changes.
        let side: CGFloat = model.isEngineer ? 76 : 64, bottom: CGFloat = model.isEngineer ? 176 : 150
        guard model.stage == .sideBySide else { return NSEdgeInsets(top: 48, left: side, bottom: bottom, right: side) }
        // Each picture has half the width, so a margin counts double.
        return NSEdgeInsets(top: 48, left: 56, bottom: model.transform.isStacked ? 92 : bottom, right: 56)
    }

    /// Where the pictures lie when nothing is zoomed: one, or both of side by side.
    private var rests: [CGRect] { model.restingRects }

    // MARK: The strip

    private func strip(_ size: CGSize, _ bands: NSEdgeInsets) -> some View {
        let isExact = model.stage == .differences && model.isEngineer && !plan.isNarrow
        let bottom = isZoomed ? size.height - bands.bottom : rests.map(\.maxY).max() ?? 0
        let y = bottom + (plan.isNarrow ? 22 : isExact ? 52 : 26)
        return ViewStrip(model: model)
            .frame(width: min(model.stage == .motion ? 500 : 440, size.width - 40))
            .frame(width: size.width)
            .offset(y: y)
            .opacity(model.hasScanned && !model.isUnrelated && (model.report.all.count > 0 || model.stage != .differences) ? 1 : 0)
            .animation(Motion.quick, value: isZoomed)
    }
}

extension ParityViewModel {
    var restingRects: [CGRect] {
        var rest = transform
        rest.resetView()
        let view = SIMD2(Double(max(1, viewportSize.width)), Double(max(1, viewportSize.height)))
        let halves: [Int?] = stage == .sideBySide ? [0, 1] : [nil]
        return halves.map { half in
            let aspect = half == 1 ? renderer.buildAspectRatio : renderer.referenceAspectRatio
            let size = viewportSize
            func point(_ u: Double, _ v: Double) -> CGPoint {
                let p = rest.imageUVToViewport(imageUV: SIMD2(u, v), viewportSize: view, imageAspect: aspect, sideBySideHalf: half)
                return CGPoint(x: p.x * size.width, y: p.y * size.height)
            }
            let a = point(0, 0), b = point(1, 1)
            return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
        }
    }
}

/// The line of Split reaches a little past the picture, so that it can be seen and taken.
private struct SplitEnds: View {
    let transform: ViewportTransform
    let rest: CGRect
    let size: CGSize

    var body: some View {
        let isFlat = transform.splitOrientation == .horizontal
        let at = transform.splitPosition * (isFlat ? size.height : size.width)
        if isFlat ? (rest.minY...rest.maxY).contains(at) : (rest.minX...rest.maxX).contains(at) {
            ForEach(0..<2, id: \.self) { end in
                Rectangle().fill(Palette.accent)
                    .frame(width: isFlat ? 14 : 1, height: isFlat ? 1 : 14)
                    .offset(x: isFlat ? (end == 0 ? rest.minX - 14 : rest.maxX) : at - 0.5, y: isFlat ? at - 0.5 : (end == 0 ? rest.minY - 14 : rest.maxY))
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Whose picture it is

private struct Captions: View {
    @Bindable var model: ParityViewModel
    let rests: [CGRect]
    let plan: WindowPlan

    var body: some View {
        ForEach(Array(captions.enumerated()), id: \.offset) { index, caption in
            let rest = rests[min(index, rests.count - 1)]
            Text(caption).font(.system(size: 14, weight: .semibold))
                .frame(width: rest.width + 18, alignment: index == 1 && rests.count == 1 ? .trailing : .leading)
                .offset(x: rest.minX - 9, y: top(rest))
                .allowsHitTesting(false)
        }
        if model.stage == .differences, model.hasScanned, let rest = rests.first {
            // In line with the corners of the picture. What can be pressed stands left, what is only told right.
            HStack(spacing: 12) {
                Words(name: "Picture", selection: Binding { model.showsDesign } set: { model.isDesignPinned = $0 }, options: [
                    .init(value: false, title: "Build"), .init(value: true, title: "Design"),
                ], spacing: 12)
                Spacer(minLength: 0)
                // Beside a narrow picture there is room to the right.
                if !plan.isNarrow { Text(readout).font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.soft).fixedSize() }
            }
            .frame(width: max(rest.width + 18, 120), height: 26, alignment: .leading)
            .offset(x: rest.minX - 9, y: top(rest) - 4)
        }
    }

    private func top(_ rest: CGRect) -> CGFloat { model.transform.zoom > 1.01 && !model.transform.isStacked ? 11 : rest.minY - 37 }

    private var captions: [String] {
        switch model.stage {
        case .differences: model.hasScanned ? [] : ["Build"]
        case .motion: [model.showsDesign ? "Design" : "Build"]
        case .split, .overlay, .sideBySide: ["Design", "Build"]
        }
    }

    /// The size of the picture, or the place and color under the pointer.
    private var readout: String {
        guard model.isEngineer else { return "Hold Space for the design" }
        let unit = model.report.unit, size = model.contentSize
        guard let uv = model.hoverUV, (0...1).contains(uv.x), (0...1).contains(uv.y), let a = model.bufferA, let b = model.bufferB else {
            return "\(unit.number(Double(size.width))) \u{00D7} \(unit.text(Double(size.height)))"
        }
        let raw = model.showsDesign ? model.transform.rawUVForA(contentUV: uv) : model.transform.rawUVForB(contentUV: uv, referenceSize: a.size)
        let color = (model.showsDesign ? a : b).sampleNormalized(u: raw.x, v: raw.y)
        return "x \(unit.number((uv.x * Double(size.width)).rounded())), y \(unit.number((uv.y * Double(size.height)).rounded()))   \(color.displayHex)"
    }
}

// MARK: - Numbers and exact places

/// The number of each difference, at its height beside the picture. The same as in the list.
struct Numbers: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        let picture = model.pictureRect, places = places
        let chosen = places.first { $0.id == model.selectedID }
        ForEach(marks(places, beside: chosen)) { mark in
            if mark.isRange { line(from: mark.from, to: mark.to, x: picture.minX - 6) }
            Button { choose(mark, places) } label: { label(mark.label, isOn: false, isPointedAt: places.contains { $0.id == model.hoveredID && mark.numbers.contains($0.number) }) }
                .buttonStyle(PressStyle())
                .onHover { inside in point(at: places.first { mark.numbers.contains($0.number) }?.id, inside) }
                .accessibilityLabel(mark.numbers.count == 1 ? "Difference \(mark.label)" : "Differences \(mark.label)")
                .offset(x: picture.minX - 16 - 60, y: mark.middle - 11)
        }
        ForEach(places.filter { $0.isTall && $0.id == (model.hoveredID ?? model.selectedID) }) { line(from: $0.top, to: $0.bottom, x: picture.minX - 6) }
        if let chosen {
            Button { if !model.isNarrow { model.select(nil) } } label: { label("\(chosen.number)", isOn: true, isPointedAt: false) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Difference \(chosen.number)")
                .offset(x: picture.minX - 16 - 60, y: chosen.y - 11)
        }
    }

    private func label(_ text: String, isOn: Bool, isPointedAt: Bool) -> some View {
        Text(text)
            .font(.system(size: 14, weight: isOn ? .semibold : .regular)).monospacedDigit()
            .foregroundStyle(isOn ? Palette.accent : isPointedAt ? Palette.ink : Palette.soft)
            .fixedSize()
            .frame(minWidth: 28, minHeight: 22, alignment: .trailing)
            .contentShape(.rect)
            .frame(width: 60, alignment: .trailing)
    }

    private func line(from: CGFloat, to: CGFloat, x: CGFloat) -> some View {
        Rectangle().fill(Palette.ghost).frame(width: 1, height: max(1, to - from)).offset(x: x, y: from).allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Place: Identifiable { var id: UUID; var number: Int; var top: CGFloat; var bottom: CGFloat; var isTall: Bool { bottom - top > 60 }; var y: CGFloat { isTall ? top + 11 : (top + bottom) / 2 } }

    private var places: [Place] {
        model.report.shown.compactMap { difference in
            guard let rect = difference.buildRect ?? difference.rect else { return nil }
            let area = model.viewRect(rect)
            return Place(id: difference.id, number: difference.number, top: area.minY, bottom: area.maxY)
        }
    }

    /// Everything but the chosen one, which has a number of its own.
    private func marks(_ places: [Place], beside chosen: Place?) -> [NumberMark] {
        NumberMark.group(places.filter { $0.id != chosen?.id }.map { ($0.number, $0.y) }, gap: 17).filter { mark in chosen.map { abs($0.y - mark.middle) >= 17 } ?? true }
    }

    /// The first of a range, then one after the other.
    private func choose(_ mark: NumberMark, _ places: [Place]) {
        model.select(places.filter { mark.numbers.contains($0.number) }.min { $0.number < $1.number }?.id)
    }

    private func point(at id: UUID?, _ inside: Bool) {
        if inside { model.hoveredID = id } else if model.hoveredID == id { model.hoveredID = nil }
    }
}

/// In a zoomed picture there is no edge to write at, so the number stands at its place.
private struct ChosenNumber: View {
    let model: ParityViewModel
    let sight: CGRect

    var body: some View {
        if let chosen = model.report[id: model.selectedID], chosen.state == .shown, let place = chosen.buildRect ?? chosen.rect, model.viewRect(place).intersects(sight) {
            let area = model.viewRect(place)
            Text("\(chosen.number)").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.accent)
                .frame(width: 28, height: 22, alignment: .trailing)
                .offset(x: max(8, area.minX - 38), y: min(max(area.minY, sight.minY), sight.maxY - 22))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Points along the right and the lower edge, and where the chosen element should be.
private struct PointRulers: View {
    let model: ParityViewModel

    var body: some View {
        let picture = model.pictureRect, unit = model.report.unit, size = model.contentSize
        let across = unit.value(Double(size.width)), down = unit.value(Double(size.height))
        Canvas { context, _ in
            guard across > 0, down > 0 else { return }
            let scale = picture.width / across, step = Self.step(scale: scale)
            func number(_ value: Double) -> Text { Text(value, format: .number.grouping(.never)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.soft) }
            for index in 0...Int(across / (step / 4)) {
                let isLong = index.isMultiple(of: 4), value = Double(index) * step / 4, x = picture.minX + value * scale
                context.fill(Path(CGRect(x: x, y: picture.maxY + 15, width: 1, height: isLong ? 7 : 4)), with: .color(Palette.ghost))
                if isLong { context.draw(number(value), at: CGPoint(x: x, y: picture.maxY + 32)) }
            }
            for index in 0...Int(down / (step / 4)) {
                let isLong = index.isMultiple(of: 4), value = Double(index) * step / 4, y = picture.minY + value * scale
                context.fill(Path(CGRect(x: picture.maxX + 18, y: y, width: isLong ? 7 : 4, height: 1)), with: .color(Palette.ghost))
                if isLong { context.draw(number(value), at: CGPoint(x: picture.maxX + 30, y: y), anchor: .leading) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        if let chosen = model.report[id: model.selectedID], chosen.state == .shown, let design = chosen.designRect, let build = chosen.buildRect, design != build {
            let rect = model.viewRect(design)
            Rectangle().stroke(Palette.accent, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(width: rect.width, height: rect.height)
                .overlay(alignment: .topTrailing) {
                    Text(chosen.shortValue).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.accent).fixedSize().offset(y: -22)
                }
                .offset(x: rect.minX, y: rect.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// A round number of points that takes at least 50 points of the screen.
    private static func step(scale: Double) -> Double {
        [20, 40, 100, 200, 400, 1000, 2000, 4000].first { $0 * scale >= 50 } ?? 10000
    }
}

// MARK: - Notes, areas and measurements

private struct AreaOverlays: View {
    @Bindable var model: ParityViewModel

    var body: some View {
        ForEach(model.report.notes) { note in
            let rect = model.viewRect(note.rect)
            let isOn = model.editingNoteID == note.id
            CropMarks(length: 8, color: isOn ? Palette.accent : Palette.soft)
                .frame(width: max(rect.width, 14), height: max(rect.height, 14))
                .overlay(alignment: .topTrailing) {
                    // Only the number can be pressed. The place itself belongs to the picture.
                    Button {
                        withAnimation(Motion.panel) { model.tab = .notes }
                        model.beginEditing(note.id)
                    } label: {
                        Text("\(note.number)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(isOn ? Palette.accent : Palette.soft)
                            .fixedSize().frame(minWidth: 24, minHeight: 22, alignment: .bottomTrailing).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .hint(note.text)
                    .accessibilityLabel("Note \(note.number). \(note.text)")
                    .offset(y: -22)
                }
                .allowsHitTesting(model.tool == nil)
                .offset(x: rect.minX, y: rect.minY)
        }
        if model.stage == .motion, !model.showsDesign, let place = model.movingRect(.reference) {
            let rect = model.viewRect(place)
            Rectangle().strokeBorder(Palette.accent, lineWidth: 1)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        ForEach(model.skippedAreas) { area in
            let rect = model.viewRect(area.rect)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: rect.size))
                path.move(to: CGPoint(x: 0, y: rect.height))
                path.addLine(to: CGPoint(x: rect.width, y: 0))
            }
            .stroke(Palette.soft, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        if let draft = model.draftNoteRect ?? model.pendingNoteRect {
            let rect = model.viewRect(draft)
            CropMarks(length: min(8, rect.width / 2), color: model.tool == .skip ? Palette.soft : Palette.accent)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
        if model.tool == .measure {
            ForEach(model.measurements + [model.draftMeasurement].compactMap { $0 }) { MeasureLine(model: model, item: $0) }
        }
    }
}

enum MeasureLabel {
    @MainActor static func text(_ item: MeasurementItem, model: ParityViewModel) -> String {
        let m = item.pixelMetrics(in: model.contentSize), unit = model.report.unit
        if abs(m.dy) < 1 { return unit.text(abs(m.dx)) }
        if abs(m.dx) < 1 { return unit.text(abs(m.dy)) }
        return "\(unit.text(m.distance)) (\(unit.number(abs(m.dx))) across, \(unit.number(abs(m.dy))) down)"
    }
}

private struct MeasureLine: View {
    let model: ParityViewModel
    let item: MeasurementItem

    var body: some View {
        let from = point(item.startUV), to = point(item.endUV)
        let length = max(hypot(to.x - from.x, to.y - from.y), 0.01)
        let end = from.x > to.x ? from : to, isAtEdge = end.x > model.viewportSize.width - 90
        let nx = -(to.y - from.y) / length * 5, ny = (to.x - from.x) / length * 5
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: from)
                path.addLine(to: to)
                for end in [from, to] {
                    path.move(to: CGPoint(x: end.x - nx, y: end.y - ny))
                    path.addLine(to: CGPoint(x: end.x + nx, y: end.y + ny))
                }
            }
            .stroke(Palette.accent, lineWidth: 1.5)
            Text(MeasureLabel.text(item, model: model))
                .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.accent)
                .fixedSize()
                // Beside the right end, where the line does not cover it. Near the edge it goes above.
                .offset(x: isAtEdge ? end.x - 80 : end.x + 9, y: isAtEdge ? end.y - 26 : end.y - 8)
        }
        .allowsHitTesting(false)
    }

    private func point(_ uv: SIMD2<Double>) -> CGPoint {
        model.viewRect(NormalizedRect(x: uv.x, y: uv.y, width: 0, height: 0)).origin
    }
}

// MARK: - Loupe

private struct LoupePanel: View {
    let model: ParityViewModel
    private let cell: CGFloat = 7

    var body: some View {
        if model.tool == .loupe, let sample = model.loupeSample, let point = model.hoverPoint {
            let side = CGFloat(sample.patchSize) * cell
            let width = side * 2 + 8 + 20, height: CGFloat = side + (model.isEngineer ? 86 : 44)
            let x = point.x + 22 + width > model.viewportSize.width - 8 ? point.x - width - 22 : point.x + 22
            let y = min(max(point.y - 50, 8), model.viewportSize.height - height - 8)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    patch("Design", sample.patchA, sample.patchSize, side)
                    patch("Build", sample.patchB, sample.patchSize, side)
                }
                if model.isEngineer {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(sample.colorA.displayHex).frame(width: side, alignment: .leading)
                            Text(sample.colorB.displayHex).frame(width: side, alignment: .leading)
                        }
                        Text("\u{0394}E \(sample.deltaE, format: .number.precision(.fractionLength(1))) at \(model.report.unit.number(Double(sample.pixelX))), \(model.report.unit.text(Double(sample.pixelY)))").foregroundStyle(Palette.soft)
                    }
                    .monospacedDigit()
                }
            }
            .font(.system(size: 13))
            .padding(10)
            .cardSurface(radius: 12)
            .fixedSize()
            .offset(x: max(8, x), y: y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func patch(_ title: String, _ colors: [RGBAColor], _ count: Int, _ side: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Canvas(rendersAsynchronously: false) { context, _ in
                for (index, color) in colors.enumerated() {
                    let rect = CGRect(x: CGFloat(index % count) * cell, y: CGFloat(index / count) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color(Color(color)))
                }
                let middle = CGRect(x: CGFloat(count / 2) * cell, y: CGFloat(count / 2) * cell, width: cell, height: cell)
                context.stroke(Path(middle.insetBy(dx: -1, dy: -1)), with: .color(.white), lineWidth: 1.5)
                context.stroke(Path(middle.insetBy(dx: -2.2, dy: -2.2)), with: .color(.black), lineWidth: 1)
            }
            .frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: 6))
            Text(title).foregroundStyle(Palette.soft)
        }
    }
}
