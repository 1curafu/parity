import Foundation

/// Numbers beside a picture. Those at one height share a label, and those too close to be told apart
/// become one range, so numbers never lie on top of each other.
public struct NumberMark: Equatable, Sendable, Identifiable {
    /// Height of the first and the last number it stands for.
    public var from: Double
    public var to: Double
    public var numbers: [Int]
    public var isRange: Bool

    public var id: Int { numbers.first ?? 0 }
    public var middle: Double { (from + to) / 2 }
    public var label: String {
        guard let first = numbers.min(), let last = numbers.max(), isRange || numbers.count > 2 && last - first == numbers.count - 1 else {
            return numbers.map(String.init).joined(separator: ", ")
        }
        return "\(first)\u{2013}\(last)"
    }

    /// - Parameters:
    ///   - places: each number with the height of its middle, in the same unit as `gap`.
    ///   - gap: how far apart two labels have to be.
    public static func group(_ places: [(number: Int, y: Double)], gap: Double) -> [NumberMark] {
        var marks: [NumberMark] = []
        for place in places.sorted(by: { ($0.y, $0.number) < ($1.y, $1.number) }) {
            if var last = marks.last, !last.isRange, place.y - last.to < gap * 0.15 {
                last.numbers = (last.numbers + [place.number]).sorted()
                marks[marks.count - 1] = last
            } else if var last = marks.last, place.y - last.to < gap {
                last.numbers = (last.numbers + [place.number]).sorted()
                last.to = place.y
                last.isRange = true
                marks[marks.count - 1] = last
            } else {
                marks.append(NumberMark(from: place.y, to: place.y, numbers: [place.number], isRange: false))
            }
        }
        return marks
    }
}
