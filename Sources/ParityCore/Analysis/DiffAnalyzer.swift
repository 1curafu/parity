import Foundation

public struct GlobalDiffSummary: Equatable, Codable, Sendable {
    public var matchPercentage: Double
    public var diffPercentage: Double
    public var changedPixels: Int
    public var totalPixels: Int
    public var ignoredPixels: Int
    public var strideStep: Int
    public var meanDeltaE: Double
    public var maxDeltaE: Double
    public var psnr: Double
    public var ssim: Double
    public var diffBoundingBox: NormalizedRect?
    public var sizeMismatch: Bool
    public var sizeA: PixelSize
    public var sizeB: PixelSize

    public static let empty = GlobalDiffSummary(
        matchPercentage: 100.0,
        diffPercentage: 0.0,
        changedPixels: 0,
        totalPixels: 0,
        ignoredPixels: 0,
        strideStep: 1,
        meanDeltaE: 0.0,
        maxDeltaE: 0.0,
        psnr: 99.9,
        ssim: 1.0,
        diffBoundingBox: nil,
        sizeMismatch: false,
        sizeA: .zero,
        sizeB: .zero
    )

    public init(
        matchPercentage: Double,
        diffPercentage: Double,
        changedPixels: Int,
        totalPixels: Int,
        ignoredPixels: Int = 0,
        strideStep: Int = 1,
        meanDeltaE: Double,
        maxDeltaE: Double,
        psnr: Double,
        ssim: Double = 1.0,
        diffBoundingBox: NormalizedRect?,
        sizeMismatch: Bool,
        sizeA: PixelSize,
        sizeB: PixelSize
    ) {
        self.matchPercentage = finiteClamp(matchPercentage, 0, 100)
        self.diffPercentage = finiteClamp(diffPercentage, 0, 100)
        self.changedPixels = max(0, changedPixels)
        self.totalPixels = max(0, totalPixels)
        self.ignoredPixels = max(0, ignoredPixels)
        self.strideStep = max(1, strideStep)
        self.meanDeltaE = meanDeltaE.isFinite ? max(0, meanDeltaE) : 0
        self.maxDeltaE = maxDeltaE.isFinite ? max(0, maxDeltaE) : 0
        self.psnr = psnr.isFinite ? finiteClamp(psnr, 0, 99.9) : 99.9
        self.ssim = ssim.isFinite ? finiteClamp(ssim, 0, 1.0) : 1.0
        self.diffBoundingBox = diffBoundingBox
        self.sizeMismatch = sizeMismatch
        self.sizeA = sizeA
        self.sizeB = sizeB
    }
}

private final class ConcurrentSliceBox<T>: @unchecked Sendable {
    var storage: [T]
    init(repeating value: T, count: Int) {
        self.storage = Array(repeating: value, count: count)
    }
}

public enum DiffAnalyzer {
    @inline(__always)
    static func exceedsThreshold(_ deltaE: Double, threshold: Double) -> Bool {
        let safeThreshold = threshold.isFinite ? max(0.0, threshold) : 2.5
        if safeThreshold <= 0.0 {
            return deltaE > 1e-6
        }
        return deltaE >= safeThreshold
    }

    @inline(__always)
    static func isIgnored(u: Double, v: Double, regions: [IgnoreRegion]) -> Bool {
        for region in regions {
            if region.rect.contains(u: u, v: v) { return true }
        }
        return false
    }

    @inline(__always)
    private static func luma(_ c: RGBAColor) -> Double {
        let alpha = Double(c.a) / 255.0
        return (0.299 * Double(c.r) + 0.587 * Double(c.g) + 0.114 * Double(c.b)) * alpha
    }

    /// Lightweight antialiasing detector (inspired by Vysniauskas / Pixelmatch):
    /// identifies 1px subpixel-smoothed text/edge pixels where a strong contrast edge exists
    /// alongside >= 2 flat-neighbor runs in both A and B.
    @inline(__always)
    static func isAntialiasedPixel(
        reference: PixelBuffer,
        build: PixelBuffer,
        u: Double,
        v: Double,
        stepU: Double,
        stepV: Double,
        transform: ViewportTransform,
        invContentW: Double,
        invContentH: Double
    ) -> Bool {
        let cA = sampleA(reference, u: u, v: v, transform: transform)
        let lA = luma(cA)
        var minDelta = 0.0
        var maxDelta = 0.0
        var zeroes = 0

        for dy in -1...1 {
            for dx in -1...1 where !(dx == 0 && dy == 0) {
                let nu = u + Double(dx) * stepU
                let nv = v + Double(dy) * stepV
                guard nu >= 0, nu <= 1, nv >= 0, nv <= 1 else { continue }
                let nA = sampleA(reference, u: nu, v: nv, transform: transform)
                let delta = luma(nA) - lA
                if abs(delta) < 1.5 {
                    zeroes += 1
                    if zeroes > 2 { return false }
                } else {
                    if delta < minDelta { minDelta = delta }
                    if delta > maxDelta { maxDelta = delta }
                }
            }
        }
        guard minDelta < -8.0 && maxDelta > 8.0 else { return false }

        // Confirm B also exhibits a local edge gradient rather than a solid color swap.
        let cB = sampleB(build, u: u, v: v, transform: transform, invContentW: invContentW, invContentH: invContentH)
        let lB = luma(cB)
        var bMin = 0.0
        var bMax = 0.0
        for dy in -1...1 {
            for dx in -1...1 where !(dx == 0 && dy == 0) {
                let nu = u + Double(dx) * stepU
                let nv = v + Double(dy) * stepV
                guard nu >= 0, nu <= 1, nv >= 0, nv <= 1 else { continue }
                let nB = sampleB(build, u: nu, v: nv, transform: transform, invContentW: invContentW, invContentH: invContentH)
                let d = luma(nB) - lB
                if d < bMin { bMin = d }
                if d > bMax { bMax = d }
            }
        }
        return bMin < -6.0 && bMax > 6.0
    }

    @inline(__always)
    private static func sampleA(_ buf: PixelBuffer, u: Double, v: Double, transform: ViewportTransform) -> RGBAColor {
        let uvA = transform.rawUVForA(contentUV: SIMD2<Double>(u, v))
        return buf.sampleNormalized(u: uvA.x, v: uvA.y)
    }

    @inline(__always)
    private static func sampleB(
        _ buf: PixelBuffer,
        u: Double,
        v: Double,
        transform: ViewportTransform,
        invContentW: Double,
        invContentH: Double
    ) -> RGBAColor {
        let uvB = transform.rawUVForBPrecomputed(
            contentUV: SIMD2<Double>(u, v),
            invContentW: invContentW,
            invContentH: invContentH
        )
        return buf.sampleNormalized(u: uvB.x, v: uvB.y)
    }

