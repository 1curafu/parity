import ParityCore
import Testing

@Suite("MotionTimeline")
struct MotionTimelineTests {
    @Test("Auto-align motion start detects delayed Track B onset and computes exact offset")
    func autoAlignDetectsDelayedMotion() {
        let staticColor = RGBAColor(r: 16, g: 18, b: 24)
        let activeColor = RGBAColor(r: 56, g: 189, b: 248)

        let framesA = (0..<12).map { i in
            let color = i < 3 ? staticColor : activeColor
            return CapturedFrame(
                id: i,
                timestampSeconds: Double(i) / 60.0,
                buffer: PixelBuffer.solid(width: 32, height: 32, color: color)
            )
        }
        let framesB = (0..<12).map { i in
            let color = i < 6 ? staticColor : activeColor
            return CapturedFrame(
                id: i,
                timestampSeconds: Double(i) / 60.0,
                buffer: PixelBuffer.solid(width: 32, height: 32, color: color)
            )
        }

        var timeline = MotionTimeline(framesA: framesA, framesB: framesB, fps: 60)
        let result = timeline.autoAlignMotionStart()

        #expect(result == MotionAlignmentResult(motionStartA: 3, motionStartB: 6, computedOffsetB: 3))
        #expect(timeline.frameOffsetB == 3)
        #expect(timeline.currentFrame == 3)

        let pair = timeline.currentPair()
        #expect(pair.a?.id == 3)
        #expect(pair.b?.id == 6)
    }

    @Test("Step wraps cleanly inside optional A-B loop range")
    func stepWrapsWithinLoop() {
        let frames = (0..<10).map { i in
            CapturedFrame(
                id: i,
                timestampSeconds: Double(i) / 60.0,
                buffer: PixelBuffer.solid(width: 8, height: 8, color: .black)
            )
        }
        var timeline = MotionTimeline(
            framesA: frames,
            framesB: frames,
            fps: 60,
            currentFrame: 4,
            loopStart: 2,
            loopEnd: 5
        )
        timeline.step(by: 1)
        #expect(timeline.currentFrame == 5)
        timeline.step(by: 1)
        #expect(timeline.currentFrame == 2)
        timeline.step(by: -1)
        #expect(timeline.currentFrame == 5)
    }
}
