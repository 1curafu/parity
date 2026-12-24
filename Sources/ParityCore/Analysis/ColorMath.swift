import Foundation

public struct RGBAColor: Equatable, Hashable, Codable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8
    public var a: UInt8

    public static let clear = RGBAColor(r: 0, g: 0, b: 0, a: 0)
    public static let black = RGBAColor(r: 0, g: 0, b: 0, a: 255)
    public static let white = RGBAColor(r: 255, g: 255, b: 255, a: 255)

    public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    public var hexWithAlpha: String {
        String(format: "#%02X%02X%02X%02X", r, g, b, a)
    }

    public var displayHex: String {
        a < 255 ? hexWithAlpha : hexString
    }

    public var normalized: SIMD4<Double> {
        SIMD4<Double>(
            Double(r) / 255.0,
            Double(g) / 255.0,
            Double(b) / 255.0,
            Double(a) / 255.0
        )
    }
}

public struct LabColor: Equatable, Sendable {
    public var l: Double
    public var a: Double
    public var b: Double

    public init(l: Double, a: Double, b: Double) {
        self.l = l
        self.a = a
        self.b = b
    }
}

/// Exact perceptual color utilities (CIE76 L*a*b* D65, CIEDE2000, WCAG 2.1 & APCA W3 contrast),
/// using precomputed LUTs so full-frame CPU analysis stays fast
/// and matches Parity's Metal GPU shader formula identically.
public enum ColorMath {
    private static let srgbLinearLUT: [Double] = (0...255).map { i in
        let c = Double(i) / 255.0
        return c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
    }

    private static let apcaPow24LUT: [Double] = (0...255).map { i in
        pow(Double(i) / 255.0, 2.4)
    }

    @inline(__always)
    public static func srgbToLinear(_ c: Double) -> Double {
        if c <= 0.04045 {
            return c / 12.92
        }
        return pow((c + 0.055) / 1.055, 2.4)
    }

    @inline(__always)
    public static func srgbByteToLinear(_ byte: UInt8) -> Double {
        srgbLinearLUT[Int(byte)]
    }

    /// Converts an sRGB color into CIE L*a*b* (D65 illuminant).
    @inline(__always)
    public static func toLab(_ color: RGBAColor) -> LabColor {
        let r = srgbLinearLUT[Int(color.r)]
        let g = srgbLinearLUT[Int(color.g)]
        let b = srgbLinearLUT[Int(color.b)]

        let x = (r * 0.4124564 + g * 0.3575761 + b * 0.1804375) / 0.95047
        let y = (r * 0.2126729 + g * 0.7151522 + b * 0.0721750) / 1.00000
        let z = (r * 0.0193339 + g * 0.1191920 + b * 0.9503041) / 1.08883

        let fx = labTransfer(x)
        let fy = labTransfer(y)
        let fz = labTransfer(z)

        return LabColor(
            l: 116.0 * fy - 16.0,
            a: 500.0 * (fx - fy),
            b: 200.0 * (fy - fz)
        )
    }

    /// Exact CIE76 L*a*b* perceptual color difference (~2.3 = just noticeable difference, ~100 = black vs white).
    /// Alpha-safe: two fully transparent pixels return 0.0, and chromatic difference scales with visible alpha
    /// identically to Parity's Metal GPU shader so semi-transparent drop shadows never spike falsely.
    @inline(__always)
    public static func deltaE(_ lhs: RGBAColor, _ rhs: RGBAColor) -> Double {
        if lhs == rhs { return 0.0 }
        if lhs.a == 0 && rhs.a == 0 { return 0.0 }
        let lab1 = toLab(lhs)
        let lab2 = toLab(rhs)
        let alphaWeight = Double(max(lhs.a, rhs.a)) / 255.0
        let dl = (lab1.l - lab2.l) * alphaWeight
        let da = (lab1.a - lab2.a) * alphaWeight
        let db = (lab1.b - lab2.b) * alphaWeight
        let alphaDiff = (Double(Int(lhs.a) - Int(rhs.a)) / 255.0) * 100.0
        return sqrt(dl * dl + da * da + db * db + alphaDiff * alphaDiff)
    }

