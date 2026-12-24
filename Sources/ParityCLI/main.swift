import Foundation
import ParityCore

private let parityCLIVersion = "1.0.0" // x-release-please-version

private func printUsage() {
    let text = """
    parity \(parityCLIVersion) — Headless CIE Lab visual diff, batch CI runner, interactive HTML & AI report generator

    USAGE:
      parity diff <reference> <build> [options]
      parity batch <reference-dir> <build-dir> [options]
      parity open <reference> <build> [--mode <m>] [--auto-align] [--auto-scan] [--tokens <spec>] [--print-url]
      parity open demo [--tokens <file|tailwind>] [--print-url]
      parity mcp
      parity demo [--out <dir>] [--tokens <file|tailwind>] [--format <fmt>]

    SOURCES (diff):
      Local PNG/JPEG/HEIC/TIFF/WebP, http(s):// URL, or simulator://booted (clean iOS Simulator)

    OPTIONS:
      --threshold <float>     CIE Lab ΔE threshold (default: 2.5; 0 = exact pixel match)
      --ciede2000             Use CIEDE2000 (ΔE00) across global metrics, Auto-Scan & heatmap
      --exact                 Full-resolution 1:1 pixel scan (disables large-image striding)
      --ignore-aa             Ignore 1px antialiasing / font-hinting edge pixels
      --ignore <x,y,w,h>      Exclude normalized [0..1] or pixel rect (repeatable)
      --tokens <file|tailwind> Map colors to design tokens (244-color Tailwind, W3C DTCG, JSON, or .css)
      --viewport <WxH>        Logical viewport for URL capture (default: 1440x900)
      --scale <float>         Pixel density for URL capture (default: 2.0)
      --auto-align            Automatically estimate and compensate 2D pixel shift
      --auto-detect           Automatically detect and annotate visual defect clusters (--auto-scan alias)
      --max-defects <int>     Max auto-detected defect clusters (default: 8)
      --mode <mode>           (open) Initial viewport mode: split | onion | diff | side-by-side
      --print-url             (open) Print the parity:// deep-link URL without launching Parity.app
      --update-baselines      (batch) Copy new/changed build images into <reference-dir>
      --out <dir>             Write full AI bundle (DIFF_REPORT.md, standalone report.html, JSON, JUnit, crops)
      --fail-under <pct>      Exit with code 2 if Match % is below this threshold (0..100)
      --format <fmt>          Output format: text | json | sarif | junit | markdown (default: text)
      --json                  Shorthand for --format json
      -v, --version           Print version
      -h, --help              Show this help
    """
    print(text)
}

private enum OutputFormat: String {
    case text
    case json
    case sarif
    case junit
    case markdown
}

private enum CLIError: LocalizedError {
    case usage(String)
    case loadFailed(String)

    var errorDescription: String? {
        switch self {
        case .usage(let msg): msg
        case .loadFailed(let path): "Could not load image at '\(path)'."
        }
    }
}

private struct ParsedOptions {
    var threshold = 2.5
    var useCIEDE2000 = false
    var exactScan = false
    var ignoreAA = false
    var ignoreSpecs: [String] = []
    var tokensSpec: String?
    var autoAlign = false
    var autoDetect = false
    var maxDefects = 8
    var viewportWidth = 1440
    var viewportHeight = 900
    var viewportScale = 2.0
    var openMode: String?
    var printURLOnly = false
    var updateBaselines = false
    var outDirPath: String?
    var failUnder: Double?
    var format: OutputFormat = .text
    var positional: [String] = []
}

private func parseIgnoreSpec(_ spec: String, imageSize: PixelSize) throws -> IgnoreRegion {
    let parts = spec.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    guard parts.count == 4, parts.allSatisfy(\.isFinite) else {
        throw CLIError.usage("Invalid --ignore '\(spec)'. Expected x,y,w,h (normalized 0..1 or pixels).")
    }
    let isPixelCoords = parts.contains { $0 > 1.0 }
    if isPixelCoords {
        guard !imageSize.isEmpty else {
            throw CLIError.usage("Cannot convert pixel --ignore coords on an empty image.")
        }
        let rect = NormalizedRect(
            x: parts[0] / Double(imageSize.width),
            y: parts[1] / Double(imageSize.height),
            width: parts[2] / Double(imageSize.width),
            height: parts[3] / Double(imageSize.height)
        )
        return IgnoreRegion(rect: rect, label: "CLI Ignore (\(spec))")
    }
    return IgnoreRegion(
        rect: NormalizedRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3]),
        label: "CLI Ignore (\(spec))"
    )
}

