import AppKit
import ParityCore
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, comparison, web, engineer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .comparison: "Comparison"
        case .web: "Web and Figma"
        case .engineer: "Engineer"
        }
    }

    var glyph: Glyph {
        switch self {
        case .general: .settings
        case .comparison: .compare
        case .web: .web
        case .engineer: .engineer
        }
    }
}

/// Which page is open. Kept while the app runs, so the window comes back where it was left.
@Observable
@MainActor
final class SettingsPlace {
    static let shared = SettingsPlace()
    var page = SettingsPage.general
}

/// Settings: pages on the left, the page on the right. Every choice applies at once, and wherever a
/// choice changes how something looks, the choice itself shows it.
struct SettingsView: View {
    @Bindable var settings: AppSettings
    @Bindable private var place = SettingsPlace.shared
    static let size = CGSize(width: 760, height: 660)

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(place.page.title).font(.system(size: 28, weight: .semibold)).tracking(-0.6).padding(.bottom, 22).accessibilityAddTraits(.isHeader)
                    switch place.page {
                    case .general: GeneralPage(settings: settings)
                    case .comparison: ComparisonPage(settings: settings)
                    case .web: WebPage(settings: settings)
                    case .engineer: EngineerPage(settings: settings)
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 44)
                .padding(.top, 52)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            // The page begins at the top of the window, not below a title bar that is not there.
            .contentMargins(0, for: .scrollContent)
            .ignoresSafeArea()
            .id(place.page)
        }
        .overlay(alignment: .top) { DragArea().frame(height: 40) }
        .font(.system(size: 15))
        .foregroundStyle(Palette.ink)
        .background(Palette.paper)
        .frame(width: Self.size.width)
        // The system adds the height of a title bar, which this window draws over.
        .frame(minHeight: Self.size.height - 32, maxHeight: .infinity)
        .popupHost()
        .buttonStyle(.word)
        .toggleStyle(.kit)
        .tint(Palette.accent)
        .ignoresSafeArea()
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background(WindowChrome(barHeight: 52))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsPage.allCases) { page in SidebarRow(page: page, isOn: place.page == page) { place.page = page }.checkable("Page \(page.title)") }
            Spacer()
            Text("Parity \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.system(size: 13)).foregroundStyle(Palette.soft)
        }
        .padding(.leading, 28)
        .padding(.top, 60)
        .padding(.bottom, 26)
        .frame(width: 196, alignment: .leading)
        .frame(maxHeight: .infinity)
    }
}

private struct SidebarRow: View {
    let page: SettingsPage
    let isOn: Bool
    let action: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Icon(page.glyph).foregroundStyle(isOn ? Palette.accent : isHovering ? Palette.ink : Palette.soft)
                Text(page.title).fontWeight(isOn ? .semibold : .regular).foregroundStyle(isOn || isHovering ? Palette.ink : Palette.soft)
            }
            .frame(height: 36)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .focusRing(isFocused, radius: 3)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Parts of a page

