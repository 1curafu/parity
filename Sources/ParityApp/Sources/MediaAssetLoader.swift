import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import ParityCore
import UniformTypeIdentifiers

enum MediaAssetLoader {
    static let supportedImageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "tiff", "tif", "bmp", "gif"]
    static let supportedVideoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    static let supportedHTMLExtensions: Set<String> = ["html", "htm"]

    static func loadImage(from url: URL) throws -> PixelBuffer {
        guard let buffer = PixelBuffer.loadImageFile(at: url) else {
            throw AssetError.invalidImage(url.lastPathComponent)
        }
        return buffer
    }

    /// Detects multi-frame animated GIF / WebP images and decodes them into a MotionTimeline sequence.
    static func loadAnimatedImageFramesIfMultiFrame(from url: URL, maxFrames: Int = 180) -> (frames: [CapturedFrame], fps: Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let total = CGImageSourceGetCount(source)
        guard total > 1 else { return nil }

        let step = max(1, (total + maxFrames - 1) / maxFrames)
        var frames: [CapturedFrame] = []
        var elapsed = 0.0
        var delaySum = 0.0

        for idx in stride(from: 0, to: total, by: step) {
            guard frames.count < maxFrames else { break }
            guard let cg = CGImageSourceCreateImageAtIndex(source, idx, nil),
                  let buf = PixelBuffer.from(cgImage: cg) else { continue }

            let delay = frameDelaySeconds(source: source, index: idx) * Double(step)
            frames.append(CapturedFrame(id: frames.count, timestampSeconds: elapsed, buffer: buf))
            elapsed += delay
            delaySum += delay
        }
        guard frames.count > 1 else { return nil }
        let avgDelay = max(1.0 / 60.0, delaySum / Double(frames.count))
        return (frames, min(60.0, max(1.0, 1.0 / avgDelay)))
    }

    private static func frameDelaySeconds(source: CGImageSource, index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return 0.08
        }
        if let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0.005 {
                return unclamped
            }
            if let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double, clamped > 0.005 {
                return clamped
            }
        }
        if let webp = props[kCGImagePropertyWebPDictionary] as? [CFString: Any],
           let d = webp[kCGImagePropertyWebPDelayTime] as? Double, d > 0.005 {
            return d
        }
        return 0.08
    }

    /// Fast sequential AVAssetReader video extraction supporting up to 120fps ProMotion clips,
    /// automatic memory capping (<= 1600px long edge for multi-frame clips), track orientation transform,
    /// and accurate effective FPS (no 4× fast-forward on long recordings!).
    static func loadVideoFrames(
        from url: URL,
        maxFrames: Int = 240,
        maxVideoDimension: Int = 1600
    ) async throws -> (frames: [CapturedFrame], fps: Double) {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(duration)
        guard totalSeconds.isFinite, totalSeconds > 0 else {
            throw AssetError.invalidVideo(url.lastPathComponent)
        }

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = videoTracks.first else {
            throw AssetError.invalidVideo(url.lastPathComponent)
        }

        let nominalRate = Double(try await track.load(.nominalFrameRate))
        let preferredTransform = try await track.load(.preferredTransform)
        let naturalSize = try await track.load(.naturalSize)
        let sourceFPS = (nominalRate.isFinite && nominalRate > 1.0) ? min(nominalRate, 120.0) : 30.0

        // Compute stride so we uniformly cover the clip within `maxFrames` without lying about playback FPS.
        let estimatedTotalFrames = max(1, Int((totalSeconds * sourceFPS).rounded()))
        let frameStride = max(1, Int(ceil(Double(estimatedTotalFrames) / Double(maxFrames))))

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw AssetError.invalidVideo(url.lastPathComponent)
        }
        reader.add(output)
        guard reader.startReading() else {
            throw AssetError.invalidVideo(url.lastPathComponent)
        }

        let ciContext = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        let orientedSize = naturalSize.applying(preferredTransform)
        let absW = abs(orientedSize.width)
        let absH = abs(orientedSize.height)
        let downscaleFactor: CGFloat = (max(absW, absH) > CGFloat(maxVideoDimension))
            ? (CGFloat(maxVideoDimension) / max(absW, absH))
            : 1.0

        var frames: [CapturedFrame] = []
        frames.reserveCapacity(min(estimatedTotalFrames, maxFrames))
        var rawIndex = 0

        while reader.status == .reading, frames.count < maxFrames {
            try Task.checkCancellation()
            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            defer { rawIndex += 1 }
            guard rawIndex % frameStride == 0 else { continue }
            guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }

            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            let timestamp = pts.isFinite ? max(0, pts) : (Double(frames.count) / sourceFPS)

            if preferredTransform.isIdentity && downscaleFactor >= 0.999 {
                if let buf = ScreenCaptureManager.convertToPixelBuffer(imageBuffer) {
                    frames.append(CapturedFrame(id: frames.count, timestampSeconds: timestamp, buffer: buf))
                }
            } else {
                var ciImage = CIImage(cvPixelBuffer: imageBuffer)
                if !preferredTransform.isIdentity {
                    ciImage = ciImage.transformed(by: preferredTransform.inverted())
                }
                if downscaleFactor < 0.999 {
                    ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: downscaleFactor, y: downscaleFactor))
                }
                let extent = ciImage.extent.integral
                if let cg = ciContext.createCGImage(ciImage, from: extent),
                   let buf = PixelBuffer.from(cgImage: cg) {
                    frames.append(CapturedFrame(id: frames.count, timestampSeconds: timestamp, buffer: buf))
                }
            }
        }

        reader.cancelReading()

        guard !frames.isEmpty else {
            throw AssetError.invalidVideo(url.lastPathComponent)
        }

        // Compute true effective FPS from extracted timestamps so playback speed matches real wall-clock time.
        let effectiveFPS: Double
        if frames.count >= 2 {
            let span = frames.last!.timestampSeconds - frames.first!.timestampSeconds
            if span > 0.01 {
                effectiveFPS = min(120.0, max(1.0, Double(frames.count - 1) / span))
            } else {
                effectiveFPS = max(1.0, sourceFPS / Double(frameStride))
            }
        } else {
            effectiveFPS = sourceFPS
        }

        return (frames, effectiveFPS)
    }

    /// Exports an animated GIF directly from rendered CGImage frames for GitHub PRs, Linear, and Slack.
    static func exportAnimatedGIF(frames: [CGImage], fps: Double, to url: URL) throws {
        guard !frames.isEmpty else { throw AssetError.exportFailed("No frames to export.") }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw AssetError.exportFailed("Could not create GIF destination.")
        }
        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)

        let delay = max(0.02, 1.0 / max(1.0, min(fps, 50.0)))
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFUnclampedDelayTime: delay,
                kCGImagePropertyGIFDelayTime: delay
            ]
        ]
        for cg in frames {
            CGImageDestinationAddImage(dest, cg, frameProps as CFDictionary)
        }
        guard CGImageDestinationFinalize(dest) else {
            throw AssetError.exportFailed("Failed to finalize animated GIF.")
        }
    }

    /// Exports an H.264 MP4 video directly from rendered CGImage frames for sharing 120Hz/60Hz diff sweeps.
    static func exportMP4(frames: [CGImage], fps: Double, to url: URL) async throws {
        guard let first = frames.first else { throw AssetError.exportFailed("No frames to export.") }
        let width = (first.width / 2) * 2
        let height = (first.height / 2) * 2
        guard width >= 16, height >= 16 else { throw AssetError.exportFailed("Frame size too small for MP4.") }

        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ]
        )
        writer.add(input)
        guard writer.startWriting() else {
            throw AssetError.exportFailed(writer.error?.localizedDescription ?? "Could not start MP4 writer.")
        }
        writer.startSession(atSourceTime: .zero)

        let timescale = CMTimeScale(max(1, Int(fps.rounded())))
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw AssetError.exportFailed("Missing sRGB colorspace.")
        }

        for (idx, cg) in frames.enumerated() {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            var pbOut: CVPixelBuffer?
            let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &pbOut)
            guard status == kCVReturnSuccess, let pb = pbOut else { continue }
            CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb),
               let ctx = CGContext(
                data: base,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                space: cs,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
               ) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            let pts = CMTime(value: CMTimeValue(idx), timescale: timescale)
            adaptor.append(pb, withPresentationTime: pts)
        }

        input.markAsFinished()
        await writer.finishWriting()
        if writer.status == .failed {
            throw AssetError.exportFailed(writer.error?.localizedDescription ?? "MP4 export failed.")
        }
    }

    enum AssetError: LocalizedError {
        case invalidImage(String)
        case invalidVideo(String)
        case exportFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidImage(let name): "Could not decode image file '\(name)'."
            case .invalidVideo(let name): "Could not extract video frames from '\(name)'."
            case .exportFailed(let reason): reason
            }
        }
    }
}
