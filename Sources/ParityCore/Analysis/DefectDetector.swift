import Foundation

/// Automatically detects distinct visual defect clusters between Reference A and Build B
/// using a max-pooled CIE Lab ΔE grid + connected-component clustering and post-warp
/// shift/color disentanglement, ranking defects by visual impact.
public enum DefectDetector {
    public struct Options: Sendable {
        public var thresholdDeltaE: Double
        public var maxClusters: Int
        public var mergeGapNormalized: Double
        public var paddingNormalized: Double
        public var minChangedRatio: Double
        public var ignoreRegions: [IgnoreRegion]
        public var ignoreAntialiasing: Bool
        public var useCIEDE2000: Bool
        public var tokenMap: DesignTokenMap?

        public init(
            thresholdDeltaE: Double = 2.5,
            maxClusters: Int = 8,
            mergeGapNormalized: Double = 0.025,
            paddingNormalized: Double = 0.012,
            minChangedRatio: Double = 0.00038,
            ignoreRegions: [IgnoreRegion] = [],
            ignoreAntialiasing: Bool = false,
            useCIEDE2000: Bool = false,
            tokenMap: DesignTokenMap? = nil
        ) {
            self.thresholdDeltaE = thresholdDeltaE.isFinite ? max(0.0, thresholdDeltaE) : 2.5
            self.maxClusters = max(1, maxClusters)
            self.mergeGapNormalized = mergeGapNormalized
            self.paddingNormalized = paddingNormalized
            self.minChangedRatio = minChangedRatio
            self.ignoreRegions = ignoreRegions
            self.ignoreAntialiasing = ignoreAntialiasing
            self.useCIEDE2000 = useCIEDE2000
            self.tokenMap = tokenMap
        }
    }

    public static func detect(
        reference: PixelBuffer,
        build: PixelBuffer,
        transform: ViewportTransform = .identity,
        options: Options = Options(),
        frameIndex: Int? = nil
    ) -> [AnnotationItem] {
        guard !reference.isEmpty, !build.isEmpty else { return [] }

        let contentSize = transform.contentPixelSize(referenceSize: reference.size)
        guard !contentSize.isEmpty else { return [] }

        // Dense adaptive grid (up to 220 cells on long axis) with 2x2 max-pooling per cell
        // so thin UI borders, small badges, and buttons on tall pages are never skipped.
        let maxGrid = 220
        let gridW: Int
        let gridH: Int
        if contentSize.width >= contentSize.height {
            gridW = min(maxGrid, contentSize.width)
            gridH = max(8, Int((Double(gridW) * Double(contentSize.height) / Double(contentSize.width)).rounded()))
        } else {
            gridH = min(maxGrid, contentSize.height)
            gridW = max(8, Int((Double(gridH) * Double(contentSize.width) / Double(contentSize.height)).rounded()))
        }

        let invW = 1.0 / Double(contentSize.width)
        let invH = 1.0 / Double(contentSize.height)
        let cellW = Double(contentSize.width) / Double(gridW)
        let cellH = Double(contentSize.height) / Double(gridH)
        let subOffsets: [(Double, Double)] = (cellW > 3.0 || cellH > 3.0)
            ? [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)]
            : [(0.5, 0.5)]
        let hasSpatialOffset = (transform.buildOffsetPixels != .zero || abs(transform.buildScale - 1.0) > 1e-6)
        let hasIgnores = !options.ignoreRegions.isEmpty

        var mask = [Bool](repeating: false, count: gridW * gridH)
        var cellDelta = [Double](repeating: 0.0, count: gridW * gridH)