    /// Computes multi-threaded perceptual diff metrics (CIE76/CIEDE2000 ΔE, PSNR, SSIM)
    /// between Reference A and Build B, honoring Ignore Regions, alignment offsets, trims,
    /// and optional antialiasing tolerance.
    public static func analyze(
        reference: PixelBuffer,
        build: PixelBuffer,
        thresholdDeltaE: Double = 2.5,
        transform: ViewportTransform = .identity,
        maxSampleDimension: Int = 1280,
        ignoreRegions: [IgnoreRegion] = [],
        ignoreAntialiasing: Bool = false,
        exact: Bool = false,
        useCIEDE2000: Bool = false
    ) -> GlobalDiffSummary {
        guard !reference.isEmpty, !build.isEmpty else { return .empty }

        let contentSize = transform.contentPixelSize(referenceSize: reference.size)
        guard !contentSize.isEmpty else { return .empty }

        let maxDim = max(contentSize.width, contentSize.height)
        let strideStep: Int
        if exact || maxDim <= maxSampleDimension {
            strideStep = 1
        } else {
            strideStep = max(1, maxDim / max(64, maxSampleDimension))
        }

        let invW = 1.0 / Double(contentSize.width)
        let invH = 1.0 / Double(contentSize.height)
        let hasSpatialOffset = (transform.buildOffsetPixels != .zero || abs(transform.buildScale - 1.0) > 1e-6)
        let hasIgnores = !ignoreRegions.isEmpty

        let yRows = Array(stride(from: 0, to: contentSize.height, by: strideStep))
        let rowCount = yRows.count
        guard rowCount > 0 else { return .empty }

        let tileCols = 8
        let tileRows = 8
        let tileCount = tileCols * tileRows

        struct TileAccum {
            var n = 0
            var sumLA = 0.0, sumLB = 0.0
            var sumLA2 = 0.0, sumLB2 = 0.0
            var sumLALB = 0.0
            var sumAA = 0.0, sumAB = 0.0
            var sumAA2 = 0.0, sumAB2 = 0.0
            var sumAAAB = 0.0
        }

        struct ChunkAccum {
            var total = 0
            var changed = 0
            var ignored = 0
            var sumDelta = 0.0
            var maxDelta = 0.0
            var mseSum = 0.0
            var alphaDiffDetected = false
            var tiles = [TileAccum](repeating: TileAccum(), count: 64)
            var minU = 1.0
            var minV = 1.0
            var maxU = 0.0
            var maxV = 0.0
        }

        let chunkCount = rowCount >= 64 ? min(8, ProcessInfo.processInfo.activeProcessorCount) : 1
        let chunkBox = ConcurrentSliceBox(repeating: ChunkAccum(), count: chunkCount)
        let rowsPerChunk = (rowCount + chunkCount - 1) / chunkCount

        let runChunk: @Sendable (Int) -> Void = { chunkIdx in
            let rStart = chunkIdx * rowsPerChunk
            let rEnd = min(rowCount, rStart + rowsPerChunk)
            guard rStart < rEnd else { return }
            var acc = ChunkAccum()

            for ri in rStart..<rEnd {
                let y = yRows[ri]
                let v = (Double(y) + 0.5) * invH
                let ty = min(tileRows - 1, Int(v * Double(tileRows)))
                for x in stride(from: 0, to: contentSize.width, by: strideStep) {
                    let u = (Double(x) + 0.5) * invW
                    if hasIgnores && isIgnored(u: u, v: v, regions: ignoreRegions) {
                        acc.ignored += 1
                        continue
                    }

                    let contentUV = SIMD2<Double>(u, v)
                    let uvA = transform.rawUVForA(contentUV: contentUV)
                    let uvB = transform.rawUVForBPrecomputed(
                        contentUV: contentUV,
                        invContentW: invW,
                        invContentH: invH
                    )

                    // Exclude uncovered border strips induced solely by spatial offset/scale alignment.
                    if hasSpatialOffset && (uvB.x < 0 || uvB.y < 0) {
                        continue
                    }

                    let cA = reference.sampleNormalized(u: uvA.x, v: uvA.y)
                    let cB = build.sampleNormalized(u: uvB.x, v: uvB.y)

                    let dE = useCIEDE2000 ? ColorMath.deltaE2000(cA, cB) : ColorMath.deltaE(cA, cB)
                    acc.total += 1
                    acc.sumDelta += dE
                    if dE > acc.maxDelta { acc.maxDelta = dE }

                    let dr = Double(Int(cA.r) - Int(cB.r))
                    let dg = Double(Int(cA.g) - Int(cB.g))
                    let db = Double(Int(cA.b) - Int(cB.b))
                    let da = Double(Int(cA.a) - Int(cB.a))
                    acc.mseSum += (dr * dr + dg * dg + db * db + da * da) * 0.25

                    let tx = min(tileCols - 1, Int(u * Double(tileCols)))
                    let tIdx = ty * tileCols + tx
                    let la = luma(cA)
                    let lb = luma(cB)
                    let aa = Double(cA.a)
                    let ab = Double(cB.a)
                    if cA.a != cB.a { acc.alphaDiffDetected = true }
                    acc.tiles[tIdx].n += 1
                    acc.tiles[tIdx].sumLA += la
                    acc.tiles[tIdx].sumLB += lb
                    acc.tiles[tIdx].sumLA2 += la * la
                    acc.tiles[tIdx].sumLB2 += lb * lb
                    acc.tiles[tIdx].sumLALB += la * lb
                    acc.tiles[tIdx].sumAA += aa
                    acc.tiles[tIdx].sumAB += ab
                    acc.tiles[tIdx].sumAA2 += aa * aa
                    acc.tiles[tIdx].sumAB2 += ab * ab
                    acc.tiles[tIdx].sumAAAB += aa * ab

                    if exceedsThreshold(dE, threshold: thresholdDeltaE) {
                        if ignoreAntialiasing && isAntialiasedPixel(
                            reference: reference,
                            build: build,
                            u: u,
                            v: v,
                            stepU: invW,
                            stepV: invH,
                            transform: transform,
                            invContentW: invW,
                            invContentH: invH
                        ) {
                            continue
                        }
                        acc.changed += 1
                        if u < acc.minU { acc.minU = u }
                        if v < acc.minV { acc.minV = v }
                        if u > acc.maxU { acc.maxU = u }
                        if v > acc.maxV { acc.maxV = v }
                    }
                }
            }
            chunkBox.storage[chunkIdx] = acc
        }

        if chunkCount > 1 {
            DispatchQueue.concurrentPerform(iterations: chunkCount, execute: runChunk)
        } else {
            runChunk(0)
        }

        var merged = ChunkAccum()
        for c in chunkBox.storage {
            merged.total += c.total
            merged.changed += c.changed
            merged.ignored += c.ignored
            merged.sumDelta += c.sumDelta
            if c.maxDelta > merged.maxDelta { merged.maxDelta = c.maxDelta }
            merged.mseSum += c.mseSum
            if c.alphaDiffDetected { merged.alphaDiffDetected = true }
            for t in 0..<tileCount {
                merged.tiles[t].n += c.tiles[t].n
                merged.tiles[t].sumLA += c.tiles[t].sumLA
                merged.tiles[t].sumLB += c.tiles[t].sumLB
                merged.tiles[t].sumLA2 += c.tiles[t].sumLA2
                merged.tiles[t].sumLB2 += c.tiles[t].sumLB2
                merged.tiles[t].sumLALB += c.tiles[t].sumLALB
                merged.tiles[t].sumAA += c.tiles[t].sumAA
                merged.tiles[t].sumAB += c.tiles[t].sumAB
                merged.tiles[t].sumAA2 += c.tiles[t].sumAA2
                merged.tiles[t].sumAB2 += c.tiles[t].sumAB2
                merged.tiles[t].sumAAAB += c.tiles[t].sumAAAB
            }
            if c.changed > 0 {
                if c.minU < merged.minU { merged.minU = c.minU }
                if c.minV < merged.minV { merged.minV = c.minV }
                if c.maxU > merged.maxU { merged.maxU = c.maxU }
                if c.maxV > merged.maxV { merged.maxV = c.maxV }
            }
        }

        guard merged.total > 0 else {
            return GlobalDiffSummary(
                matchPercentage: 100.0,
                diffPercentage: 0.0,
                changedPixels: 0,
                totalPixels: 0,
                ignoredPixels: merged.ignored,
                strideStep: strideStep,
                meanDeltaE: 0.0,
                maxDeltaE: 0.0,
                psnr: 99.9,
                ssim: 1.0,
                diffBoundingBox: nil,
                sizeMismatch: reference.size != build.size,
                sizeA: reference.size,
                sizeB: build.size
            )
        }
        let n = Double(merged.total)
        let diffRatio = Double(merged.changed) / n
        let matchPct = finiteClamp((1.0 - diffRatio) * 100.0, 0.0, 100.0)
        let diffPct = finiteClamp(diffRatio * 100.0, 0.0, 100.0)
        let mse = merged.mseSum / n
        let psnr = mse <= 1e-9 ? 99.9 : min(99.9, 10.0 * log10((255.0 * 255.0) / mse))

        // Alpha-aware tiled 8×8 Mean Structural Similarity (MSSIM) so localized defects
        // and alpha-only opacity changes register accurately.
        let c1 = (0.01 * 255.0) * (0.01 * 255.0)
        let c2 = (0.03 * 255.0) * (0.03 * 255.0)
        var ssimWeightedSum = 0.0
        var ssimWeightTotal = 0.0
        for tile in merged.tiles where tile.n > 0 {
            let tn = Double(tile.n)
            let muA = tile.sumLA / tn
            let muB = tile.sumLB / tn
            let varA = max(0.0, tile.sumLA2 / tn - muA * muA)
            let varB = max(0.0, tile.sumLB2 / tn - muB * muB)
            let covAB = tile.sumLALB / tn - muA * muB
            let numL = (2.0 * muA * muB + c1) * (2.0 * covAB + c2)
            let denL = (muA * muA + muB * muB + c1) * (varA + varB + c2)
            let tileLumaSSIM = denL > 1e-9 ? finiteClamp(numL / denL, 0.0, 1.0) : 1.0

            let tileScore: Double
            if merged.alphaDiffDetected {
                let muAA = tile.sumAA / tn
                let muAB = tile.sumAB / tn
                let varAA = max(0.0, tile.sumAA2 / tn - muAA * muAA)
                let varAB = max(0.0, tile.sumAB2 / tn - muAB * muAB)
                let covA = tile.sumAAAB / tn - muAA * muAB
                let numA = (2.0 * muAA * muAB + c1) * (2.0 * covA + c2)
                let denA = (muAA * muAA + muAB * muAB + c1) * (varAA + varAB + c2)
                let tileAlphaSSIM = denA > 1e-9 ? finiteClamp(numA / denA, 0.0, 1.0) : 1.0
                tileScore = 0.55 * tileLumaSSIM + 0.45 * tileAlphaSSIM
            } else {
                tileScore = tileLumaSSIM
            }
            ssimWeightedSum += tileScore * tn
            ssimWeightTotal += tn
        }
        let ssim = ssimWeightTotal > 0 ? finiteClamp(ssimWeightedSum / ssimWeightTotal, 0.0, 1.0) : 1.0

        let bbox: NormalizedRect? = merged.changed > 0
            ? NormalizedRect(
                x: merged.minU,
                y: merged.minV,
                width: max(0.002, merged.maxU - merged.minU),
                height: max(0.002, merged.maxV - merged.minV)
            ).clampedToUnit()
            : nil

        return GlobalDiffSummary(
            matchPercentage: matchPct,
            diffPercentage: diffPct,
            changedPixels: merged.changed,
            totalPixels: merged.total,
            ignoredPixels: merged.ignored,
            strideStep: strideStep,
            meanDeltaE: merged.sumDelta / n,
            maxDeltaE: merged.maxDelta,
            psnr: psnr,
            ssim: ssim,
            diffBoundingBox: bbox,
            sizeMismatch: reference.size != build.size,
            sizeA: reference.size,
            sizeB: build.size
        )
    }

