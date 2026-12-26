import SwiftUI

/// The app's own controls. Their manners come from macOS: they answer on press, show keyboard focus,
/// dim when they cannot be used and speak to VoiceOver as what they are. Most of them are words.
/// What is on is bold.

// MARK: For the self-check

#if DEBUG
/// Where controls lie in their window, so that the self-check can click them like a person does.
@MainActor
enum ControlPlaces { static var frames: [String: CGRect] = [:] }
#endif

extension View {
    /// Tells the self-check of a debug build where this control is. Does nothing for people.
    @ViewBuilder func checkable(_ name: String) -> some View {
        #if DEBUG
        if AppSettings.isVerificationRun {
            onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { ControlPlaces.frames[name] = $0 }.onDisappear { ControlPlaces.frames[name] = nil }
        } else { self }
        #else
        self
        #endif
    }
}

// MARK: Buttons

/// The one filled button of a place.
struct PillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @State private var isHovering = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(Palette.paper)
                .padding(.horizontal, 16)
                .frame(minHeight: 38)
                .background(Palette.ink.opacity(isHovering ? 0.85 : 1), in: .rect(cornerRadius: 9))
                .focusRing(isFocused, radius: 9)
                .scaleEffect(configuration.isPressed && !Motion.isReduced ? 0.98 : 1)
                .opacity(isEnabled ? 1 : Palette.disabled)
                .animation(Motion.quick, value: isHovering)
                .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
                .contentShape(.rect)
                .onHover { isHovering = $0 }
                .focusEffectDisabled()
        }
    }
}

/// Words that act. A thin line under them says so.
struct WordStyle: ButtonStyle {
    var isQuiet = false

    func makeBody(configuration: Configuration) -> some View { Face(isQuiet: isQuiet, configuration: configuration) }

    private struct Face: View {
        let isQuiet: Bool
        let configuration: Configuration
        @State private var isHovering = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .fontWeight(.medium)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isQuiet ? Palette.soft : Palette.ink)
                .padding(.bottom, 1)
                .overlay(alignment: .bottom) { Rectangle().fill(isHovering ? (isQuiet ? Palette.soft : Palette.ink) : Palette.ghost).frame(height: 1) }
                .opacity(!isEnabled ? Palette.disabled : configuration.isPressed ? 0.6 : 1)
                .focusRing(isFocused, radius: 3)
                // The words are small, the place to press is not.
                .padding(.vertical, 5)
                .contentShape(.rect)
                .padding(.vertical, -5)
                .onHover { isHovering = $0 }
                .focusEffectDisabled()
        }
    }
}

extension ButtonStyle where Self == PillStyle {
    static var pill: PillStyle { PillStyle() }
}

extension ButtonStyle where Self == WordStyle {
    static var word: WordStyle { WordStyle() }
    static var quietWord: WordStyle { WordStyle(isQuiet: true) }
}

extension View {
    func focusRing(_ isFocused: Bool, radius: CGFloat) -> some View {
        overlay {
            if isFocused { RoundedRectangle(cornerRadius: radius + 3).strokeBorder(Palette.accent, lineWidth: 2).padding(-4) }
        }
    }
}

/// An icon in the bar. Blue when it is on.
struct IconButton: View {
    let glyph: Glyph
    let name: String
    var isOn = false
    var size: CGFloat = 34
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Icon(glyph)
                .foregroundStyle(isOn ? Palette.accent : isHovering ? Palette.ink : Palette.soft)
                .frame(width: size, height: size)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .focusRing(isFocused, radius: 5)
        .opacity(isEnabled ? 1 : Palette.disabled)
        .onHover { isHovering = $0 }
        .animation(Motion.quick, value: isHovering)
        .animation(Motion.quick, value: isOn)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Only the small give under the finger, for things that bring their own face.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

/// Copies something and says so in its own place.
struct CopyButton: View {
    let title: String
    let action: () -> Void
    @State private var isDone = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        Button {
            action()
            task?.cancel()
            isDone = true
            task = Task {
                try? await Task.sleep(for: .seconds(1.4))
                if !Task.isCancelled { isDone = false }
            }
        } label: {
            // The answer may be a little wider than the word. Nothing beside it moves.
            Text(title).opacity(isDone ? 0 : 1).overlay(alignment: .leading) { Text("Copied").fixedSize().opacity(isDone ? 1 : 0) }
        }
        .accessibilityLabel(isDone ? "Copied" : title)
    }
}

// MARK: Switch

struct KitSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @FocusState private var isFocused: Bool

        var body: some View {
            Button { withAnimation(Motion.isReduced ? .easeOut(duration: 0.12) : .snappy(duration: 0.22)) { configuration.isOn.toggle() } } label: {
                HStack(spacing: 24) {
                    configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                    ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                        RoundedRectangle(cornerRadius: 6).fill(configuration.isOn ? Palette.ink : Palette.ghost)
                        RoundedRectangle(cornerRadius: 4).fill(configuration.isOn ? Palette.raised : Color.white).frame(width: 14, height: 14).padding(3)
                    }
                    .frame(width: 34, height: 20)
                    .focusRing(isFocused, radius: 6)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focused($isFocused)
            .focusEffectDisabled()
            .opacity(isEnabled ? 1 : Palette.disabled)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }
    }
}

extension ToggleStyle where Self == KitSwitchStyle {
    static var kit: KitSwitchStyle { KitSwitchStyle() }
}

