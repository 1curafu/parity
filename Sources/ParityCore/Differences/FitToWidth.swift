import Foundation

/// Pictures of the same screen often differ in height: a longer page, or a status bar cut off.
/// Stretching one to the other would make every line below the first change look different, so
/// the longer one is cut at the bottom and both keep their proportions.
public enum FitToWidth {
    public enum Longer: Sendable { case design, build }

    public static func trims(design: PixelSize, build: PixelSize) -> (design: TrimInsets, build: TrimInsets, longer: Longer)? {
        guard !design.isEmpty, !build.isEmpty else { return nil }
        // Height each picture has when both are drawn equally wide.
        let designHeight = Double(design.height) / Double(design.width)
        let buildHeight = Double(build.height) / Double(build.width)
        let ratio = designHeight / buildHeight
        guard abs(ratio - 1) > 0.004 else { return nil }
        if ratio > 1 {
            let cut = 1 - 1 / ratio
            return cut <= 0.45 ? (TrimInsets(bottom: cut), .zero, .design) : nil
        }
        let cut = 1 - ratio
        return cut <= 0.45 ? (.zero, TrimInsets(bottom: cut), .build) : nil
    }
}