        for gy in 0..<gridH {
            for gx in 0..<gridW {
                var peakDE = 0.0
                for (ox, oy) in subOffsets {
                    let py = min(contentSize.height - 1, Int(((Double(gy) + oy) * cellH).rounded(.down)))
                    let px = min(contentSize.width - 1, Int(((Double(gx) + ox) * cellW).rounded(.down)))
                    let u = (Double(px) + 0.5) * invW
                    let v = (Double(py) + 0.5) * invH
                    if hasIgnores && DiffAnalyzer.isIgnored(u: u, v: v, regions: options.ignoreRegions) {
                        continue
                    }
                    let contentUV = SIMD2<Double>(u, v)
                    let uvA = transform.rawUVForA(contentUV: contentUV)
                    let uvB = transform.rawUVForBPrecomputed(contentUV: contentUV, invContentW: invW, invContentH: invH)
                    if hasSpatialOffset && (uvB.x < 0 || uvB.y < 0) {
                        continue
                    }
                    let cA = reference.sampleNormalized(u: uvA.x, v: uvA.y)
                    let cB = build.sampleNormalized(u: uvB.x, v: uvB.y)
                    let dE = options.useCIEDE2000 ? ColorMath.deltaE2000(cA, cB) : ColorMath.deltaE(cA, cB)
                    if dE > peakDE {
                        if options.ignoreAntialiasing && DiffAnalyzer.exceedsThreshold(dE, threshold: options.thresholdDeltaE) {
                            if DiffAnalyzer.isAntialiasedPixel(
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
                        }
                        peakDE = dE
                    }
                }

                let idx = gy * gridW + gx
                if DiffAnalyzer.exceedsThreshold(peakDE, threshold: options.thresholdDeltaE) {
                    mask[idx] = true
                    cellDelta[idx] = peakDE
                }
            }
        }

        // 1-cell morphological dilation bridges 1px antialiasing gaps inside the same UI element.
        var dilated = mask
        for gy in 0..<gridH {
            for gx in 0..<gridW where mask[gy * gridW + gx] {
                for dy in -1...1 {
                    let ny = gy + dy
                    guard ny >= 0, ny < gridH else { continue }
                    for dx in -1...1 {
                        let nx = gx + dx
                        guard nx >= 0, nx < gridW else { continue }
                        dilated[ny * gridW + nx] = true
                    }
                }
            }
        }

        // BFS connected components
        var visited = [Bool](repeating: false, count: gridW * gridH)
        struct RawCluster {
            var minX: Int
            var minY: Int
            var maxX: Int
            var maxY: Int
            var changedCells: Int
            var sumDeltaE: Double
        }
        var clusters: [RawCluster] = []
        var queue: [Int] = []
        queue.reserveCapacity(256)

        for start in 0..<(gridW * gridH) where dilated[start] && !visited[start] {
            visited[start] = true
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            var head = 0

            var minX = gridW, minY = gridH, maxX = 0, maxY = 0
            var changedCells = 0
            var sumDE = 0.0

            while head < queue.count {
                let curr = queue[head]
                head += 1
                let cx = curr % gridW
                let cy = curr / gridW

                if mask[curr] {
                    if cx < minX { minX = cx }
                    if cy < minY { minY = cy }
                    if cx > maxX { maxX = cx }
                    if cy > maxY { maxY = cy }
                    changedCells += 1
                    sumDE += cellDelta[curr]
                }

                for dy in -1...1 {
                    let ny = cy + dy
                    guard ny >= 0, ny < gridH else { continue }
                    for dx in -1...1 {
                        let nx = cx + dx
                        guard nx >= 0, nx < gridW else { continue }
                        let nIdx = ny * gridW + nx
                        if dilated[nIdx] && !visited[nIdx] {
                            visited[nIdx] = true
                            queue.append(nIdx)
                        }
                    }
                }
            }

            if changedCells > 0 {
                clusters.append(RawCluster(
                    minX: minX, minY: minY, maxX: maxX, maxY: maxY,
                    changedCells: changedCells, sumDeltaE: sumDE
                ))
            }
        }

        let totalGridCells = Double(gridW * gridH)
        struct NormalizedCluster {
            var rect: NormalizedRect
            var impact: Double
            var meanDeltaE: Double
        }

        var boxes: [NormalizedCluster] = clusters.compactMap { c in
            let ratio = Double(c.changedCells) / totalGridCells
            guard ratio >= options.minChangedRatio else { return nil }
            let x0 = Double(c.minX) / Double(gridW) - options.paddingNormalized
            let y0 = Double(c.minY) / Double(gridH) - options.paddingNormalized
            let x1 = Double(c.maxX + 1) / Double(gridW) + options.paddingNormalized
            let y1 = Double(c.maxY + 1) / Double(gridH) + options.paddingNormalized
            let rect = NormalizedRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).clampedToUnit()
            return NormalizedCluster(
                rect: rect,
                impact: c.sumDeltaE,
                meanDeltaE: c.sumDeltaE / Double(c.changedCells)
            )
        }