/// A line of its own, with a hairline above it.
private struct Line<Content: View>: View {
    var isFirst = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isFirst { Rule() }
            content.padding(.top, isFirst ? 0 : 13).padding(.bottom, 13).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Named: View {
    let title: String
    var text: String?

    init(_ title: String, _ text: String? = nil) {
        self.title = title
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            if let text { Text(text).font(.system(size: 14)).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

private struct Row<Control: View>: View {
    let title: String
    let text: String?
    @ViewBuilder let control: Control

    init(_ title: String, _ text: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.text = text
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 24) {
            Named(title, text).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 16) { control }
        }
    }
}

/// A choice that is a small picture of its own result. Corner marks lie around the chosen one.
private struct PictureChoice<Value: Hashable, Picture: View>: View {
    let name: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    @ViewBuilder let picture: (Value) -> Picture

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button { withAnimation(Motion.quick) { selection = option.value } } label: {
                    VStack(spacing: 15) {
                        picture(option.value)
                            .frame(maxWidth: .infinity)
                            .frame(height: 76)
                            .background(Palette.fill)
                            .clipShape(.rect(cornerRadius: 3))
                            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.hair, lineWidth: 1) }
                            .overlay { CropMarks(color: Palette.accent).padding(-6).opacity(isOn ? 1 : 0) }
                        Text(option.title).font(.system(size: 14, weight: isOn ? .semibold : .regular)).lineLimit(1).foregroundStyle(isOn ? Palette.ink : Palette.soft)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

private struct Problem: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Icon(.warning, size: 14)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - General

private struct GeneralPage: View {
    @Bindable var settings: AppSettings
    @State private var asksToDelete = false
    @State private var recentCount = RecentComparison.load().count

    var body: some View {
        PictureChoice(name: "Mode", selection: $settings.workspaceMode, options: [(.visual, "Visual"), (.engineer, "Engineer")]) { ModePicture(isEngineer: $0.isEngineer) }
        PictureChoice(name: "Appearance", selection: $settings.appearance, options: [(.light, "Light"), (.dark, "Dark"), (.system, "Same as Mac")]) { mode in
            HStack(spacing: 0) {
                WindowPicture(isDark: mode == .dark, isRight: false)
                WindowPicture(isDark: mode != .light, isRight: true)
            }
        }
        Line { Toggle(isOn: $settings.reloadsChangedFiles) { Named("Reload files when they change", "Save a picture again and it is compared again.") } }
        Line { Toggle(isOn: $settings.keepsRecent) { Named("Keep recent comparisons", "The last six stay on this Mac.") } }
        if recentCount > 0 {
            Line {
                if asksToDelete {
                    Row("Delete \(recentCount == 1 ? "it" : "all \(recentCount)")?", "Comparisons you saved as files stay.") {
                        Button("Keep") { withAnimation(Motion.quick) { asksToDelete = false } }.buttonStyle(.quietWord)
                        Button("Delete") {
                            ParityViewModel.clearRecents()
                            withAnimation(Motion.quick) {
                                recentCount = 0
                                asksToDelete = false
                            }
                        }
                    }
                } else {
                    Row("Recent comparisons", "\(recentCount) on this Mac.") { Button("Delete all") { withAnimation(Motion.quick) { asksToDelete = true } } }
                }
            }
        }
        Line {
            Row("Guide", settings.hasSeenGuide ? "Six short steps on the example." : "It starts the next time you open the example.") {
                Button("Show") {
                    settings.hasSeenGuide = false
                    guard let model = FrontWindow.shared.model else { return }
                    model.renderer.attachedView?.window?.makeKeyAndOrderFront(nil)
                    Task { await model.startExample(withGuide: true) }
                }
            }
        }
    }
}

/// The same answer in both modes: a sentence, or a table.
private struct ModePicture: View {
    let isEngineer: Bool

    var body: some View {
        if isEngineer {
            Grid(horizontalSpacing: 9, verticalSpacing: 11) {
                ForEach(0..<3, id: \.self) { _ in GridRow { bar(24, Palette.soft); bar(30, Palette.ink); bar(30, Palette.ink) } }
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                bar(60, Palette.ink)
                bar(92, Palette.soft)
                bar(74, Palette.soft)
            }
        }
    }

    private func bar(_ width: CGFloat, _ color: Color) -> some View { Capsule().fill(color).frame(width: width, height: 3) }
}

private struct WindowPicture: View {
    let isDark: Bool
    let isRight: Bool

    var body: some View {
        Color(white: isDark ? 0.078 : 1)
            .overlay(alignment: isRight ? .leading : .trailing) {
                Rectangle().fill(Color(white: isDark ? 0.227 : 0.886)).frame(width: 20, height: 30).padding(isRight ? .leading : .trailing, 3.5)
            }
    }
}

// MARK: - Comparison

private struct ComparisonPage: View {
    @Bindable var settings: AppSettings

    private var meaning: String {
        switch settings.startingSensitivity {
        case ..<1.6: "Every change counts."
        case ..<4: "What people notice."
        case ..<12: "Only clear changes."
        default: "Only strong changes."
        }
    }

    var body: some View {
        HStack(spacing: 20) {
            // Two greys exactly as far apart as the weakest change that still counts.
            HStack(spacing: 0) {
                Self.grey(58)
                Self.grey(min(58 + settings.startingSensitivity, 100))
            }
            .frame(width: 96, height: 52)
            .clipShape(.rect(cornerRadius: 4))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(meaning).fontWeight(.semibold)
                Text("Colors closer than these two start hidden.").font(.system(size: 14)).foregroundStyle(Palette.soft)
            }
        }
        .padding(.bottom, 22)
        TickRuler(
            position: Binding { SensitivityScale.position(of: settings.startingSensitivity) } set: { settings.startingSensitivity = SensitivityScale.strength(at: $0) },
            ticks: TickRuler.plain, name: "Starting sensitivity", value: meaning
        )
        HStack {
            Text("Everything")
            Spacer()
            Text("Only strong")
        }
        .font(.system(size: 13)).foregroundStyle(Palette.soft).padding(.top, 7).padding(.bottom, 24)
        Line { Toggle(isOn: $settings.linesUpPictures) { Named("Line pictures up", "Moves a shifted build and crops a longer one, and tells you.") } }
        Line { Toggle(isOn: $settings.ignoresAntialiasing) { Named("Ignore smoothed edges", "For pictures drawn by different programs.") }.checkable("Ignore smoothed edges") }
        Line {
            Row("Around the pictures") {
                Words(name: "Around the pictures", selection: $settings.backdrop, options: [
                    .init(value: .auto, title: "Window"), .init(value: .light, title: "Light"), .init(value: .dark, title: "Dark"), .init(value: .checker, title: "Checkers"),
                ], spacing: 16)
            }
        }
    }

    /// A neutral grey with the given CIE lightness, so that one step of the ruler is one step for the eye.
    private static func grey(_ lightness: Double) -> Color {
        let linear = lightness > 8 ? pow((lightness + 16) / 116, 3) : lightness / 903.3
        return Color(white: linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055)
    }
}

// MARK: - Web and Figma

private struct WebPage: View {
    @Bindable var settings: AppSettings
    @State private var token = ""

    var body: some View {
        PictureChoice(name: "Screen", selection: $settings.webPreset, options: DevicePreset.allCases.map { ($0, $0.shortName) }) { device in
            let size = Self.outline(device)
            RoundedRectangle(cornerRadius: 3).stroke(Palette.ink, lineWidth: 1.35).frame(width: size.width, height: size.height)
        }
        Line { Row("Screen size") {
            if settings.webPreset == .custom { OwnScreenSize(settings: settings) } else { Text("\(settings.size(of: settings.webPreset)) pt").font(.system(size: 14)).monospacedDigit().foregroundStyle(Palette.soft) }
        } }
        Line { Toggle(isOn: $settings.webFullPage) { Named("Whole page", "Not only the first screen.") } }
        Line { Toggle(isOn: $settings.webReducesMotion) { Named("Ask pages for less movement", "Pages that support it stand still.") } }
        Line {
            Row("Page appearance") {
                Words(name: "Page appearance", selection: $settings.webColorScheme, options: [
                    .init(value: .system, title: "Same as Mac"), .init(value: .light, title: "Light"), .init(value: .dark, title: "Dark"),
                ], spacing: 16)
            }
        }
        Line {
            if settings.figmaToken.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Named("Figma token", "Read only. Kept in your Keychain, sent only to Figma.")
                        Spacer()
                        Button("How to get one") { NSWorkspace.shared.open(AppLinks.figmaToken) }.buttonStyle(.quietWord).font(.system(size: 14))
                    }
                    HStack(spacing: 16) {
                        Field(prompt: "Paste it here", text: $token, isSecret: true, onSubmit: save)
                        if !token.isEmpty { Button("Save", action: save) }
                    }
                }
            } else {
                Row("Figma token", "Saved in your Keychain, sent only to Figma.") { Button("Remove") { settings.figmaToken = "" } }
            }
            if let problem = settings.figmaTokenError { Problem(text: problem) }
        }
    }

    private static func outline(_ device: DevicePreset) -> CGSize {
        switch device {
        case .iphonePro: CGSize(width: 14, height: 29)
        case .custom: CGSize(width: 24, height: 24)
        case .iphoneCompact: CGSize(width: 13, height: 23)
        case .ipadPro11: CGSize(width: 28, height: 40)
        case .desktop1440: CGSize(width: 50, height: 31)
        case .desktopQHD: CGSize(width: 64, height: 36)
        }
    }

    private func save() {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        settings.figmaToken = value
        token = ""
    }
}

