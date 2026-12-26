import Foundation

/// What can be measured about motion from pictures: when each side starts to move. Curves and durations are not measured, so they are not here.
public struct MotionDifference: Equatable, Sendable {
    public var designStart: Int
    public var buildStart: Int
    public var fps: Double

    public init(designStart: Int, buildStart: Int, fps: Double) {
        self.designStart = designStart
        self.buildStart = buildStart
        self.fps = fps.isFinite && fps > 0 ? fps : 60
    }

    public var delayFrames: Int { buildStart - designStart }
    public var delayMilliseconds: Int { Int((Double(delayFrames) / fps * 1000).rounded()) }
    public func milliseconds(atFrame frame: Int) -> Int { Int((Double(frame) / fps * 1000).rounded()) }

    public func swapped() -> MotionDifference {
        MotionDifference(designStart: buildStart, buildStart: designStart, fps: fps)
    }

    /// Nil when either side never clearly starts, or when both start on the same frame.
    /// A manual frame offset plays no part: the pictures' own timing is what is reported.
    public static func measure(in timeline: MotionTimeline) -> MotionDifference? {
        guard timeline.framesA.count > 1, timeline.framesB.count > 1,
              let a = MotionTimeline.detectMotionStart(in: timeline.framesA),
              let b = MotionTimeline.detectMotionStart(in: timeline.framesB),
              a != b
        else { return nil }
        return MotionDifference(designStart: a, buildStart: b, fps: timeline.fps)
    }
}