        // Fast union-find merge of overlapping/nearby bounding boxes (avoids O(K^3) restarts).
        if boxes.count > 1 {
            var parent = Array(0..<boxes.count)
            func find(_ x: Int) -> Int {
                var r = x
                while parent[r] != r { r = parent[r] }
                var c = x
                while parent[c] != r {
                    let next = parent[c]
                    parent[c] = r
                    c = next
                }
                return r
            }
            var changedMerge = true
            var passes = 0
            while changedMerge && passes < 6 {
                changedMerge = false
                passes += 1
                // Rebuild group rects per pass
                var groupRect: [Int: NormalizedRect] = [:]
                for i in 0..<boxes.count {
                    let r = find(i)
                    groupRect[r] = groupRect[r].map { unionRect($0, boxes[i].rect) } ?? boxes[i].rect
                }
                let roots = Array(groupRect.keys).sorted()
                for aIdx in 0..<roots.count {
                    let ra = roots[aIdx]
                    guard let rectA = groupRect[ra] else { continue }
                    for bIdx in (aIdx + 1)..<roots.count {
                        let rb = roots[bIdx]
                        guard let rectB = groupRect[rb] else { continue }
                        if rectsNearOrOverlapping(rectA, rectB, gap: options.mergeGapNormalized) {
                            let fa = find(ra)
                            let fb = find(rb)
                            if fa != fb {
                                parent[fb] = fa
                                changedMerge = true
                            }
                        }
                    }
                }
            }
            var grouped: [Int: NormalizedCluster] = [:]
            for i in 0..<boxes.count {
                let r = find(i)
                if let existing = grouped[r] {
                    grouped[r] = NormalizedCluster(
                        rect: unionRect(existing.rect, boxes[i].rect),
                        impact: existing.impact + boxes[i].impact,
                        meanDeltaE: max(existing.meanDeltaE, boxes[i].meanDeltaE)
                    )
                } else {
                    grouped[r] = boxes[i]
                }
            }
            boxes = Array(grouped.values)
        }

        // Rank by visual impact and compute exact regional CIE Lab metrics
        boxes.sort { $0.impact > $1.impact }
        var results: [AnnotationItem] = []