// MARK: - Engineer

private struct EngineerPage: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Line(isFirst: true) {
            VStack(alignment: .leading, spacing: 10) {
                Row("Name colors by", "Reads JSON and CSS files.") {
                    Words(name: "Color names", selection: TokenChoice.binding(settings), options: TokenChoice.allCases.map { .init(value: $0, title: $0.title) }, spacing: 16)
                }
                if let map = settings.tokenMap {
                    HStack(spacing: 14) {
                        Text(settings.tokenDescription).foregroundStyle(Palette.soft).lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 4) { ForEach(Array(sample(of: map).enumerated()), id: \.offset) { Swatch(color: $1) } }
                        Spacer(minLength: 0)
                        if settings.tokenSource != AppSettings.builtInTokens { Button("Change") { TokenChoice.chooseFile(settings) } }
                    }
                    .font(.system(size: 14))
                }
                if let problem = settings.tokenError { Problem(text: problem) }
            }
        }
        Line {
            Row("Color distance", "What the ruler and the list go by.") {
                Words(name: "Color distance", selection: $settings.colorFormula, options: ColorFormula.allCases.map { .init(value: $0, title: $0.title) }, spacing: 16)
            }
        }
        Line { Toggle(isOn: $settings.showsAPCA) { Named("Show APCA contrast", "Beside the WCAG ratio.") } }
        Line {
            Row("Command line tool", ToolInstaller.shared.message ?? "Compare from Terminal and coding agents.") {
                Button("Install") { ToolInstaller.install() }
            }
        }
    }

    /// A few colors from all over the file.
    private func sample(of map: DesignTokenMap) -> [RGBAColor] {
        stride(from: 0, to: map.count, by: max(1, map.count / 8)).prefix(8).map { map.entries[$0].color }
    }
}
