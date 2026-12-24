import Foundation
import ParityCore

/// Native zero-dependency Model Context Protocol (MCP) JSON-RPC 2.0 stdio server (`parity mcp`)
/// for Claude Code, Cursor, Antigravity, and any MCP-compatible coding agent.
enum ParityMCPServer {
    static func run(version: String) -> Int32 {
        // Ensure stdout is unbuffered so JSON-RPC responses flush immediately.
        setbuf(stdout, nil)

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let data = trimmed.data(using: .utf8),
                  let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                writeResponse([
                    "jsonrpc": "2.0",
                    "id": NSNull(),
                    "error": ["code": -32700, "message": "Parse error: invalid JSON-RPC payload"]
                ])
                continue
            }

            let method = req["method"] as? String ?? ""
            let idVal = req["id"]
            let isNotification = (idVal == nil)

            switch method {
            case "initialize":
                let clientProtocol = (req["params"] as? [String: Any])?["protocolVersion"] as? String ?? "2024-11-05"
                writeResponse([
                    "jsonrpc": "2.0",
                    "id": idVal ?? NSNull(),
                    "result": [
                        "protocolVersion": clientProtocol,
                        "capabilities": [
                            "tools": [:]
                        ],
                        "serverInfo": [
                            "name": "parity",
                            "version": version
                        ]
                    ]
                ])

            case "notifications/initialized", "notifications/cancelled":
                continue

            case "ping":
                if !isNotification {
                    writeResponse(["jsonrpc": "2.0", "id": idVal ?? NSNull(), "result": [:]])
                }

            case "tools/list":
                writeResponse([
                    "jsonrpc": "2.0",
                    "id": idVal ?? NSNull(),
                    "result": ["tools": toolSchemas()]
                ])

            case "tools/call":
                let params = req["params"] as? [String: Any] ?? [:]
                let toolName = params["name"] as? String ?? ""
                let arguments = params["arguments"] as? [String: Any] ?? [:]
                let (payloadText, isError) = executeTool(name: toolName, args: arguments)
                writeResponse([
                    "jsonrpc": "2.0",
                    "id": idVal ?? NSNull(),
                    "result": [
                        "content": [["type": "text", "text": payloadText]],
                        "isError": isError
                    ]
                ])

            default:
                if !isNotification {
                    writeResponse([
                        "jsonrpc": "2.0",
                        "id": idVal ?? NSNull(),
                        "error": ["code": -32601, "message": "Method not found: \(method)"]
                    ])
                }
            }
        }
        return 0
    }

    private static func writeResponse(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]),
              var str = String(data: data, encoding: .utf8) else { return }
        str.append("\n")
        FileHandle.standardOutput.write(Data(str.utf8))
    }

    private static func toolSchemas() -> [[String: Any]] {
        [
            [
                "name": "parity_diff",
                "description": "Compare a Reference A against Build B (local image paths, http/https URLs, or 'simulator://booted') using CIE Lab / CIEDE2000, auto-align, defect clustering, Tailwind/CSS/JSON design tokens, WCAG 2.1 + APCA W3 contrast, corner-radius detection, and optional standalone HTML/crops export.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "reference": ["type": "string", "description": "Path to reference image, http(s) URL, or 'simulator://booted'"],
                        "build": ["type": "string", "description": "Path to build image, http(s) URL, or 'simulator://booted'"],
                        "threshold": ["type": "number", "description": "CIE Lab ΔE threshold (default: 2.5; 0 = exact)"],
                        "ciede2000": ["type": "boolean", "description": "Use CIEDE2000 perceptual metric (default: false)"],
                        "exact": ["type": "boolean", "description": "Full 1:1 resolution scan without striding (default: false)"],
                        "ignore_aa": ["type": "boolean", "description": "Ignore 1px antialiasing fringes (default: false)"],
                        "auto_align": ["type": "boolean", "description": "Solve global 2D spatial shift before diffing (default: false)"],
                        "auto_detect": ["type": "boolean", "description": "Cluster and rank visual defects (default: true)"],
                        "tokens": ["type": "string", "description": "'tailwind' (full 244-color palette) or path to tokens.json / globals.css"],
                        "out_dir": ["type": "string", "description": "Optional output directory for standalone report.html, DIFF_REPORT.md, JSON & PNG crops"],
                        "viewport": ["type": "string", "description": "Viewport WxH for URL capture (default: 1440x900)"],
                        "format": ["type": "string", "enum": ["markdown", "json", "sarif"], "description": "Response format (default: markdown)"]
                    ],
                    "required": ["reference", "build"]
                ]
            ],
            [
                "name": "parity_batch",
                "description": "Recursively compare baseline and build screenshot directories and return pass/fail summary JSON.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "reference_dir": ["type": "string", "description": "Baseline screenshot directory"],
                        "build_dir": ["type": "string", "description": "Current build screenshot directory"],
                        "threshold": ["type": "number", "description": "CIE Lab ΔE threshold (default: 2.5)"],
                        "fail_under": ["type": "number", "description": "Minimum match % required to pass (default: 99.0)"],
                        "ciede2000": ["type": "boolean", "description": "Use CIEDE2000 metric"],
                        "ignore_aa": ["type": "boolean", "description": "Suppress 1px antialiasing fringes"],
                        "auto_align": ["type": "boolean", "description": "Auto-align global pixel offset per pair"],
                        "tokens": ["type": "string", "description": "'tailwind' or path to tokens.json / globals.css"],
                        "out_dir": ["type": "string", "description": "Optional directory to write index.html, junit.xml & per-screen reports"]
                    ],
                    "required": ["reference_dir", "build_dir"]
                ]
            ],
            [
                "name": "parity_capture_simulator",
                "description": "Capture a clean, bezel-free PNG screenshot from the booted Xcode iOS Simulator via xcrun simctl.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "output_path": ["type": "string", "description": "Destination PNG file path"],
                        "device": ["type": "string", "description": "Simulator UDID or 'booted' (default: booted)"]
                    ],
                    "required": ["output_path"]
                ]
            ],
            [
                "name": "parity_open",
                "description": "Construct or open a parity:// deep-link to inspect two targets interactively inside Parity.app.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "reference": ["type": "string", "description": "Reference file path or URL (or 'demo')"],
                        "build": ["type": "string", "description": "Build file path or URL (omit when reference='demo')"],
                        "mode": ["type": "string", "enum": ["split", "onion", "diff", "side-by-side"]],
                        "auto_align": ["type": "boolean"],
                        "auto_scan": ["type": "boolean"],
                        "tokens": ["type": "string"],
                        "print_url_only": ["type": "boolean", "description": "Return parity:// URL without launching GUI"]
                    ],
                    "required": ["reference"]
                ]
            ]
        ]
    }

    private static func executeTool(name: String, args: [String: Any]) -> (String, Bool) {
        do {
            switch name {
            case "parity_diff":
                guard let refSpec = args["reference"] as? String, !refSpec.isEmpty,
                      let buildSpec = args["build"] as? String, !buildSpec.isEmpty else {
                    return ("Missing required string arguments 'reference' and 'build'.", true)
                }
                let threshold = (args["threshold"] as? NSNumber)?.doubleValue ?? 2.5
                let use2000 = (args["ciede2000"] as? Bool) ?? false
                let exact = (args["exact"] as? Bool) ?? false
                let ignoreAA = (args["ignore_aa"] as? Bool) ?? false
                let autoAlign = (args["auto_align"] as? Bool) ?? false
                let autoDetect = (args["auto_detect"] as? Bool) ?? true
                let tokensSpec = args["tokens"] as? String
                let outDir = args["out_dir"] as? String
                let format = (args["format"] as? String)?.lowercased() ?? "markdown"
                let (vpW, vpH) = parseViewportString(args["viewport"] as? String)

                let tokenMap: DesignTokenMap? = try {
                    guard let tokensSpec, !tokensSpec.isEmpty else { return nil }
                    if tokensSpec.lowercased() == "tailwind" { return .tailwindPreset }
                    return try DesignTokenMap.load(from: URL(fileURLWithPath: tokensSpec))
                }()

                let loadedA = try CLISourceLoader.loadSource(refSpec, slot: .reference, viewportWidth: vpW, viewportHeight: vpH)
                let loadedB = try CLISourceLoader.loadSource(buildSpec, slot: .build, viewportWidth: vpW, viewportHeight: vpH)

                var transform = ViewportTransform.identity
                if autoAlign {
                    let aligned = SpatialAligner.estimateOffset(reference: loadedA.buffer, build: loadedB.buffer, transform: transform)
                    transform.buildOffsetPixels = aligned.offsetPixels
                }

                let summary = DiffAnalyzer.analyze(
                    reference: loadedA.buffer,
                    build: loadedB.buffer,
                    thresholdDeltaE: threshold,
                    transform: transform,
                    ignoreAntialiasing: ignoreAA,
                    exact: exact,
                    useCIEDE2000: use2000
                )

                let annotations = autoDetect
                    ? DefectDetector.detect(
                        reference: loadedA.buffer,
                        build: loadedB.buffer,
                        transform: transform,
                        options: DefectDetector.Options(
                            thresholdDeltaE: threshold,
                            ignoreAntialiasing: ignoreAA,
                            useCIEDE2000: use2000,
                            tokenMap: tokenMap
                        )
                    )
                    : []

                let ctx = DiffExportContext(
                    sourceA: loadedA.descriptor,
                    sourceB: loadedB.descriptor,
                    devicePreset: .custom,
                    globalSummary: summary,
                    annotations: annotations,
                    checklist: [],
                    transform: transform,
                    thresholdDeltaE: threshold,
                    useCIEDE2000: use2000,
                    ignoreAntialiasing: ignoreAA
                )

                var bundleNote = ""
                if let outDir, !outDir.isEmpty {
                    let res = try AIPromptExporter.writeBundle(
                        to: URL(fileURLWithPath: outDir, isDirectory: true),
                        context: ctx,
                        reference: loadedA.buffer,
                        build: loadedB.buffer,
                        includeInteractiveHTML: true
                    )
                    bundleNote = "\n\nExported standalone report & crops to: \(res.directoryURL.path)"
                }

                switch format {
                case "json":
                    return (AIPromptExporter.renderJSON(ctx), false)
                case "sarif":
                    return (AIPromptExporter.renderSARIF(ctx), false)
                default:
                    return (AIPromptExporter.renderMarkdown(ctx, includeRelativeCropPaths: outDir != nil) + bundleNote, false)
                }

            case "parity_batch":
                guard let refDir = args["reference_dir"] as? String,
                      let buildDir = args["build_dir"] as? String else {
                    return ("Missing required 'reference_dir' and 'build_dir'.", true)
                }
                let threshold = (args["threshold"] as? NSNumber)?.doubleValue ?? 2.5
                let failUnder = (args["fail_under"] as? NSNumber)?.doubleValue ?? 99.0
                let use2000 = (args["ciede2000"] as? Bool) ?? false
                let ignoreAA = (args["ignore_aa"] as? Bool) ?? false
                let autoAlign = (args["auto_align"] as? Bool) ?? false
                let tokensSpec = args["tokens"] as? String
                let outDir = args["out_dir"] as? String

                let tokenMap: DesignTokenMap? = try {
                    guard let tokensSpec, !tokensSpec.isEmpty else { return nil }
                    if tokensSpec.lowercased() == "tailwind" { return .tailwindPreset }
                    return try DesignTokenMap.load(from: URL(fileURLWithPath: tokensSpec))
                }()

                let result = try BatchRunner.execute(
                    refDirPath: refDir,
                    buildDirPath: buildDir,
                    threshold: threshold,
                    useCIEDE2000: use2000,
                    exactScan: false,
                    ignoreAA: ignoreAA,
                    ignoreSpecs: [],
                    autoAlign: autoAlign,
                    autoDetect: true,
                    maxDefects: 8,
                    updateBaselines: false,
                    failUnder: failUnder,
                    outDirPath: outDir,
                    tokenMap: tokenMap
                )
                let enc = JSONEncoder()
                enc.outputFormatting = [.prettyPrinted, .sortedKeys]
                let json = (try? enc.encode(result.cases)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
                return (json, false)

            case "parity_capture_simulator":
                guard let outPath = args["output_path"] as? String, !outPath.isEmpty else {
                    return ("Missing required 'output_path'.", true)
                }
                let device = (args["device"] as? String) ?? "booted"
                let cap = try CLISourceLoader.captureSimulator(device: device, saveTo: outPath)
                return ("Captured simulator (\(device)) \(cap.buffer.size.formatted) PNG to \(cap.path)", false)

            case "parity_open":
                guard let refSpec = args["reference"] as? String, !refSpec.isEmpty else {
                    return ("Missing required 'reference'.", true)
                }
                var comps = URLComponents()
                comps.scheme = "parity"
                var items: [URLQueryItem] = []
                if refSpec.lowercased() == "demo" {
                    comps.host = "demo"
                } else {
                    guard let buildSpec = args["build"] as? String, !buildSpec.isEmpty else {
                        return ("Missing required 'build' argument when reference != 'demo'.", true)
                    }
                    comps.host = "compare"
                    items.append(.init(name: "a", value: resolveDeepLinkTargetPath(refSpec)))
                    items.append(.init(name: "b", value: resolveDeepLinkTargetPath(buildSpec)))
                    if let mode = args["mode"] as? String, !mode.isEmpty {
                        items.append(.init(name: "mode", value: mode))
                    }
                    if (args["auto_align"] as? Bool) == true { items.append(.init(name: "autoAlign", value: "1")) }
                    if (args["auto_scan"] as? Bool) == true { items.append(.init(name: "autoScan", value: "1")) }
                }
                if let tokens = args["tokens"] as? String, !tokens.isEmpty {
                    items.append(.init(name: "tokens", value: tokens.lowercased() == "tailwind" ? "tailwind" : resolveDeepLinkTargetPath(tokens)))
                }
                if !items.isEmpty { comps.queryItems = items }
                guard let url = comps.url else {
                    return ("Could not build parity:// URL.", true)
                }
                if (args["print_url_only"] as? Bool) == true {
                    return (url.absoluteString, false)
                }
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                proc.arguments = [url.absoluteString]
                try proc.run()
                proc.waitUntilExit()
                return ("Opened \(url.absoluteString)", proc.terminationStatus != 0)

            default:
                return ("Unknown Parity MCP tool: '\(name)'", true)
            }
        } catch {
            return ("Error: \(error.localizedDescription)", true)
        }
    }

    static func parseViewportString(_ spec: String?) -> (Int, Int) {
        guard let spec, !spec.isEmpty else { return (1440, 900) }
        let parts = spec.lowercased().split(whereSeparator: { $0 == "x" || $0 == "×" || $0 == "," })
        if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w >= 100, h >= 100 {
            return (w, h)
        }
        return (1440, 900)
    }

    static func resolveDeepLinkTargetPath(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("file://") {
            return raw
        }
        return URL(fileURLWithPath: raw).standardizedFileURL.path
    }
}