    /// Computes high-precision pixel metrics for a specific annotated region,
    /// including post-warp shift vs color disentanglement, WCAG foreground/background contrast,
    /// rectangular component corner-radius detection, and optional semantic design-token mapping.
    public static func analyzeRegion(
        reference: PixelBuffer,
        build: PixelBuffer,
        rect: NormalizedRect,
        thresholdDeltaE: Double = 2.5,
        transform: ViewportTransform = .identity,
        ignoreRegions: [IgnoreRegion] = [],
        ignoreAntialiasing: Bool = false,
        useCIEDE2000: Bool = false,
        tokenMap: DesignTokenMap? = nil
    ) -> RegionDiffMetrics {
        let clamped = rect.clampedToUnit()
        let contentSize = transform.contentPixelSize(referenceSize: reference.size)
        let pixelRect = clamped.pixelRect(in: contentSize)
        guard !reference.isEmpty, !build.isEmpty, !pixelRect.isEmpty else {
            return RegionDiffMetrics(
                matchPercentage: 100,
                changedPixels: 0,
                totalPixels: 0,
                meanDeltaE: 0,
                maxDeltaE: 0,
                averageColorA: .clear,
                averageColorB: .clear
            )
        }

        let step = max(1, max(pixelRect.width, pixelRect.height) / 320)
        let invW = 1.0 / Double(contentSize.width)
        let invH = 1.0 / Double(contentSize.height)
        let hasIgnores = !ignoreRegions.isEmpty
        let hasSpatialOffset = (transform.buildOffsetPixels != .zero || abs(transform.buildScale - 1.0) > 1e-6)

        var total = 0
        var changed = 0
        var sumDelta = 0.0
        var maxDelta = 0.0
        var sumRA = 0, sumGA = 0, sumBA = 0, sumAA = 0
        var sumRB = 0, sumGB = 0, sumBB = 0, sumAB = 0

        struct ColorBucket {
            var key: Int = 0
            var count: Int = 0
            var r: Int = 0
            var g: Int = 0
            var b: Int = 0
            var a: Int = 0
        }
        var bucketsA: [Int: ColorBucket] = [:]
        var bucketsB: [Int: ColorBucket] = [:]

        @inline(__always)
        func quantKey(_ c: RGBAColor) -> Int {
            ((Int(c.r) >> 3) << 14) | ((Int(c.g) >> 3) << 9) | ((Int(c.b) >> 3) << 4) | (Int(c.a) >> 4)
        }

        func dominantColor(from buckets: [Int: ColorBucket]) -> RGBAColor? {
            // Deterministic tie-breaker on bucket key so Swift randomized Dictionary order never flips results.
            buckets.values.max { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count < rhs.count }
                return lhs.key < rhs.key
            }.map {
                RGBAColor(
                    r: UInt8($0.r / $0.count),
                    g: UInt8($0.g / $0.count),
                    b: UInt8($0.b / $0.count),
                    a: UInt8($0.a / $0.count)
                )
            }
        }

