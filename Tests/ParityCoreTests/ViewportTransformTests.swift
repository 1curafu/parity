import Foundation
import ParityCore
import Testing

@Suite("ViewportTransform")
struct ViewportTransformTests {
    @Test("Round-trip viewport <-> image UV is exact at arbitrary zoom and pan")
    func roundTripCoordinateMapping() {
        let transform = ViewportTransform(
            zoom: 2.5,
            pan: SIMD2<Double>(0.12, -0.08)
        )
        let viewport = SIMD2<Double>(1440, 900)
        let imageAspect = 960.0 / 680.0
        let uv = SIMD2<Double>(0.37, 0.64)

        let vp = transform.imageUVToViewport(
            imageUV: uv,
            viewportSize: viewport,
            imageAspect: imageAspect
        )
        let back = transform.viewportToImageUV(
            viewportUV: vp,
            viewportSize: viewport,
            imageAspect: imageAspect
        )

        #expect(abs(back.x - uv.x) < 1e-9)
        #expect(abs(back.y - uv.y) < 1e-9)
    }

    @Test("Side-by-Side halves map symmetrically to the same image UV")
    func sideBySideSymmetry() {
        let transform = ViewportTransform(zoom: 1.5, pan: SIMD2<Double>(0.05, 0.02))
        let viewport = SIMD2<Double>(1600, 900)
        let imageAspect = 1.0
        let uv = SIMD2<Double>(0.25, 0.75)

        let leftVP = transform.imageUVToViewport(
            imageUV: uv,
            viewportSize: viewport,
            imageAspect: imageAspect,
            sideBySideHalf: 0
        )
        let rightVP = transform.imageUVToViewport(
            imageUV: uv,
            viewportSize: viewport,
            imageAspect: imageAspect,
            sideBySideHalf: 1
        )

        #expect(leftVP.x < 0.5)
        #expect(rightVP.x >= 0.5)

        let backLeft = transform.viewportToImageUV(
            viewportUV: leftVP,
            viewportSize: viewport,
            imageAspect: imageAspect,
            sideBySide: true
        )
        let backRight = transform.viewportToImageUV(
            viewportUV: rightVP,
            viewportSize: viewport,
            imageAspect: imageAspect,
            sideBySide: true
        )

        #expect(abs(backLeft.x - uv.x) < 1e-9)
        #expect(abs(backRight.x - uv.x) < 1e-9)
        #expect(abs(backLeft.y - backRight.y) < 1e-9)
    }

    @Test("Trim insets map unit content UV inside trimmed texture bounds")
    func trimInsetMapping() {
        let trim = TrimInsets(top: 0.1, left: 0.05, bottom: 0.1, right: 0.05)
        let topLeft = trim.mapUV(SIMD2<Double>(0, 0))
        let bottomRight = trim.mapUV(SIMD2<Double>(1, 1))
        #expect(abs(topLeft.x - 0.05) < 1e-9)
        #expect(abs(topLeft.y - 0.10) < 1e-9)
        #expect(abs(bottomRight.x - 0.95) < 1e-9)
        #expect(abs(bottomRight.y - 0.90) < 1e-9)
    }
}

@Suite("Room around the picture")
struct ViewportMarginTests {
    @Test("The fitted picture stays inside the margins and points still map back", arguments: [0.5, 1.8])
    func margins(aspect: Double) {
        var t = ViewportTransform()
        t.margins = ViewportMargins(left: 0.05, top: 0.1, right: 0.1, bottom: 0.15)
        let viewport = SIMD2<Double>(1000, 700)
        let rect = t.fittedImageRect(viewportSize: viewport, imageAspect: aspect)
        #expect(rect.minX >= 0.05 - 1e-9 && rect.maxX <= 0.9 + 1e-9)
        #expect(rect.minY >= 0.1 - 1e-9 && rect.maxY <= 0.85 + 1e-9)
        #expect(abs(rect.width * 1000 / (rect.height * 700) - aspect) < 1e-6)
        t.zoomAround(newZoom: 3, anchorViewportUV: SIMD2(0.4, 0.5), viewportSize: viewport, imageAspect: aspect)
        let uv = SIMD2<Double>(0.3, 0.7)
        let there = t.imageUVToViewport(imageUV: uv, viewportSize: viewport, imageAspect: aspect)
        let back = t.viewportToImageUV(viewportUV: there, viewportSize: viewport, imageAspect: aspect)
        #expect(abs(back.x - uv.x) < 1e-9 && abs(back.y - uv.y) < 1e-9)
    }

    @Test("Margins belong to the window and are not saved")
    func notSaved() throws {
        var t = ViewportTransform(zoom: 2)
        t.margins = ViewportMargins(left: 0.1, top: 0.1, right: 0.1, bottom: 0.1)
        let data = try JSONEncoder().encode(t)
        #expect(!String(decoding: data, as: UTF8.self).contains("margins"))
        #expect(try JSONDecoder().decode(ViewportTransform.self, from: data) == ViewportTransform(zoom: 2))
    }

