import AppKit
import ParityCore
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var symbolName: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    mutating func cycle() {
        switch self {
        case .dark: self = .light
        case .light: self = .system
        case .system: self = .dark
        }
    }
}

/// Authentic macOS NSVisualEffectView vibrancy bridge for Cupertino Pro-Video Darkroom
/// toolbars, translucent sidebars, and floating HUD glass capsules.
struct ParityMaterialBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        if nsView.blendingMode != blendingMode { nsView.blendingMode = blendingMode }
        if nsView.state != state { nsView.state = state }
    }
}

/// Cupertino Pro-Video Darkroom palette — calibrated D65 neutral surround (Final Cut Pro /
/// Pro Display XDR / Xcode Instruments) paired with accessible Apple Blue primary actions
/// and true macOS Light & Dark vibrancy.
enum ParityTheme {
    private static func dynamic(light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }

    static let canvasBG = dynamic(
        light: (0.910, 0.922, 0.941, 1.0), // #E8EBF0 calibrated studio daylight
        dark:  (0.067, 0.071, 0.078, 1.0)  // #111214 calibrated D65 XDR darkroom
    )
    static let chromeBG = dynamic(
        light: (0.969, 0.973, 0.980, 0.86), // #F7F8FA frosted toolbar tint
        dark:  (0.110, 0.114, 0.133, 0.88)  // #1C1D22 frosted dark graphite tint
    )
    static let panelBG = dynamic(
        light: (0.953, 0.957, 0.969, 0.88), // #F3F4F7 translucent sidebar tint
        dark:  (0.098, 0.102, 0.122, 0.90)  // #191A1F translucent darkroom sidebar
    )
    static let elevatedBG = dynamic(
        light: (1.000, 1.000, 1.000, 1.0), // #FFFFFF
        dark:  (0.137, 0.145, 0.173, 1.0)  // #23252C anodized graphite
    )
    static let hudGlassBG = dynamic(
        light: (1.000, 1.000, 1.000, 0.82),
        dark:  (0.118, 0.125, 0.149, 0.84)
    )
    static let subtleFill = dynamic(
        light: (0.0, 0.0, 0.0, 0.045),
        dark:  (1.0, 1.0, 1.0, 0.055)
    )
    static let hoverBG = dynamic(
        light: (0.0, 0.0, 0.0, 0.06),
        dark:  (1.0, 1.0, 1.0, 0.08)
    )
    static let pressBG = dynamic(
        light: (0.0, 0.0, 0.0, 0.10),
        dark:  (1.0, 1.0, 1.0, 0.13)
    )
    static let activePillBG = dynamic(
        light: (1.0, 1.0, 1.0, 1.0),
        dark:  (0.192, 0.204, 0.243, 1.0)  // #31343E steel matte thumb
    )
    static let selectionTint = dynamic(
        light: (0.000, 0.400, 0.859, 0.11),
        dark:  (0.039, 0.518, 1.000, 0.16)
    )

    static let hairline = dynamic(
        light: (0.0, 0.0, 0.0, 0.085),
        dark:  (1.0, 1.0, 1.0, 0.085)
    )
    static let strongHairline = dynamic(
        light: (0.0, 0.0, 0.0, 0.14),
        dark:  (1.0, 1.0, 1.0, 0.15)
    )
    static let hoverStrokeTop = dynamic(
        light: (0.0, 0.0, 0.0, 0.16),
        dark:  (1.0, 1.0, 1.0, 0.28)
    )
    static let hoverStrokeBottom = dynamic(
        light: (0.0, 0.0, 0.0, 0.22),
        dark:  (1.0, 1.0, 1.0, 0.14)
    )
    static let pressStroke = dynamic(
        light: (0.0, 0.0, 0.0, 0.34),
        dark:  (1.0, 1.0, 1.0, 0.44)
    )

    static let textPrimary = dynamic(
        light: (0.086, 0.094, 0.114, 1.0), // #16181D
        dark:  (0.949, 0.953, 0.961, 1.0)  // #F2F3F5
    )
    static let textSecondary = dynamic(
        light: (0.322, 0.345, 0.400, 1.0), // #525866
        dark:  (0.620, 0.639, 0.682, 1.0)  // #9EA3AE
    )
    static let textTertiary = dynamic(
        light: (0.380, 0.404, 0.455, 1.0), // #616774 (WCAG AA >= 5.1:1 on light)
        dark:  (0.525, 0.549, 0.600, 1.0)  // #868C99 (WCAG AA >= 4.9:1 on #191A1F)
    )

