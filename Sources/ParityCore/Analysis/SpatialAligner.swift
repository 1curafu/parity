import Foundation

public struct SpatialAlignmentResult: Equatable, Sendable {
    public let offsetPixels: SIMD2<Double>
    public let scoreBefore: Double
    public let scoreAfter: Double

    public init(offsetPixels: SIMD2<Double>, scoreBefore: Double, scoreAfter: Double) {
        self.offsetPixels = offsetPixels
        self.scoreBefore = scoreBefore
        self.scoreAfter = scoreAfter
    }
}

/// Robust coarse-to-fine 2D pixel shift solver that aligns Build B to Reference A automatically
/// (removing header/scroll/capture offsets down to 1px accuracy while ignoring localized UI bugs).
public enum SpatialAligner {
    public static func estimateOffset(
        reference: PixelBuffer,
        build: PixelBuffer,
        transform: ViewportTransform = .identity,
        maxSearchPixels: Int = 64
    ) -> SpatialAlignmentResult {
        guard !reference.isEmpty, !build.isEmpty else {
            return SpatialAlignmentResult(offsetPixels: .zero, scoreBefore: 0, scoreAfter: 0)
        }

        let contentSize = transform.contentPixelSize(referenceSize: reference.size)
        guard contentSize.width >= 8, contentSize.height >= 8 else {
            return SpatialAlignmentResult(offsetPixels: transform.buildOffsetPixels, scoreBefore: 0, scoreAfter: 0)
        }

        let searchRange = min(maxSearchPixels, max(2, min(contentSize.width, contentSize.height) / 5))
        let startDX = Int(transform.buildOffsetPixels.x.rounded())
        let startDY = Int(transform.buildOffsetPixels.y.rounded())

        let baselineCoarse = evaluateRobustError(
            reference: reference,
            build: build,
            transform: transform,
            offset: SIMD2<Double>(Double(startDX), Double(startDY)),
            sampleGrid: 32
        )

        // Pass 1: Coarse search centered around current starting offset (startDX, startDY)
        var bestDX = startDX
        var bestDY = startDY
        var bestErr = baselineCoarse

        let coarseStep = max(2, searchRange / 12)
        for dy in stride(from: startDY - searchRange, through: startDY + searchRange, by: coarseStep) {
            for dx in stride(from: startDX - searchRange, through: startDX + searchRange, by: coarseStep) {
                let err = evaluateRobustError(
                    reference: reference,
                    build: build,
                    transform: transform,
                    offset: SIMD2<Double>(Double(dx), Double(dy)),
                    sampleGrid: 32
                )
                if err < bestErr {
                    bestErr = err
                    bestDX = dx
                    bestDY = dy
                }
            }
        }

        // Pass 2: Fine 1px refinement around best coarse candidate
        let baselineFine = evaluateRobustError(
            reference: reference,
            build: build,
            transform: transform,
            offset: SIMD2<Double>(Double(startDX), Double(startDY)),
            sampleGrid: 52
        )
        let refineRadius = coarseStep
        var fineDX = bestDX
        var fineDY = bestDY
        var fineErr = evaluateRobustError(
            reference: reference,
            build: build,
            transform: transform,
            offset: SIMD2<Double>(Double(bestDX), Double(bestDY)),
            sampleGrid: 52
        )

        for dy in (bestDY - refineRadius)...(bestDY + refineRadius) {
            for dx in (bestDX - refineRadius)...(bestDX + refineRadius) {
                let err = evaluateRobustError(
                    reference: reference,
                    build: build,
                    transform: transform,
                    offset: SIMD2<Double>(Double(dx), Double(dy)),
                    sampleGrid: 52
                )
                if err < fineErr {
                    fineErr = err
                    fineDX = dx
                    fineDY = dy
                }
            }
        }

        // Stability guard: don't jitter off an already-aligned baseline unless improvement is decisive (>= 3%).
        if fineErr >= baselineFine * 0.97 {
            return SpatialAlignmentResult(
                offsetPixels: SIMD2<Double>(Double(startDX), Double(startDY)),
                scoreBefore: baselineFine,
                scoreAfter: baselineFine
            )
        }

        return SpatialAlignmentResult(
            offsetPixels: SIMD2<Double>(Double(fineDX), Double(fineDY)),
            scoreBefore: baselineFine,
            scoreAfter: fineErr
        )
    }

    /// Truncated L1 (outlier-capped) RGBA error so localized color/content bugs don't pull global layout alignment.
    private static func evaluateRobustError(
        reference: PixelBuffer,
        build: PixelBuffer,
        transform: ViewportTransform,
        offset: SIMD2<Double>,
        sampleGrid: Int
    ) -> Double {
        var candidate = transform
        candidate.buildOffsetPixels = offset
        let contentSize = candidate.contentPixelSize(referenceSize: reference.size)
        guard !contentSize.isEmpty else { return 0.14 }
        let invW = 1.0 / Double(contentSize.width)
        let invH = 1.0 / Double(contentSize.height)

        let marginX = min(0.22, max(0.08, abs(offset.x) * invW + 0.04))
        let marginY = min(0.22, max(0.08, abs(offset.y) * invH + 0.04))
        let spanX = max(0.2, 1.0 - marginX * 2.0)
        let spanY = max(0.2, 1.0 - marginY * 2.0)
        let outlierCap = 0.14
        var sum = 0.0
        var count = 0

        for iy in 0..<sampleGrid {
            let v = marginY + (Double(iy) + 0.5) / Double(sampleGrid) * spanY
            for ix in 0..<sampleGrid {
                let u = marginX + (Double(ix) + 0.5) / Double(sampleGrid) * spanX
                let contentUV = SIMD2<Double>(u, v)
                let uvA = candidate.rawUVForA(contentUV: contentUV)
                let uvB = candidate.rawUVForBPrecomputed(contentUV: contentUV, invContentW: invW, invContentH: invH)
                guard uvB.x >= 0, uvB.y >= 0 else { continue }

                let cA = reference.sampleNormalized(u: uvA.x, v: uvA.y)
                let cB = build.sampleNormalized(u: uvB.x, v: uvB.y)
                let dr = abs(Double(Int(cA.r) - Int(cB.r)))
                let dg = abs(Double(Int(cA.g) - Int(cB.g)))
                let db = abs(Double(Int(cA.b) - Int(cB.b)))
                let da = abs(Double(Int(cA.a) - Int(cB.a)))
                let diff = (dr + dg + db + da) / (4.0 * 255.0)
                sum += min(diff, outlierCap)
                count += 1
            }
        }
        return count > 0 ? (sum / Double(count)) : outlierCap
    }
}