private func loadTokenMap(spec: String?) throws -> DesignTokenMap? {
    guard let spec, !spec.isEmpty else { return nil }
    if spec.lowercased() == "tailwind" {
        return DesignTokenMap.tailwindPreset
    }
    let url = URL(fileURLWithPath: spec)
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw CLIError.usage("Token map file not found at '\(spec)'.")
    }
    return try DesignTokenMap.load(from: url)
}

private func collectImageRelativePaths(in rootURL: URL) -> [String] {
    let fm = FileManager.default
    let allowedExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "tif", "tiff", "heic", "bmp"]
    let standardizedRoot = rootURL.standardizedFileURL.path
    guard let enumerator = fm.enumerator(
        at: rootURL.standardizedFileURL,
        includingPropertiesForKeys: [.isRegularFileKey],
        options: [.skipsHiddenFiles]
    ) else {
        return []
    }

    var results: [String] = []
    for case let fileURL as URL in enumerator {
        guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]),
              values.isRegularFile == true else { continue }
        let ext = fileURL.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else { continue }
        let fullPath = fileURL.standardizedFileURL.path
        if fullPath.hasPrefix(standardizedRoot + "/") {
            results.append(String(fullPath.dropFirst(standardizedRoot.count + 1)))
        } else {
            results.append(fileURL.lastPathComponent)
        }
    }
    return results.sorted()
}

private func sanitizeSubfolderName(_ relativePath: String) -> String {
    let noExt = (relativePath as NSString).deletingPathExtension
    let mapped = noExt.map { ch -> Character in
        if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" { return ch }
        return "_"
    }
    let clean = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    return clean.isEmpty ? "screen" : clean
}

private func uniqueSubfolderName(for relativePath: String, used: inout Set<String>) -> String {
    let base = sanitizeSubfolderName(relativePath)
    if used.insert(base).inserted {
        return base
    }
    let ext = ((relativePath as NSString).pathExtension).lowercased()
    if !ext.isEmpty {
        let withExt = "\(base)_\(ext)"
        if used.insert(withExt).inserted {
            return withExt
        }
    }
    var suffix = 2
    while true {
        let candidate = "\(base)-\(suffix)"
        if used.insert(candidate).inserted {
            return candidate
        }
        suffix += 1
    }
}

private func resolveDeepLinkTarget(_ raw: String) -> String {
    let lower = raw.lowercased()
    if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("file://") {
        return raw
    }
    return URL(fileURLWithPath: raw).standardizedFileURL.path
}

private func runOpen(options: ParsedOptions) throws -> Int32 {
    var components = URLComponents()
    components.scheme = "parity"
    var items: [URLQueryItem] = []

    if options.positional.count == 1 && options.positional[0].lowercased() == "demo" {
        components.host = "demo"
    } else if options.positional.count == 2 {
        components.host = "compare"
        items.append(URLQueryItem(name: "a", value: resolveDeepLinkTarget(options.positional[0])))
        items.append(URLQueryItem(name: "b", value: resolveDeepLinkTarget(options.positional[1])))
        if let mode = options.openMode {
            items.append(URLQueryItem(name: "mode", value: mode))
        }
        if options.autoAlign {
            items.append(URLQueryItem(name: "autoAlign", value: "1"))
        }
        if options.autoDetect {
            items.append(URLQueryItem(name: "autoScan", value: "1"))
        }
    } else {
        throw CLIError.usage("Usage: parity open <reference> <build> [--mode split|onion|diff|side-by-side] [--auto-align] [--auto-scan] [--tokens <spec>] [--print-url]\n       parity open demo [--tokens <spec>] [--print-url]")
    }

    if let spec = options.tokensSpec, !spec.isEmpty {
        let resolvedSpec = spec.lowercased() == "tailwind" ? "tailwind" : resolveDeepLinkTarget(spec)
        items.append(URLQueryItem(name: "tokens", value: resolvedSpec))
    }
    if !items.isEmpty {
        components.queryItems = items
    }

    guard let deepLinkURL = components.url else {
        throw CLIError.usage("Failed to construct parity:// deep-link URL.")
    }

    if options.printURLOnly {
        print(deepLinkURL.absoluteString)
        return 0
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = [deepLinkURL.absoluteString]
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        throw CLIError.usage("Failed to launch Parity.app for URL '\(deepLinkURL.absoluteString)' (exit \(process.terminationStatus)).")
    }
    print("Opened in Parity.app: \(deepLinkURL.absoluteString)")
    return 0
}