        for py in stride(from: pixelRect.y, to: pixelRect.y + pixelRect.height, by: step) {
            let v = (Double(py) + 0.5) * invH
            for px in stride(from: pixelRect.x, to: pixelRect.x + pixelRect.width, by: step) {
                let u = (Double(px) + 0.5) * invW
                if hasIgnores && isIgnored(u: u, v: v, regions: ignoreRegions) { continue }
                let uv = SIMD2<Double>(u, v)

                let uvA = transform.rawUVForA(contentUV: uv)
                let uvB = transform.rawUVForBPrecomputed(contentUV: uv, invContentW: invW, invContentH: invH)
                if hasSpatialOffset && (uvB.x < 0 || uvB.y < 0) { continue }

                let cA = reference.sampleNormalized(u: uvA.x, v: uvA.y)
                let cB = build.sampleNormalized(u: uvB.x, v: uvB.y)

                let dE = useCIEDE2000 ? ColorMath.deltaE2000(cA, cB) : ColorMath.deltaE(cA, cB)
                total += 1
                sumDelta += dE
                if dE > maxDelta { maxDelta = dE }
                if exceedsThreshold(dE, threshold: thresholdDeltaE) {
                    if ignoreAntialiasing && isAntialiasedPixel(
                        reference: reference,
                        build: build,
                        u: u,
                        v: v,
                        stepU: invW,
                        stepV: invH,
                        transform: transform,
                        invContentW: invW,
                        invContentH: invH
                    ) {
                        // Do not count 1px antialiasing fringe as a changed defect pixel
                    } else {
                        changed += 1
                        let keyA = quantKey(cA)
                        var bA = bucketsA[keyA] ?? ColorBucket(key: keyA)
                        bA.count += 1; bA.r += Int(cA.r); bA.g += Int(cA.g); bA.b += Int(cA.b); bA.a += Int(cA.a)
                        bucketsA[keyA] = bA

                        let keyB = quantKey(cB)
                        var bB = bucketsB[keyB] ?? ColorBucket(key: keyB)
                        bB.count += 1; bB.r += Int(cB.r); bB.g += Int(cB.g); bB.b += Int(cB.b); bB.a += Int(cB.a)
                        bucketsB[keyB] = bB
                    }
                }

                sumRA += Int(cA.r); sumGA += Int(cA.g); sumBA += Int(cA.b); sumAA += Int(cA.a)
                sumRB += Int(cB.r); sumGB += Int(cB.g); sumBB += Int(cB.b); sumAB += Int(cB.a)
            }
        }

        guard total > 0 else {
            return RegionDiffMetrics(
                matchPercentage: 100,
                changedPixels: 0,
                totalPixels: 0,
                meanDeltaE: 0,
                maxDeltaE: 0,
                averageColorA: .clear,
                averageColorB: .clear
            )
        }

        let avgA = RGBAColor(
            r: UInt8(sumRA / total),
            g: UInt8(sumGA / total),
            b: UInt8(sumBA / total),
            a: UInt8(sumAA / total)
        )
        let avgB = RGBAColor(
            r: UInt8(sumRB / total),
            g: UInt8(sumGB / total),
            b: UInt8(sumBB / total),
            a: UInt8(sumAB / total)
        )
        var domA = dominantColor(from: bucketsA)
        var domB = dominantColor(from: bucketsB)

        // Estimate local geometric translation via color-invariant edge-gradient correlation.
        let shift: (dx: Int, dy: Int)? = changed > 0
            ? estimateLocalEdgeShift(
                reference: reference,
                build: build,
                pixelRect: pixelRect,
                contentSize: contentSize,
                transform: transform
            )
            : nil

        // Post-warp color disentanglement: when a local shift (dx, dy) is found, compare A(x,y) against
        // warped B(x+dx, y+dy) inside the region so pure spacing shifts never hallucinate color token drift!
        var postWarpDE: Double? = nil
        if let s = shift {
            var wBucketsA: [Int: ColorBucket] = [:]
            var wBucketsB: [Int: ColorBucket] = [:]
            var wTotal = 0
            var wChanged = 0
            var wSumDE = 0.0

            let xMin = max(pixelRect.x, pixelRect.x - s.dx)
            let xMax = min(pixelRect.x + pixelRect.width, pixelRect.x + pixelRect.width - s.dx)
            let yMin = max(pixelRect.y, pixelRect.y - s.dy)
            let yMax = min(pixelRect.y + pixelRect.height, pixelRect.y + pixelRect.height - s.dy)

            if xMax > xMin && yMax > yMin {
                for py in stride(from: yMin, to: yMax, by: step) {
                    let vA = (Double(py) + 0.5) * invH
                    let vB = (Double(py + s.dy) + 0.5) * invH
                    for px in stride(from: xMin, to: xMax, by: step) {
                        let uA = (Double(px) + 0.5) * invW
                        let uB = (Double(px + s.dx) + 0.5) * invW
                        let uvA = transform.rawUVForA(contentUV: SIMD2<Double>(uA, vA))
                        let uvB = transform.rawUVForBPrecomputed(
                            contentUV: SIMD2<Double>(uB, vB),
                            invContentW: invW,
                            invContentH: invH
                        )
                        guard uvB.x >= 0, uvB.y >= 0 else { continue }
                        let cA = reference.sampleNormalized(u: uvA.x, v: uvA.y)
                        let cB = build.sampleNormalized(u: uvB.x, v: uvB.y)
                        let dE = useCIEDE2000 ? ColorMath.deltaE2000(cA, cB) : ColorMath.deltaE(cA, cB)
                        wTotal += 1
                        wSumDE += dE
                        if exceedsThreshold(dE, threshold: thresholdDeltaE) {
                            wChanged += 1
                            let kA = quantKey(cA)
                            var bA = wBucketsA[kA] ?? ColorBucket(key: kA)
                            bA.count += 1; bA.r += Int(cA.r); bA.g += Int(cA.g); bA.b += Int(cA.b); bA.a += Int(cA.a)
                            wBucketsA[kA] = bA

                            let kB = quantKey(cB)
                            var bB = wBucketsB[kB] ?? ColorBucket(key: kB)
                            bB.count += 1; bB.r += Int(cB.r); bB.g += Int(cB.g); bB.b += Int(cB.b); bB.a += Int(cB.a)
                            wBucketsB[kB] = bB
                        }
                    }
                }
            }

            if wTotal > 0 {
                let residualRatio = Double(wChanged) / Double(wTotal)
                let residualMeanDE = wSumDE / Double(wTotal)
                if residualRatio < 0.04 && residualMeanDE < max(2.5, thresholdDeltaE) {
                    // Pure geometric shift — zero true color token change!
                    postWarpDE = residualMeanDE
                    if let sameColor = dominantColor(from: bucketsA) {
                        domA = sameColor
                        domB = sameColor
                    }
                } else if let wDomA = dominantColor(from: wBucketsA),
                          let wDomB = dominantColor(from: wBucketsB) {
                    domA = wDomA
                    domB = wDomB
                    postWarpDE = useCIEDE2000 ? ColorMath.deltaE2000(wDomA, wDomB) : ColorMath.deltaE(wDomA, wDomB)
                }
            }
        }

