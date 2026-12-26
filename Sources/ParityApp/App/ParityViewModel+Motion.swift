import ParityCore
import QuartzCore
import SwiftUI

/// Playing and measuring movement.
extension ParityViewModel {
    func togglePlaying() {
        guard hasMotion else { return }
        if isPlaying { return stopPlaying() }
        if stage != .motion { stage = .motion }
        // Playing again from the end starts over.
        if timeline.currentFrame >= (timeline.loopEnd ?? timeline.maxFrameIndex) { seek(to: timeline.loopStart ?? 0) }
        playbackAccumulator = 0
        lastPlaybackTick = CACurrentMediaTime()
        isPlaying = true
    }

    func stopPlaying() {
        guard isPlaying else { return }
        isPlaying = false
        refreshLoupe()
    }

    func advancePlayback(at now: CFTimeInterval) {
        defer { lastPlaybackTick = now }
        playbackAccumulator += min(0.1, max(0, now - lastPlaybackTick)) * timeline.fps * playbackSpeed
        let steps = Int(playbackAccumulator)
        guard steps > 0 else { return }
        playbackAccumulator -= Double(steps)
        let end = timeline.loopEnd ?? timeline.maxFrameIndex
        let isLooping = timeline.loopStart != nil || timeline.loopEnd != nil
        if !isLooping, timeline.currentFrame + steps >= end {
            seek(to: end)
            stopPlaying()
        } else {
            timeline.step(by: steps)
            showFrame()
        }
    }

    func seek(to frame: Int) {
        guard timeline.hasFrames else { return }
        timeline.seek(to: frame)
        showFrame()
        if !isPlaying { refreshLoupe() }
    }

    func stepFrame(_ delta: Int) {
        guard hasMotion else { return }
        stopPlaying()
        seek(to: min(max(timeline.currentFrame + delta, 0), timeline.maxFrameIndex))
    }

    private func showFrame() {
        let pair = timeline.currentPair()
        if let frame = pair.a {
            shownA = frame.buffer
            renderer.upload(pixelBuffer: frame.buffer, to: .reference)
        }
        if let frame = pair.b {
            shownB = frame.buffer
            renderer.upload(pixelBuffer: frame.buffer, to: .build)
        }
        syncRenderer()
    }

    func showRestingPictures() {
        shownA = nil
        shownB = nil
        if let bufferA { renderer.upload(pixelBuffer: bufferA, to: .reference) }
        if let bufferB { renderer.upload(pixelBuffer: bufferB, to: .build) }
        syncRenderer()
    }

    /// Where the moving part of one side is on the frame that is shown.
    func movingRect(_ slot: SourceSlot) -> NormalizedRect? {
        let bounds = slot == .reference ? movingA : movingB
        guard !bounds.isEmpty, let size = bufferA?.size else { return nil }
        let frame = min(max(timeline.currentFrame + (slot == .build ? timeline.frameOffsetB : 0), 0), bounds.count - 1)
        return bounds[frame].map { transform.contentRect(ofRaw: $0, slot: slot, referenceSize: size) }
    }

    func measureMotion() {
        motionTask?.cancel()
        guard timeline.framesA.count > 1, timeline.framesB.count > 1 else {
            motion = nil
            divergence = []
            movingA = []
            movingB = []
            return
        }
        let timeline = timeline
        motionTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                (MotionDifference.measure(in: timeline), timeline.frameDivergenceCurve(sampleGrid: 32),
                 MotionTimeline.movingBounds(in: timeline.framesA), MotionTimeline.movingBounds(in: timeline.framesB))
            }.value
            guard !Task.isCancelled, let self else { return }
            self.motion = result.0
            self.movingA = result.2
            self.movingB = result.3
            self.syncRenderer()
            self.startEasing()
            withAnimation(Motion.panel) { self.divergence = result.1 }
        }
    }

    func jumpToWorstFrame() {
        guard let peak = divergence.indices.max(by: { divergence[$0] < divergence[$1] }) else { return }
        if stage != .motion { stage = .motion }
        stopPlaying()
        seek(to: peak)
    }

    /// Where a frame is in time, for people: "0.21 s".
    func seconds(at frame: Int) -> String { String(format: "%.2f s", Double(frame) / max(timeline.fps, 1)) }

    // MARK: Loop and offset

    func setLoopStart() {
        timeline.loopStart = timeline.currentFrame
        if let end = timeline.loopEnd, end <= timeline.currentFrame { timeline.loopEnd = nil }
    }

    func setLoopEnd() {
        timeline.loopEnd = timeline.currentFrame
        if let start = timeline.loopStart, start >= timeline.currentFrame { timeline.loopStart = nil }
    }

    func clearLoop() {
        timeline.loopStart = nil
        timeline.loopEnd = nil
    }

    func shiftBuildFrames(_ delta: Int) {
        timeline.frameOffsetB += delta
        showFrame()
        remeasureCurve()
    }

    func toggleStartsTogether() {
        if timeline.frameOffsetB != 0 { timeline.frameOffsetB = 0 } else { timeline.frameOffsetB = motion?.delayFrames ?? 0 }
        showFrame()
        remeasureCurve()
    }

    func remeasureCurve() {
        let timeline = timeline
        Task { [weak self] in
            let curve = await Task.detached(priority: .userInitiated) { timeline.frameDivergenceCurve(sampleGrid: 32) }.value
            guard let self, self.timeline.frameOffsetB == timeline.frameOffsetB else { return }
            withAnimation(Motion.panel) { self.divergence = curve }
        }
    }
}
