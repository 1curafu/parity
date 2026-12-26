import AppKit
import ParityCore
import SwiftUI
import UniformTypeIdentifiers

/// Tools for the picture, and below them everything that changes how both pictures are compared.
struct SideTools: View {
    @Bindable var model: ParityViewModel
    let plan: WindowPlan

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ToolRow(model: model, tool: .loupe, glyph: .loupe, name: "Loupe", key: "Z", hint: "Compare single pixels")
                ToolRow(model: model, tool: .measure, glyph: .measure, name: "Measure", key: "M", hint: "Measure a distance")
                ToolRow(model: model, tool: .note, glyph: .note, name: "Note", key: "N", hint: "Write something about a place")
                ToolRow(model: model, tool: .skip, glyph: .skip, name: "Skip area", key: "G", hint: "Leave a place out of the comparison")
                zoom
                Color.clear.frame(height: 18)
                RowButton(glyph: .adjust, name: "Adjust", isOn: model.isAdjusting) { withAnimation(Motion.panel) { model.isAdjusting.toggle() } }
                    .popup("adjust", isPresented: Binding { model.isAdjusting && !plan.hasRoomToAdjust } set: { if !$0 { model.isAdjusting = false } }, edge: .leading) { AdjustCard(model: model) }
                    .accessibilityHint("Line up, crop, compare")
                if model.isAdjusting, plan.hasRoomToAdjust { AdjustRows(model: model).padding(.top, 4).transition(.opacity) }
            }
            .padding(.bottom, 16)
        }
        .scrollIndicators(.never)
        .font(.system(size: 14))
    }

    private var zoom: some View {
        let zoom = model.transform.zoom
        return HStack(spacing: 0) {
            SignButton(text: "\u{2212}", isEnabled: zoom > 1.01) { change(zoom / 1.5) }.accessibilityLabel("Zoom out").padding(.leading, -7)
            Text("\(Int((zoom * 100).rounded()))%").monospacedDigit().foregroundStyle(Palette.soft).frame(minWidth: 44)
            SignButton(text: "+", isEnabled: zoom < 15.9) { change(zoom * 1.5) }.accessibilityLabel("Zoom in")
            if zoom > 1.01 { Button("Fit") { model.resetView() }.padding(.leading, 6).hint("Whole picture (0)") }
        }
        .frame(height: 32)
    }

    private func change(_ zoom: Double) {
        if zoom > model.transform.zoom, let chosen = model.report[id: model.selectedID]?.rect { return model.center(on: chosen, zoom: min(zoom, 16)) }
        model.setZoom(zoom < 1.1 ? 1 : zoom, animated: true)
    }
}

private struct ToolRow: View {
    @Bindable var model: ParityViewModel
    let tool: CanvasTool
    let glyph: Glyph
    let name: String
    let key: String
    let hint: String

    var body: some View {
        RowButton(glyph: glyph, name: name, key: key, isOn: model.tool == tool) { model.tool = model.tool == tool ? nil : tool }
            .disabled(model.isUnrelated)
            .opacity(model.isUnrelated ? Palette.disabled : 1)
            .hint(hint)
            .checkable(name)
    }
}

private struct RowButton: View {
    let glyph: Glyph
    let name: String
    var key: String?
    let isOn: Bool
    let action: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Icon(glyph).foregroundStyle(isOn ? Palette.accent : isHovering ? Palette.ink : Palette.soft)
                Text(name).fontWeight(isOn ? .semibold : .regular)
                Spacer(minLength: 0)
                if let key { Text(key).foregroundStyle(Palette.soft).accessibilityHidden(true) }
            }
            .frame(height: 32)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .focusRing(isFocused, radius: 3)
        .onHover { isHovering = $0 }
        .animation(Motion.quick, value: isHovering)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The same rows on a card, where there is no room beside the picture.
struct AdjustCard: View {
    let model: ParityViewModel

    var body: some View {
        AdjustRows(model: model)
            .font(.system(size: 14))
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
            .padding(.top, 4)
            .frame(width: 268)
    }
}

private struct AdjustRows: View {
    @Bindable var model: ParityViewModel

    @State private var ownCrops: Set<SourceSlot> = []