struct BatchExecutionResult {
    let cases: [AIPromptExporter.BatchCaseResult]
    let sarifResults: [[String: Any]]
    let updatedBaselines: [String]
    let junitXML: String
    let failedCount: Int
    let passedCount: Int
}

enum BatchRunner {
    static func execute(
        refDirPath: String,
        buildDirPath: String,
        threshold: Double,
        useCIEDE2000: Bool,
        exactScan: Bool,
        ignoreAA: Bool,
        ignoreSpecs: [String],
        autoAlign: Bool,
        autoDetect: Bool,
        maxDefects: Int,
        updateBaselines: Bool,
        failUnder: Double?,
        outDirPath: String?,
        tokenMap: DesignTokenMap?
    ) throws -> BatchExecutionResult {
        let fm = FileManager.default
        let refRoot = URL(fileURLWithPath: refDirPath, isDirectory: true)
        let buildRoot = URL(fileURLWithPath: buildDirPath, isDirectory: true)

        var isRefDir: ObjCBool = false
        var isBuildDir: ObjCBool = false
        guard fm.fileExists(atPath: buildRoot.path, isDirectory: &isBuildDir), isBuildDir.boolValue else {
            throw CLIError.usage("Build directory not found: '\(buildRoot.path)'.")
        }
        if !fm.fileExists(atPath: refRoot.path, isDirectory: &isRefDir) {
            if updateBaselines {
                try fm.createDirectory(at: refRoot, withIntermediateDirectories: true)
                isRefDir = true
            } else {
                throw CLIError.usage("Reference directory not found: '\(refRoot.path)'.")
            }
        } else if !isRefDir.boolValue {
            throw CLIError.usage("Reference path is not a directory: '\(refRoot.path)'.")
        }

        let refPaths = Set(collectImageRelativePaths(in: refRoot))
        let buildPaths = Set(collectImageRelativePaths(in: buildRoot))
        let allRelative = Array(refPaths.union(buildPaths)).sorted()
        guard !allRelative.isEmpty else {
            throw CLIError.usage("No image files (.png, .jpg, .webp, .heic, .tiff) found in reference or build directories.")
        }

        let outRootURL = outDirPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let outRootURL {
            try fm.createDirectory(at: outRootURL, withIntermediateDirectories: true)
        }

        let effectiveFailUnder = failUnder ?? 100.0
        var cases: [AIPromptExporter.BatchCaseResult] = []
        var sarifResults: [[String: Any]] = []
        var updatedBaselines: [String] = []
        var usedSubfolders: Set<String> = []

        for rel in allRelative {
            let tStart = Date()
            let refURL = refRoot.appendingPathComponent(rel)
            let buildURL = buildRoot.appendingPathComponent(rel)
            let hasRef = refPaths.contains(rel)
            let hasBuild = buildPaths.contains(rel)

            if !hasRef && hasBuild {
                if updateBaselines {
                    try fm.createDirectory(at: refURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? fm.removeItem(at: refURL)
                    try fm.copyItem(at: buildURL, to: refURL)
                    updatedBaselines.append(rel)
                    cases.append(.init(
                        relativePath: rel,
                        status: "updated",
                        matchPercentage: 100,
                        meanDeltaE: 0,
                        ssim: 1,
                        defectCount: 0,
                        failureMessage: nil,
                        durationSeconds: Date().timeIntervalSince(tStart)
                    ))
                } else {
                    let msg = "Missing baseline reference image for '\(rel)'."
                    cases.append(.init(
                        relativePath: rel,
                        status: "missing_reference",
                        matchPercentage: 0,
                        meanDeltaE: 100,
                        ssim: 0,
                        defectCount: 1,
                        failureMessage: msg,
                        durationSeconds: Date().timeIntervalSince(tStart)
                    ))
                    sarifResults.append([
                        "ruleId": "parity/missing-baseline",
                        "level": "error",
                        "message": ["text": msg],
                        "locations": [["physicalLocation": ["artifactLocation": ["uri": rel]]]]
                    ])
                }
                continue
            }

            if hasRef && !hasBuild {
                let msg = "Missing build image for baseline '\(rel)'."
                cases.append(.init(
                    relativePath: rel,
                    status: "missing_build",
                    matchPercentage: 0,
                    meanDeltaE: 100,
                    ssim: 0,
                    defectCount: 1,
                    failureMessage: msg,
                    durationSeconds: Date().timeIntervalSince(tStart)
                ))
                sarifResults.append([
                    "ruleId": "parity/missing-build",
                    "level": "error",
                    "message": ["text": msg],
                    "locations": [["physicalLocation": ["artifactLocation": ["uri": rel]]]]
                ])
                continue
            }

            guard let refBuf = PixelBuffer.loadImageFile(at: refURL) else {
                throw CLIError.loadFailed(refURL.path)
            }
            guard let buildBuf = PixelBuffer.loadImageFile(at: buildURL) else {
                throw CLIError.loadFailed(buildURL.path)
            }

            let ignoreRegions = try ignoreSpecs.map { try parseIgnoreSpec($0, imageSize: refBuf.size) }
            var transform = ViewportTransform.identity
            if autoAlign {
                let aligned = SpatialAligner.estimateOffset(reference: refBuf, build: buildBuf, transform: transform)
                transform.buildOffsetPixels = aligned.offsetPixels
            }

            let summary = DiffAnalyzer.analyze(
                reference: refBuf,
                build: buildBuf,
                thresholdDeltaE: threshold,
                transform: transform,
                ignoreRegions: ignoreRegions,
                ignoreAntialiasing: ignoreAA,
                exact: exactScan,
                useCIEDE2000: useCIEDE2000
            )

            let passedGate: Bool
            if let failUnder {
                passedGate = summary.matchPercentage >= failUnder
            } else {
                passedGate = summary.changedPixels == 0
            }

            let shouldDetect = autoDetect || !passedGate
            let annotations: [AnnotationItem] = shouldDetect
                ? DefectDetector.detect(
                    reference: refBuf,
                    build: buildBuf,
                    transform: transform,
                    options: DefectDetector.Options(
                        thresholdDeltaE: threshold,
                        maxClusters: maxDefects,
                        ignoreRegions: ignoreRegions,
                        ignoreAntialiasing: ignoreAA,
                        useCIEDE2000: useCIEDE2000,
                        tokenMap: tokenMap
                    )
                )
                : []

            var status = passedGate ? "pass" : "fail"
            var failureMsg: String? = nil
            if !passedGate {
                if updateBaselines {
                    try? fm.removeItem(at: refURL)
                    try fm.copyItem(at: buildURL, to: refURL)
                    updatedBaselines.append(rel)
                    status = "updated"
                } else {
                    failureMsg = String(
                        format: "Match %.2f%% < %.2f%% (mean ΔE %.2f, MSSIM %.3f, %d defects)",
                        summary.matchPercentage,
                        effectiveFailUnder,
                        summary.meanDeltaE,
                        summary.ssim,
                        annotations.count
                    )
                }
            }

            var reportRelPath: String? = nil
            if let outRootURL, (!passedGate || autoDetect) {
                let subName = uniqueSubfolderName(for: rel, used: &usedSubfolders)
                let subDir = outRootURL.appendingPathComponent(subName, isDirectory: true)
                let ctx = DiffExportContext(
                    sourceA: SourceDescriptor(slot: .reference, kind: .imageFile(path: refURL.path), displayName: rel, pixelSize: refBuf.size),
                    sourceB: SourceDescriptor(slot: .build, kind: .imageFile(path: buildURL.path), displayName: rel, pixelSize: buildBuf.size),
                    devicePreset: .custom,
                    globalSummary: summary,
                    annotations: annotations,
                    ignoreRegions: ignoreRegions,
                    checklist: [],
                    transform: transform,
                    thresholdDeltaE: threshold,
                    useCIEDE2000: useCIEDE2000,
                    ignoreAntialiasing: ignoreAA
                )
                _ = try AIPromptExporter.writeBundle(to: subDir, context: ctx, reference: refBuf, build: buildBuf, includeInteractiveHTML: true)
                reportRelPath = "\(subName)/report.html"
            }

            if status == "fail" {
                let contentSize = transform.contentPixelSize(referenceSize: refBuf.size)
                if annotations.isEmpty {
                    sarifResults.append([
                        "ruleId": "parity/visual",
                        "level": "error",
                        "message": ["text": failureMsg ?? "Visual mismatch"],
                        "locations": [["physicalLocation": ["artifactLocation": ["uri": rel]]]]
                    ])
                } else {
                    for item in annotations {
                        let pr = item.rect.pixelRect(in: contentSize)
                        let level = item.severity == .critical ? "error" : "warning"
                        sarifResults.append([
                            "ruleId": "parity/\(item.severity.rawValue)",
                            "level": level,
                            "message": ["text": "\(item.title) at \(pr.formatted). \(item.note)"],
                            "locations": [["physicalLocation": ["artifactLocation": ["uri": rel]]]]
                        ])
                    }
                }
            }

            cases.append(.init(
                relativePath: rel,
                status: status,
                matchPercentage: summary.matchPercentage,
                meanDeltaE: summary.meanDeltaE,
                ssim: summary.ssim,
                defectCount: annotations.count,
                failureMessage: failureMsg,
                reportRelativePath: reportRelPath,
                durationSeconds: Date().timeIntervalSince(tStart)
            ))
        }

        let junitXML = AIPromptExporter.renderJUnitXML(suiteName: "Parity Batch Visual Diff", cases: cases)
        if let outRootURL {
            let indexHTML = AIPromptExporter.renderBatchIndexHTML(
                cases: cases,
                thresholdDeltaE: threshold,
                failUnder: failUnder
            )
            try indexHTML.write(to: outRootURL.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
            try junitXML.write(to: outRootURL.appendingPathComponent("junit.xml"), atomically: true, encoding: .utf8)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let jsonData = try? encoder.encode(cases) {
                try jsonData.write(to: outRootURL.appendingPathComponent("batch-report.json"), options: .atomic)
            }
        }

        let failedCount = cases.filter { $0.status == "fail" || $0.status == "missing_reference" || $0.status == "missing_build" }.count
        return BatchExecutionResult(
            cases: cases,
            sarifResults: sarifResults,
            updatedBaselines: updatedBaselines,
            junitXML: junitXML,
            failedCount: failedCount,
            passedCount: cases.count - failedCount
        )
    }
}

private func runBatch(options: ParsedOptions, tokenMap: DesignTokenMap?) throws -> Int32 {
    guard options.positional.count == 2 else {
        throw CLIError.usage("Usage: parity batch <reference-dir> <build-dir> [options]")
    }
    let res = try BatchRunner.execute(
        refDirPath: options.positional[0],
        buildDirPath: options.positional[1],
        threshold: options.threshold,
        useCIEDE2000: options.useCIEDE2000,
        exactScan: options.exactScan,
        ignoreAA: options.ignoreAA,
        ignoreSpecs: options.ignoreSpecs,
        autoAlign: options.autoAlign,
        autoDetect: options.autoDetect,
        maxDefects: options.maxDefects,
        updateBaselines: options.updateBaselines,
        failUnder: options.failUnder,
        outDirPath: options.outDirPath,
        tokenMap: tokenMap
    )

    let cases = res.cases
    let refRoot = URL(fileURLWithPath: options.positional[0], isDirectory: true)
    let outRootURL = options.outDirPath.map { URL(fileURLWithPath: $0, isDirectory: true) }

    switch options.format {
    case .junit:
        print(res.junitXML, terminator: "")
    case .json:
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(cases), let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    case .sarif:
        let sarif: [String: Any] = [
            "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
            "version": "2.1.0",
            "runs": [[
                "tool": ["driver": ["name": "Parity", "informationUri": "https://github.com/1curafu/parity", "version": parityCLIVersion]],
                "results": res.sarifResults
            ]]
        ]
        if let data = try? JSONSerialization.data(withJSONObject: sarif, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
           let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    case .markdown:
        print("# Parity Batch Visual Diff (\(res.passedCount)/\(cases.count) passed)")
        print("")
        print("| Status | Screen | Match | Mean ΔE | MSSIM | Defects |")
        print("|---|---|---:|---:|---:|---:|")
        for c in cases {
            print(String(format: "| `%@` | `%@` | %.2f%% | %.2f | %.3f | %d |", c.status.uppercased(), c.relativePath, c.matchPercentage, c.meanDeltaE, c.ssim, c.defectCount))
        }
    case .text:
        print("Parity Batch · \(res.passedCount)/\(cases.count) passed · \(res.failedCount) failed")
        for c in cases {
            let icon = (c.status == "pass" || c.status == "updated") ? "✓" : "✗"
            print(String(
                format: "  %@ [%@] %@ · %.2f%% match · ΔE %.2f · MSSIM %.3f · %d defect(s)",
                icon, c.status.uppercased(), c.relativePath, c.matchPercentage, c.meanDeltaE, c.ssim, c.defectCount
            ))
        }
        if !res.updatedBaselines.isEmpty {
            print("Updated \(res.updatedBaselines.count) baseline(s) in \(refRoot.path).")
        }
        if let outRootURL {
            print("Batch report written to: \(outRootURL.path) (index.html, junit.xml, batch-report.json)")
        }
    }

    return res.failedCount > 0 ? 2 : 0
}

private func run() throws -> Int32 {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let command = args.first else {
        printUsage()
        return 0
    }
    if command == "-h" || command == "--help" {
        printUsage()
        return 0
    }
    if command == "-v" || command == "--version" {
        print("parity \(parityCLIVersion)")
        return 0
    }
    if command == "mcp" {
        return ParityMCPServer.run(version: parityCLIVersion)
    }

    var opts = ParsedOptions()
    var endOfOptions = false

    var i = 1
    while i < args.count {
        let arg = args[i]
        if endOfOptions {
            opts.positional.append(arg)
            i += 1
            continue
        }
        if arg == "--" {
            endOfOptions = true
            i += 1
            continue
        }
        switch arg {
        case "--threshold":
            guard i + 1 < args.count, let v = Double(args[i + 1]), v.isFinite, v >= 0 else {
                throw CLIError.usage("Invalid float value for --threshold (must be finite >= 0)")
            }
            opts.threshold = v
            i += 2
        case "--ciede2000":
            opts.useCIEDE2000 = true
            i += 1
        case "--exact":
            opts.exactScan = true
            i += 1
        case "--ignore-aa":
            opts.ignoreAA = true
            i += 1
        case "--ignore":
            guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else {
                throw CLIError.usage("Missing x,y,w,h value for --ignore")
            }
            opts.ignoreSpecs.append(args[i + 1])
            i += 2
        case "--tokens":
            guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else {
                throw CLIError.usage("Missing file path or 'tailwind' for --tokens")
            }
            opts.tokensSpec = args[i + 1]
            i += 2
        case "--viewport":
            guard i + 1 < args.count else {
                throw CLIError.usage("Missing WxH value for --viewport (e.g. 1440x900)")
            }
            let raw = args[i + 1].lowercased()
            let dims = raw.split(whereSeparator: { $0 == "x" || $0 == "×" || $0 == "," })
            guard dims.count == 2, let w = Int(dims[0]), let h = Int(dims[1]), w >= 100, h >= 100 else {
                throw CLIError.usage("Invalid --viewport '\(args[i + 1])'. Expected WxH (e.g. 1440x900).")
            }
            opts.viewportWidth = w
            opts.viewportHeight = h
            i += 2
        case "--scale":
            guard i + 1 < args.count, let s = Double(args[i + 1]), s.isFinite, s >= 1.0, s <= 4.0 else {
                throw CLIError.usage("Invalid --scale (must be 1..4)")
            }
            opts.viewportScale = s
            i += 2
        case "--auto-align":
            opts.autoAlign = true
            i += 1
        case "--auto-detect", "--auto-scan":
            opts.autoDetect = true
            i += 1
        case "--mode":
            guard i + 1 < args.count else {
                throw CLIError.usage("Missing value for --mode. Expected: split | onion | diff | side-by-side")
            }
            let rawMode = args[i + 1].lowercased()
            let allowedModes: Set<String> = ["split", "onion", "diff", "heatmap", "sbs", "side-by-side", "sidebyside"]
            guard allowedModes.contains(rawMode) else {
                throw CLIError.usage("Invalid --mode '\(args[i + 1])'. Expected: split | onion | diff | side-by-side")
            }
            opts.openMode = rawMode
            i += 2
        case "--print-url":
            opts.printURLOnly = true
            i += 1
        case "--max-defects":
            guard i + 1 < args.count, let v = Int(args[i + 1]), v >= 1 else {
                throw CLIError.usage("Invalid integer value for --max-defects (must be >= 1)")
            }
            opts.maxDefects = v
            i += 2
        case "--update-baselines":
            opts.updateBaselines = true
            i += 1
        case "--out":
            guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else {
                throw CLIError.usage("Missing directory path for --out")
            }
            opts.outDirPath = args[i + 1]
            i += 2
        case "--fail-under":
            guard i + 1 < args.count, let v = Double(args[i + 1]), v.isFinite, v >= 0, v <= 100 else {
                throw CLIError.usage("Invalid percentage value for --fail-under (must be 0..100)")
            }
            opts.failUnder = v
            i += 2
        case "--format":
            guard i + 1 < args.count, let fmt = OutputFormat(rawValue: args[i + 1].lowercased()) else {
                throw CLIError.usage("Invalid --format. Expected: text | json | sarif | junit | markdown")
            }
            opts.format = fmt
            i += 2
        case "--json":
            opts.format = .json
            i += 1
        case "-h", "--help":
            printUsage()
            return 0
        case "-v", "--version":
            print("parity \(parityCLIVersion)")
            return 0
        default:
            if arg.hasPrefix("-") {
                throw CLIError.usage("Unknown option '\(arg)'. Run 'parity --help'.")
            }
            opts.positional.append(arg)
            i += 1
        }
    }

    if command == "open" {
        return try runOpen(options: opts)
    }

    let tokenMap = try loadTokenMap(spec: opts.tokensSpec)

    if command == "batch" {
        return try runBatch(options: opts, tokenMap: tokenMap)
    }

    let refBuf: PixelBuffer
    let buildBuf: PixelBuffer
    let sourceA: SourceDescriptor
    let sourceB: SourceDescriptor

    switch command {
    case "diff":
        guard opts.positional.count == 2 else {
            throw CLIError.usage("Usage: parity diff <reference> <build> [options]")
        }
        let loadedA = try CLISourceLoader.loadSource(
            opts.positional[0],
            slot: .reference,
            viewportWidth: opts.viewportWidth,
            viewportHeight: opts.viewportHeight,
            scale: opts.viewportScale
        )
        let loadedB = try CLISourceLoader.loadSource(
            opts.positional[1],
            slot: .build,
            viewportWidth: opts.viewportWidth,
            viewportHeight: opts.viewportHeight,
            scale: opts.viewportScale
        )
        refBuf = loadedA.buffer
        buildBuf = loadedB.buffer
        sourceA = loadedA.descriptor
        sourceB = loadedB.descriptor
    case "demo":
        guard opts.positional.isEmpty else {
            throw CLIError.usage("Unexpected arguments for 'parity demo'.")
        }
        let demo = DemoPairGenerator.generateStaticPair()
        refBuf = demo.referenceFrames[0].buffer
        buildBuf = demo.buildFrames[0].buffer
        sourceA = SourceDescriptor(slot: .reference, kind: .demo(name: "Proto"), displayName: "Demo Prototype", pixelSize: refBuf.size)
        sourceB = SourceDescriptor(slot: .build, kind: .demo(name: "Build"), displayName: "Demo Build", pixelSize: buildBuf.size)
        opts.autoDetect = true
    default:
        throw CLIError.usage("Unknown command '\(command)'. Run 'parity --help'.")
    }

    let tStart = Date()
    let ignoreRegions = try opts.ignoreSpecs.map { try parseIgnoreSpec($0, imageSize: refBuf.size) }

    var transform = ViewportTransform.identity
    if opts.autoAlign {
        let aligned = SpatialAligner.estimateOffset(reference: refBuf, build: buildBuf, transform: transform)
        transform.buildOffsetPixels = aligned.offsetPixels
    }

    let summary = DiffAnalyzer.analyze(
        reference: refBuf,
        build: buildBuf,
        thresholdDeltaE: opts.threshold,
        transform: transform,
        ignoreRegions: ignoreRegions,
        ignoreAntialiasing: opts.ignoreAA,
        exact: opts.exactScan,
        useCIEDE2000: opts.useCIEDE2000
    )

    let annotations: [AnnotationItem] = opts.autoDetect
        ? DefectDetector.detect(
            reference: refBuf,
            build: buildBuf,
            transform: transform,
            options: DefectDetector.Options(
                thresholdDeltaE: opts.threshold,
                maxClusters: opts.maxDefects,
                ignoreRegions: ignoreRegions,
                ignoreAntialiasing: opts.ignoreAA,
                useCIEDE2000: opts.useCIEDE2000,
                tokenMap: tokenMap
            )
        )
        : []

    let context = DiffExportContext(
        sourceA: sourceA,
        sourceB: sourceB,
        devicePreset: .custom,
        globalSummary: summary,
        annotations: annotations,
        ignoreRegions: ignoreRegions,
        checklist: [],
        transform: transform,
        thresholdDeltaE: opts.threshold,
        useCIEDE2000: opts.useCIEDE2000,
        ignoreAntialiasing: opts.ignoreAA
    )

    var exportedPath: String?
    if let outDirPath = opts.outDirPath {
        let outURL = URL(fileURLWithPath: outDirPath, isDirectory: true)
        let res = try AIPromptExporter.writeBundle(
            to: outURL,
            context: context,
            reference: refBuf,
            build: buildBuf,
            includeInteractiveHTML: true
        )
        exportedPath = res.directoryURL.path
    }

    let failedGate = opts.failUnder.map { summary.matchPercentage < $0 } ?? false

    switch opts.format {
    case .json:
        print(AIPromptExporter.renderJSON(context))
    case .sarif:
        print(AIPromptExporter.renderSARIF(context))
    case .junit:
        let caseRes = AIPromptExporter.BatchCaseResult(
            relativePath: sourceB.displayName,
            status: failedGate ? "fail" : "pass",
            matchPercentage: summary.matchPercentage,
            meanDeltaE: summary.meanDeltaE,
            ssim: summary.ssim,
            defectCount: annotations.count,
            failureMessage: failedGate ? String(format: "Match %.2f%% below --fail-under %.2f%%", summary.matchPercentage, opts.failUnder ?? 100) : nil,
            durationSeconds: Date().timeIntervalSince(tStart)
        )
        print(AIPromptExporter.renderJUnitXML(cases: [caseRes]), terminator: "")
    case .markdown:
        print(AIPromptExporter.renderMarkdown(context, includeRelativeCropPaths: exportedPath != nil))
    case .text:
        print(String(
            format: "Parity Diff · Match: %.2f%% · Changed: %.2f%% · Mean ΔE: %.2f · Max ΔE: %.1f · PSNR: %.1f dB · SSIM: %.3f",
            summary.matchPercentage,
            summary.diffPercentage,
            summary.meanDeltaE,
            summary.maxDeltaE,
            summary.psnr,
            summary.ssim
        ))
        if opts.autoAlign {
            print(String(format: "Auto-Align Offset: (%+.0f, %+.0f) px", transform.buildOffsetPixels.x, transform.buildOffsetPixels.y))
        }
        if !annotations.isEmpty {
            print("Detected Defects (\(annotations.count)):")
            let contentSize = transform.contentPixelSize(referenceSize: refBuf.size)
            for item in annotations {
                let pr = item.rect.pixelRect(in: contentSize)
                print("  #\(item.index) [\(item.severity.title.uppercased())] \(item.title) · \(pr.formatted) · \(item.note)")
            }
        }
        if let exportedPath {
            print("Bundle written to: \(exportedPath) (DIFF_REPORT.md, report.html, diff-report.json)")
        }
    }

    if failedGate, let failUnder = opts.failUnder {
        fputs(String(format: "FAIL: Match %.2f%% is below --fail-under %.2f%%\n", summary.matchPercentage, failUnder), stderr)
        return 2
    }
    return 0
}

do {
    exit(try run())
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
