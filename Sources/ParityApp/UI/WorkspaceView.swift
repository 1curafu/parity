import AppKit
import ParityCore
import SwiftUI

/// Where everything lies in a window of a given size. Words on the left, the picture on its sheet of
/// paper, tools on the right. A narrow window has one column: words, picture, one difference.
struct WindowPlan: Equatable {
    var size: CGSize
    var isAdjusting = false
    /// Measured heights of the words above and the difference below the picture in a narrow window.
    var headerHeight: CGFloat = 62
    var cardHeight: CGFloat = 96

    static let columnX: CGFloat = 56, columnWidth: CGFloat = 312, top: CGFloat = 97
    /// The line from the words to the picture runs down here.
    static let gutter: CGFloat = 388

    var isNarrow: Bool { size.width < 980 }
    /// Below this, the settings of the comparison open as a card instead of pushing the picture aside.
    var hasRoomToAdjust: Bool { size.width >= 1080 }
    var toolsWidth: CGFloat { isAdjusting && hasRoomToAdjust ? 232 : 132 }

    var paper: CGRect {
        if isNarrow {
            let top = 72 + headerHeight + 14
            return CGRect(x: 20, y: top, width: max(200, size.width - 40), height: max(180, size.height - top - cardHeight - 10 - 48))
        }
        let right = size.width - 28 - toolsWidth - 26
        return CGRect(x: 396, y: 56, width: max(200, right - 396), height: max(200, size.height - 72))
    }

    /// Room for the two empty sheets at the start.
    var sheets: CGRect {
        if isNarrow {
            let top = 72 + headerHeight + 40
            return CGRect(x: 32, y: top, width: size.width - 64, height: max(160, size.height - top - 170))
        }
        return CGRect(x: 396, y: 104, width: size.width - 396 - 28, height: max(200, size.height - 104 - 100))
    }
}

/// One comparison window.
struct WorkspaceView: View {
    @Bindable var model: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isJoined = true
    @State private var showsCanvas = false
    @State private var headerHeight: CGFloat = 62
    @State private var cardHeight: CGFloat = 96
    @State private var dropSide: SourceSlot?
    @State private var joinTask: Task<Void, Never>?

    private var canvasScheme: ColorScheme {
        switch model.settings.backdrop {
        case .dark: .dark
        case .light: .light
        case .auto, .checker: colorScheme
        }
    }

    var body: some View {
        followingSettings
            .modifier(GuideSteps(model: model))
            .navigationTitle(model.title)
            .onAppear(perform: appear)
            .onChange(of: model.hasBoth) { _, hasBoth in
                if hasBoth { join() } else { part() }
            }
            .onChange(of: model.selectedID) { model.selectFirstIfNarrow() }
            .onChange(of: model.menuState) { FrontWindow.shared.refresh() }
    }

    private func appear() {
        if model.hasBoth {
            showsCanvas = true
            return
        }
        // The stack rests for a moment, then the sheets come apart.
        Task {
            try? await Task.sleep(for: .milliseconds(AppSettings.isVerificationRun ? 0 : 260))
            withAnimation(Motion.sheets) { isJoined = model.hasBoth }
        }
    }

    private var followingSettings: some View {
        styled
            .onChange(of: canvasScheme, initial: true) { _, scheme in model.isLightMode = scheme == .light }
            .onChange(of: model.settings.backdrop) { model.syncRenderer() }
            .onChange(of: model.settings.ignoresAntialiasing) { model.scan() }
            .onChange(of: model.settings.tokenSource) { model.scan() }
            .onChange(of: model.settings.colorFormula) { model.rebuildReport() }
            .onChange(of: model.settings.workspaceMode) { _, mode in model.setMode(mode, remember: false) }
    }

    /// The layout with the manners all its parts share.
    private var styled: some View {
        layout
            .overlay { sheets }
            .popupHost()
            .font(.system(size: 15))
            .foregroundStyle(Palette.ink)
            .buttonStyle(.word)
            .toggleStyle(.kit)
            .tint(Palette.accent)
            .ignoresSafeArea()
    }

    private var layout: some View {
        GeometryReader { geometry in
            let plan = WindowPlan(size: geometry.size, isAdjusting: model.isAdjusting && model.hasBoth, headerHeight: headerHeight, cardHeight: cardHeight)
            parts(plan)
                .overlayPreferenceValue(RowPlaces.self) { places in
                    if showsCanvas { LeadLines(model: model, plan: plan, places: places) }
                }
                .animation(Motion.panel, value: plan.toolsWidth)
                .onChange(of: plan.isNarrow, initial: true) { _, isNarrow in
                    model.isNarrow = isNarrow
                    model.selectFirstIfNarrow()
                }
        }
    }