    private var isMoved: Bool { model.transform.buildOffsetPixels != .zero || abs(model.transform.buildScale - 1) > 0.0001 || !model.transform.trimA.isZero || !model.transform.trimB.isZero }

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: 0) {
            title("Line up") {
                HStack(spacing: 14) {
                    if isMoved { Button("Reset") { model.resetAlignment() } }
                    Button("Auto") { model.lineUp() }
                }
                .buttonStyle(.quietWord)
            }
            .hint("Option and the arrow keys move the build")
            row("Right") { NumberStepper(name: "Move build right", value: offset(\.x)).padding(.trailing, -7) }
            row("Down") { NumberStepper(name: "Move build down", value: offset(\.y)).padding(.trailing, -7) }
            row("Scale") {
                NumberStepper(name: "Scale build", value: Binding { model.transform.buildScale * 100 } set: { value in
                    model.transform.buildScale = min(max(value / 100, 0.25), 4)
                    model.scan(delay: .milliseconds(200))
                }, suffix: "%").padding(.trailing, -7)
            }
            title("Crop") { EmptyView() }
            crop("Design", .reference)
            crop("Build", .build)
            title("Compare") { EmptyView() }
            if model.isEngineer {
                row("Formula") { ChoiceButton(name: "Formula", selection: $settings.colorFormula, options: ColorFormula.allCases.map { ($0, $0.title) }) }
            }
            row("Smoothed edges") { ChoiceButton(name: "Smoothed edges", selection: $settings.ignoresAntialiasing, options: [(false, "Counted"), (true, "Ignored")]) }
            if model.isEngineer {
                row("Color names") { ChoiceButton(name: "Color names", selection: TokenChoice.binding(settings), options: TokenChoice.allCases.map { ($0, $0.title) }) }
            }
            title("Look") { EmptyView() }
            row("Around") { ChoiceButton(name: "Around the picture", selection: $settings.backdrop, options: [(.auto, "Window"), (.light, "Light"), (.dark, "Dark"), (.checker, "Checkers")]) }
            row("Color vision") {
                ChoiceButton(name: "Color vision", selection: $model.visionSimulation, options: [
                    (.none, "Normal"), (.protanopia, "No red"), (.deuteranopia, "No green"), (.tritanopia, "No blue"), (.achromatopsia, "No color"),
                ])
            }
        }
    }

    private func title(_ text: String, @ViewBuilder _ end: () -> some View) -> some View {
        HStack {
            Text(text).fontWeight(.semibold)
            Spacer(minLength: 0)
            end()
        }
        .frame(minHeight: 27)
        .padding(.top, 12)
    }

    private func row(_ text: String, @ViewBuilder _ end: () -> some View) -> some View {
        HStack {
            Text(text).foregroundStyle(Palette.soft)
            Spacer(minLength: 0)
            end()
        }
        .frame(minHeight: 27)
    }

    private func offset(_ axis: WritableKeyPath<SIMD2<Double>, Double>) -> Binding<Double> {
        Binding { model.transform.buildOffsetPixels[keyPath: axis] } set: { value in
            model.transform.buildOffsetPixels[keyPath: axis] = min(max(value, -4000), 4000)
            model.scan(delay: .milliseconds(200))
        }
    }

    // MARK: Crop

    private enum Crop: Hashable { case preset(WindowTrimPreset), own }

    @ViewBuilder private func crop(_ title: String, _ slot: SourceSlot) -> some View {
        let preset = slot == .reference ? model.trimPresetA : model.trimPresetB, insets = slot == .reference ? model.transform.trimA : model.transform.trimB
        let isOwn = ownCrops.contains(slot) || insets != preset.insets
        row(title) {
            ChoiceButton(name: "Crop \(title.lowercased())", selection: Binding { isOwn ? .own : .preset(preset) } set: { choice in
                switch choice {
                case .own: ownCrops.insert(slot)
                case .preset(let preset):
                    ownCrops.remove(slot)
                    model.setTrim(preset, for: slot)
                }
            }, options: [
                (Crop.preset(.none), "Nothing"), (.preset(.macTitlebar), "Title bar"), (.preset(.browserToolbar), "Browser bars"), (.preset(.iosSimulatorBezel), "Simulator frame"), (.own, "By hand"),
            ])
        }
        if isOwn {
            edge("Top", slot, \.top, insets, isFlat: true)
            edge("Bottom", slot, \.bottom, insets, isFlat: true)
            edge("Left", slot, \.left, insets, isFlat: false)
            edge("Right", slot, \.right, insets, isFlat: false)
        }
    }

    /// How much is cut off, in the unit everything else is measured in.
    private func edge(_ title: String, _ slot: SourceSlot, _ path: WritableKeyPath<TrimInsets, Double>, _ insets: TrimInsets, isFlat: Bool) -> some View {
        let size = model.source(slot).pixelSize
        let whole = max(1, model.report.unit.value(Double(isFlat ? size.height : size.width)))
        return row(title) {
            NumberStepper(name: "Crop \(title.lowercased())", value: Binding { insets[keyPath: path] * whole } set: { model.setTrim(path, to: $0 / whole, for: slot) }).padding(.trailing, -7)
        }
        .padding(.leading, 12)
    }
}

/// Where the names of colors come from.
enum TokenChoice: CaseIterable, Hashable {
    case none, tailwind, file

    var title: String {
        switch self {
        case .none: "Nothing"
        case .tailwind: "Tailwind"
        case .file: "Own file"
        }
    }

    @MainActor static func binding(_ settings: AppSettings) -> Binding<TokenChoice> {
        Binding {
            settings.tokenMap == nil ? .none : settings.tokenSource == AppSettings.builtInTokens ? .tailwind : .file
        } set: { choice in
            switch choice {
            case .none: settings.clearTokens()
            case .tailwind: settings.useBuiltInTokens()
            case .file: chooseFile(settings)
            }
        }
    }

    @MainActor static func chooseFile(_ settings: AppSettings) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "css") ?? .plainText, .plainText]
        panel.message = "Choose a JSON or CSS file with color values."
        if panel.runModal() == .OK, let url = panel.url { settings.loadTokens(from: url) }
    }
}
