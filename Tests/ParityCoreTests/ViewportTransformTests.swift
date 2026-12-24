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
