import ParityCore
import Testing

@Suite("ColorMath")
struct ColorMathTests {
    @Test("Identical colors have zero ΔE")
    func identicalDeltaEIsZero() {
        let color = RGBAColor(r: 56, g: 189, b: 248, a: 255)
        #expect(ColorMath.deltaE(color, color) == 0.0)
        #expect(ColorMath.fastPerceptualDistance(color, color) == 0.0)
    }

    @Test("Black vs White ΔE is near 100 and WCAG contrast is 21:1")
    func blackVsWhite() {
        let dE = ColorMath.deltaE(.black, .white)
        #expect(dE > 99.0 && dE < 101.0)

        let contrast = ColorMath.contrastRatio(.black, .white)
        #expect(abs(contrast - 21.0) < 0.01)
    }

    @Test("Hex formatting is uppercase and exact")
    func hexFormatting() {
        let sky = RGBAColor(r: 0x38, g: 0xBD, b: 0xF8, a: 0x80)
        #expect(sky.hexString == "#38BDF8")
        #expect(sky.hexWithAlpha == "#38BDF880")
    }

    @Test("Subtle gray drift produces smaller ΔE than primary hue swap")
    func perceptualOrdering() {
        let ref = RGBAColor(r: 0x38, g: 0xBD, b: 0xF8)
        let slight = RGBAColor(r: 0x3A, g: 0xBF, b: 0xFA)
        let swapped = RGBAColor(r: 0xF5, g: 0x9E, b: 0x0B)
        #expect(ColorMath.deltaE(ref, slight) < 3.0)
        #expect(ColorMath.deltaE(ref, swapped) > 40.0)
    }
}
