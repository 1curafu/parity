import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Immutable, Sendable straight (unpremultiplied) sRGB RGBA8 CPU pixel buffer
/// (top-left origin, 4 bytes per pixel). Keeping straight sRGB guarantees exact
/// HEX readouts, accurate CIE Lab ΔE, and consistent GPU/CPU rendering even on
/// translucent UI layers and PNG prototypes.
public struct PixelBuffer: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let bytes: [UInt8]

    public var bytesPerRow: Int { width * 4 }
    public var size: PixelSize { PixelSize(width: width, height: height) }
    public var isEmpty: Bool { width == 0 || height == 0 || bytes.count < width * height * 4 }

    public init(width: Int, height: Int, bytes: [UInt8]) {
        precondition(width >= 0 && height >= 0)
        precondition(bytes.count == width * height * 4)
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    public static func solid(width: Int, height: Int, color: RGBAColor) -> PixelBuffer {
        let w = max(0, width)
        let h = max(0, height)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = color.r
            bytes[i + 1] = color.g
            bytes[i + 2] = color.b
            bytes[i + 3] = color.a
        }
        return PixelBuffer(width: w, height: h, bytes: bytes)
    }

    /// Loads an image file (PNG, JPEG, HEIC, TIFF, WebP) while honoring EXIF orientation tags.
    public static func loadImageFile(at url: URL) -> PixelBuffer? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let rawImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let orientation: Int = {
            guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let val = props[kCGImagePropertyOrientation] as? Int else {
                return 1
            }
            return val
        }()
        return from(cgImage: rawImage, exifOrientation: orientation)
    }

    /// Converts a CGImage into a straight sRGB RGBA8 PixelBuffer, optionally applying an EXIF orientation (1...8).
    public static func from(cgImage: CGImage, exifOrientation: Int = 1) -> PixelBuffer? {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else { return nil }

        let swapAxes = (exifOrientation >= 5 && exifOrientation <= 8)
        let width = swapAxes ? srcH : srcW
        let height = swapAxes ? srcW : srcH
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        let rendered: Bool = bytes.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            context.interpolationQuality = .high
            let w = CGFloat(width)
            let h = CGFloat(height)
            switch exifOrientation {
            case 2: // Flip horizontal
                context.translateBy(x: w, y: 0)
                context.scaleBy(x: -1, y: 1)
            case 3: // Rotate 180
                context.translateBy(x: w, y: h)
                context.rotate(by: .pi)
            case 4: // Flip vertical
                context.translateBy(x: 0, y: h)
                context.scaleBy(x: 1, y: -1)
            case 5: // Transpose (flip across main diagonal TL <-> BR)
                context.concatenate(CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: w, ty: h))
            case 6: // Rotate 90 CW (portrait iPhone photo)
                context.concatenate(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: h))
            case 7: // Transverse (flip across anti-diagonal TR <-> BL)
                context.concatenate(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
            case 8: // Rotate 90 CCW
                context.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: w, ty: 0))
            default:
                break
            }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: srcW, height: srcH))
            return true
        }

        guard rendered else { return nil }
        unpremultiplyInPlace(&bytes)
        return PixelBuffer(width: width, height: height, bytes: bytes)
    }

    /// Unpremultiplies premultiplied RGBA8 bytes in place to exact straight RGBA8.
    public static func unpremultiplyInPlace(_ bytes: inout [UInt8]) {
        bytes.withUnsafeMutableBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return }
            let count = buf.count
            var i = 0
            while i + 3 < count {
                let a = Int(ptr[i + 3])
                if a > 0 && a < 255 {
                    let half = a / 2
                    ptr[i] = UInt8(min(255, (Int(ptr[i]) * 255 + half) / a))
                    ptr[i + 1] = UInt8(min(255, (Int(ptr[i + 1]) * 255 + half) / a))
                    ptr[i + 2] = UInt8(min(255, (Int(ptr[i + 2]) * 255 + half) / a))
                } else if a == 0 {
                    ptr[i] = 0
                    ptr[i + 1] = 0
                    ptr[i + 2] = 0
                }
                i += 4
            }
        }
    }

    /// Returns a downscaled copy capped at `maxDimension` on the long edge (used to bound live-recording RAM).
    public func downscaled(maxDimension: Int) -> PixelBuffer {
        let cap = max(64, maxDimension)
        let longEdge = max(width, height)
        guard !isEmpty, longEdge > cap else { return self }
        let scale = Double(cap) / Double(longEdge)
        let newW = max(1, Int((Double(width) * scale).rounded()))
        let newH = max(1, Int((Double(height) * scale).rounded()))
        guard let cg = makeCGImage(), let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            return self
        }
        let bytesPerRow = newW * 4
        var outBytes = [UInt8](repeating: 0, count: newH * bytesPerRow)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let ok: Bool = outBytes.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: newW,
                    height: newH,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: newW, height: newH))
            return true
        }
        guard ok else { return self }
        Self.unpremultiplyInPlace(&outBytes)
        return PixelBuffer(width: newW, height: newH, bytes: outBytes)
    }

    public func makeCGImage() -> CGImage? {
        guard !isEmpty, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var data = Data(count: bytes.count)
        data.withUnsafeMutableBytes { dstRaw in
            bytes.withUnsafeBytes { srcRaw in
                guard let dst = dstRaw.bindMemory(to: UInt8.self).baseAddress,
                      let src = srcRaw.bindMemory(to: UInt8.self).baseAddress else { return }
                let count = bytes.count
                var i = 0
                while i + 3 < count {
                    let a = Int(src[i + 3])
                    if a == 255 {
                        dst[i] = src[i]
                        dst[i + 1] = src[i + 1]
                        dst[i + 2] = src[i + 2]
                        dst[i + 3] = 255
                    } else if a == 0 {
                        dst[i] = 0; dst[i + 1] = 0; dst[i + 2] = 0; dst[i + 3] = 0
                    } else {
                        dst[i] = UInt8((Int(src[i]) * a + 127) / 255)
                        dst[i + 1] = UInt8((Int(src[i + 1]) * a + 127) / 255)
                        dst[i + 2] = UInt8((Int(src[i + 2]) * a + 127) / 255)
                        dst[i + 3] = UInt8(a)
                    }
                    i += 4
                }
            }
        }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let bitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    public func encodePNG() -> Data? {
        guard let cgImage = makeCGImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    @inline(__always)
    public func pixel(x: Int, y: Int) -> RGBAColor {
        guard x >= 0, x < width, y >= 0, y < height else { return .clear }
        let idx = (y * width + x) * 4
        return RGBAColor(r: bytes[idx], g: bytes[idx + 1], b: bytes[idx + 2], a: bytes[idx + 3])
    }

    @inline(__always)
    public func sampleNormalized(u: Double, v: Double) -> RGBAColor {
        guard u.isFinite, v.isFinite, u >= 0, u <= 1.0, v >= 0, v <= 1.0, width > 0, height > 0 else {
            return .clear
        }
        let x = u >= 1.0 ? (width - 1) : min(max(Int((u * Double(width)).rounded(.down)), 0), width - 1)
        let y = v >= 1.0 ? (height - 1) : min(max(Int((v * Double(height)).rounded(.down)), 0), height - 1)
        return pixel(x: x, y: y)
    }

    public func crop(pixelRect: PixelRect) -> PixelBuffer? {
        guard !isEmpty, !pixelRect.isEmpty else { return nil }
        guard pixelRect.x < width, pixelRect.y < height else { return nil }
        let x0 = max(pixelRect.x, 0)
        let y0 = max(pixelRect.y, 0)
        let w = min(pixelRect.width, width - x0)
        let h = min(pixelRect.height, height - y0)
        guard w > 0, h > 0 else { return nil }

        let rowBytes = w * 4
        var out = [UInt8](repeating: 0, count: h * rowBytes)
        out.withUnsafeMutableBytes { dstRaw in
            bytes.withUnsafeBytes { srcRaw in
                guard let dstBase = dstRaw.baseAddress, let srcBase = srcRaw.baseAddress else { return }
                for row in 0..<h {
                    let srcOffset = ((y0 + row) * width + x0) * 4
                    let dstOffset = row * rowBytes
                    memcpy(dstBase.advanced(by: dstOffset), srcBase.advanced(by: srcOffset), rowBytes)
                }
            }
        }
        return PixelBuffer(width: w, height: h, bytes: out)
    }

    public func cropNormalized(_ rect: NormalizedRect) -> PixelBuffer? {
        crop(pixelRect: rect.pixelRect(in: size))
    }

    /// Extracts an aligned crop in Reference A content space, respecting trim insets,
    /// Build B offset, and Build B scale so thumbnails and AI export PNGs match the
    /// Metal comparison viewport pixel-for-pixel.
    public func extractAlignedRegion(
        rect: NormalizedRect,
        slot: SourceSlot,
        referenceSize: PixelSize,
        transform: ViewportTransform
    ) -> PixelBuffer? {
        guard !isEmpty, !referenceSize.isEmpty else { return nil }
        let contentSize = transform.contentPixelSize(referenceSize: referenceSize)
        let pixelRect = rect.clampedToUnit().pixelRect(in: contentSize)
        guard !pixelRect.isEmpty else { return nil }

        let outW = pixelRect.width
        let outH = pixelRect.height
        var out = [UInt8](repeating: 0, count: outW * outH * 4)

        for row in 0..<outH {
            let v = (Double(pixelRect.y + row) + 0.5) / Double(contentSize.height)
            for col in 0..<outW {
                let u = (Double(pixelRect.x + col) + 0.5) / Double(contentSize.width)
                let contentUV = SIMD2<Double>(u, v)
                let rawUV: SIMD2<Double> = (slot == .reference)
                    ? transform.rawUVForA(contentUV: contentUV)
                    : transform.rawUVForB(contentUV: contentUV, referenceSize: referenceSize)
                let c = sampleNormalized(u: rawUV.x, v: rawUV.y)
                let idx = (row * outW + col) * 4
                out[idx] = c.r
                out[idx + 1] = c.g
                out[idx + 2] = c.b
                out[idx + 3] = c.a
            }
        }
        return PixelBuffer(width: outW, height: outH, bytes: out)
    }
}