    private func parts(_ plan: WindowPlan) -> some View {
        ZStack(alignment: .topLeading) {
            Palette.ground
            TopBar(model: model, plan: plan)
            stage(plan)
            if !showsCanvas { StartSheets(model: model, plan: plan, isJoined: isJoined).transition(.opacity) }
            if plan.isNarrow { narrow(plan) } else { columns(plan) }
        }
    }

    // MARK: Two columns

    @ViewBuilder private func columns(_ plan: WindowPlan) -> some View {
        let room = plan.size.height - WindowPlan.top
        WordColumn(model: model)
            .frame(width: WindowPlan.columnWidth, height: max(100, room - 34), alignment: .topLeading)
            .offset(x: WindowPlan.columnX, y: WindowPlan.top)
        if model.hasBoth {
            SideTools(model: model, plan: plan)
                .frame(width: plan.toolsWidth, height: max(100, room - 20), alignment: .top)
                .offset(x: plan.size.width - 28 - plan.toolsWidth, y: WindowPlan.top)
                .transition(.opacity)
        }
    }

    // MARK: The sheet of paper

    private func stage(_ plan: WindowPlan) -> some View {
        // Always there, so that the sheets know where the picture will be.
        CanvasStage(model: model, plan: plan)
            .overlay { if showsCanvas { dropHalves } }
            .onDrop(of: DropReader.types, delegate: SideDrop(model: model, side: $dropSide, width: plan.paper.width))
            .frame(width: plan.paper.width, height: plan.paper.height)
            .clipShape(.rect(cornerRadius: 12))
            .environment(\.colorScheme, canvasScheme)
            .opacity(showsCanvas ? 1 : 0)
            .allowsHitTesting(showsCanvas)
            .accessibilityHidden(!showsCanvas)
            .offset(x: plan.paper.minX, y: plan.paper.minY)
    }

    // MARK: One column

    @ViewBuilder private func narrow(_ plan: WindowPlan) -> some View {
        NarrowHeader(model: model)
            .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { headerHeight = $0 }
            .frame(width: plan.size.width - 64, alignment: .topLeading)
            .offset(x: 32, y: 72)
        if model.hasBoth {
            VStack(spacing: 0) {
                NarrowCard(model: model)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { cardHeight = $0 }
                ViewWords(model: model).frame(height: 48)
            }
            .frame(width: plan.size.width - 40)
            .frame(width: plan.size.width, height: plan.size.height, alignment: .bottom)
            .allowsHitTesting(showsCanvas)
            .opacity(showsCanvas ? 1 : 0)
        } else if !model.hasAny, model.loading.isEmpty {
            RecentList(model: model)
                .frame(width: plan.size.width - 64)
                .frame(width: plan.size.width, height: plan.size.height - 20, alignment: .bottom)
        }
    }

    // MARK: Sheets over the window

    private var sheets: some View {
        ZStack {
            switch model.sheet {
            case .report?: PaperSheet(maxSize: CGSize(width: model.renderer.buildAspectRatio > 1.2 ? 1000 : 820, height: 620), close: closeSheet) { ReportSheet(model: model) }
            case .fixes?: PaperSheet(maxSize: CGSize(width: 640, height: 620), close: closeSheet) { FixesSheet(model: model) }
            case .help?: PaperSheet(maxSize: CGSize(width: 620, height: CGFloat.infinity), close: closeSheet) { HelpView(model: model) }
            case nil: EmptyView()
            }
        }
        .animation(Motion.panel, value: model.sheet)
    }

    private func closeSheet() { model.sheet = nil }

    // MARK: Together and apart

