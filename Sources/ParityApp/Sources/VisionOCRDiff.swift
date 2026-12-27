import CoreGraphics
import Foundation
import Vision

/// On-device Apple Silicon Vision OCR text comparator.
/// Runs offline after each scan, to name areas by their wording and to find changed text.
enum VisionOCRDiff {
    /// The wording on each side of an area. Both are empty when either side cannot be read with
    /// confidence, so that a misread letter never becomes a "changed text".
    /// Nothing when the system could not read at all just now, which is not the same as "no words".
    nonisolated static func readPair(cropA: CGImage?, cropB: CGImage?) -> (String, String)? {
        guard let cropA, let cropB,
              cropA.width >= 24, cropA.height >= 12, cropB.width >= 24, cropB.height >= 12 else { return ("", "") }
        guard let a = recognizeText(in: cropA), let b = recognizeText(in: cropB) else { return nil }
        let isClearA = !a.text.isEmpty && a.minConfidence >= 0.78 && looksReadable(a.text)
        let isClearB = !b.text.isEmpty && b.minConfidence >= 0.78 && looksReadable(b.text)
        // The same words read twice with small slips are the same words.
        if isClearA, isClearB {
            return isSameWording(a.text, b.text) ? (b.text, b.text) : (a.text, b.text)
        }
        if isClearA { return b.text.isEmpty ? (a.text, "") : (a.text, a.text) }
        if isClearB { return a.text.isEmpty ? ("", b.text) : (b.text, b.text) }
        return ("", "")
    }

    /// After a restart of the Mac the first reading takes up to a minute, because the system prepares its
    /// model. Done once at launch, it is over before the first pictures arrive.
    nonisolated static func warmUp() {
        let context = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        if let blank = context?.makeImage() { _ = recognizeText(in: blank) }
    }

    private nonisolated static func isSameWording(_ a: String, _ b: String) -> Bool {
        // Characters that recognition mixes up in small text.
        func fold(_ s: String) -> String {
            normalizeAlphanumeric(s).map { "il1|".contains($0) ? "1" : ("o0".contains($0) ? "0" : String($0)) }.joined()
        }
        return fold(a) == fold(b)
    }

    private nonisolated static func recognizeText(in cgImage: CGImage) -> (text: String, minConfidence: Float)? {
        let prepared = prepareForOCR(cgImage)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: prepared, options: [:])
        do {
            try handler.perform([request])
            let observations = request.results ?? []
            var kept: [String] = []
            var minConf: Float = 1.0
            for obs in observations {
                guard let top = obs.topCandidates(1).first, top.confidence >= 0.72 else { continue }
                kept.append(top.string)
                minConf = min(minConf, top.confidence)
            }
            let joined = kept
                .joined(separator: " ")
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (joined, kept.isEmpty ? 0 : minConf)
        } catch {
            return nil
        }
    }

    /// Upscale small UI button/badge crops 2× with an edge-clamped margin so Vision sees crisp glyph strokes.
    private nonisolated static func prepareForOCR(_ image: CGImage) -> CGImage {
        let scale: Int = (image.height < 180 || image.width < 520) ? 2 : 1
        let pad = 16
        let outW = image.width * scale + pad * 2
        let outH = image.height * scale + pad * 2
        guard outW <= 2400, outH <= 2400,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: outW,
                  height: outH,
                  bitsPerComponent: 8,
                  bytesPerRow: outW * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return image
        }
        ctx.interpolationQuality = .high
        // Fill margin with stretched crop background so high-contrast dark/light buttons don't create false borders.
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.draw(image, in: CGRect(x: pad, y: pad, width: image.width * scale, height: image.height * scale))
        return ctx.makeImage() ?? image
    }

    private nonisolated static func normalizeAlphanumeric(_ s: String) -> String {
        let allowed = s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(allowed))
    }

    private nonisolated static func looksReadable(_ s: String) -> Bool {
        let scalars = Array(s.unicodeScalars)
        guard !scalars.isEmpty else { return false }
        // Accented letters inside a number are zeros and ones that were misread.
        let isMisreadNumber = s.split(separator: " ").contains { word in
            word.contains(where: \.isNumber) && word.contains { $0.isLetter && !$0.isASCII }
        }
        if isMisreadNumber { return false }
        let alnum = scalars.filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0) }.count
        return Double(alnum) / Double(scalars.count) >= 0.72
    }
}