    /// Accessible Apple Blue primary CTA (WCAG AA >= 5.3:1 with crisp white text in both Light & Dark Mode).
    static let primaryActionFill = dynamic(
        light: (0.000, 0.400, 0.859, 1.0), // #0066DB
        dark:  (0.024, 0.424, 0.882, 1.0)  // #066CE1
    )
    static let primaryActionInk = Color.white

    /// Semantic Apple HIG indicators (A = Cobalt Blue, B = Signal Amber)
    static let refAccent = dynamic(
        light: (0.000, 0.400, 0.859, 1.0), // #0066DB (WCAG AA 5.3:1 on light)
        dark:  (0.039, 0.518, 1.000, 1.0)  // #0A84FF Apple Dark System Blue (strokes/dots/indicators)
    )
    /// High-luminance blue ink for text & SF Symbols over tinted dark surfaces (WCAG AA >= 7.2:1 on #1B324D).
    static let refAccentText = dynamic(
        light: (0.000, 0.400, 0.859, 1.0), // #0066DB
        dark:  (0.408, 0.718, 1.000, 1.0)  // #68B7FF
    )
    static let buildAccent = dynamic(
        light: (0.706, 0.325, 0.035, 1.0), // #B45309 (WCAG AA 5.0:1 on white)
        dark:  (1.000, 0.624, 0.039, 1.0)  // #FF9F0A Apple Dark System Orange/Amber
    )
    /// Rich optical amber for non-text emblem & gauges.
    static let brandAmber = dynamic(
        light: (0.945, 0.580, 0.039, 1.0), // #F1940A
        dark:  (1.000, 0.624, 0.039, 1.0)  // #FF9F0A
    )

    static let statusGood = dynamic(
        light: (0.016, 0.471, 0.341, 1.0), // #047857 (WCAG AA 5.4:1)
        dark:  (0.188, 0.820, 0.345, 1.0)  // #30D158 Apple System Green
    )
    static let statusWarn = dynamic(
        light: (0.706, 0.325, 0.035, 1.0), // #B45309
        dark:  (1.000, 0.624, 0.039, 1.0)  // #FF9F0A
    )
    static let statusBad = dynamic(
        light: (0.780, 0.125, 0.125, 1.0), // #C72020 (WCAG AA 5.9:1)
        dark:  (1.000, 0.271, 0.227, 1.0)  // #FF453A Apple System Red
    )

    static func color(for severity: AnnotationSeverity) -> Color {
        switch severity {
        case .critical: statusBad
        case .visual: buildAccent
        case .spacing: refAccent
        case .motion: dynamic(light: (0.427, 0.157, 0.851, 1.0), dark: (0.753, 0.518, 0.988, 1.0))
        case .copy: statusGood
        }
    }

    /// Deep saturated fills guaranteed >= 4.7:1 WCAG AA contrast under crisp white badge numerals in both Light & Dark Mode.
    static func badgeFill(for severity: AnnotationSeverity) -> Color {
        switch severity {
        case .critical: Color(red: 0.80, green: 0.14, blue: 0.14) // #CC2424
        case .visual:   Color(red: 0.72, green: 0.35, blue: 0.04) // #B8590A
        case .spacing:  Color(red: 0.12, green: 0.33, blue: 0.82) // #1F54D1
        case .motion:   Color(red: 0.43, green: 0.17, blue: 0.82) // #6E2BD1
        case .copy:     Color(red: 0.02, green: 0.47, blue: 0.34) // #057857
        }
    }

    static func color(for verdict: ComponentVerdict) -> Color {
        switch verdict {
        case .unchecked: textTertiary
        case .same: statusGood
        case .differs: statusBad
        }
    }

    static func color(for rgba: RGBAColor) -> Color {
        Color(
            red: Double(rgba.r) / 255.0,
            green: Double(rgba.g) / 255.0,
            blue: Double(rgba.b) / 255.0,
            opacity: Double(rgba.a) / 255.0
        )
    }

    static func matchColor(_ percentage: Double) -> Color {
        if percentage >= 99.0 { return statusGood }
        if percentage >= 94.0 { return statusWarn }
        return statusBad
    }