    /// Standard CIEDE2000 (ΔE00) perceptual color difference — fixes CIE76's blue/purple oversensitivity
    /// and neutral-gray undersensitivity for enterprise visual regression gates.
    public static func deltaE2000(_ lhs: RGBAColor, _ rhs: RGBAColor) -> Double {
        if lhs == rhs { return 0.0 }
        if lhs.a == 0 && rhs.a == 0 { return 0.0 }
        let lab1 = toLab(lhs)
        let lab2 = toLab(rhs)

        let c1 = hypot(lab1.a, lab1.b)
        let c2 = hypot(lab2.a, lab2.b)
        let cBar = 0.5 * (c1 + c2)
        let cBar7 = pow(cBar, 7.0)
        let g = 0.5 * (1.0 - sqrt(cBar7 / (cBar7 + 6103515625.0))) // 25^7

        let a1p = (1.0 + g) * lab1.a
        let a2p = (1.0 + g) * lab2.a
        let c1p = hypot(a1p, lab1.b)
        let c2p = hypot(a2p, lab2.b)

        func hueAngle(_ b: Double, _ ap: Double) -> Double {
            if abs(b) < 1e-12 && abs(ap) < 1e-12 { return 0.0 }
            var deg = atan2(b, ap) * 180.0 / .pi
            if deg < 0 { deg += 360.0 }
            return deg
        }

        let h1p = hueAngle(lab1.b, a1p)
        let h2p = hueAngle(lab2.b, a2p)

        let dLp = lab2.l - lab1.l
        let dCp = c2p - c1p

        var dhp: Double = 0.0
        if c1p * c2p > 1e-12 {
            let diff = h2p - h1p
            if abs(diff) <= 180.0 {
                dhp = diff
            } else if diff > 180.0 {
                dhp = diff - 360.0
            } else {
                dhp = diff + 360.0
            }
        }
        let dHp = 2.0 * sqrt(c1p * c2p) * sin((dhp * 0.5) * .pi / 180.0)

        let lBarP = 0.5 * (lab1.l + lab2.l)
        let cBarP = 0.5 * (c1p + c2p)

        var hBarP: Double
        if c1p * c2p <= 1e-12 {
            hBarP = h1p + h2p
        } else if abs(h1p - h2p) <= 180.0 {
            hBarP = 0.5 * (h1p + h2p)
        } else if (h1p + h2p) < 360.0 {
            hBarP = 0.5 * (h1p + h2p + 360.0)
        } else {
            hBarP = 0.5 * (h1p + h2p - 360.0)
        }

        let t = 1.0
            - 0.17 * cos((hBarP - 30.0) * .pi / 180.0)
            + 0.24 * cos((2.0 * hBarP) * .pi / 180.0)
            + 0.32 * cos((3.0 * hBarP + 6.0) * .pi / 180.0)
            - 0.20 * cos((4.0 * hBarP - 63.0) * .pi / 180.0)

        let dTheta = 30.0 * exp(-pow((hBarP - 275.0) / 25.0, 2.0))
        let cBarP7 = pow(cBarP, 7.0)
        let rC = 2.0 * sqrt(cBarP7 / (cBarP7 + 6103515625.0))
        let lTerm = pow(lBarP - 50.0, 2.0)
        let sL = 1.0 + (0.015 * lTerm) / sqrt(20.0 + lTerm)
        let sC = 1.0 + 0.045 * cBarP
        let sH = 1.0 + 0.015 * cBarP * t
        let rT = -sin((2.0 * dTheta) * .pi / 180.0) * rC

        let termL = dLp / sL
        let termC = dCp / sC
        let termH = dHp / sH
        let colorDE = sqrt(max(0.0, termL * termL + termC * termC + termH * termH + rT * termC * termH))
        let alphaWeight = Double(max(lhs.a, rhs.a)) / 255.0
        let alphaDiff = (Double(Int(lhs.a) - Int(rhs.a)) / 255.0) * 100.0
        return hypot(colorDE * alphaWeight, alphaDiff)
    }