        let matchPct = (1.0 - Double(changed) / Double(total)) * 100.0
        let finalColorA = domA ?? avgA
        let finalColorB = domB ?? avgB
        let tokenNameA = tokenMap?.match(color: finalColorA)?.name
        let tokenNameB = tokenMap?.match(color: finalColorB)?.name

        // Measure WCAG 2.1 & APCA W3 contrast inside A & B (compensating for local shift in B so both measure the same UI element).
        let rawContrastA = estimateRegionContrast(
            buffer: reference,
            pixelRect: pixelRect,
            contentSize: contentSize,
            transform: transform,
            slot: .reference,
            shiftX: 0,
            shiftY: 0
        )
        let rawContrastB = estimateRegionContrast(
            buffer: build,
            pixelRect: pixelRect,
            contentSize: contentSize,
            transform: transform,
            slot: .build,
            shiftX: shift?.dx ?? 0,
            shiftY: shift?.dy ?? 0
        )
        let contrastA: Double?
        let contrastB: Double?
        let apcaA: Double?
        let apcaB: Double?
        if let cA = rawContrastA, let cB = rawContrastB, max(cA.wcag, cB.wcag) >= 2.0 {
            contrastA = cA.wcag
            contrastB = cB.wcag
            apcaA = cA.apcaLc
            apcaB = cB.apcaLc
        } else {
            contrastA = nil
            contrastB = nil
            apcaA = nil
            apcaB = nil
        }

        // Measure rounded-rect corner radius inside A & B (for buttons, cards, badges >= 28×20px).
        let rawRadiusA = estimateCornerRadius(
            buffer: reference,
            pixelRect: pixelRect,
            contentSize: contentSize,
            transform: transform,
            slot: .reference,
            shiftX: 0,
            shiftY: 0
        )
        let rawRadiusB = estimateCornerRadius(
            buffer: build,
            pixelRect: pixelRect,
            contentSize: contentSize,
            transform: transform,
            slot: .build,
            shiftX: shift?.dx ?? 0,
            shiftY: shift?.dy ?? 0
        )
        let cornerRadiusA: Int?
        let cornerRadiusB: Int?
        if let rA = rawRadiusA, let rB = rawRadiusB, abs(rA - rB) >= 2 {
            cornerRadiusA = rA
            cornerRadiusB = rB
        } else {
            cornerRadiusA = nil
            cornerRadiusB = nil
        }