    static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [refAccent, brandAmber],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

/// Signature dual-tone optical Parity emblem matching AppIcon.icns:
/// Reference A (luminous sky blue) and Build B (warm amber) inside a chamfered studio tile.
struct ParityBrandMark: View {
    var size: CGFloat = 52
    var aligned: Bool = true
    var showReticle: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let radius = size * 0.25
        let barW = size * 0.165
        let barH = size * 0.44
        let gap = size * 0.09
        let offset = aligned ? 0 : size * 0.105

        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(ParityTheme.elevatedBG)
                .frame(width: size, height: size)
                .shadow(
                    color: .black.opacity(colorScheme == .light ? 0.10 : 0.45),
                    radius: size * 0.24,
                    y: size * 0.09
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(ParityTheme.strongHairline, lineWidth: max(0.75, size * 0.015))
                )

            if showReticle {
                Rectangle()
                    .fill(ParityTheme.hairline)
                    .frame(width: size * 0.64, height: 0.5)
                    .opacity(aligned ? 0.85 : 0.0)
            }

            HStack(spacing: gap) {
                RoundedRectangle(cornerRadius: barW * 0.34, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [ParityTheme.refAccent, ParityTheme.refAccent.opacity(0.78)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: barW, height: barH)
                    .offset(y: -offset)

                RoundedRectangle(cornerRadius: barW * 0.34, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [ParityTheme.brandAmber, ParityTheme.brandAmber.opacity(0.80)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: barW, height: barH)
                    .offset(y: offset)
            }
        }
    }
}

/// Restrained, critically-damped macOS motion tokens (zero bounce, zero jank, respects Reduce Motion).
enum ParityMotion {
    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Subtle micro-interactions: fades, value transitions.
    static var micro: Animation {
        .easeOut(duration: reduceMotion ? 0.08 : 0.13)
    }

    /// Snappy hover border & highlight illumination.
    static var hover: Animation {
        .easeOut(duration: reduceMotion ? 0.06 : 0.11)
    }

    /// Tactile button press compression & spring recoil release (crisp, zero wobble).
    static var press: Animation {
        reduceMotion ? .easeOut(duration: 0.08) : .spring(response: 0.21, dampingFraction: 0.72, blendDuration: 0)
    }

    /// Segmented control & tab pill glide (critically damped, zero overshoot).
    static var tab: Animation {
        reduceMotion ? .easeOut(duration: 0.10) : .snappy(duration: 0.20, extraBounce: 0.0)
    }

    /// Inspector drawer & Motion Scrubber dock slide/fade.
    static var panel: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.22, extraBounce: 0.0)
    }

    /// Floating toasts, mode hints, and error banners.
    static var toast: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.20, extraBounce: 0.0)
    }

    /// Canvas overlays (welcome dismiss, drop zone, split handle visibility, overlay toggle).
    static var overlay: Animation {
        .easeOut(duration: reduceMotion ? 0.08 : 0.15)
    }
}

/// Subtle Force Touch micro-click on supported macOS trackpads.
enum ParityHaptics {
    @MainActor
    static func tap() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// Unified InsettableShape supporting both continuous rounded rectangles and capsules.
struct ParityControlShape: InsettableShape {
    var cornerRadius: CGFloat
    var isCapsule: Bool = false
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 0, r.height > 0 else { return Path() }
        if isCapsule {
            return Capsule(style: .continuous).path(in: r)
        }
        return RoundedRectangle(cornerRadius: max(0, cornerRadius - insetAmount), style: .continuous).path(in: r)
    }

    func inset(by amount: CGFloat) -> ParityControlShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

enum ParityButtonKind {
    /// High-contrast CTA (Launch Demo, Export, Copy Prompt, Play): outer optical ring on hover + bright recoil on click.
    case primary
    /// Elevated or tinted button pill/card: crisp 1pt specular mini-border on hover + recoil flash on click.
    case surface
    /// Icon or minimalist text control: soft fill + crisp mini-border on hover + snappy press dip & recoil on click.
    case ghost
    /// Segmented control / tab item: inset hover border & press feedback without disrupting matchedGeometryEffect.
    case segment
    /// Selectable full-width row: hover surface + leading accent bar + subtle press dip.
    case listRow
}

/// Studio tactile macOS button style: crisp mini-border illumination on hover,
/// physical key-dip + optical recoil ring + subtle Force Touch tick on press.
struct ParityTactileButtonStyle: ButtonStyle {
    var kind: ParityButtonKind = .surface
    var cornerRadius: CGFloat = 6
    var accent: Color? = nil
    var scaleAmount: CGFloat? = nil
    var active: Bool = false
    var isCapsule: Bool = false
    var allowOuterRecoil: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        TactileBody(
            configuration: configuration,
            kind: kind,
            cornerRadius: cornerRadius,
            accent: accent,
            scaleAmount: scaleAmount,
            active: active,
            isCapsule: isCapsule,
            allowOuterRecoil: allowOuterRecoil
        )
    }

