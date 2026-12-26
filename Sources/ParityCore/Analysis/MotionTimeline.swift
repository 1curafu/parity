import Foundation

public struct CapturedFrame: Identifiable, Equatable, Sendable {
    public let id: Int
    public let timestampSeconds: Double
    public let buffer: PixelBuffer

    public init(id: Int, timestampSeconds: Double, buffer: PixelBuffer) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.buffer = buffer
    }
}

public struct MotionAlignmentResult: Equatable, Sendable {
    public let motionStartA: Int
    public let motionStartB: Int
    public let computedOffsetB: Int

    public init(motionStartA: Int, motionStartB: Int, computedOffsetB: Int) {
        self.motionStartA = motionStartA
        self.motionStartB = motionStartB
        self.computedOffsetB = computedOffsetB
    }
}

/// Synchronized dual-track frame timeline for 120Hz motion & spring comparison.
public struct MotionTimeline: Equatable, Sendable {
    public var framesA: [CapturedFrame]
    public var framesB: [CapturedFrame]
    public var fps: Double
    /// Frame offset added when sampling Track B: `indexB = currentFrame + frameOffsetB`.
    public var frameOffsetB: Int
    public var currentFrame: Int
    public var loopStart: Int?
    public var loopEnd: Int?

    public init(
        framesA: [CapturedFrame] = [],
        framesB: [CapturedFrame] = [],
        fps: Double = 60.0,
        frameOffsetB: Int = 0,
        currentFrame: Int = 0,
        loopStart: Int? = nil,
        loopEnd: Int? = nil
    ) {
        self.framesA = framesA
        self.framesB = framesB
        self.fps = fps.isFinite ? max(1.0, fps) : 60.0
        self.frameOffsetB = frameOffsetB
        let maxIdx = max(0, max(framesA.count, framesB.count) - 1)
        self.currentFrame = min(max(0, currentFrame), maxIdx)
        self.loopStart = loopStart.map { min(max(0, $0), maxIdx) }
        self.loopEnd = loopEnd.map { min(max(0, $0), maxIdx) }
    }

    public var hasFrames: Bool {
        !framesA.isEmpty || !framesB.isEmpty
    }

    public var frameCount: Int {
        max(framesA.count, framesB.count)
    }

    public var maxFrameIndex: Int {
        max(0, frameCount - 1)
    }

    public var durationSeconds: Double {
        guard frameCount > 1 else { return 0 }
        return Double(frameCount - 1) / fps
    }

    public var currentTimeSeconds: Double {
        Double(currentFrame) / fps
    }

    public func currentPair() -> (a: CapturedFrame?, b: CapturedFrame?) {
        framePair(at: currentFrame)
    }

    public func framePair(at index: Int) -> (a: CapturedFrame?, b: CapturedFrame?) {
        let a: CapturedFrame? = framesA.isEmpty ? nil : framesA[clampIndex(index, count: framesA.count)]
        let bIndex = index + frameOffsetB
        let b: CapturedFrame? = framesB.isEmpty ? nil : framesB[clampIndex(bIndex, count: framesB.count)]
        return (a, b)
    }

    public mutating func step(by delta: Int) {
        guard frameCount > 0 else { return }
        let rawLower = min(max(0, loopStart ?? 0), maxFrameIndex)
        let rawUpper = min(max(0, loopEnd ?? maxFrameIndex), maxFrameIndex)
        let lower = min(rawLower, rawUpper)
        let upper = max(rawLower, rawUpper)
        let rangeLen = max(1, upper - lower + 1)

        let offsetInLoop = ((currentFrame - lower) + delta) % rangeLen
        let normalized = offsetInLoop < 0 ? (offsetInLoop + rangeLen) : offsetInLoop
        currentFrame = lower + normalized
    }

    public mutating func seek(to index: Int) {
        guard frameCount > 0 else {
            currentFrame = 0
            return
        }
        currentFrame = clampIndex(index, count: frameCount)
    }

    /// Detects the first frame index where pixel content meaningfully moves away from frame 0,
    /// using a capped lower-decile noise floor so H.264 jitter doesn't false-trigger while
    /// continuous-motion clips still detect frame 1 accurately.
    public static func detectMotionStart(
        in frames: [CapturedFrame],
        threshold: Double = 0.0025
    ) -> Int? {
        guard frames.count >= 2 else { return nil }
        let baseline = frames[0].buffer
        var scoresFromZero: [Double] = []
        scoresFromZero.reserveCapacity(frames.count - 1)
        var stepScores: [Double] = []
        stepScores.reserveCapacity(frames.count - 1)

        for i in 1..<frames.count {
            scoresFromZero.append(DiffAnalyzer.frameChangeScore(previous: baseline, current: frames[i].buffer))
            stepScores.append(DiffAnalyzer.frameChangeScore(previous: frames[i - 1].buffer, current: frames[i].buffer))
        }

        // Estimate static compression noise floor from the quietest 12% of deltas, capped at 0.012
        // so continuously moving clips don't inflate the threshold and suppress onset detection.
        let sortedSteps = stepScores.sorted()
        let quietIdx = min(sortedSteps.count - 1, max(0, sortedSteps.count / 8))
        let noiseFloor = min(0.012, sortedSteps[quietIdx])
        let adaptiveThreshold = max(threshold, noiseFloor * 3.5)

        for i in 0..<scoresFromZero.count {
            if scoresFromZero[i] >= adaptiveThreshold {
                if noiseFloor > 0.0005 {
                    let sustained = (i + 1 < scoresFromZero.count) && (scoresFromZero[i + 1] >= adaptiveThreshold)
                    let strong = scoresFromZero[i] >= adaptiveThreshold * 1.8
                    guard sustained || strong else { continue }
                }
                return i + 1
            }
        }
        return nil
    }

