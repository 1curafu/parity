import AppKit
import SwiftUI

/// Cards, menus and hints that open from the thing they belong to. They live inside the window, drawn
/// by the app, so they look the same everywhere and grow out of their own button.
struct PopupItem: Identifiable {
    enum Edge { case below, above, leading, trailing }

    var id: String
    var anchor: Anchor<CGRect>
    var edge: Edge
    var isHint: Bool
    var content: AnyView
    var dismiss: @MainActor () -> Void
}

private struct PopupKey: PreferenceKey {
    static var defaultValue: [PopupItem] { [] }
    static func reduce(value: inout [PopupItem], nextValue: () -> [PopupItem]) { value += nextValue() }
}

/// Which windows have something open that owns the keyboard.
@MainActor
enum PopupState { static var windows: Set<Int> = [] }

extension View {
    /// Opens a card beside this view while `isPresented` is true. A click outside or Escape closes it.
    func popup(_ id: String, isPresented: Binding<Bool>, edge: PopupItem.Edge = .below, @ViewBuilder content: @escaping () -> some View) -> some View {
        transformAnchorPreference(key: PopupKey.self, value: .bounds) { value, anchor in
            guard isPresented.wrappedValue else { return }
            value.append(PopupItem(id: id, anchor: anchor, edge: edge, isHint: false, content: AnyView(content())) { isPresented.wrappedValue = false })
        }
    }

    /// A short explanation after the pointer has rested here. "Loupe (Z)" shows Z as a key.
    @ViewBuilder func hint(_ text: String?) -> some View {
        if let text, !text.isEmpty { modifier(HintModifier(text: text)) } else { self }
    }

    /// Goes on the outermost view of a window.
    func popupHost() -> some View { modifier(PopupHost()) }
}

private struct HintModifier: ViewModifier {
    let text: String
    @State private var isShown = false
    @State private var task: Task<Void, Never>?
    @State private var id = UUID().uuidString
    /// Once one hint was read, the next one comes at once.
    @MainActor private static var lastSeen = Date.distantPast

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                task?.cancel()
                if inside {
                    let isWarm = Date.now.timeIntervalSince(Self.lastSeen) < 0.6
                    task = Task {
                        try? await Task.sleep(for: .milliseconds(isWarm ? 60 : 650))
                        guard !Task.isCancelled else { return }
                        isShown = true
                    }
                } else if isShown {
                    Self.lastSeen = .now
                    isShown = false
                }
            }
            .simultaneousGesture(TapGesture().onEnded {
                task?.cancel()
                isShown = false
            })
            .onDisappear { task?.cancel() }
            .accessibilityHint(parts.text)
            .transformAnchorPreference(key: PopupKey.self, value: .bounds) { value, anchor in
                guard isShown else { return }
                value.append(PopupItem(id: id, anchor: anchor, edge: .below, isHint: true, content: AnyView(HintBubble(text: parts.text, key: parts.key))) {})
            }
    }

    private var parts: (text: String, key: String?) {
        guard text.hasSuffix(")"), let open = text.range(of: " (", options: .backwards) else { return (text, nil) }
        return (String(text[..<open.lowerBound]), String(text[open.upperBound...].dropLast()))
    }
}

private struct HintBubble: View {
    let text: String
    let key: String?

    var body: some View {
        HStack(spacing: 8) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            if let key { Text(key).opacity(0.65) }
        }
        .font(.system(size: 13))
        .foregroundStyle(Palette.paper)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Palette.ink, in: .rect(cornerRadius: 7))
        .frame(maxWidth: 300, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct PopupHost: ViewModifier {
    func body(content: Content) -> some View {
        content.overlayPreferenceValue(PopupKey.self) { items in
            GeometryReader { geometry in
                let cards = items.filter { !$0.isHint }
                ZStack(alignment: .topLeading) {
                    if !cards.isEmpty {
                        Color.black.opacity(0.001)
                            .onTapGesture { withAnimation(Motion.quick) { cards.last?.dismiss() } }
                            .accessibilityHidden(true)
                    }
                    ForEach(cards.isEmpty ? Array(items.suffix(1)) : cards) { item in
                        let anchor = geometry[item.anchor]
                        PopupPlacement(anchor: anchor, edge: item.edge) {
                            item.content
                                .environment(\.dismissPopup, DismissPopup { withAnimation(Motion.quick) { item.dismiss() } })
                                .modifier(PopupSurface(isHint: item.isHint))
                        }
                        .allowsHitTesting(!item.isHint)
                        .transition(Motion.isReduced || item.isHint ? .opacity : .scale(scale: 0.95, anchor: UnitPoint(
                            x: anchor.midX / max(geometry.size.width, 1), y: anchor.midY / max(geometry.size.height, 1)
                        )).combined(with: .opacity))
                        .accessibilityAddTraits(item.isHint ? [] : .isModal)
                        .accessibilityHidden(item.isHint)
                    }
                }
                .animation(Motion.isReduced ? .easeOut(duration: 0.12) : .smooth(duration: 0.2), value: items.map(\.id))
                .background(EscapeWatcher(isActive: !cards.isEmpty) { withAnimation(Motion.quick) { cards.last?.dismiss() } })
            }
        }
    }
}

private struct PopupSurface: ViewModifier {
    let isHint: Bool

    // A hint brings its own dark surface.
    func body(content: Content) -> some View { if isHint { content } else { content.cardSurface() } }
}

extension EnvironmentValues {
    @Entry var dismissPopup = DismissPopup()
}

/// Closes the card a view is in.
@MainActor
struct DismissPopup {
    var action: () -> Void = {}
    nonisolated init() {}
    init(_ action: @escaping () -> Void) { self.action = action }
    func callAsFunction() { action() }
}

/// Puts one card beside its anchor and keeps it inside the window.
private struct PopupPlacement: Layout {
    let anchor: CGRect
    let edge: PopupItem.Edge

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let limit = ProposedViewSize(width: bounds.width - 16, height: bounds.height - 16)
        for view in subviews {
            let size = view.sizeThatFits(limit), gap: CGFloat = 7
            var x = anchor.midX - size.width / 2, y = anchor.maxY + gap
            switch edge {
            case .below: if y + size.height > bounds.height - 8, anchor.minY - gap - size.height > 8 { y = anchor.minY - gap - size.height }
            case .above: y = anchor.minY - gap - size.height < 8 ? anchor.maxY + gap : anchor.minY - gap - size.height
            case .leading, .trailing:
                let before = anchor.minX - gap - size.width, after = anchor.maxX + gap
                x = edge == .leading ? (before >= 8 ? before : after) : (after + size.width <= bounds.width - 8 ? after : before)
                y = anchor.midY - size.height / 2
            }
            x = min(max(x, 8), max(8, bounds.width - size.width - 8))
            y = min(max(y, 8), max(8, bounds.height - size.height - 8))
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
        }
    }
}