    @inline(__always)
    public static func fastPerceptualDistance(_ lhs: RGBAColor, _ rhs: RGBAColor) -> Double {
        deltaE(lhs, rhs)
    }

    public static func relativeLuminance(_ color: RGBAColor) -> Double {
        let r = srgbLinearLUT[Int(color.r)]
        let g = srgbLinearLUT[Int(color.g)]
        let b = srgbLinearLUT[Int(color.b)]
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    public static func contrastRatio(_ a: RGBAColor, _ b: RGBAColor) -> Double {
        let l1 = relativeLuminance(a)
        let l2 = relativeLuminance(b)
        let bright = max(l1, l2)
        let dark = min(l1, l2)
        return (bright + 0.05) / (dark + 0.05)
    }

    public static func wcagRating(for ratio: Double) -> String {
        if ratio >= 7.0 { return "AAA" }
        if ratio >= 4.5 { return "AA" }
        if ratio >= 3.0 { return "AA Large" }
        return "FAIL"
    }

    /// Official APCA W3 (0.0.98G-4g) polarity-aware perceptual lightness contrast (`Lc` in `-108...+106`).
    /// Positive `Lc` = dark text on light background; negative `Lc` = light text on dark background.
    public static func apcaContrast(text: RGBAColor, background: RGBAColor) -> Double {
        let fg = compositeOver(text, background: background)
        let yTxtRaw = 0.2126729 * apcaPow24LUT[Int(fg.r)]
            + 0.7151522 * apcaPow24LUT[Int(fg.g)]
            + 0.0721750 * apcaPow24LUT[Int(fg.b)]
        let yBgRaw = 0.2126729 * apcaPow24LUT[Int(background.r)]
            + 0.7151522 * apcaPow24LUT[Int(background.g)]
            + 0.0721750 * apcaPow24LUT[Int(background.b)]

        let yTxt = yTxtRaw > 0.022 ? yTxtRaw : (yTxtRaw + pow(0.022 - yTxtRaw, 1.414))
        let yBg = yBgRaw > 0.022 ? yBgRaw : (yBgRaw + pow(0.022 - yBgRaw, 1.414))

        if abs(yBg - yTxt) < 0.0005 { return 0.0 }

        if yBg > yTxt {
            let sapc = (pow(yBg, 0.56) - pow(yTxt, 0.57)) * 1.14
            return sapc < 0.1 ? 0.0 : (sapc - 0.027) * 100.0
        } else {
            let sapc = (pow(yBg, 0.65) - pow(yTxt, 0.62)) * 1.14
            return sapc > -0.1 ? 0.0 : (sapc + 0.027) * 100.0
        }
    }

    /// APCA readability tier based on `|Lc|`: Body (`>=75`), UI (`>=60`), Large (`>=45`), Low (`<45`).
    public static func apcaRating(for lc: Double) -> String {
        let mag = abs(lc)
        if mag >= 75.0 { return "Body" }
        if mag >= 60.0 { return "UI" }
        if mag >= 45.0 { return "Large" }
        return "Low"
    }

    /// Composites a straight RGBA foreground over an opaque RGB background.
    @inline(__always)
    public static func compositeOver(_ fg: RGBAColor, background bg: RGBAColor) -> RGBAColor {
        if fg.a == 255 { return fg }
        if fg.a == 0 { return bg }
        let alpha = Double(fg.a) / 255.0
        let inv = 1.0 - alpha
        return RGBAColor(
            r: UInt8(min(255, max(0, Int((Double(fg.r) * alpha + Double(bg.r) * inv).rounded())))),
            g: UInt8(min(255, max(0, Int((Double(fg.g) * alpha + Double(bg.g) * inv).rounded())))),
            b: UInt8(min(255, max(0, Int((Double(fg.b) * alpha + Double(bg.b) * inv).rounded())))),
            a: 255
        )
    }

    @inline(__always)
    private static func labTransfer(_ t: Double) -> Double {
        let threshold = 0.008856451679035631 // (6/29)^3
        if t > threshold {
            return cbrt(t)
        }
        return t * 7.787037037037037 + 0.13793103448275862 // t / (3*(6/29)^2) + 4/29
    }
}