        return RegionDiffMetrics(
            matchPercentage: finiteClamp(matchPct, 0.0, 100.0),
            changedPixels: changed,
            totalPixels: total,
            meanDeltaE: sumDelta / Double(total),
            maxDeltaE: maxDelta,
            averageColorA: avgA,
            averageColorB: avgB,
            dominantChangedColorA: domA,
            dominantChangedColorB: domB,
            estimatedShiftX: shift?.dx,
            estimatedShiftY: shift?.dy,
            postWarpColorDeltaE: postWarpDE,
            contrastRatioA: contrastA,
            contrastRatioB: contrastB,
            apcaContrastA: apcaA,
            apcaContrastB: apcaB,
            tokenNameA: tokenNameA,
            tokenNameB: tokenNameB,
            cornerRadiusA: cornerRadiusA,
            cornerRadiusB: cornerRadiusB
        )
    }

    private struct MeasuredRegionContrast {
        let wcag: Double
        let apcaLc: Double
    }

    /// Samples the dominant surface color and highest-contrast legible foreground color (text/icon)
    /// inside a region to compute both WCAG 2.1 contrast ratio and polarity-aware APCA W3 `Lc`.
    private static func estimateRegionContrast(
        buffer: PixelBuffer,
        pixelRect: PixelRect,
        contentSize: PixelSize,
        transform: ViewportTransform,
        slot: SourceSlot,
        shiftX: Int,
        shiftY: Int
    ) -> MeasuredRegionContrast? {
        guard pixelRect.width >= 16, pixelRect.height >= 12 else { return nil }
        let invW = 1.0 / Double(contentSize.width)
        let invH = 1.0 / Double(contentSize.height)
        let step = max(1, max(pixelRect.width, pixelRect.height) / 140)

        struct Bucket {
            var key: Int
            var count: Int = 0
            var r: Int = 0
            var g: Int = 0
            var b: Int = 0
        }
        var buckets: [Int: Bucket] = [:]
        var sampleCount = 0

        let x0 = max(0, pixelRect.x + shiftX)
        let y0 = max(0, pixelRect.y + shiftY)
        let x1 = min(contentSize.width, pixelRect.x + pixelRect.width + shiftX)
        let y1 = min(contentSize.height, pixelRect.y + pixelRect.height + shiftY)
        guard x1 - x0 >= 8, y1 - y0 >= 8 else { return nil }

        // Inset slightly so outer surrounding card margin doesn't masquerade as the component's own surface.
        let insetX = min((x1 - x0) / 8, 8)
        let insetY = min((y1 - y0) / 8, 6)
        let ix0 = x0 + insetX
        let iy0 = y0 + insetY
        let ix1 = max(ix0 + 4, x1 - insetX)
        let iy1 = max(iy0 + 4, y1 - insetY)

        for py in stride(from: iy0, to: iy1, by: step) {
            let v = (Double(py) + 0.5) * invH
            for px in stride(from: ix0, to: ix1, by: step) {
                let u = (Double(px) + 0.5) * invW
                let uv = SIMD2<Double>(u, v)
                let rawUV = slot == .reference
                    ? transform.rawUVForA(contentUV: uv)
                    : transform.rawUVForBPrecomputed(contentUV: uv, invContentW: invW, invContentH: invH)
                guard rawUV.x >= 0, rawUV.y >= 0 else { continue }
                let c = buffer.sampleNormalized(u: rawUV.x, v: rawUV.y)
                guard c.a >= 128 else { continue }
                let key = ((Int(c.r) >> 4) << 8) | ((Int(c.g) >> 4) << 4) | (Int(c.b) >> 4)
                var bucket = buckets[key] ?? Bucket(key: key)
                bucket.count += 1; bucket.r += Int(c.r); bucket.g += Int(c.g); bucket.b += Int(c.b)
                buckets[key] = bucket
                sampleCount += 1
            }
        }
        guard sampleCount >= 24,
              let bgBucket = buckets.values.max(by: { $0.count != $1.count ? $0.count < $1.count : $0.key < $1.key }) else {
            return nil
        }
        let bgColor = RGBAColor(
            r: UInt8(bgBucket.r / bgBucket.count),
            g: UInt8(bgBucket.g / bgBucket.count),
            b: UInt8(bgBucket.b / bgBucket.count)
        )
        // Find the most contrasting non-noise foreground bucket (representing text or icon strokes, >= 0.6% of interior pixels).
        let minFgPixels = max(3, Int((Double(sampleCount) * 0.006).rounded()))
        var bestRatio = 1.0
        var bestFgColor: RGBAColor?
        for bucket in buckets.values where bucket.key != bgBucket.key && bucket.count >= minFgPixels {
            let c = RGBAColor(
                r: UInt8(bucket.r / bucket.count),
                g: UInt8(bucket.g / bucket.count),
                b: UInt8(bucket.b / bucket.count)
            )
            let ratio = ColorMath.contrastRatio(c, bgColor)
            if ratio > bestRatio {
                bestRatio = ratio
                bestFgColor = c
            }
        }
        guard bestRatio >= 1.6, let fg = bestFgColor else { return nil }
        let apca = ColorMath.apcaContrast(text: fg, background: bgColor)
        return MeasuredRegionContrast(wcag: bestRatio, apcaLc: apca)
    }

    /// Estimates the corner radius (px) of a solid rectangular UI component (button, pill, card) inside `pixelRect`
    /// by measuring diagonal corner inset `d` from its tight bounding box: `r = d / (√2 - 1)`.
    private static func estimateCornerRadius(
        buffer: PixelBuffer,
        pixelRect: PixelRect,
        contentSize: PixelSize,
        transform: ViewportTransform,
        slot: SourceSlot,
        shiftX: Int,
        shiftY: Int
    ) -> Int? {
        guard pixelRect.width >= 28, pixelRect.height >= 20, pixelRect.width <= 1200, pixelRect.height <= 600 else {
            return nil
        }
        let invW = 1.0 / Double(contentSize.width)
        let invH = 1.0 / Double(contentSize.height)

        let x0 = max(0, pixelRect.x + shiftX - 4)
        let y0 = max(0, pixelRect.y + shiftY - 4)
        let x1 = min(contentSize.width, pixelRect.x + pixelRect.width + shiftX + 4)
        let y1 = min(contentSize.height, pixelRect.y + pixelRect.height + shiftY + 4)
        let w = x1 - x0
        let h = y1 - y0
        guard w >= 24, h >= 18 else { return nil }

        func samplePixel(_ lx: Int, _ ly: Int) -> RGBAColor {
            let u = (Double(x0 + lx) + 0.5) * invW
            let v = (Double(y0 + ly) + 0.5) * invH
            let uv = SIMD2<Double>(u, v)
            let rawUV = slot == .reference
                ? transform.rawUVForA(contentUV: uv)
                : transform.rawUVForBPrecomputed(contentUV: uv, invContentW: invW, invContentH: invH)
            return buffer.sampleNormalized(u: rawUV.x, v: rawUV.y)
        }

        // Determine local exterior background color from the 1px outer perimeter of the expanded box.
        struct BgBucket { var key: Int; var count: Int = 0; var r = 0; var g = 0; var b = 0; var a = 0 }
        var borderBuckets: [Int: BgBucket] = [:]
        func addBorder(_ c: RGBAColor) {
            let key = ((Int(c.r) >> 3) << 12) | ((Int(c.g) >> 3) << 7) | ((Int(c.b) >> 3) << 2) | (Int(c.a) >> 6)
            var b = borderBuckets[key] ?? BgBucket(key: key)
            b.count += 1; b.r += Int(c.r); b.g += Int(c.g); b.b += Int(c.b); b.a += Int(c.a)
            borderBuckets[key] = b
        }
        for lx in stride(from: 0, to: w, by: 2) {
            addBorder(samplePixel(lx, 0))
            addBorder(samplePixel(lx, h - 1))
        }
        for ly in stride(from: 0, to: h, by: 2) {
            addBorder(samplePixel(0, ly))
            addBorder(samplePixel(w - 1, ly))
        }
        guard let bgB = borderBuckets.values.max(by: { $0.count != $1.count ? $0.count < $1.count : $0.key < $1.key }) else {
            return nil
        }
        let bg = RGBAColor(
            r: UInt8(bgB.r / bgB.count),
            g: UInt8(bgB.g / bgB.count),
            b: UInt8(bgB.b / bgB.count),
            a: UInt8(bgB.a / bgB.count)
        )

        var mask = [Bool](repeating: false, count: w * h)
        var minX = w, maxX = -1, minY = h, maxY = -1
        var fgCount = 0
        for ly in 0..<h {
            let row = ly * w
            for lx in 0..<w {
                let c = samplePixel(lx, ly)
                if ColorMath.deltaE(c, bg) >= 12.0 {
                    mask[row + lx] = true
                    fgCount += 1
                    if lx < minX { minX = lx }
                    if lx > maxX { maxX = lx }
                    if ly < minY { minY = ly }
                    if ly > maxY { maxY = ly }
                }
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        let bw = maxX - minX + 1
        let bh = maxY - minY + 1
        guard bw >= 24, bh >= 16 else { return nil }

        // Require solid rectangular fill ratio >= 0.58 so text blocks aren't mistaken for buttons/cards.
        let fillRatio = Double(fgCount) / Double(bw * bh)
        guard fillRatio >= 0.58 else { return nil }

        // Verify the shape isn't clipped against the outer frame (at least 1px border clearance on all 4 sides).
        guard minX >= 1, minY >= 1, maxX <= w - 2, maxY <= h - 2 else { return nil }

        let maxDiag = min(bw, bh) / 2
        guard maxDiag >= 4 else { return nil }

        // Measure 45-degree diagonal distance from each bbox corner into the shape:
        // for a circular arc of radius r, the arc intersects the diagonal at (r*(1 - 1/√2), r*(1 - 1/√2)),
        // so axis step k ≈ r * (1 - 1/√2) ≈ 0.292893 * r  =>  r ≈ k / 0.292893.
        let cornerDirs: [(Int, Int, Int, Int)] = [
            (minX, minY,  1,  1),
            (maxX, minY, -1,  1),
            (minX, maxY,  1, -1),
            (maxX, maxY, -1, -1)
        ]
        var radii: [Double] = []
        for (sx, sy, dx, dy) in cornerDirs {
            var hitStep: Double? = nil
            for k in 0..<maxDiag {
                let px = sx + dx * k
                let py = sy + dy * k
                if mask[py * w + px] {
                    hitStep = Double(k)
                    break
                }
            }
            guard let k = hitStep else { return nil }
            let estimatedR = k / 0.2928932188
            radii.append(min(estimatedR, Double(min(bw, bh)) * 0.5))
        }
        radii.sort()
        // All 4 corners should agree within 5px for a true rounded rectangle / pill.
        guard (radii[3] - radii[0]) <= 5.5 else { return nil }
        let medianR = (radii[1] + radii[2]) * 0.5
        return Int(medianR.rounded())
    }

    /// Estimates exact local 2D pixel shift of Build B relative to Reference A inside `pixelRect`
    /// using properly normalized color-invariant edge+alpha correlation (up to ±36px / 18pt @2x).
    private static func estimateLocalEdgeShift(
        reference: PixelBuffer,
        build: PixelBuffer,
        pixelRect: PixelRect,
        contentSize: PixelSize,
        transform: ViewportTransform
    ) -> (dx: Int, dy: Int)? {
        guard pixelRect.width >= 16, pixelRect.height >= 12 else { return nil }

        let maxShift = min(36, max(6, min(pixelRect.width, pixelRect.height) / 2))
        let x0 = max(0, pixelRect.x - maxShift)
        let y0 = max(0, pixelRect.y - maxShift)
        let x1 = min(contentSize.width, pixelRect.x + pixelRect.width + maxShift)
        let y1 = min(contentSize.height, pixelRect.y + pixelRect.height + maxShift)
        let rawW = x1 - x0
        let rawH = y1 - y0
        guard rawW >= 12, rawH >= 10 else { return nil }

        let ds = max(1, max(rawW, rawH) / 260)
        let w = rawW / ds
        let h = rawH / ds
        let searchR = max(1, maxShift / ds)
        guard w > searchR * 2 + 4, h > searchR * 2 + 4 else { return nil }

        let invW = 1.0 / Double(contentSize.width)
        let invH = 1.0 / Double(contentSize.height)
        var lumA = [Float](repeating: 0, count: w * h)
        var lumB = [Float](repeating: 0, count: w * h)
        var alphaA = [Float](repeating: 0, count: w * h)
        var alphaB = [Float](repeating: 0, count: w * h)

        for ly in 0..<h {
            let py = y0 + ly * ds
            let v = (Double(py) + 0.5) * invH
            for lx in 0..<w {
                let px = x0 + lx * ds
                let u = (Double(px) + 0.5) * invW
                let uv = SIMD2<Double>(u, v)
                let uvA = transform.rawUVForA(contentUV: uv)
                let uvB = transform.rawUVForBPrecomputed(contentUV: uv, invContentW: invW, invContentH: invH)
                let cA = reference.sampleNormalized(u: uvA.x, v: uvA.y)
                let cB = build.sampleNormalized(u: uvB.x, v: uvB.y)
                let idx = ly * w + lx
                lumA[idx] = 0.299 * Float(cA.r) + 0.587 * Float(cA.g) + 0.114 * Float(cA.b)
                lumB[idx] = 0.299 * Float(cB.r) + 0.587 * Float(cB.g) + 0.114 * Float(cB.b)
                alphaA[idx] = Float(cA.a)
                alphaB[idx] = Float(cB.a)
            }
        }

        // Combined luminance + alpha edge magnitudes (handles both opaque UI and transparent icons/overlays)
        var edgeA = [Float](repeating: 0, count: w * h)
        var edgeB = [Float](repeating: 0, count: w * h)

        for ly in 1..<(h - 1) {
            for lx in 1..<(w - 1) {
                let idx = ly * w + lx
                let gLA = abs(lumA[idx + 1] - lumA[idx - 1]) + abs(lumA[idx + w] - lumA[idx - w])
                let gAA = abs(alphaA[idx + 1] - alphaA[idx - 1]) + abs(alphaA[idx + w] - alphaA[idx - w])
                let gLB = abs(lumB[idx + 1] - lumB[idx - 1]) + abs(lumB[idx + w] - lumB[idx - w])
                let gAB = abs(alphaB[idx + 1] - alphaB[idx - 1]) + abs(alphaB[idx + w] - alphaB[idx - w])
                edgeA[idx] = min(max(gLA, gAA), 48.0)
                edgeB[idx] = min(max(gLB, gAB), 48.0)
            }
        }

        let yStart = searchR + 1
        let yEnd = h - searchR - 1
        let xStart = searchR + 1
        let xEnd = w - searchR - 1

        var energyA: Float = 0
        for ly in yStart..<yEnd {
            let row = ly * w
            for lx in xStart..<xEnd {
                let v = edgeA[row + lx]
                energyA += v * v
            }
        }
        guard energyA > 3500 else { return nil }

        // True per-shift Normalized Cross-Correlation: computes energyB over the shifted window (dx, dy)
        // so NCC stays strictly bounded in [0, 1] and never biases toward external edges.
        func corr(dx: Int, dy: Int, pixelStep: Int) -> Double {
            var dot: Float = 0
            var enA: Float = 0
            var enB: Float = 0
            for ly in stride(from: yStart, to: yEnd, by: pixelStep) {
                let rowA = ly * w
                let rowB = (ly + dy) * w + dx
                for lx in stride(from: xStart, to: xEnd, by: pixelStep) {
                    let a = edgeA[rowA + lx]
                    let b = edgeB[rowB + lx]
                    dot += a * b
                    enA += a * a
                    enB += b * b
                }
            }
            let d = sqrt(Double(enA) * Double(enB))
            guard d > 500.0 / Double(pixelStep * pixelStep) else { return 0 }
            return Double(dot) / d
        }

        let coarseStep = searchR >= 10 ? 3 : (searchR >= 5 ? 2 : 1)
        var coarseCandidates: [(dx: Int, dy: Int, score: Double)] = []
        for dy in stride(from: -searchR, through: searchR, by: coarseStep) {
            for dx in stride(from: -searchR, through: searchR, by: coarseStep) {
                let s = corr(dx: dx, dy: dy, pixelStep: coarseStep >= 2 ? 2 : 1)
                coarseCandidates.append((dx, dy, s))
            }
        }
        coarseCandidates.sort { $0.score > $1.score }

        let zeroScore = corr(dx: 0, dy: 0, pixelStep: 1)
        var bestScore = zeroScore
        var bestDX = 0
        var bestDY = 0

        @inline(__always)
        func offsetKey(_ dx: Int, _ dy: Int) -> Int {
            (dy + 128) * 512 + (dx + 128)
        }
        var evaluated = Set<Int>()
        evaluated.insert(offsetKey(0, 0))

        let peaks = Array(coarseCandidates.prefix(3))
        let refineR = coarseStep
        for peak in peaks {
            for dy in max(-searchR, peak.dy - refineR)...min(searchR, peak.dy + refineR) {
                for dx in max(-searchR, peak.dx - refineR)...min(searchR, peak.dx + refineR) {
                    guard evaluated.insert(offsetKey(dx, dy)).inserted else { continue }
                    let s = corr(dx: dx, dy: dy, pixelStep: 1)
                    if s > bestScore {
                        bestScore = s
                        bestDX = dx
                        bestDY = dy
                    }
                }
            }
        }

        guard (bestDX != 0 || bestDY != 0),
              bestScore >= 0.60,
              bestScore - zeroScore >= 0.08 else {
            return nil
        }

        return (bestDX * ds, bestDY * ds)
    }

    /// Multi-threaded CPU heatmap renderer matching Parity's GPU heatmap style (for AI export bundles & CLI).
    public static func renderHeatmapBuffer(
        reference: PixelBuffer,
        build: PixelBuffer,
        thresholdDeltaE: Double = 2.5,
        amplification: Double = 3.0,
        transform: ViewportTransform = .identity,
        ignoreRegions: [IgnoreRegion] = [],
        ignoreAntialiasing: Bool = false,
        useCIEDE2000: Bool = false
    ) -> PixelBuffer {
        let contentSize = transform.contentPixelSize(referenceSize: reference.size)
        let w = contentSize.width
        let h = contentSize.height
        guard w > 0, h > 0, !build.isEmpty else { return reference }

        let invW = 1.0 / Double(w)
        let invH = 1.0 / Double(h)
        let hasIgnores = !ignoreRegions.isEmpty
        let hasSpatialOffset = (transform.buildOffsetPixels != .zero || abs(transform.buildScale - 1.0) > 1e-6)
        let safeThreshold = max(0.0, thresholdDeltaE)
        let safeAmp = max(0.1, amplification)

        let outBox = ConcurrentSliceBox<UInt8>(repeating: 0, count: w * h * 4)
        let chunkCount = h >= 64 ? min(8, ProcessInfo.processInfo.activeProcessorCount) : 1
        let rowsPerChunk = (h + chunkCount - 1) / chunkCount

        let renderChunk: @Sendable (Int) -> Void = { chunkIdx in
            let yStart = chunkIdx * rowsPerChunk
            let yEnd = min(h, yStart + rowsPerChunk)
            guard yStart < yEnd else { return }

            for y in yStart..<yEnd {
                let v = (Double(y) + 0.5) * invH
                for x in 0..<w {
                    let u = (Double(x) + 0.5) * invW
                    let uv = SIMD2<Double>(u, v)
                    let uvA = transform.rawUVForA(contentUV: uv)
                    let cA = reference.sampleNormalized(u: uvA.x, v: uvA.y)
                    let idx = (y * w + x) * 4

                    if hasIgnores && isIgnored(u: u, v: v, regions: ignoreRegions) {
                        let hatch = ((x + y) / 6) % 2 == 0 ? 34 : 22
                        outBox.storage[idx] = UInt8(hatch)
                        outBox.storage[idx + 1] = UInt8(hatch)
                        outBox.storage[idx + 2] = UInt8(hatch + 6)
                        outBox.storage[idx + 3] = 255
                        continue
                    }

                    let uvB = transform.rawUVForBPrecomputed(contentUV: uv, invContentW: invW, invContentH: invH)
                    // Uncovered border strips caused purely by spatial alignment offset/scale render dimmed, not false red.
                    if hasSpatialOffset && (uvB.x < 0 || uvB.y < 0) {
                        let alphaFrac = Double(cA.a) / 255.0
                        let l = (0.299 * Double(cA.r) + 0.587 * Double(cA.g) + 0.114 * Double(cA.b)) * alphaFrac * 0.22 + (1.0 - alphaFrac) * 14.0
                        let gray = UInt8(min(255, max(0, Int(l))))
                        outBox.storage[idx] = gray
                        outBox.storage[idx + 1] = gray
                        outBox.storage[idx + 2] = UInt8(min(255, Int(l * 1.06)))
                        outBox.storage[idx + 3] = 255
                        continue
                    }

                    let cB = build.sampleNormalized(u: uvB.x, v: uvB.y)
                    let dE = useCIEDE2000 ? ColorMath.deltaE2000(cA, cB) : ColorMath.deltaE(cA, cB)

                    var isChanged = exceedsThreshold(dE, threshold: safeThreshold)
                    if isChanged && ignoreAntialiasing && isAntialiasedPixel(
                        reference: reference,
                        build: build,
                        u: u,
                        v: v,
                        stepU: invW,
                        stepV: invH,
                        transform: transform,
                        invContentW: invW,
                        invContentH: invH
                    ) {
                        isChanged = false
                    }

                    if !isChanged {
                        let alphaFrac = Double(cA.a) / 255.0
                        let l = (0.299 * Double(cA.r) + 0.587 * Double(cA.g) + 0.114 * Double(cA.b)) * alphaFrac * 0.28 + (1.0 - alphaFrac) * 18.0
                        let gray = UInt8(min(255, max(0, Int(l))))
                        outBox.storage[idx] = gray
                        outBox.storage[idx + 1] = gray
                        outBox.storage[idx + 2] = UInt8(min(255, Int(l * 1.08)))
                        outBox.storage[idx + 3] = 255
                    } else {
                        let norm = finiteClamp(((dE - safeThreshold) / 40.0) * safeAmp, 0.0, 1.0)
                        let heat = heatmapRamp(norm)
                        outBox.storage[idx] = heat.r
                        outBox.storage[idx + 1] = heat.g
                        outBox.storage[idx + 2] = heat.b
                        outBox.storage[idx + 3] = 255
                    }
                }
            }
        }

        if chunkCount > 1 {
            DispatchQueue.concurrentPerform(iterations: chunkCount, execute: renderChunk)
        } else {
            renderChunk(0)
        }
        return PixelBuffer(width: w, height: h, bytes: outBox.storage)
    }

    /// Fast normalized [0, 1] inter-frame change score (including alpha) used to detect animation onset.
    public static func frameChangeScore(
        previous: PixelBuffer,
        current: PixelBuffer,
        sampleGrid: Int = 64
    ) -> Double {
        guard !previous.isEmpty, !current.isEmpty else { return 0.0 }
        let stepX = max(1, previous.width / sampleGrid)
        let stepY = max(1, previous.height / sampleGrid)
        var total = 0
        var sum = 0.0

        for y in stride(from: 0, to: previous.height, by: stepY) {
            let v = (Double(y) + 0.5) / Double(previous.height)
            for x in stride(from: 0, to: previous.width, by: stepX) {
                let u = (Double(x) + 0.5) / Double(previous.width)
                let a = previous.pixel(x: x, y: y)
                let b = current.sampleNormalized(u: u, v: v)
                let diff = (abs(Double(Int(a.r) - Int(b.r)))
                    + abs(Double(Int(a.g) - Int(b.g)))
                    + abs(Double(Int(a.b) - Int(b.b)))
                    + abs(Double(Int(a.a) - Int(b.a)))) / (4.0 * 255.0)
                sum += diff
                total += 1
            }
        }
        return total > 0 ? (sum / Double(total)) : 0.0
    }

    /// Perceptual cyan -> amber -> crimson heatmap ramp matching the Metal shader.
    private static func heatmapRamp(_ t: Double) -> RGBAColor {
        let clamped = finiteClamp(t, 0.0, 1.0)
        let r: Double
        let g: Double
        let b: Double
        if clamped < 0.35 {
            let k = clamped / 0.35
            r = 0.10 + 0.12 * k
            g = 0.65 + 0.25 * k
            b = 0.95 - 0.20 * k
        } else if clamped < 0.70 {
            let k = (clamped - 0.35) / 0.35
            r = 0.22 + 0.76 * k
            g = 0.90 - 0.15 * k
            b = 0.75 - 0.65 * k
        } else {
            let k = (clamped - 0.70) / 0.30
            r = 0.98 + 0.02 * k
            g = 0.75 - 0.60 * k
            b = 0.10 + 0.12 * k
        }
        return RGBAColor(
            r: UInt8(min(255, max(0, Int(r * 255)))),
            g: UInt8(min(255, max(0, Int(g * 255)))),
            b: UInt8(min(255, max(0, Int(b * 255)))),
            a: 255
        )
    }
}