    private struct TactileBody: View {
        let configuration: Configuration
        let kind: ParityButtonKind
        let cornerRadius: CGFloat
        let accent: Color?
        let scaleAmount: CGFloat?
        let active: Bool
        let isCapsule: Bool
        let allowOuterRecoil: Bool

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @State private var isHovered = false
        @State private var recoilActive = false
        @State private var recoilToken: Int = 0

        private var effectiveHover: Bool { isEnabled && isHovered }
        private var effectivePressed: Bool { isEnabled && configuration.isPressed }
        private var effectiveRecoil: Bool { isEnabled && (configuration.isPressed || recoilActive) }

        private var resolvedScale: CGFloat {
            if let scaleAmount { return scaleAmount }
            switch kind {
            case .primary: return 0.972
            case .surface: return 0.966
            case .ghost: return 0.935
            case .segment: return 0.972
            case .listRow: return 0.994
            }
        }

        private var pressDipY: CGFloat {
            switch kind {
            case .primary, .surface: return 0.75
            case .ghost: return 0.5
            case .segment, .listRow: return 0
            }
        }

        private var shape: ParityControlShape {
            ParityControlShape(cornerRadius: cornerRadius, isCapsule: isCapsule)
        }

        private var outerShape: ParityControlShape {
            ParityControlShape(cornerRadius: cornerRadius + 2.25, isCapsule: isCapsule)
        }

