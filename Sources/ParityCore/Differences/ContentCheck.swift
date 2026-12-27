import Foundation

/// Tells "the same thing, moved or recolored" from "another thing in the same place".
enum ContentCheck {
    static func verify(_ item: inout AnnotationItem, reference: PixelBuffer, build: PixelBuffer, transform: ViewportTransform) {
        guard var metrics = item.metrics else { return }
        defer { item.metrics = metrics }
        let area = Area(reference: reference, build: build, rect: item.rect, transform: transform)
        guard area.width >= 8, area.height >= 8 else { return }

        let dx = metrics.estimatedShiftX ?? 0, dy = metrics.estimatedShiftY ?? 0
        if dx != 0 || dy != 0 {
            if let a = metrics.contentBoundsA, let b = metrics.contentBoundsB, abs(a.width - b.width) <= 2, abs(a.height - b.height) <= 2,
               abs(b.x - a.x - dx) <= 3, abs(b.y - a.y - dy) <= 3 {
                // Both outlines are known and agree with the shift. They are exact to the pixel.
                metrics.estimatedShiftX = b.x - a.x
                metrics.estimatedShiftY = b.y - a.y
                return
            }
            guard area.similarity(dx: dx, dy: dy) < 0.85 else { return }
            // The shift does not explain what is seen, so it is not a shift.
            metrics.estimatedShiftX = nil
            metrics.estimatedShiftY = nil
        }
        if area.similarity(dx: 0, dy: 0) < 0.8, area.usesSameColors(metrics.displayColorA, metrics.displayColorB) {
            metrics.showsOtherContent = true
        }
    }

    private struct Area {
        let reference: PixelBuffer, build: PixelBuffer, transform: ViewportTransform
        let content: PixelSize
        let x: Int, y: Int, width: Int, height: Int

        init(reference: PixelBuffer, build: PixelBuffer, rect: NormalizedRect, transform: ViewportTransform) {
            self.reference = reference
            self.build = build
            self.transform = transform
            content = transform.contentPixelSize(referenceSize: reference.size)
            let pixels = rect.pixelRect(in: content)
            (x, y, width, height) = (pixels.x, pixels.y, pixels.width, pixels.height)
        }

        func color(_ slot: SourceSlot, _ px: Int, _ py: Int) -> RGBAColor? {
            guard px >= 0, py >= 0, px < content.width, py < content.height else { return nil }
            let uv = SIMD2((Double(px) + 0.5) / Double(content.width), (Double(py) + 0.5) / Double(content.height))
            let raw = slot == .reference ? transform.rawUVForA(contentUV: uv) : transform.rawUVForB(contentUV: uv, referenceSize: reference.size)
            return (slot == .reference ? reference : build).sampleNormalized(u: raw.x, v: raw.y)
        }

        /// Correlation of light and dark between the build and the shifted design, 0 to 1. A new
        /// color keeps it high, because the shape of light and dark stays; the sign may flip.
        func similarity(dx: Int, dy: Int) -> Double {
            func light(_ c: RGBAColor) -> Double { 0.299 * Double(c.r) + 0.587 * Double(c.g) + 0.114 * Double(c.b) }
            let step = max(1, max(width, height) / 160)
            var n = 0.0, sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0
            for py in stride(from: y, to: y + height, by: step) {
                for px in stride(from: x, to: x + width, by: step) {
                    guard let ca = color(.reference, px - dx, py - dy), let cb = color(.build, px, py) else { continue }
                    let a = light(ca), b = light(cb)
                    n += 1
                    sa += a
                    sb += b
                    saa += a * a
                    sbb += b * b
                    sab += a * b
                }
            }
            guard n > 16 else { return 0 }
            let va = saa / n - sa * sa / n / n, vb = sbb / n - sb * sb / n / n
            // An area without shape on both sides is a plain fill, and a fill is the same thing.
            if va < 4, vb < 4 { return 1 }
            guard va >= 4, vb >= 4 else { return 0 }
            return abs(sab / n - sa * sb / n / n) / (va * vb).squareRoot()
        }

        /// Both colors are found on both sides, so nothing was recolored.
        func usesSameColors(_ first: RGBAColor, _ second: RGBAColor) -> Bool {
            let step = max(1, max(width, height) / 120)
            var total = 0, counts = [0, 0, 0, 0]
            for py in stride(from: y, to: y + height, by: step) {
                for px in stride(from: x, to: x + width, by: step) {
                    guard let a = color(.reference, px, py), let b = color(.build, px, py) else { continue }
                    total += 1
                    for (index, value) in [(a, first), (a, second), (b, first), (b, second)].enumerated() where ColorMath.deltaE(value.0, value.1) < 6 {
                        counts[index] += 1
                    }
                }
            }
            return total > 0 && counts.allSatisfy { Double($0) / Double(total) > 0.02 }
        }
    }
}
