import Foundation
import ParityCore

/// Direct Figma REST API frame renderer — turns any `figma.com/design/...?node-id=...` or
/// `figma.com/file/...?node-id=...` URL into an exact `@1x`/`@2x`/`@3x` sRGB `PixelBuffer`
/// with 1-click `⌘R` refresh. Zero third-party dependencies; token stays strictly local.
enum FigmaClient {
    struct ParsedLink: Equatable, Sendable {
        let fileKey: String
        let nodeId: String
        let canonicalURL: String
    }

    enum FigmaError: LocalizedError {
        case invalidURL
        case missingNodeID
        case missingToken
        case httpError(Int, String)
        case noImageReturned
        case decodeFailed

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                "Paste a valid Figma URL (figma.com/design/<fileKey>/...?node-id=1-2)."
            case .missingNodeID:
                "URL is missing 'node-id=...'. In Figma, right-click a frame → Copy link to selection."
            case .missingToken:
                "Enter your Figma Personal Access Token (Figma → Settings → Personal access tokens)."
            case .httpError(let code, let detail):
                "Figma API returned HTTP \(code): \(detail)"
            case .noImageReturned:
                "Figma could not render that node ID. Confirm the frame exists and your token has read access."
            case .decodeFailed:
                "Failed to decode PNG returned by Figma."
            }
        }
    }

    static func parseURL(_ raw: String) throws -> ParsedLink {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased(),
              host == "figma.com" || host.hasSuffix(".figma.com") else {
            throw FigmaError.invalidURL
        }
        let segments = url.pathComponents.filter { $0 != "/" }
        // Matches /design/<key>/..., /file/<key>/..., /proto/<key>/..., /board/<key>/...
        guard segments.count >= 2,
              ["design", "file", "proto", "board"].contains(segments[0].lowercased()),
              !segments[1].isEmpty else {
            throw FigmaError.invalidURL
        }
        let fileKey = segments[1]

        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let rawNode = comps?.queryItems?.first(where: { $0.name.lowercased() == "node-id" })?.value,
              !rawNode.isEmpty else {
            throw FigmaError.missingNodeID
        }
        // Figma URLs use `12-34` while REST API accepts `12:34`
        let normalizedNode = rawNode.replacingOccurrences(of: "-", with: ":")
        return ParsedLink(fileKey: fileKey, nodeId: normalizedNode, canonicalURL: trimmed)
    }

    static func fetchFrame(
        fileKey: String,
        nodeId: String,
        scale: Double = 2.0,
        token: String
    ) async throws -> (buffer: PixelBuffer, label: String) {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else { throw FigmaError.missingToken }

        let safeScale = max(1.0, min(4.0, scale))
        var comps = URLComponents(string: "https://api.figma.com/v1/images/\(fileKey)")!
        comps.queryItems = [
            URLQueryItem(name: "ids", value: nodeId),
            URLQueryItem(name: "format", value: "png"),
            URLQueryItem(name: "scale", value: String(format: "%.0f", safeScale))
        ]
        var req = URLRequest(url: comps.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue(cleanToken, forHTTPHeaderField: "X-Figma-Token")

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = String(data: data, encoding: .utf8)?.prefix(160) ?? "Unauthorized"
            throw FigmaError.httpError(http.statusCode, String(msg))
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = json["images"] as? [String: Any],
              let imageURLStr = (images[nodeId] as? String) ?? images.values.compactMap({ $0 as? String }).first,
              let imageURL = URL(string: imageURLStr) else {
            throw FigmaError.noImageReturned
        }

        let (imgData, imgResp) = try await URLSession.shared.data(from: imageURL)
        if let http = imgResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw FigmaError.httpError(http.statusCode, "Image CDN download failed")
        }

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("parity-figma-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        try imgData.write(to: tmpURL, options: .atomic)
        guard let buf = PixelBuffer.loadImageFile(at: tmpURL) else {
            throw FigmaError.decodeFailed
        }
        return (buf, "Figma \(nodeId) @\(Int(safeScale))x")
    }
}