// MARK: Choices

/// A few words side by side. The chosen one is bold, and has a line under it where it opens a place.
struct Words<Value: Hashable>: View {
    struct Option: Identifiable {
        var value: Value
        var title: String
        /// A quiet number behind the word.
        var count: String?
        var hint: String?
        var isEnabled = true
        var id: Value { value }
    }

    let name: String
    @Binding var selection: Value
    let options: [Option]
    var size: CGFloat = 14
    var spacing: CGFloat = 18
    var hasLine = false
    @Namespace private var space
    @State private var hovered: Value?
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(options) { option in
                let isOn = option.value == selection
                Button { choose(option) } label: {
                    HStack(spacing: 5) {
                        Text(option.title)
                            .fontWeight(isOn ? .semibold : .regular)
                            // Bold text is wider. Its room is kept, so nothing shifts.
                            .background { Text(option.title).fontWeight(.semibold).hidden().fixedSize() }
                            .foregroundStyle(isOn || hovered == option.value ? Palette.ink : Palette.soft)
                        if let count = option.count { Text(count).monospacedDigit().foregroundStyle(Palette.soft) }
                    }
                    .font(.system(size: size))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: 30)
                    .overlay(alignment: .bottom) {
                        if hasLine, isOn { Capsule().fill(Palette.ink).frame(height: 2).padding(.bottom, 1).matchedGeometryEffect(id: "line", in: space) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .focusable(false)
                .disabled(!option.isEnabled)
                .opacity(option.isEnabled ? 1 : Palette.disabled)
                .onHover { inside in hovered = inside ? option.value : hovered == option.value ? nil : hovered }
                .hint(option.hint)
                .checkable("\(name) \(option.title)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .focusRing(isFocused, radius: 4)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onMoveCommand { direction in
            let usable = options.filter(\.isEnabled)
            guard let index = usable.firstIndex(where: { $0.value == selection }) else { return }
            if direction == .left, index > 0 { choose(usable[index - 1]) }
            if direction == .right, index < usable.count - 1 { choose(usable[index + 1]) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }

    private func choose(_ option: Option) {
        withAnimation(Motion.isReduced ? .easeOut(duration: 0.12) : .snappy(duration: 0.26)) { selection = option.value }
    }
}

// MARK: Fields

/// Text on a line. The line turns blue while something is being written.
struct Field: View {
    let prompt: String
    @Binding var text: String
    var isSecret = false
    var size: CGFloat = 15
    var isFocusedAtStart = false
    var onSubmit: () -> Void = {}
    /// The field was left by a click elsewhere.
    var onLeave: () -> Void = {}
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isSecret { SecureField(prompt, text: $text, prompt: promptText) } else { TextField(prompt, text: $text, prompt: promptText) }
        }
        .textFieldStyle(.plain)
        .labelsHidden()
        .font(.system(size: size))
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .focused($isFocused)
        .onSubmit(onSubmit)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(isFocused ? Palette.accent : Palette.ghost).frame(height: 1) }
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onAppear { if isFocusedAtStart { isFocused = true } }
        .onChange(of: isFocused) { _, focused in if !focused { onLeave() } }
        .animation(Motion.quick, value: isFocused)
        .accessibilityLabel(prompt)
    }

    private var promptText: Text { Text(prompt).foregroundStyle(Palette.soft) }
}

/// A number between two small steps. It can be typed as well.
struct NumberStepper: View {
    let name: String
    @Binding var value: Double
    var step = 1.0
    var suffix = ""
    @State private var text = ""
    /// What stood there before anything was typed.
    @State private var written = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sign("\u{2212}", "Less", -1)
            TextField(name, text: $text)
                .textFieldStyle(.plain)
                .labelsHidden()
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(width: suffix.isEmpty ? 34 : 46)
                .focused($isFocused)
                .onSubmit { commit(); isFocused = false }
                .overlay(alignment: .bottom) { if isFocused { Rectangle().fill(Palette.accent).frame(height: 1).offset(y: 2) } }
            sign("+", "More", 1)
        }
        .font(.system(size: 14))
        .foregroundStyle(Palette.ink)
        .onAppear(perform: refresh)
        // Changed from elsewhere, such as Reset. Only what is being typed right now stays.
        .onChange(of: value) { if !isFocused || text == written { refresh() } }
        .onChange(of: isFocused) { _, focused in if !focused { commit() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }

    private func sign(_ text: String, _ label: String, _ direction: Double) -> some View {
        SignButton(text: text) {
            value += direction * step
            refresh()
        }
        .accessibilityLabel(label)
    }

    private func refresh() {
        text = format(value)
        written = text
    }

    private func commit() {
        // Leaving the field is not a change. The shown number is rounded, the real one is not.
        guard text != written else { return }
        let digits = text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "\u{2212}", with: "-")
        if let number = Double(digits.trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.-").inverted)) { value = number }
        refresh()
    }

    private func format(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) + suffix }
}

/// A plus or a minus.
struct SignButton: View {
    let text: String
    var isEnabled = true
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 15)).foregroundStyle(isHovering ? Palette.ink : Palette.soft).frame(width: 24, height: 24).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .focusable(false)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : Palette.disabled)
        .onHover { isHovering = $0 }
    }
}

/// A hairline.
struct Rule: View {
    var body: some View { Rectangle().fill(Palette.hair).frame(height: 1).accessibilityHidden(true) }
}