        for box in boxes {
            guard results.count < options.maxClusters else { break }
            let metrics = DiffAnalyzer.analyzeRegion(
                reference: reference,
                build: build,
                rect: box.rect,
                thresholdDeltaE: options.thresholdDeltaE,
                transform: transform,
                ignoreRegions: options.ignoreRegions,
                ignoreAntialiasing: options.ignoreAntialiasing,
                useCIEDE2000: options.useCIEDE2000,
                tokenMap: options.tokenMap
            )
            guard metrics.changedPixels > 0 else { continue }
            let pr = box.rect.pixelRect(in: contentSize)
            let tokenA = metrics.displayColorA
            let tokenB = metrics.displayColorB
            let hasNamedToken = (metrics.tokenNameA != nil || metrics.tokenNameB != nil)
            let tokenLabelA = metrics.tokenNameA.map { "\($0) (\(tokenA.displayHex))" } ?? tokenA.displayHex
            let tokenLabelB = metrics.tokenNameB.map { "\($0) (\(tokenB.displayHex))" } ?? tokenB.displayHex
            let colorWord = hasNamedToken ? "token" : "color"
            let colorWordCap = hasNamedToken ? "Token" : "Color"
            let colorShift = metrics.effectiveColorDriftDeltaE
            let hasLocalShift = metrics.formattedShift != nil

            let severity: AnnotationSeverity
            if hasLocalShift && colorShift < 4.0 {
                // Pure geometric translation (verified post-warp): always classify as spacing!
                severity = .spacing
            } else if metrics.meanDeltaE >= 22.0 || metrics.matchPercentage < 55.0 {
                severity = .critical
            } else if pr.height <= 32 || pr.width <= 32 {
                severity = .spacing
            } else {
                severity = .visual
            }

            let zone = spatialZoneLabel(for: box.rect)
            let title: String
            var note: String
            if let shiftText = metrics.formattedShift {
                if colorShift >= 6.0 {
                    title = "\(zone) shift & color"
                    note = String(
                        format: "Shifted %@ · %@ %@ → %@ (ΔE %.1f, %.0f%% match).",
                        shiftText,
                        colorWord,
                        tokenLabelA,
                        tokenLabelB,
                        colorShift,
                        metrics.matchPercentage
                    )
                } else {
                    title = "\(zone) offset (\(metrics.compactShiftBadge ?? shiftText))"
                    note = String(
                        format: "Build B element shifted %@ relative to Reference A (%.0f%% match, mean ΔE %.1f).",
                        shiftText,
                        metrics.matchPercentage,
                        metrics.meanDeltaE
                    )
                }
            } else if colorShift < 1.5 && tokenLabelA == tokenLabelB {
                title = "\(zone) visual mismatch"
                note = String(
                    format: "Layout / typography drift · %.0f%% match (mean ΔE %.1f).",
                    metrics.matchPercentage,
                    metrics.meanDeltaE
                )
            } else {
                title = colorShift >= 8.0 ? "\(zone) color / style drift" : "\(zone) visual mismatch"
                note = String(
                    format: "%@ %@ → %@ (ΔE %.1f) · %.0f%% match (mean ΔE %.1f).",
                    colorWordCap,
                    tokenLabelA,
                    tokenLabelB,
                    colorShift,
                    metrics.matchPercentage,
                    metrics.meanDeltaE
                )
            }

            if let radiusDiff = metrics.formattedCornerRadiusDiff {
                note += " Corner radius \(radiusDiff)."
            }
            if metrics.hasSignificantContrastChange,
               let cA = metrics.contrastRatioA,
               let cB = metrics.contrastRatioB {
                var contrastNote = String(
                    format: " WCAG contrast %.1f:1 (%@) → %.1f:1 (%@)",
                    cA, ColorMath.wcagRating(for: cA),
                    cB, ColorMath.wcagRating(for: cB)
                )
                if let lcA = metrics.apcaContrastA, let lcB = metrics.apcaContrastB {
                    contrastNote += String(format: " · APCA Lc %+.0f → %+.0f", lcA, lcB)
                }
                note += contrastNote + "."
            }

            results.append(AnnotationItem(
                index: results.count + 1,
                title: title,
                note: note,
                severity: severity,
                rect: box.rect,
                metrics: metrics,
                frameIndex: frameIndex
            ))
        }
        return results
    }

    private static func rectsNearOrOverlapping(_ a: NormalizedRect, _ b: NormalizedRect, gap: Double) -> Bool {
        let sepX = (a.maxX + gap < b.minX) || (b.maxX + gap < a.minX)
        let sepY = (a.maxY + gap < b.minY) || (b.maxY + gap < a.minY)
        return !sepX && !sepY
    }

    private static func unionRect(_ a: NormalizedRect, _ b: NormalizedRect) -> NormalizedRect {
        let x0 = min(a.minX, b.minX)
        let y0 = min(a.minY, b.minY)
        let x1 = max(a.maxX, b.maxX)
        let y1 = max(a.maxY, b.maxY)
        return NormalizedRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).clampedToUnit()
    }

    private static func spatialZoneLabel(for rect: NormalizedRect) -> String {
        let cx = rect.minX + rect.width * 0.5
        let cy = rect.minY + rect.height * 0.5
        let vPos = cy < 0.33 ? "Top" : (cy > 0.67 ? "Bottom" : "Middle")
        let hPos = cx < 0.35 ? "left" : (cx > 0.65 ? "right" : "center")
        if vPos == "Middle" && hPos == "center" { return "Center" }
        return "\(vPos)-\(hPos)"
    }
}
