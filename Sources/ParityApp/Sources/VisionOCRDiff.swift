import CoreGraphics
import Foundation
import Vision

/// On-device Apple Silicon Vision OCR text comparator.
/// Runs strictly offline in the background during Auto-Scan to surface genuine copy/truncation
/// regressions (e.g., `"Deploy Now" → "Deploy…"`) while suppressing low-confidence OCR jitter
/// on small or shifted UI crops.
enum VisionOCRDiff {
    nonisolated static func compareText(cropA: CGImage?, cropB: CGImage?) -> String? {
        guard let cropA, let cropB else { return nil }
        guard cropA.width >= 32, cropA.height >= 16, cropB.width >= 32, cropB.height >= 16 else { return nil }

        let resA = recognizeText(in: cropA)
        let resB = recognizeText(in: cropB)

        let textA = resA.text
        let textB = resB.text
        guard !textA.isEmpty || !textB.isEmpty else { return nil }
        guard textA != textB else { return nil }

        // Require genuinely high-confidence OCR reads so tiny shifted glyphs never hallucinate gibberish diffs.
        if !textA.isEmpty && resA.minConfidence < 0.78 { return nil }
        if !textB.isEmpty && resB.minConfidence < 0.78 { return nil }

        // Ignore trivial whitespace / punctuation-only jitter when alphanumeric copy is unchanged.
        let normA = normalizeAlphanumeric(textA)
        let normB = normalizeAlphanumeric(textB)
        guard normA != normB else { return nil }

        // Reject OCR noise containing mostly non-letter symbols or gibberish tokens.
        if !textA.isEmpty && !looksReadable(textA) { return nil }
        if !textB.isEmpty && !looksReadable(textB) { return nil }

        let aDisplay = textA.isEmpty ? "(missing)" : "\"\(truncate(textA, max: 44))\""
        let bDisplay = textB.isEmpty ? "(missing)" : "\"\(truncate(textB, max: 44))\""
        return "\(aDisplay) → \(bDisplay)"
    }

    private nonisolated static func recognizeText(in cgImage: CGImage) -> (text: String, minConfidence: Float) {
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
            return ("", 0)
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
        let alnum = scalars.filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0) }.count
        return Double(alnum) / Double(scalars.count) >= 0.72
    }

    private nonisolated static func truncate(_ s: String, max: Int) -> String {
        guard s.count > max else { return s }
        return String(s.prefix(max - 1)) + "…"
    }
}
