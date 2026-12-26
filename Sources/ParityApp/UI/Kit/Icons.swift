import SwiftUI

/// Parity's own icons. All are drawn with one line on an 18-point field, from the same few parts the
/// app itself is made of: sheets, corners and ticks.
enum Glyph: String, CaseIterable {
    case loupe, measure, note, skip, send, swap, engineer, compare, settings, adjust, web
    case picture, clipboard, phone, window, reload
    case close, check, up, down, left, right, play, pause, previous, next, warning

    fileprivate var isFilled: Bool { self == .play || self == .pause }

    fileprivate func draw(_ p: inout Path) {
        func line(_ points: (CGFloat, CGFloat)...) {
            p.move(to: CGPoint(x: points[0].0, y: points[0].1))
            points.dropFirst().forEach { p.addLine(to: CGPoint(x: $0.0, y: $0.1)) }
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 1) {
            p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: r, height: r))
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { p.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }

        switch self {
        case .loupe:
            // One pixel under the glass.
            circle(7.5, 7.5, 5)
            box(6, 6, 3, 3, 0)
            line((11.2, 11.2), (15.5, 15.5))
        case .measure:
            line((2.5, 4.5), (2.5, 13.5))
            line((15.5, 4.5), (15.5, 13.5))
            line((2.5, 9), (15.5, 9))
            line((6.8, 7), (6.8, 9))
            line((11.2, 7), (11.2, 9))
        case .note:
            line((11, 15.5), (3, 15.5), (3, 2.5), (15, 2.5), (15, 11.5), (11, 15.5), (11, 11.5), (15, 11.5))
            line((6, 6.5), (12, 6.5))
        case .send:
            line((8, 4), (3, 4), (3, 15), (14, 15), (14, 10))
            line((8, 10), (15.5, 2.5))
            line((11, 2.5), (15.5, 2.5), (15.5, 7))
        case .engineer:
            // Two brackets with an exact value between them.
            line((6, 3.5), (3, 3.5), (3, 14.5), (6, 14.5))
            line((12, 3.5), (15, 3.5), (15, 14.5), (12, 14.5))
            line((7.5, 7.2), (10.5, 7.2))
            line((7.5, 10.8), (10.5, 10.8))
        case .compare:
            line((11.5, 5), (11.5, 2.5), (2.5, 2.5), (2.5, 13), (6, 13))
            box(6, 5, 9.5, 10.5, 0.5)
        case .settings:
            line((9, 2.2), (14.9, 5.6), (14.9, 12.4), (9, 15.8), (3.1, 12.4), (3.1, 5.6))
            p.closeSubpath()
            circle(9, 9, 2.3)
        case .skip:
            line((3, 6), (3, 3), (6, 3))
            line((12, 3), (15, 3), (15, 6))
            line((15, 12), (15, 15), (12, 15))
            line((6, 15), (3, 15), (3, 12))
            line((6, 9), (12, 9))
        case .swap:
            line((3, 6), (14, 6))
            line((11, 3), (14, 6), (11, 9))
            line((15, 12), (4, 12))
            line((7, 9), (4, 12), (7, 15))
        case .adjust:
            line((2.5, 5.5), (15.5, 5.5))
            line((2.5, 12.5), (15.5, 12.5))
            line((11.5, 3), (11.5, 8))
            line((6.5, 10), (6.5, 15))
        case .web:
            circle(9, 9, 6.5)
            p.addEllipse(in: CGRect(x: 6, y: 2.5, width: 6, height: 13))
            line((2.5, 9), (15.5, 9))
        case .picture:
            box(2.5, 3, 13, 12)
            line((2.5, 12.5), (6.5, 8.8), (9.5, 11.8), (11.8, 9.8), (15.5, 13))
            circle(11.8, 6.5, 1)
        case .clipboard:
            line((6, 4), (3.5, 4), (3.5, 15.5), (14.5, 15.5), (14.5, 4), (12, 4))
            box(6, 2.5, 6, 3, 0.5)
            line((6.5, 9), (11.5, 9))
            line((6.5, 12), (9.5, 12))
        case .phone:
            box(4.8, 2, 8.4, 14, 1.8)
            line((8, 13.5), (10, 13.5))
        case .window:
            box(2.5, 3, 13, 12)
            line((2.5, 6.5), (15.5, 6.5))
        case .reload:
            p.addArc(center: CGPoint(x: 9, y: 9), radius: 6, startAngle: .degrees(-35), endAngle: .degrees(-315), clockwise: true)
            line((14.8, 2.4), (14.2, 5.8), (10.8, 5.2))
        case .close:
            line((4.5, 4.5), (13.5, 13.5))
            line((13.5, 4.5), (4.5, 13.5))
        case .check: line((3.5, 9.5), (7.2, 13.2), (14.5, 5))
        case .up: line((4, 11.5), (9, 6.5), (14, 11.5))
        case .down: line((4, 6.5), (9, 11.5), (14, 6.5))
        case .left: line((11.5, 4), (6.5, 9), (11.5, 14))
        case .right: line((6.5, 4), (11.5, 9), (6.5, 14))
        case .play:
            line((5, 3), (15, 9), (5, 15))
            p.closeSubpath()
        case .previous:
            line((13, 3.5), (6.5, 9), (13, 14.5))
            p.closeSubpath()
            line((4.5, 3.5), (4.5, 14.5))
        case .next:
            line((5, 3.5), (11.5, 9), (5, 14.5))
            p.closeSubpath()
            line((13.5, 3.5), (13.5, 14.5))
        case .pause:
            box(4.2, 3, 3.2, 12, 0.6)
            box(10.6, 3, 3.2, 12, 0.6)
        case .warning:
            line((9, 2.8), (16, 15), (2, 15))
            p.closeSubpath()
            line((9, 7), (9, 10.5))
            line((9, 12.6), (9, 12.7))
        }
    }
}

struct Icon: View {
    let glyph: Glyph
    var size: CGFloat
    @Environment(\.legibilityWeight) private var weight

    init(_ glyph: Glyph, size: CGFloat = 18) {
        self.glyph = glyph
        self.size = size
    }

    var body: some View {
        let shape = GlyphShape(glyph: glyph)
        Group {
            if glyph.isFilled { shape.fill() } else {
                // The line keeps its weight when the icon is small.
                shape.stroke(style: StrokeStyle(lineWidth: (weight == .bold ? 1.9 : 1.35) * max(size / 18, 0.9), lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct GlyphShape: Shape {
    let glyph: Glyph

    func path(in rect: CGRect) -> Path {
        var path = Path()
        glyph.draw(&path)
        return path.applying(CGAffineTransform(scaleX: rect.width / 18, y: rect.height / 18))
    }
}