    /// Finds the motion onset in both tracks and sets `frameOffsetB` so they trigger simultaneously.
    @discardableResult
    public mutating func autoAlignMotionStart(threshold: Double = 0.0025) -> MotionAlignmentResult? {
        guard let startA = Self.detectMotionStart(in: framesA, threshold: threshold),
              let startB = Self.detectMotionStart(in: framesB, threshold: threshold) else {
            return nil
        }
        let offset = startB - startA
        self.frameOffsetB = offset
        self.currentFrame = clampIndex(startA, count: frameCount)
        return MotionAlignmentResult(
            motionStartA: startA,
            motionStartB: startB,
            computedOffsetB: offset
        )
    }

    /// Computes per-frame visual divergence [0, 1] across the overlapping timeline window
    /// (excluding frozen overhang beyond Track B's true bounds so Sync Start peaks stay crisp).
    public func frameDivergenceCurve(sampleGrid: Int = 36) -> [Double] {
        guard frameCount > 0, !framesA.isEmpty, !framesB.isEmpty else { return [] }
        var curve: [Double] = []
        curve.reserveCapacity(frameCount)
        for i in 0..<frameCount {
            let bIndex = i + frameOffsetB
            if i >= framesA.count || bIndex < 0 || bIndex >= framesB.count {
                curve.append(0)
                continue
            }
            let a = framesA[i].buffer
            let b = framesB[bIndex].buffer
            curve.append(DiffAnalyzer.frameChangeScore(previous: a, current: b, sampleGrid: sampleGrid))
        }
        return curve
    }

    /// Returns the frame index with the highest divergence between Track A and Track B.
    public func peakDivergenceFrame(sampleGrid: Int = 36) -> Int? {
        let curve = frameDivergenceCurve(sampleGrid: sampleGrid)
        guard let maxVal = curve.max(), maxVal > 0 else { return nil }
        return curve.firstIndex(of: maxVal)
    }

    /// Where the moving part of one side is on every frame. What moves differs from the first frame and from
    /// the last one, so its place is where both areas overlap. Nothing on frames where nothing moves yet.
    public static func movingBounds(in frames: [CapturedFrame], grid: Int = 120) -> [NormalizedRect?] {
        guard let first = frames.first?.buffer, let last = frames.last?.buffer, frames.count > 1, !first.isEmpty else { return frames.map { _ in nil } }
        let columns = min(grid, first.width), rows = min(max(1, Int(Double(grid) * Double(first.height) / Double(max(1, first.width)))), grid * 3, first.height)
        func samples(_ buffer: PixelBuffer) -> [RGBAColor] {
            (0..<rows).flatMap { y in (0..<columns).map { x in buffer.sampleNormalized(u: (Double(x) + 0.5) / Double(columns), v: (Double(y) + 0.5) / Double(rows)) } }
        }
        func bounds(_ a: [RGBAColor], _ b: [RGBAColor]) -> NormalizedRect? {
            var left = columns, right = -1, top = rows, bottom = -1
            for y in 0..<rows {
                for x in 0..<columns {
                    let p = a[y * columns + x], q = b[y * columns + x]
                    guard abs(Int(p.r) - Int(q.r)) + abs(Int(p.g) - Int(q.g)) + abs(Int(p.b) - Int(q.b)) > 12 else { continue }
                    left = min(left, x)
                    right = max(right, x)
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
            guard right >= left else { return nil }
            return NormalizedRect(
                x: Double(left) / Double(columns), y: Double(top) / Double(rows),
                width: Double(right - left + 1) / Double(columns), height: Double(bottom - top + 1) / Double(rows)
            )
        }
        let start = samples(first), end = samples(last)
        return frames.map { frame in
            let now = samples(frame.buffer)
            guard let moved = bounds(now, start) else { return nil }
            guard let left = bounds(now, end) else { return moved }
            let x = max(moved.minX, left.minX), y = max(moved.minY, left.minY)
            let width = min(moved.maxX, left.maxX) - x, height = min(moved.maxY, left.maxY) - y
            return width > 0 && height > 0 ? NormalizedRect(x: x, y: y, width: width, height: height) : moved
        }
    }

    private func clampIndex(_ index: Int, count: Int) -> Int {
        min(max(index, 0), max(0, count - 1))
    }
}