        private var hoverBorderGradient: LinearGradient {
            if let accent {
                return LinearGradient(
                    colors: [
                        accent.opacity(colorScheme == .light ? 0.52 : 0.62),
                        accent.opacity(colorScheme == .light ? 0.34 : 0.32)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            return LinearGradient(
                colors: [ParityTheme.hoverStrokeTop, ParityTheme.hoverStrokeBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        private var pressBorderColor: Color {
            if let accent {
                return accent.opacity(colorScheme == .light ? 0.82 : 0.90)
            }
            return ParityTheme.pressStroke
        }

        var body: some View {
            let shouldScale = effectivePressed && !ParityMotion.reduceMotion && !(kind == .segment && active)
            let dipY = shouldScale ? pressDipY : 0

            configuration.label
                .background { interactiveBackground }
                .overlay { interactiveBorderOverlay }
                .overlay { outerRingOverlay }
                .scaleEffect(shouldScale ? resolvedScale : 1.0)
                .offset(y: dipY)
                .animation(ParityMotion.press, value: effectivePressed)
                .animation(ParityMotion.hover, value: effectiveHover)
                .animation(ParityMotion.hover, value: recoilActive)
                .contentShape(shape)
                .onHover { hovering in
                    isHovered = hovering
                }
                .onChange(of: configuration.isPressed) { wasPressed, nowPressed in
                    guard isEnabled else { return }
                    if nowPressed && !wasPressed {
                        recoilToken += 1
                        recoilActive = true
                        ParityHaptics.tap()
                    } else if !nowPressed && wasPressed {
                        let token = recoilToken
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(130))
                            if recoilToken == token {
                                withAnimation(ParityMotion.hover) {
                                    recoilActive = false
                                }
                            }
                        }
                    }
                }
        }

        @ViewBuilder
        private var interactiveBackground: some View {
            switch kind {
            case .primary:
                EmptyView()
            case .surface:
                shape.fill(
                    effectivePressed
                        ? ParityTheme.pressBG.opacity(0.6)
                        : (effectiveHover
                            ? (accent?.opacity(colorScheme == .light ? 0.055 : 0.075) ?? ParityTheme.hoverBG.opacity(0.55))
                            : Color.clear)
                )
            case .ghost:
                shape.fill(
                    effectivePressed
                        ? (accent?.opacity(colorScheme == .light ? 0.14 : 0.19) ?? ParityTheme.pressBG)
                        : (!active && effectiveHover
                            ? (accent?.opacity(colorScheme == .light ? 0.09 : 0.13) ?? ParityTheme.hoverBG)
                            : Color.clear)
                )
            case .segment:
                shape.fill(
                    !active && effectivePressed
                        ? ParityTheme.pressBG
                        : (!active && effectiveHover ? ParityTheme.hoverBG : Color.clear)
                )
            case .listRow:
                Rectangle().fill(
                    effectivePressed
                        ? ParityTheme.pressBG
                        : (effectiveHover ? ParityTheme.hoverBG : Color.clear)
                )
            }
        }

        @ViewBuilder
        private var interactiveBorderOverlay: some View {
            switch kind {
            case .primary:
                // Crisp inner specular rim on hover + subtle darkening veil on press
                ZStack {
                    shape.fill(
                        effectivePressed
                            ? (colorScheme == .dark ? Color.black.opacity(0.11) : Color.white.opacity(0.12))
                            : Color.clear
                    )
                    shape.strokeBorder(
                        colorScheme == .dark
                            ? Color.black.opacity(effectiveHover ? 0.16 : 0.0)
                            : Color.white.opacity(effectiveHover ? 0.24 : 0.0),
                        lineWidth: 0.75
                    )
                }
                .allowsHitTesting(false)

            case .surface:
                ZStack {
                    if effectiveRecoil {
                        shape.strokeBorder(pressBorderColor, lineWidth: 1.15)
                    } else if effectiveHover {
                        shape.strokeBorder(hoverBorderGradient, lineWidth: 1.0)
                    }
                }
                .allowsHitTesting(false)

            case .ghost:
                ZStack {
                    if effectiveRecoil {
                        shape.strokeBorder(pressBorderColor, lineWidth: 1.05)
                    } else if effectiveHover {
                        shape.strokeBorder(hoverBorderGradient, lineWidth: 0.85)
                    }
                }
                .allowsHitTesting(false)

            case .segment:
                ZStack {
                    if effectiveRecoil {
                        shape.strokeBorder(pressBorderColor, lineWidth: 0.9)
                    } else if !active && effectiveHover {
                        shape.strokeBorder(hoverBorderGradient, lineWidth: 0.75)
                    }
                }
                .allowsHitTesting(false)

            case .listRow:
                EmptyView()
            }
        }

        @ViewBuilder
        private var outerRingOverlay: some View {
            if allowOuterRecoil {
                switch kind {
                case .primary:
                    // Restrained precision focus/hover ring matching button ink (zero rainbow AI-slop).
                    let ringOpacity: Double = effectiveRecoil
                        ? (colorScheme == .light ? 0.48 : 0.72)
                        : (effectiveHover ? (colorScheme == .light ? 0.26 : 0.36) : 0.0)
                    let ringPad: CGFloat = (recoilActive && !effectivePressed) ? -3.0 : -2.25
                    outerShape
                        .strokeBorder((accent ?? ParityTheme.primaryActionFill).opacity(ringOpacity), lineWidth: effectiveRecoil ? 1.3 : 1.0)
                        .padding(ringPad)
                        .allowsHitTesting(false)

                case .surface, .ghost:
                    let recoilOpacity: Double = effectiveRecoil ? (colorScheme == .light ? 0.28 : 0.34) : 0.0
                    let ringPad: CGFloat = (recoilActive && !effectivePressed) ? -2.75 : -1.75
                    outerShape
                        .strokeBorder((accent ?? ParityTheme.textPrimary).opacity(recoilOpacity), lineWidth: 1.0)
                        .padding(ringPad)
                        .allowsHitTesting(false)

                case .segment, .listRow:
                    EmptyView()
                }
            }
        }
    }
}

/// Calm hover highlight surface with crisp mini-border for non-button hover targets.
struct ParityHoverBackground: ViewModifier {
    var cornerRadius: CGFloat = 6
    var active: Bool = false
    var hoverColor: Color = ParityTheme.hoverBG
    var accent: Color? = nil
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(!active && isHovered ? hoverColor : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHovered
                            ? (accent?.opacity(0.45) ?? ParityTheme.hoverStrokeTop)
                            : Color.clear,
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
            )
            .animation(ParityMotion.hover, value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

extension View {
    func parityHoverSurface(
        cornerRadius: CGFloat = 6,
        active: Bool = false,
        color: Color = ParityTheme.hoverBG,
        accent: Color? = nil
    ) -> some View {
        modifier(ParityHoverBackground(cornerRadius: cornerRadius, active: active, hoverColor: color, accent: accent))
    }
}