    @Test("Narrow pictures side by side lean towards the middle and still map back at every zoom")
    func leaningHalves() {
        var t = ViewportTransform()
        t.margins = ViewportMargins(left: 0.05, top: 0.1, right: 0.05, bottom: 0.1)
        let view = SIMD2(1000.0, 600.0)
        let right = t.imageUVToViewport(imageUV: SIMD2(1, 0), viewportSize: view, imageAspect: 0.6, sideBySideHalf: 0)
        let left = t.imageUVToViewport(imageUV: SIMD2(0, 0), viewportSize: view, imageAspect: 0.6, sideBySideHalf: 1)
        #expect(abs(right.x - 0.475) < 1e-9 && abs(left.x - 0.525) < 1e-9)
        // Pictures of different shapes begin at the same height.
        for (aspect, half) in [(0.6, 0), (1.5, 1), (3.0, 1)] {
            #expect(abs(t.imageUVToViewport(imageUV: SIMD2(0, 0), viewportSize: view, imageAspect: aspect, sideBySideHalf: half).y - 0.1) < 1e-9)
        }
        for zoom in [1, 1.4, 3] {
            for half in 0...1 {
                var z = t
                let place = t.imageUVToViewport(imageUV: SIMD2(0.4, 0.5), viewportSize: view, imageAspect: 0.6, sideBySideHalf: half)
                z.zoomAround(newZoom: zoom, anchorViewportUV: place, viewportSize: view, imageAspect: 0.6, sideBySide: true)
                let still = z.viewportToImageUV(viewportUV: place, viewportSize: view, imageAspect: 0.6, sideBySide: true)
                #expect(abs(still.x - 0.4) < 1e-6 && abs(still.y - 0.5) < 1e-6)
            }
        }
    }

    @Test("Wide pictures above each other: every place maps back, and zooming keeps the place under the pointer")
    func stackedHalves() {
        var t = ViewportTransform()
        t.isStacked = true
        t.margins = ViewportMargins(left: 0.05, top: 48.0 / 680, right: 0.05, bottom: 92.0 / 680)
        t.stackGap = 50.0 / 680
        let view = SIMD2(700.0, 680.0)
        func corner(_ v: Double, _ half: Int) -> Double { t.imageUVToViewport(imageUV: SIMD2(0, v), viewportSize: view, imageAspect: 1.6, sideBySideHalf: half).y * 680 }
        #expect(abs(corner(0, 0) - 48) < 1e-6 && abs(corner(1, 1) - 588) < 1e-6)
        #expect(abs(corner(0, 1) - corner(1, 0) - 50) < 1e-6)
        #expect(abs((corner(1, 0) - corner(0, 0)) - (corner(1, 1) - corner(0, 1))) < 1e-6)
        for half in 0...1 {
            let place = t.imageUVToViewport(imageUV: SIMD2(0.3, 0.7), viewportSize: view, imageAspect: 1.6, sideBySideHalf: half)
            #expect(t.half(at: place) == half)
            let back = t.viewportToImageUV(viewportUV: place, viewportSize: view, imageAspect: 1.6, sideBySide: true)
            #expect(abs(back.x - 0.3) < 1e-9 && abs(back.y - 0.7) < 1e-9)
            var zoomed = t
            zoomed.zoomAround(newZoom: 2, anchorViewportUV: place, viewportSize: view, imageAspect: 1.6, sideBySide: true)
            let still = zoomed.viewportToImageUV(viewportUV: place, viewportSize: view, imageAspect: 1.6, sideBySide: true)
            #expect(abs(still.x - 0.3) < 1e-6 && abs(still.y - 0.7) < 1e-6)
        }
    }

    @Test("An area of a whole picture and its place in the comparison are the same place")
    func contentRects() {
        var t = ViewportTransform()
        t.trimA = TrimInsets(top: 0.1, left: 0.05)
        t.trimB = TrimInsets(top: 0.04, bottom: 0.06)
        t.buildOffsetPixels = SIMD2(12, -8)
        t.buildScale = 1.1
        let size = PixelSize(width: 800, height: 1000), raw = NormalizedRect(x: 0.3, y: 0.4, width: 0.2, height: 0.1)
        for slot in [SourceSlot.reference, .build] {
            let area = t.contentRect(ofRaw: raw, slot: slot, referenceSize: size)
            for (corner, expected) in [(SIMD2(area.minX, area.minY), SIMD2(0.3, 0.4)), (SIMD2(area.maxX, area.maxY), SIMD2(0.5, 0.5))] {
                let back = slot == .reference ? t.rawUVForA(contentUV: corner) : t.rawUVForB(contentUV: corner, referenceSize: size)
                #expect(abs(back.x - expected.x) < 1e-9 && abs(back.y - expected.y) < 1e-9)
            }
        }
    }
}