    private func join() {
        joinTask?.cancel()
        joinTask = Task {
            if Motion.isReduced {
                withAnimation(.easeOut(duration: 0.25)) { showsCanvas = true }
                isJoined = true
                return
            }
            withAnimation(Motion.sheets) { isJoined = true }
            try? await Task.sleep(for: .milliseconds(560))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) { showsCanvas = true }
        }
    }

    private func part() {
        joinTask?.cancel()
        isJoined = !Motion.isReduced
        showsCanvas = false
        withAnimation(Motion.sheets) { isJoined = false }
    }

    // MARK: Dropping onto a comparison

    @ViewBuilder private var dropHalves: some View {
        if let dropSide {
            HStack(spacing: 0) {
                ForEach([SourceSlot.reference, .build]) { slot in
                    ZStack {
                        Rectangle().fill(Palette.paper.opacity(0.88))
                        Text(slot == .reference ? "Replace the design" : "Replace the build")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(dropSide == slot ? Palette.ink : Palette.soft)
                    }
                    .overlay { if dropSide == slot { CropMarks(length: 14, color: Palette.accent).padding(18) } }
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

// MARK: - The bar

/// The app's own bar: what is compared, how it is explained, and what can be done with it.
private struct TopBar: View {
    @Bindable var model: ParityViewModel
    let plan: WindowPlan
    @State private var isFullScreen = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ZStack {
            DragArea()
            HStack(spacing: 0) {
                if model.hasBoth { sources } else { nameMenu }
                Spacer(minLength: 0)
                tools
            }
            .padding(.leading, isFullScreen ? 24 : Chrome.buttonsWidth)
            .padding(.trailing, 20)
            if model.hasBoth {
                Words(name: "Mode", selection: Binding { model.mode } set: { model.setMode($0) }, options: [
                    .init(value: .visual, title: "Visual", hint: "Plain sentences (\u{2325}\u{2318}E)"),
                    .init(value: .engineer, title: "Engineer", hint: "Exact values and fixes (\u{2325}\u{2318}E)"),
                ], hasLine: true)
                .position(x: plan.isNarrow ? plan.size.width * 0.47 : plan.paper.midX, y: Chrome.barHeight / 2)
            }
        }
        .frame(width: plan.size.width, height: Chrome.barHeight)
        .background(WindowChrome(onFullScreen: { full in withAnimation(Motion.panel) { isFullScreen = full } }, onFront: { FrontWindow.shared.enter(model) }))
    }

    // MARK: Left

    private var nameMenu: some View {
        MenuButton(id: "name", entries: {
            [
                MenuEntry(title: "Open the Example", key: "\u{21E7}\u{2318}D") { Task { await model.startExample() } },
                MenuEntry(title: "Open a Saved Comparison\u{2026}", key: "\u{2325}\u{2318}O") { model.chooseSession() },
                .line,
                MenuEntry(title: "New Comparison", isEnabled: model.hasAny) { model.newComparison() },
            ]
        }) {
            BarLabel(text: model.hasAny ? model.title : "New comparison")
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Comparison")
    }

    private var sources: some View {
        HStack(spacing: 8) {
            SourceMenu(model: model, slot: .reference, isNarrow: plan.isNarrow)
            Button { model.swapSides() } label: { Icon(.swap, size: 16).foregroundStyle(Palette.soft).frame(width: 22, height: 30).contentShape(.rect) }
                .buttonStyle(PressStyle())
                .hint("Swap (X)")
                .accessibilityLabel("Swap design and build")
            SourceMenu(model: model, slot: .build, isNarrow: plan.isNarrow)
        }
    }

    // MARK: Right

    private var tools: some View {
        HStack(spacing: 4) {
            if model.hasBoth {
                if plan.isNarrow {
                    tool(.loupe, "Loupe", .loupe, "Loupe (Z)")
                    tool(.measure, "Measure", .measure, "Measure (M)")
                    tool(.note, "Note", .note, "Note (N)")
                    tool(.skip, "Skip area", .skip, "Skip area (G)")
                    IconButton(glyph: .adjust, name: "Adjust", isOn: model.isAdjusting) { withAnimation(Motion.quick) { model.isAdjusting.toggle() } }
                        .hint("Line up, crop, compare")
                        .popup("adjust", isPresented: $model.isAdjusting) { AdjustCard(model: model) }
                }
                MenuButton(id: "share", entries: shareEntries) { BarIcon(glyph: .send) }
                    .buttonStyle(PressStyle())
                    .disabled(model.isExporting)
                    .accessibilityLabel("Share")
                    .checkable("Share")
                    .hint("Share")
            }
            IconButton(glyph: .settings, name: "Settings") { openSettings() }.hint("Settings (\u{2318},)")
            Button { model.sheet = .help } label: { BarIcon(text: "?") }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Help")
                .hint("Help (?)")
        }
    }

    private func tool(_ glyph: Glyph, _ name: String, _ tool: CanvasTool, _ hint: String) -> some View {
        IconButton(glyph: glyph, name: name, isOn: model.tool == tool) { model.tool = model.tool == tool ? nil : tool }
            .hint(hint)
            .disabled(model.isUnrelated)
    }

    private func shareEntries() -> [MenuEntry] {
        [
            MenuEntry(title: "Send Report\u{2026}", key: "\u{21E7}\u{2318}E") { model.sheet = .report },
            MenuEntry(title: "Copy Fixes", key: "\u{2318}E", isEnabled: !model.isUnrelated) { model.copyFixes() },
            .line,
            MenuEntry(title: "Copy Picture", key: "\u{2325}\u{2318}C") { model.copyPicture() },
            MenuEntry(title: "Save Picture\u{2026}") { model.savePicture() },
            MenuEntry(title: "Save Video\u{2026}") { model.saveVideo(asGIF: false) },
            MenuEntry(title: "Save GIF\u{2026}") { model.saveVideo(asGIF: true) },
        ] + (model.isEngineer ? [.line, MenuEntry(title: "Save Folder with All Files\u{2026}") { model.saveBundle() }] : [])
    }
}

/// An icon or a sign that opens something, with the manners of `IconButton`.
private struct BarIcon: View {
    var glyph: Glyph?
    var text = ""
    @State private var isHovering = false

    var body: some View {
        Group {
            if let glyph { Icon(glyph) } else { Text(text).font(.system(size: 15, weight: .medium)) }
        }
        .foregroundStyle(isHovering ? Palette.ink : Palette.soft)
        .frame(width: 34, height: 34)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .animation(Motion.quick, value: isHovering)
    }
}

private struct BarLabel: View {
    var name = ""
    var text: String
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            if !name.isEmpty { Text(name).fontWeight(.semibold).foregroundStyle(Palette.ink) }
            if !text.isEmpty { Text(text).lineLimit(1).truncationMode(.middle).frame(maxWidth: 132, alignment: .leading).fixedSize(horizontal: true, vertical: false) }
            Icon(.down, size: 9)
        }
        .font(.system(size: 14))
        .foregroundStyle(isHovering ? Palette.ink : Palette.soft)
        .frame(height: 30)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }
}

/// One side of the comparison and everything that changes its picture.
private struct SourceMenu: View {
    @Bindable var model: ParityViewModel
    let slot: SourceSlot
    let isNarrow: Bool

    private var isDesign: Bool { slot == .reference }

    var body: some View {
        MenuButton(id: "source-\(slot.rawValue)", entries: entries) {
            BarLabel(name: isDesign ? "Design" : "Build", text: isNarrow ? "" : model.source(slot).displayName)
        }
        .buttonStyle(PressStyle())
        .popup("replace-\(slot.rawValue)", isPresented: Binding { model.pickingSlot == slot && model.hasBoth } set: { if !$0, model.pickingSlot == slot { model.pickingSlot = nil } }) {
            SourcePicker(model: model, slot: slot)
        }
        .accessibilityLabel("\(isDesign ? "Design" : "Build"), \(model.source(slot).displayName)")
        .checkable(isDesign ? "Design menu" : "Build menu")
    }

    private func entries() -> [MenuEntry] {
        [
            MenuEntry(title: "Reload", key: isDesign ? "\u{2325}\u{2318}R" : "\u{2318}R", isEnabled: model.canReload(slot)) { model.reload(slot) },
            MenuEntry(title: "Replace\u{2026}", key: isDesign ? "\u{2318}O" : "\u{21E7}\u{2318}O") { model.pickingSlot = slot },
            MenuEntry(title: "Paste", key: isDesign ? "\u{2325}\u{2318}V" : "\u{21E7}\u{2325}\u{2318}V") { model.paste(into: slot) },
        ] + (model.isLive ? [MenuEntry(title: model.isRecording ? "Stop Recording" : "Record Movement", key: "R") { model.toggleRecording() }] : []) + [
            MenuEntry(title: "Remove") { model.remove(slot) },
            .line,
            MenuEntry(title: "New Comparison") { model.newComparison() },
            MenuEntry(title: "Save Comparison\u{2026}", key: "\u{2318}S") { model.save(asNew: false) },
        ]
    }
}

/// The left half of the paper replaces the design, the right half the build.
private struct SideDrop: DropDelegate {
    let model: ParityViewModel
    @Binding var side: SourceSlot?
    let width: CGFloat

    private func slot(_ info: DropInfo) -> SourceSlot { info.location.x < width / 2 ? .reference : .build }

    func dropEntered(info: DropInfo) { withAnimation(Motion.quick) { side = slot(info) } }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        if side != slot(info) { side = slot(info) }
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { withAnimation(Motion.quick) { side = nil } }
    func performDrop(info: DropInfo) -> Bool {
        let target = slot(info)
        side = nil
        DropReader.read(info.itemProviders(for: DropReader.types), model: model, slot: target)
        return true
    }
}

// MARK: - From the words to the place

/// Where the titles of the chosen and the pointed-at difference are, and the list they are in.
struct RowPlaces: PreferenceKey {
    struct Value {
        var titles: [UUID: Anchor<CGRect>] = [:]
        var list: Anchor<CGRect>?
    }

    static var defaultValue: Value { Value() }
    static func reduce(value: inout Value, nextValue: () -> Value) {
        let next = nextValue()
        value.titles.merge(next.titles) { $1 }
        value.list = next.list ?? value.list
    }
}

/// One line from a difference in the list to its place in the picture, where it becomes an underline.
private struct LeadLines: View {
    let model: ParityViewModel
    let plan: WindowPlan
    let places: RowPlaces.Value

    var body: some View {
        GeometryReader { geometry in
            if [.differences, .sideBySide].contains(model.stage), model.hasScanned, !model.isUnrelated, model.sheet == nil {
                if let hovered = model.hoveredID, hovered != model.selectedID { line(hovered, geometry, Palette.ghost) }
                if let selected = model.selectedID { line(selected, geometry, Palette.accent) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func line(_ id: UUID, _ geometry: GeometryProxy, _ color: Color) -> some View {
        if let difference = model.report[id: id], difference.state == .shown, let target = target(of: difference) {
            if plan.isNarrow {
                LeadShape(x0: target.minX, y0: target.maxY, gutter: target.minX, y1: target.maxY, x1: target.maxX).stroke(color, style: Self.pen)
            } else if let title = places.titles[id].map({ geometry[$0] }), let list = places.list.map({ geometry[$0] }), title.midY > list.minY + 6, title.midY < list.maxY - 12 {
                LeadShape(x0: min(title.maxX + 10, WindowPlan.gutter), y0: title.midY, gutter: WindowPlan.gutter, y1: target.maxY, x1: target.maxX).stroke(color, style: Self.pen)
            }
        }
    }

    private static let pen = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

    /// The area in the window, with the underline a little below it. Nothing when it is out of sight.
    private func target(of difference: Difference) -> CGRect? {
        let picture = model.pictureRect.offsetBy(dx: plan.paper.minX, dy: plan.paper.minY)
        guard let rect = difference.buildRect ?? difference.rect else {
            guard model.stage == .differences, model.transform.zoom < 1.01, !plan.isNarrow else { return nil }
            return CGRect(x: picture.minX, y: picture.minY, width: picture.width, height: picture.height + 18)
        }
        var area = model.viewRect(rect).offsetBy(dx: plan.paper.minX, dy: plan.paper.minY)
        area.size.height += 7
        guard model.transform.zoom > 1.01 else { return area }
        let sight = plan.paper.inset(by: CanvasStage.bands(model, plan))
        guard sight.contains(CGPoint(x: area.midX, y: area.maxY)) else { return nil }
        area.size.width = min(area.maxX, sight.maxX) - area.minX
        return area
    }
}

private struct LeadShape: Shape {
    var x0: CGFloat, y0: CGFloat, gutter: CGFloat, y1: CGFloat, x1: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(x0, y0), AnimatablePair(y1, x1)) }
        set {
            x0 = newValue.first.first
            y0 = newValue.first.second
            y1 = newValue.second.first
            x1 = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: x0, y: y0))
            path.addLine(to: CGPoint(x: gutter, y: y0))
            path.addLine(to: CGPoint(x: gutter, y: y1))
            path.addLine(to: CGPoint(x: x1, y: y1))
        }
    }
}

extension CGRect {
    func inset(by insets: NSEdgeInsets) -> CGRect {
        CGRect(x: minX + insets.left, y: minY + insets.top, width: max(0, width - insets.left - insets.right), height: max(0, height - insets.top - insets.bottom))
    }
}
