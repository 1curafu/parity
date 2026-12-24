import Foundation

public struct MeasurementItem: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var startUV: SIMD2<Double>
    public var endUV: SIMD2<Double>
    public var label: String

    public init(
        id: UUID = UUID(),
        startUV: SIMD2<Double>,
        endUV: SIMD2<Double>,
        label: String = ""
    ) {
        self.id = id
        self.startUV = SIMD2<Double>(finiteClamp(startUV.x, 0, 1), finiteClamp(startUV.y, 0, 1))
        self.endUV = SIMD2<Double>(finiteClamp(endUV.x, 0, 1), finiteClamp(endUV.y, 0, 1))
        self.label = label
    }

    public func pixelMetrics(in contentSize: PixelSize) -> MeasurementPixelMetrics {
        guard !contentSize.isEmpty else {
            return MeasurementPixelMetrics(x1: 0, y1: 0, x2: 0, y2: 0, dx: 0, dy: 0, distance: 0)
        }
        let x1 = finiteClamp(startUV.x, 0, 1) * Double(contentSize.width)
        let y1 = finiteClamp(startUV.y, 0, 1) * Double(contentSize.height)
        let x2 = finiteClamp(endUV.x, 0, 1) * Double(contentSize.width)
        let y2 = finiteClamp(endUV.y, 0, 1) * Double(contentSize.height)
        let dx = x2 - x1
        let dy = y2 - y1
        let dist = hypot(dx, dy)
        return MeasurementPixelMetrics(
            x1: Int(x1.rounded()),
            y1: Int(y1.rounded()),
            x2: Int(x2.rounded()),
            y2: Int(y2.rounded()),
            dx: dx,
            dy: dy,
            distance: dist
        )
    }
}

public struct MeasurementPixelMetrics: Equatable, Codable, Sendable {
    public let x1: Int
    public let y1: Int
    public let x2: Int
    public let y2: Int
    public let dx: Double
    public let dy: Double
    public let distance: Double

    public var compactBadge: String {
        let absX = abs(dx)
        let absY = abs(dy)
        if absY < 1.0 {
            return String(format: "%.0fpx W", absX)
        }
        if absX < 1.0 {
            return String(format: "%.0fpx H", absY)
        }
        return String(format: "%.0fpx (%.0f×%.0f)", distance, absX, absY)
    }
}