/// Escape closes what is open, whatever has the keyboard.
private struct EscapeWatcher: NSViewRepresentable {
    let isActive: Bool
    let action: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) {
        view.action = action
        view.isActive = isActive
        view.publish()
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var isActive = false
        var action: () -> Void = {}
        private var monitor: Any?
        private var number: Int?

        func publish() {
            guard let window else { return }
            number = window.windowNumber
            if isActive { PopupState.windows.insert(window.windowNumber) } else { PopupState.windows.remove(window.windowNumber) }
            guard isActive != (monitor != nil) else { return }
            if isActive {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    let isMine = MainActor.assumeIsolated {
                        guard let self, self.isActive, event.keyCode == 53, event.windowNumber == self.window?.windowNumber else { return false }
                        self.action()
                        return true
                    }
                    return isMine ? nil : event
                }
            } else {
                stop()
                // What was being typed in is gone. Without this the window keeps sending it the keys.
                window.makeFirstResponder(nil)
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let number { PopupState.windows.remove(number) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

// MARK: Menus

struct MenuEntry: Identifiable {
    var id = UUID()
    var title: String
    var key: String?
    var glyph: Glyph?
    var isOn = false
    var isEnabled = true
    var isLine = false
    var action: @MainActor () -> Void = {}

    static var line: MenuEntry { MenuEntry(title: "", isLine: true) }
}

/// A list of commands. The pointer or the arrow keys choose, Return does it.
struct MenuList: View {
    let entries: [MenuEntry]
    @State private var chosen: Int?
    @FocusState private var isFocused: Bool
    @Environment(\.dismissPopup) private var dismiss

    private var hasChecks: Bool { entries.contains(where: \.isOn) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                if entry.isLine { Rule().padding(.vertical, 6).padding(.horizontal, 10) } else {
                    Button { run(entry) } label: {
                        HStack(spacing: 11) {
                            if let glyph = entry.glyph { Icon(glyph).foregroundStyle(Palette.soft) }
                            Text(entry.title).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 22)
                            if let key = entry.key { Text(key).foregroundStyle(Palette.soft) }
                            if hasChecks { Icon(.check, size: 13).foregroundStyle(Palette.soft).opacity(entry.isOn ? 1 : 0) }
                        }
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 33)
                        .background(chosen == index && entry.isEnabled ? Palette.fill : .clear, in: .rect(cornerRadius: 7))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .disabled(!entry.isEnabled)
                    .opacity(entry.isEnabled ? 1 : 0.35)
                    .onHover { if $0 { chosen = index } else if chosen == index { chosen = nil } }
                    .accessibilityAddTraits(entry.isOn ? .isSelected : [])
                }
            }
        }
        .padding(6)
        .frame(minWidth: 212, maxWidth: 380)
        .fixedSize()
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onAppear { isFocused = true }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.return) { runChosen() }
        .onKeyPress(.space) { runChosen() }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let usable = entries.indices.filter { !entries[$0].isLine && entries[$0].isEnabled }
        guard !usable.isEmpty else { return .handled }
        let now = chosen.flatMap { usable.firstIndex(of: $0) } ?? (step > 0 ? -1 : usable.count)
        chosen = usable[(now + step + usable.count) % usable.count]
        return .handled
    }

    private func runChosen() -> KeyPress.Result {
        if let chosen { run(entries[chosen]) }
        return .handled
    }

    private func run(_ entry: MenuEntry) {
        guard entry.isEnabled, !entry.isLine else { return }
        dismiss()
        entry.action()
    }
}

/// A button that opens a menu.
struct MenuButton<Label: View>: View {
    let id: String
    let entries: () -> [MenuEntry]
    @ViewBuilder let label: () -> Label
    @State private var isOpen = false

    var body: some View {
        Button { withAnimation(Motion.quick) { isOpen.toggle() } } label: { label() }
            .popup(id, isPresented: $isOpen) { MenuList(entries: entries()) }
    }
}

/// One value out of several, shown as the value itself.
struct ChoiceButton<Value: Hashable>: View {
    let name: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    var body: some View {
        MenuButton(id: name) {
            options.map { option in MenuEntry(title: option.title, isOn: option.value == selection) { selection = option.value } }
        } label: {
            HStack(spacing: 6) {
                Text(options.first { $0.value == selection }?.title ?? "").lineLimit(1)
                Icon(.down, size: 9)
            }
            .font(.system(size: 14))
            .foregroundStyle(Palette.ink)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
        .accessibilityValue(options.first { $0.value == selection }?.title ?? "")
    }
}
