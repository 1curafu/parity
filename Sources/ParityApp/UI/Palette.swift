import AppKit
import ParityCore
import SwiftUI

/// Two grounds: paper is what is looked at, the quiet ground is everything else. Greys have equal red,
/// green and blue, so the window never tints what is being judged. The one color is a blue for the
/// difference being asked about.
enum Palette {
    static let ground = grey(light: 0.945, dark: 0.078)
    static let paper = grey(light: 1.0, dark: 0.1333)
    /// Menus and sheets, above both grounds.
    static let raised = grey(light: 1.0, dark: 0.149)
    static let fill = grey(light: 0.937, dark: 0.18)
    static let ink = grey(light: 0.067, dark: 0.953, lightContrast: 0, darkContrast: 1)
    static let soft = grey(light: 0.369, dark: 0.678, lightContrast: 0.18, darkContrast: 0.88)
    static let ghost = grey(light: 0.788, dark: 0.314, lightContrast: 0.45, darkContrast: 0.68)
    static let hair = grey(light: 0.863, dark: 0.22, lightContrast: 0.45, darkContrast: 0.6)
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        switch appearance.bestMatch(from: names) {
        case .darkAqua?: NSColor(srgbRed: 0.56, green: 0.706, blue: 1, alpha: 1)
        case .accessibilityHighContrastDarkAqua?: NSColor(srgbRed: 0.72, green: 0.82, blue: 1, alpha: 1)
        case .accessibilityHighContrastAqua?: NSColor(srgbRed: 0.06, green: 0.23, blue: 0.62, alpha: 1)
        default: NSColor(srgbRed: 0.141, green: 0.341, blue: 0.773, alpha: 1)
        }
    })

    /// How strong something is that cannot be used right now.
    static let disabled = 0.45

    private static let names: [NSAppearance.Name] = [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]

    private static func grey(light: CGFloat, dark: CGFloat, lightContrast: CGFloat? = nil, darkContrast: CGFloat? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let level: CGFloat = switch appearance.bestMatch(from: names) {
            case .darkAqua?: dark
            case .accessibilityHighContrastDarkAqua?: darkContrast ?? dark
            case .accessibilityHighContrastAqua?: lightContrast ?? light
            default: light
            }
            return NSColor(srgbRed: level, green: level, blue: level, alpha: 1)
        })
    }
}

extension Color {
    init(_ color: RGBAColor) {
        self.init(.sRGB, red: Double(color.r) / 255, green: Double(color.g) / 255, blue: Double(color.b) / 255, opacity: Double(color.a) / 255)
    }
}

/// One floating surface for menus and small cards.
private struct CardSurface: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            // Only the card casts a shadow. On the content it would darken every color shown there.
            .background { RoundedRectangle(cornerRadius: radius).fill(Palette.raised).shadow(color: .black.opacity(scheme == .dark ? 0.55 : 0.13), radius: 26, y: 12) }
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.ghost.opacity(scheme == .dark || contrast == .increased ? 1 : 0.35), lineWidth: contrast == .increased ? 1 : 0.5) }
    }
}

extension View {
    func cardSurface(radius: CGFloat = 11) -> some View { modifier(CardSurface(radius: radius)) }
}

/// Four small corners around a picture, like the marks a printer cuts along.
struct CropMarks: View {
    var length: CGFloat = 9
    var color = Palette.soft

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width, h = geometry.size.height
            Path { path in
                for (x, dx) in [(0.5, length), (w - 0.5, -length)] {
                    for (y, dy) in [(0.5, length), (h - 0.5, -length)] {
                        path.move(to: CGPoint(x: x + dx, y: y))
                        path.addLine(to: CGPoint(x: x, y: y))
                        path.addLine(to: CGPoint(x: x, y: y + dy))
                    }
                }
            }
            .stroke(color, lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The app's own waiting sign: a wave that runs along the ticks of the ruler.
struct TickProgress: View {
    var count = 11
    var spacing: CGFloat = 7.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : nil)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for index in 0..<count {
                    let phase = time * 1.1 - Double(index) / Double(count)
                    let wave = pow(max(0, cos((phase - phase.rounded(.down)) * 2 * .pi)), 4)
                    let height = reduceMotion ? 8 : 6 + 12 * wave
                    let x = CGFloat(index) * spacing + 1
                    let rect = CGRect(x: x, y: size.height - height, width: 1.5, height: height)
                    let strength = reduceMotion ? 0.4 + 0.4 * abs(sin(time)) : 0.45 + 0.55 * wave
                    context.fill(Path(rect), with: .color(Palette.ink.opacity(strength)))
                }
            }
        }
        .frame(width: CGFloat(count - 1) * spacing + 3, height: 18)
        .accessibilityLabel("Working")
    }
}

/// Design and Build as two small fields of color.
struct Swatch: View {
    let color: RGBAColor
    var size: CGFloat = 9

    var body: some View {
        RoundedRectangle(cornerRadius: size > 20 ? 4 : 2)
            .fill(Color(color))
            .strokeBorder(Palette.ink.opacity(0.2), lineWidth: 0.5)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Lines children up like words and starts a new line when there is no room.
struct FlowLayout: Layout {
    var spacing: CGFloat = 14
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y + (row.height - item.size.height) / 2),
                    proposal: ProposedViewSize(item.size)
                )
            }
        }
    }

    private struct Row { var items: [(index: Int, x: CGFloat, size: CGSize)] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            var row = rows[rows.count - 1]
            if !row.items.isEmpty, row.width + spacing + size.width > width {
                rows.append(Row(y: row.y + row.height + lineSpacing))
                row = rows[rows.count - 1]
            }
            let x = row.items.isEmpty ? 0 : row.width + spacing
            row.items.append((index, x, size))
            row.width = x + size.width
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
