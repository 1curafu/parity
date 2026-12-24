import Foundation

public struct TimelineExportInfo: Equatable, Codable, Sendable {
    public var frameCountA: Int
    public var frameCountB: Int
    public var currentFrame: Int
    public var fps: Double
    public var frameOffsetB: Int

    public init(
        frameCountA: Int,
        frameCountB: Int,
        currentFrame: Int,
        fps: Double,
        frameOffsetB: Int
    ) {
        self.frameCountA = frameCountA
        self.frameCountB = frameCountB
        self.currentFrame = currentFrame
        self.fps = fps
        self.frameOffsetB = frameOffsetB
    }
}

public struct DiffExportContext: Equatable, Codable, Sendable {
    public var sourceA: SourceDescriptor
    public var sourceB: SourceDescriptor
    public var devicePreset: DevicePreset
    public var globalSummary: GlobalDiffSummary
    public var annotations: [AnnotationItem]
    public var measurements: [MeasurementItem]
    public var ignoreRegions: [IgnoreRegion]
    public var checklist: [ComponentCheckItem]
    public var transform: ViewportTransform
    public var timeline: TimelineExportInfo?
    public var thresholdDeltaE: Double
    public var diffAmplification: Double
    public var notes: String

    public init(
        sourceA: SourceDescriptor,
        sourceB: SourceDescriptor,
        devicePreset: DevicePreset,
        globalSummary: GlobalDiffSummary,
        annotations: [AnnotationItem],
        measurements: [MeasurementItem] = [],
        ignoreRegions: [IgnoreRegion] = [],
        checklist: [ComponentCheckItem],
        transform: ViewportTransform,
        timeline: TimelineExportInfo? = nil,
        thresholdDeltaE: Double = 2.5,
        diffAmplification: Double = 3.0,
        notes: String = ""
    ) {
        self.sourceA = sourceA
        self.sourceB = sourceB
        self.devicePreset = devicePreset
        self.globalSummary = globalSummary
        self.annotations = annotations
        self.measurements = measurements
        self.ignoreRegions = ignoreRegions
        self.checklist = checklist
        self.transform = transform
        self.timeline = timeline
        self.thresholdDeltaE = thresholdDeltaE.isFinite ? max(0, thresholdDeltaE) : 2.5
        self.diffAmplification = diffAmplification.isFinite ? max(0.5, diffAmplification) : 3.0
        self.notes = notes
    }
}

public struct ExportedBundleResult: Equatable, Sendable {
    public var directoryURL: URL
    public var markdownURL: URL
    public var jsonURL: URL
    public var htmlURL: URL?
    public var exportedFiles: [URL]
}

/// Generates structured visual-diff prompts, SARIF CI reports, self-contained interactive HTML reports,
/// and crop bundles ready to paste into Claude Code, Codex, Cursor, or Antigravity.
public enum AIPromptExporter {
    public static func renderMarkdown(
        _ context: DiffExportContext,
        includeRelativeCropPaths: Bool = false
    ) -> String {
        var lines: [String] = []
        lines.append("# Parity Visual Diff Report")
        lines.append("")
        lines.append("Fix every listed visual/motion discrepancy in **Build B** so it matches **Reference A** exactly.")
        lines.append("")

        let refSize = context.sourceA.pixelSize.isEmpty ? context.globalSummary.sizeA : context.sourceA.pixelSize
        let buildSize = context.sourceB.pixelSize.isEmpty ? context.globalSummary.sizeB : context.sourceB.pixelSize

        lines.append("## Comparison Context")
        lines.append("- **Reference (A):** \(escapeMD(context.sourceA.displayName)) (`\(context.sourceA.kind.shortTypeLabel)`, \(refSize.formatted))")
        lines.append("- **Live Build (B):** \(escapeMD(context.sourceB.displayName)) (`\(context.sourceB.kind.shortTypeLabel)`, \(buildSize.formatted))")
        lines.append("- **Device / Target:** \(context.devicePreset.title) (\(context.devicePreset.summary))")
        lines.append(String(
            format: "- **Overall Match:** %.2f%% (%.2f%% pixels changed at ΔE ≥ %.1f · mean ΔE %.2f · max ΔE %.1f · PSNR %.1f dB · SSIM %.3f)",
            context.globalSummary.matchPercentage,
            context.globalSummary.diffPercentage,
            context.thresholdDeltaE,
            context.globalSummary.meanDeltaE,
            context.globalSummary.maxDeltaE,
            context.globalSummary.psnr,
            context.globalSummary.ssim
        ))

        if context.globalSummary.sizeMismatch {
            lines.append("- **Resolution Notice:** Reference (\(refSize.formatted)) and Build (\(buildSize.formatted)) differ in size.")
        }
        if context.transform.buildOffsetPixels != .zero || abs(context.transform.buildScale - 1.0) > 1e-4 {
            lines.append(String(
                format: "- **Manual Alignment Applied:** offset (%.1f, %.1f) px · scale %.3f×",
                context.transform.buildOffsetPixels.x,
                context.transform.buildOffsetPixels.y,
                context.transform.buildScale
            ))
        }
        if !context.ignoreRegions.isEmpty {
            lines.append("- **Excluded Dynamic Regions:** \(context.ignoreRegions.count) ignore mask(s) applied (\(context.globalSummary.ignoredPixels) px excluded)")
        }
        if let timeline = context.timeline {
            lines.append(String(
                format: "- **Motion Frame:** #%d at %.0f fps (Track B offset: %+d frames)",
                timeline.currentFrame,
                timeline.fps,
                timeline.frameOffsetB
            ))
        }
        if includeRelativeCropPaths {
            lines.append("- **Full Captures & Viewer:** `report.html`, `full-reference.png`, `full-build.png`, `full-diff-heatmap.png`")
        }

        let markedChecklist = context.checklist.filter { $0.verdict != .unchecked }
        if !markedChecklist.isEmpty {
            lines.append("")
            lines.append("## Component Parity Checklist")
            for item in markedChecklist {
                let extra = flattenInline(item.note)
                if extra.isEmpty {
                    lines.append("- **\(escapeMD(item.name)):** `\(item.verdict.badgeText)`")
                } else {
                    lines.append("- **\(escapeMD(item.name)):** `\(item.verdict.badgeText)` — \(escapeMD(extra))")
                }
            }
        }

        lines.append("")
        let contentSize = context.transform.contentPixelSize(referenceSize: refSize)
        lines.append("## Annotated Visual Defects (\(context.annotations.count))")
        if context.annotations.isEmpty {
            if let bbox = context.globalSummary.diffBoundingBox {
                let pr = bbox.pixelRect(in: contentSize)
                lines.append("No manual boxes placed. Largest detected diff bounding box: `\(pr.formatted)` (\(pct(bbox.x))%, \(pct(bbox.y))% → \(pct(bbox.width))%×\(pct(bbox.height))%).")
            } else {
                lines.append("No pixel differences detected above threshold.")
            }
        } else {
            let sorted = context.annotations.sorted(by: { $0.index < $1.index })
            for (ordinal, item) in sorted.enumerated() {
                let pr = item.rect.pixelRect(in: contentSize)
                lines.append("")
                lines.append("### #\(item.index) [\(item.severity.title.uppercased())] \(escapeMD(item.title))")
                lines.append("- **Region:** `\(pr.formatted)` (normalized `x:\(pct(item.rect.x))% y:\(pct(item.rect.y))% w:\(pct(item.rect.width))% h:\(pct(item.rect.height))%`)")
                if let frame = item.frameIndex {
                    lines.append("- **Frame:** `#\(frame)`")
                }
                if let m = item.metrics {
                    lines.append(String(
                        format: "- **Measured Diff:** %.1f%% match (%d/%d sampled px changed · mean ΔE %.2f · max ΔE %.1f)",
                        m.matchPercentage,
                        m.changedPixels,
                        m.totalPixels,
                        m.meanDeltaE,
                        m.maxDeltaE
                    ))
                    if let shiftText = m.formattedShift {
                        lines.append("- **Detected Local Shift:** Build B element is shifted `\(shiftText)` relative to Reference A")
                    }
                    let tokenA = m.displayColorA
                    let tokenB = m.displayColorB
                    let colorDE = m.effectiveColorDriftDeltaE
                    if colorDE >= 2.0 || m.formattedShift == nil {
                        let tokenLabel = (m.dominantChangedColorA != nil) ? "Changed Color Token" : "Average Color"
                        let fmtA = m.tokenNameA.map { "`\(tokenA.displayHex)` (`\(escapeMD($0))`)" } ?? "`\(tokenA.displayHex)`"
                        let fmtB = m.tokenNameB.map { "`\(tokenB.displayHex)` (`\(escapeMD($0))`)" } ?? "`\(tokenB.displayHex)`"
                        lines.append("- **\(tokenLabel):** Reference \(fmtA) → Build \(fmtB) (ΔE \(String(format: "%.1f", colorDE)))")
                    }
                    if let radiusDiff = m.formattedCornerRadiusDiff {
                        lines.append("- **Corner Radius:** `\(radiusDiff)`")
                    }
                    if let ocr = m.ocrDiffSummary, !ocr.isEmpty {
                        lines.append("- **Detected Copy / Text Diff (OCR):** \(escapeMD(flattenInline(ocr)))")
                    }
                    if let cA = m.contrastRatioA, let cB = m.contrastRatioB {
                        var contrastLine = String(
                            format: "- **Contrast:** WCAG %.2f:1 (%@) → %.2f:1 (%@)",
                            cA, ColorMath.wcagRating(for: cA),
                            cB, ColorMath.wcagRating(for: cB)
                        )
                        if let lcA = m.apcaContrastA, let lcB = m.apcaContrastB {
                            contrastLine += String(
                                format: " · APCA Lc %+.0f (%@) → %+.0f (%@)",
                                lcA, ColorMath.apcaRating(for: lcA),
                                lcB, ColorMath.apcaRating(for: lcB)
                            )
                        }
                        lines.append(contrastLine)
                    }
                }
                let trimmedNote = flattenInline(item.note)
                if !trimmedNote.isEmpty {
                    lines.append("- **Observation:** \(escapeMD(trimmedNote))")
                }
                if includeRelativeCropPaths {
                    let prefix = cropPrefix(itemIndex: item.index, ordinal: ordinal)
                    lines.append("- **Crops:** `crops/\(prefix)-reference.png` · `crops/\(prefix)-build.png` · `crops/\(prefix)-diff.png`")
                }
            }
        }

        if !context.measurements.isEmpty {
            lines.append("")
            lines.append("## Caliper Measurements (\(context.measurements.count))")
            for (idx, m) in context.measurements.enumerated() {
                let pm = m.pixelMetrics(in: contentSize)
                let cleanLabel = flattenInline(m.label)
                let labelSuffix = cleanLabel.isEmpty ? "" : " — \(escapeMD(cleanLabel))"
                lines.append(String(
                    format: "- **M%d:** `(%d, %d) → (%d, %d)` · **%.1f px** (`Δx %.1fpx, Δy %.1fpx`)%@",
                    idx + 1, pm.x1, pm.y1, pm.x2, pm.y2, pm.distance, pm.dx, pm.dy, labelSuffix
                ))
            }
        }

        let extraNotes = context.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extraNotes.isEmpty {
            lines.append("")
            lines.append("## Additional Notes")
            lines.append(extraNotes)
        }

        lines.append("")
        lines.append("## Verification Instructions")
        lines.append("1. Fix each numbered defect in source code without introducing regressions in components marked `SAME`.")
        lines.append("2. Verify spacing, typography, color tokens, radii, and animation curves against Reference A.")
        lines.append("3. Re-capture in Parity and confirm regional diff ΔE drops below \(String(format: "%.1f", context.thresholdDeltaE)).")

        return lines.joined(separator: "\n") + "\n"
    }

    public static func renderJSON(_ context: DiffExportContext) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "99.9",
            negativeInfinity: "0.0",
            nan: "0.0"
        )
        guard let data = try? encoder.encode(context),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }

    /// Generates a GitHub Code Scanning / CI-compatible SARIF 2.1.0 report.
    public static func renderSARIF(_ context: DiffExportContext) -> String {
        let contentSize = context.transform.contentPixelSize(
            referenceSize: context.sourceA.pixelSize.isEmpty ? context.globalSummary.sizeA : context.sourceA.pixelSize
        )
        let uri = context.sourceB.displayName
        var resultsArray: [[String: Any]] = []
        for item in context.annotations.sorted(by: { $0.index < $1.index }) {
            let pr = item.rect.pixelRect(in: contentSize)
            let level: String = switch item.severity {
            case .critical: "error"
            case .visual, .spacing, .motion: "warning"
            case .copy: "note"
            }
            let message = "\(item.title) at \(pr.formatted). \(item.note)".trimmingCharacters(in: .whitespacesAndNewlines)
            resultsArray.append([
                "ruleId": "parity/\(item.severity.rawValue)",
                "level": level,
                "message": ["text": message],
                "locations": [[
                    "physicalLocation": [
                        "artifactLocation": ["uri": uri]
                    ]
                ]]
            ])
        }
        let sarif: [String: Any] = [
            "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
            "version": "2.1.0",
            "runs": [[
                "tool": [
                    "driver": [
                        "name": "Parity",
                        "informationUri": "https://github.com/1curafu/parity",
                        "version": "1.0.0" // x-release-please-version
                    ]
                ],
                "results": resultsArray
            ]]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: sarif, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    /// Generates a self-contained interactive HTML report (Split / Onion / Heatmap viewer + defect list + 1-click AI prompt copy).
    public static func renderInteractiveHTML(_ context: DiffExportContext, markdownPrompt: String) -> String {
        let refSize = context.sourceA.pixelSize.isEmpty ? context.globalSummary.sizeA : context.sourceA.pixelSize
        let contentSize = context.transform.contentPixelSize(referenceSize: refSize)

        var defectCards = ""
        for item in context.annotations.sorted(by: { $0.index < $1.index }) {
            let pr = item.rect.pixelRect(in: contentSize)
            let badgeColor: String = switch item.severity {
            case .critical: "#DC2626"
            case .visual: "#D97706"
            case .spacing: "#2563EB"
            case .motion: "#7C3AED"
            case .copy: "#059669"
            }
            let shiftBadge = item.metrics?.compactShiftBadge.map { "<span class=\"chip warn\">\(escapeHTML($0))</span>" } ?? ""
            let radiusBadge = item.metrics?.formattedCornerRadiusDiff.map { "<span class=\"chip\">R \(escapeHTML($0))</span>" } ?? ""
            let tokenBadge: String = {
                guard let m = item.metrics, let tA = m.tokenNameA, let tB = m.tokenNameB, tA != tB else { return "" }
                return "<span class=\"chip\">\(escapeHTML(tA)) → \(escapeHTML(tB))</span>"
            }()
            let wcagBadge: String = {
                guard let m = item.metrics, m.hasSignificantContrastChange, let cA = m.contrastRatioA, let cB = m.contrastRatioB else { return "" }
                let apcaPart: String = {
                    guard let lcA = m.apcaContrastA, let lcB = m.apcaContrastB else { return "" }
                    return String(format: " · Lc %+.0f→%+.0f", lcA, lcB)
                }()
                return String(format: "<span class=\"chip\">WCAG %.1f→%.1f%@</span>", cA, cB, apcaPart)
            }()
            let matchBadge = item.metrics.map { String(format: "<span class=\"chip\">%.0f%% · ΔE %.1f</span>", $0.matchPercentage, $0.meanDeltaE) } ?? ""
            defectCards += """
            <div class="card" data-idx="\(item.index)" onclick="highlightBox(this,\(item.rect.x),\(item.rect.y),\(item.rect.width),\(item.rect.height))">
              <div class="card-head">
                <span class="idx" style="background:\(badgeColor)">\(item.index)</span>
                <span class="title">\(escapeHTML(item.title))</span>
              </div>
              <div class="meta">\(shiftBadge)\(radiusBadge)\(tokenBadge)\(wcagBadge)\(matchBadge)<span class="coords">\(escapeHTML(pr.formatted))</span></div>
              <p class="note">\(escapeHTML(item.note))</p>
            </div>
            """
        }
        if defectCards.isEmpty {
            defectCards = "<p class=\"empty\">No visual defects detected above ΔE \(String(format: "%.1f", context.thresholdDeltaE)).</p>"
        }

        let escapedPrompt = escapeHTML(markdownPrompt)
        let matchText = String(format: "%.2f%%", context.globalSummary.matchPercentage)
        let meanDE = String(format: "%.2f", context.globalSummary.meanDeltaE)
        let ssimText = String(format: "%.3f", context.globalSummary.ssim)

        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width,initial-scale=1" />
        <title>Parity Diff Report · \(escapeHTML(context.sourceA.displayName)) vs \(escapeHTML(context.sourceB.displayName))</title>
        <style>
          :root { --bg:#0d0e10; --chrome:#121315; --panel:#151618; --card:#1a1c20; --border:rgba(255,255,255,.10); --txt:#f3f4f6; --mut:#90949e; --a:#60a5fa; --b:#f59e0b; --chip:rgba(255,255,255,.07); --pill-bg:rgba(20,21,24,.92); --cta-bg:#f3f4f6; --cta-fg:#0d0e10; --tab-act:rgba(255,255,255,.12); --curtain:rgba(255,255,255,.92); }
          [data-theme="light"] { --bg:#f2f3f6; --chrome:#ffffff; --panel:#f8f9fb; --card:#ffffff; --border:rgba(15,23,42,.11); --txt:#111318; --mut:#5b6170; --a:#2563eb; --b:#d97706; --chip:rgba(15,23,42,.06); --pill-bg:rgba(255,255,255,.94); --cta-bg:#111318; --cta-fg:#ffffff; --tab-act:rgba(15,23,42,.09); --curtain:rgba(15,23,42,.88); }
          * { box-sizing:border-box; margin:0; padding:0; }
          body { font:13px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif; background:var(--bg); color:var(--txt); height:100vh; display:flex; flex-direction:column; overflow:hidden; }
          header { height:48px; padding:0 16px; background:var(--chrome); border-bottom:1px solid var(--border); display:flex; align-items:center; gap:10px; }
          .brand { font-weight:600; display:flex; align-items:center; gap:8px; }
          .bars { display:inline-flex; gap:2px; padding:4px 5px; background:var(--card); border:1px solid var(--border); border-radius:6px; }
          .bars span { width:4px; height:12px; border-radius:1.5px; }
          .tabs { display:flex; gap:2px; padding:2px; background:var(--chip); border:1px solid var(--border); border-radius:8px; margin:0 auto; }
          .tabs button { background:transparent; color:var(--mut); border:0; padding:5px 12px; border-radius:6px; cursor:pointer; font:inherit; font-size:12px; }
          .tabs button.active { background:var(--tab-act); color:var(--txt); font-weight:500; }
          .icon-btn { background:var(--card); color:var(--txt); border:1px solid var(--border); border-radius:6px; padding:5px 9px; font:500 11.5px ui-monospace,monospace; cursor:pointer; }
          .cta { background:var(--cta-bg); color:var(--cta-fg); border:0; border-radius:6px; padding:6px 12px; font-weight:600; font-size:12px; cursor:pointer; }
          .main { flex:1; display:flex; min-height:0; }
          .stage { flex:1; position:relative; display:flex; align-items:center; justify-content:center; padding:20px; overflow:hidden; }
          .frame { position:relative; max-width:100%; max-height:100%; line-height:0; border:1px solid var(--border); border-radius:8px; overflow:hidden; user-select:none; cursor:ew-resize; touch-action:none; }
          .frame.no-drag { cursor:default; }
          .frame img { display:block; max-width:100%; max-height:calc(100vh - 120px); object-fit:contain; pointer-events:none; }
          #imgA, #imgDiff { position:absolute; inset:0; width:100%; height:100%; }
          #imgDiff { display:none; }
          #curtain { position:absolute; top:0; bottom:0; left:50%; width:1.5px; background:var(--curtain); pointer-events:none; box-shadow:0 0 0 1px rgba(0,0,0,.22); }
          #curtain::after { content:"A ⇄ B"; position:absolute; top:50%; left:50%; transform:translate(-50%,-50%); background:var(--pill-bg); color:var(--txt); border:1px solid var(--border); border-radius:99px; padding:3px 8px; font:600 9.5px ui-monospace,monospace; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,.25); }
          #box { position:absolute; border:2px solid #f87171; border-radius:4px; display:none; pointer-events:none; box-shadow:0 0 0 2000px rgba(0,0,0,.18); }
          .slider-bar { position:absolute; bottom:14px; left:50%; transform:translateX(-50%); background:var(--pill-bg); border:1px solid var(--border); border-radius:99px; padding:6px 14px; display:flex; align-items:center; gap:10px; font-size:11px; color:var(--mut); }
          aside { width:340px; background:var(--panel); border-left:1px solid var(--border); display:flex; flex-direction:column; overflow:auto; padding:14px; gap:10px; }
          .stat { background:var(--card); border:1px solid var(--border); border-radius:10px; padding:12px; display:flex; justify-content:space-between; align-items:baseline; }
          .stat .pct { font:600 22px ui-monospace,SFMono-Regular,monospace; color:var(--b); }
          .stat .sub { font:11px ui-monospace,SFMono-Regular,monospace; color:var(--mut); text-align:right; }
          .card { background:var(--card); border:1px solid var(--border); border-radius:9px; padding:10px; cursor:pointer; transition:border-color .12s; }
          .card:hover, .card.selected { border-color:var(--a); }
          .card-head { display:flex; align-items:center; gap:7px; margin-bottom:6px; }
          .idx { color:#fff; font:700 10px ui-monospace,monospace; width:18px; height:18px; border-radius:4px; display:inline-flex; align-items:center; justify-content:center; flex-shrink:0; }
          .title { font-weight:600; font-size:12px; }
          .meta { display:flex; flex-wrap:wrap; gap:5px; align-items:center; margin-bottom:5px; }
          .chip { font:500 10px ui-monospace,monospace; background:var(--chip); padding:2px 6px; border-radius:4px; color:var(--mut); }
          .chip.warn { background:rgba(245,158,11,.15); color:var(--b); }
          .coords { font:10px ui-monospace,monospace; color:var(--mut); opacity:.8; margin-left:auto; }
          .note { font-size:11.5px; color:var(--mut); }
          .empty { color:var(--mut); padding:12px 0; }
          .hint { font:10.5px ui-monospace,monospace; color:var(--mut); text-align:center; padding-top:4px; }
        </style>
        </head>
        <body>
        <header>
          <div class="brand"><span class="bars"><span style="background:var(--a)"></span><span style="background:var(--b)"></span></span>Parity Report</div>
          <div class="tabs">
            <button id="tab-split" class="active" onclick="setMode('split')">Split (1)</button>
            <button id="tab-onion" onclick="setMode('onion')">Onion (2)</button>
            <button id="tab-diff" onclick="setMode('diff')">Heatmap (3)</button>
          </div>
          <button class="icon-btn" id="themeBtn" onclick="toggleTheme()" title="Toggle Light / Dark theme (T)">Light</button>
          <button class="cta" onclick="copyPrompt(this)">Copy AI Diff Prompt</button>
        </header>
        <div class="main">
          <div class="stage">
            <div class="frame" id="frame">
              <img id="imgB" src="full-build.png" alt="Build B" />
              <img id="imgA" src="full-reference.png" alt="Reference A" />
              <img id="imgDiff" src="full-diff-heatmap.png" alt="Heatmap" />
              <div id="curtain"></div>
              <div id="box"></div>
            </div>
            <div class="slider-bar">
              <span id="sliderLabel">Split A ⇄ B</span>
              <input id="slider" type="range" min="0" max="100" value="50" oninput="updateSlider(this.value)" />
              <span id="sliderVal" style="font-family:ui-monospace,monospace;min-width:30px;text-align:right">50%</span>
            </div>
          </div>
          <aside>
            <div class="stat">
              <div><div style="font:600 9px ui-monospace,monospace;color:var(--mut)">PARITY MATCH</div><div class="pct">\(matchText)</div></div>
              <div class="sub">Mean ΔE \(meanDE)<br/>SSIM \(ssimText)</div>
            </div>
            \(defectCards)
            <div class="hint">Drag image to scrub · Keys 1 / 2 / 3 · T theme · Esc clear box</div>
          </aside>
        </div>
        <textarea id="promptData" style="display:none">\(escapedPrompt)</textarea>
        <script>
        let mode = 'split', activeCard = null, dragging = false;
        const frame = document.getElementById('frame');
        const slider = document.getElementById('slider');
        function setMode(m) {
          mode = m;
          document.querySelectorAll('.tabs button').forEach(b => b.classList.remove('active'));
          document.getElementById('tab-' + m).classList.add('active');
          const a = document.getElementById('imgA'), d = document.getElementById('imgDiff'), c = document.getElementById('curtain'), lbl = document.getElementById('sliderLabel');
          frame.classList.toggle('no-drag', m !== 'split');
          if (m === 'split') { d.style.display='none'; a.style.opacity='1'; c.style.display='block'; slider.parentElement.style.display='flex'; lbl.textContent='Split A ⇄ B'; updateSlider(slider.value); }
          else if (m === 'onion') { d.style.display='none'; a.style.clipPath='none'; c.style.display='none'; slider.parentElement.style.display='flex'; lbl.textContent='Onion Opacity'; updateSlider(slider.value); }
          else { d.style.display='block'; c.style.display='none'; slider.parentElement.style.display='none'; }
        }
        function updateSlider(v) {
          const val = Math.max(0, Math.min(100, Number(v)));
          slider.value = val;
          document.getElementById('sliderVal').textContent = Math.round(val) + '%';
          const a = document.getElementById('imgA'), c = document.getElementById('curtain');
          if (mode === 'split') { a.style.clipPath = 'inset(0 ' + (100 - val) + '% 0 0)'; c.style.left = val + '%'; }
          else if (mode === 'onion') { a.style.opacity = (1 - val / 100).toFixed(2); }
        }
        function scrubPointer(e) {
          if (mode !== 'split') return;
          const r = frame.getBoundingClientRect();
          if (r.width <= 0) return;
          let pct = ((e.clientX - r.left) / r.width) * 100;
          if (Math.abs(pct - 50) < 1.2) pct = 50;
          updateSlider(pct);
        }
        frame.addEventListener('pointerdown', e => { if (mode !== 'split') return; dragging = true; frame.setPointerCapture(e.pointerId); scrubPointer(e); });
        frame.addEventListener('pointermove', e => { if (dragging) scrubPointer(e); });
        frame.addEventListener('pointerup', () => { dragging = false; });
        frame.addEventListener('pointercancel', () => { dragging = false; });
        function highlightBox(card, x, y, w, h) {
          const b = document.getElementById('box');
          if (activeCard === card) { clearBox(); return; }
          if (activeCard) activeCard.classList.remove('selected');
          activeCard = card; card.classList.add('selected');
          b.style.display = 'block'; b.style.left=(x*100)+'%'; b.style.top=(y*100)+'%'; b.style.width=(w*100)+'%'; b.style.height=(h*100)+'%';
        }
        function clearBox() {
          if (activeCard) { activeCard.classList.remove('selected'); activeCard = null; }
          document.getElementById('box').style.display = 'none';
        }
        function toggleTheme() {
          const isLight = document.documentElement.getAttribute('data-theme') === 'light';
          document.documentElement.setAttribute('data-theme', isLight ? 'dark' : 'light');
          document.getElementById('themeBtn').textContent = isLight ? 'Light' : 'Dark';
        }
        function copyPrompt(btn) {
          navigator.clipboard.writeText(document.getElementById('promptData').value);
          btn.textContent = 'Copied ✓'; setTimeout(() => btn.textContent = 'Copy AI Diff Prompt', 1600);
        }
        window.addEventListener('keydown', e => {
          if (e.metaKey || e.ctrlKey || e.altKey) return;
          if (e.key === '1') setMode('split');
          else if (e.key === '2') setMode('onion');
          else if (e.key === '3') setMode('diff');
          else if (e.key.toLowerCase() === 't') toggleTheme();
          else if (e.key === 'Escape') clearBox();
        });
        updateSlider(50);
        </script>
        </body>
        </html>
        """
    }

    /// Writes a complete AI-ready folder bundle containing DIFF_REPORT.md, diff-report.json,
    /// interactive report.html, full reference/build/heatmap PNGs, and cropped A/B/diff pairs per annotation.
    public static func writeBundle(
        to directoryURL: URL,
        context: DiffExportContext,
        reference: PixelBuffer?,
        build: PixelBuffer?,
        includeInteractiveHTML: Bool = true
    ) throws -> ExportedBundleResult {
        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        var exported: [URL] = []

        let markdown = renderMarkdown(context, includeRelativeCropPaths: true)
        let mdURL = directoryURL.appendingPathComponent("DIFF_REPORT.md")
        try markdown.write(to: mdURL, atomically: true, encoding: .utf8)
        exported.append(mdURL)

        let json = renderJSON(context)
        let jsonURL = directoryURL.appendingPathComponent("diff-report.json")
        try json.write(to: jsonURL, atomically: true, encoding: .utf8)
        exported.append(jsonURL)

        var htmlURL: URL? = nil
        if includeInteractiveHTML {
            let html = renderInteractiveHTML(context, markdownPrompt: markdown)
            let url = directoryURL.appendingPathComponent("report.html")
            try html.write(to: url, atomically: true, encoding: .utf8)
            exported.append(url)
            htmlURL = url
        }

        let refSize = reference?.size ?? context.sourceA.pixelSize
        var heatmapBuffer: PixelBuffer?
        let fullUnit = NormalizedRect(x: 0, y: 0, width: 1, height: 1)

        if let reference {
            let alignedFullA = context.transform.trimA.isZero
                ? reference
                : (reference.extractAlignedRegion(rect: fullUnit, slot: .reference, referenceSize: refSize, transform: context.transform) ?? reference)
            if let data = alignedFullA.encodePNG() {
                let url = directoryURL.appendingPathComponent("full-reference.png")
                try data.write(to: url, options: .atomic)
                exported.append(url)
            }
        }
        if let build {
            let needsAlignedB = !context.transform.trimA.isZero
                || !context.transform.trimB.isZero
                || context.transform.buildOffsetPixels != .zero
                || abs(context.transform.buildScale - 1.0) > 1e-4
                || (reference != nil && reference!.size != build.size)
            let alignedFullB = needsAlignedB
                ? (build.extractAlignedRegion(rect: fullUnit, slot: .build, referenceSize: refSize, transform: context.transform) ?? build)
                : build
            if let data = alignedFullB.encodePNG() {
                let url = directoryURL.appendingPathComponent("full-build.png")
                try data.write(to: url, options: .atomic)
                exported.append(url)
            }
        }
        if let reference, let build {
            let heatmap = DiffAnalyzer.renderHeatmapBuffer(
                reference: reference,
                build: build,
                thresholdDeltaE: context.thresholdDeltaE,
                amplification: context.diffAmplification,
                transform: context.transform,
                ignoreRegions: context.ignoreRegions
            )
            heatmapBuffer = heatmap
            if let data = heatmap.encodePNG() {
                let url = directoryURL.appendingPathComponent("full-diff-heatmap.png")
                try data.write(to: url, options: .atomic)
                exported.append(url)
            }
        }

        if !context.annotations.isEmpty {
            let cropsDir = directoryURL.appendingPathComponent("crops", isDirectory: true)
            try fm.createDirectory(at: cropsDir, withIntermediateDirectories: true)

            let sorted = context.annotations.sorted(by: { $0.index < $1.index })
            for (ordinal, item) in sorted.enumerated() {
                let prefix = cropPrefix(itemIndex: item.index, ordinal: ordinal)
                if let reference,
                   let cropA = reference.extractAlignedRegion(rect: item.rect, slot: .reference, referenceSize: refSize, transform: context.transform),
                   let png = cropA.encodePNG() {
                    let url = cropsDir.appendingPathComponent("\(prefix)-reference.png")
                    try png.write(to: url, options: .atomic)
                    exported.append(url)
                }
                if let build,
                   let cropB = build.extractAlignedRegion(rect: item.rect, slot: .build, referenceSize: refSize, transform: context.transform),
                   let png = cropB.encodePNG() {
                    let url = cropsDir.appendingPathComponent("\(prefix)-build.png")
                    try png.write(to: url, options: .atomic)
                    exported.append(url)
                }
                if let heatmapBuffer, let cropD = heatmapBuffer.cropNormalized(item.rect), let png = cropD.encodePNG() {
                    let url = cropsDir.appendingPathComponent("\(prefix)-diff.png")
                    try png.write(to: url, options: .atomic)
                    exported.append(url)
                }
            }
        }

        return ExportedBundleResult(
            directoryURL: directoryURL,
            markdownURL: mdURL,
            jsonURL: jsonURL,
            htmlURL: htmlURL,
            exportedFiles: exported
        )
    }

    private static func cropPrefix(itemIndex: Int, ordinal: Int) -> String {
        let safeIdx = max(1, itemIndex)
        if safeIdx == ordinal + 1 {
            return String(format: "issue-%02d", safeIdx)
        }
        return String(format: "issue-%02d-%02d", safeIdx, ordinal + 1)
    }

    private static func pct(_ value: Double) -> String {
        String(format: "%.1f", finiteClamp(value, 0, 1) * 100.0)
    }

    private static func flattenInline(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func escapeMD(_ text: String) -> String {
        text.replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "|", with: "\\|")
    }

    /// Result entry for a single image pair in a headless `parity batch` run.
    public struct BatchCaseResult: Equatable, Codable, Sendable {
        public var relativePath: String
        public var status: String // "pass" | "fail" | "missing_reference" | "missing_build" | "updated"
        public var matchPercentage: Double
        public var meanDeltaE: Double
        public var ssim: Double
        public var defectCount: Int
        public var failureMessage: String?
        public var reportRelativePath: String?
        public var durationSeconds: Double

        public init(
            relativePath: String,
            status: String,
            matchPercentage: Double,
            meanDeltaE: Double,
            ssim: Double,
            defectCount: Int,
            failureMessage: String? = nil,
            reportRelativePath: String? = nil,
            durationSeconds: Double = 0
        ) {
            self.relativePath = relativePath
            self.status = status
            self.matchPercentage = finiteClamp(matchPercentage, 0, 100)
            self.meanDeltaE = meanDeltaE.isFinite ? max(0, meanDeltaE) : 0
            self.ssim = finiteClamp(ssim, 0, 1)
            self.defectCount = max(0, defectCount)
            self.failureMessage = failureMessage
            self.reportRelativePath = reportRelativePath
            self.durationSeconds = durationSeconds.isFinite ? max(0, durationSeconds) : 0
        }
    }

    /// Generates a CI-compatible JUnit XML test report for GitHub Actions, GitLab CI, CircleCI, and Jenkins.
    public static func renderJUnitXML(
        suiteName: String = "Parity Visual Diff",
        cases: [BatchCaseResult]
    ) -> String {
        let failures = cases.filter { $0.status == "fail" || $0.status == "missing_reference" || $0.status == "missing_build" }.count
        let totalTime = cases.reduce(0.0) { $0 + $1.durationSeconds }
        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(String(
            format: #"<testsuites tests="%d" failures="%d" time="%.3f">"#,
            cases.count, failures, totalTime
        ))
        lines.append(String(
            format: #"  <testsuite name="%@" tests="%d" failures="%d" time="%.3f">"#,
            escapeXML(suiteName), cases.count, failures, totalTime
        ))
        for item in cases {
            let nameAttr = escapeXML(item.relativePath)
            let timeStr = String(format: "%.3f", item.durationSeconds)
            if item.status == "fail" || item.status == "missing_reference" || item.status == "missing_build" {
                let msg = escapeXML(item.failureMessage ?? String(format: "Match %.2f%% (ΔE %.2f, %d defects)", item.matchPercentage, item.meanDeltaE, item.defectCount))
                lines.append(#"    <testcase classname="parity.visual" name="\#(nameAttr)" time="\#(timeStr)">"#)
                lines.append(#"      <failure type="VisualDiffFailure" message="\#(msg)">\#(msg)</failure>"#)
                lines.append(#"    </testcase>"#)
            } else {
                lines.append(#"    <testcase classname="parity.visual" name="\#(nameAttr)" time="\#(timeStr)" />"#)
            }
        }
        lines.append("  </testsuite>")
        lines.append("</testsuites>")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Generates an index dashboard HTML linking all per-screen interactive `report.html` bundles from `parity batch`.
    public static func renderBatchIndexHTML(
        cases: [BatchCaseResult],
        thresholdDeltaE: Double,
        failUnder: Double?
    ) -> String {
        let passed = cases.filter { $0.status == "pass" || $0.status == "updated" }.count
        let failed = cases.count - passed
        var rows = ""
        for item in cases {
            let isPass = (item.status == "pass" || item.status == "updated")
            let pillClass = isPass ? "pass" : "fail"
            let linkCell: String
            if let rel = item.reportRelativePath {
                linkCell = "<a href=\"\(escapeHTML(rel))\">Open Report →</a>"
            } else {
                linkCell = "<span class=\"mut\">—</span>"
            }
            rows += """
            <tr>
              <td><span class="pill \(pillClass)">\(escapeHTML(item.status.uppercased()))</span></td>
              <td class="mono">\(escapeHTML(item.relativePath))</td>
              <td class="mono">\(String(format: "%.2f%%", item.matchPercentage))</td>
              <td class="mono">\(String(format: "%.2f", item.meanDeltaE))</td>
              <td class="mono">\(String(format: "%.3f", item.ssim))</td>
              <td class="mono">\(item.defectCount)</td>
              <td>\(linkCell)</td>
            </tr>
            """
        }
        let gateText = failUnder.map { String(format: "Gate ≥ %.2f%%", $0) } ?? "No fail-under gate"
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8" />
        <title>Parity Batch Visual Diff Report</title>
        <style>
          :root { --bg:#0d0e10; --card:#16181c; --border:rgba(255,255,255,.10); --txt:#f3f4f6; --mut:#90949e; --good:#34d399; --bad:#f87171; --a:#60a5fa; }
          * { box-sizing:border-box; margin:0; padding:0; }
          body { font:13px/1.5 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif; background:var(--bg); color:var(--txt); padding:28px; max-width:1120px; margin:0 auto; }
          header { display:flex; justify-content:space-between; align-items:baseline; margin-bottom:20px; border-bottom:1px solid var(--border); padding-bottom:14px; }
          h1 { font-size:20px; font-weight:600; }
          .meta { font:12px ui-monospace,monospace; color:var(--mut); }
          table { width:100%; border-collapse:collapse; background:var(--card); border:1px solid var(--border); border-radius:10px; overflow:hidden; }
          th, td { text-align:left; padding:10px 14px; border-bottom:1px solid var(--border); }
          th { font:600 11px ui-monospace,monospace; color:var(--mut); text-transform:uppercase; letter-spacing:.4px; }
          .mono { font-family:ui-monospace,SFMono-Regular,monospace; font-size:12px; }
          .mut { color:var(--mut); }
          .pill { display:inline-block; padding:2px 7px; border-radius:4px; font:700 10px ui-monospace,monospace; }
          .pill.pass { background:rgba(52,211,153,.14); color:var(--good); }
          .pill.fail { background:rgba(248,113,113,.15); color:var(--bad); }
          a { color:var(--a); text-decoration:none; font-weight:500; }
          a:hover { text-decoration:underline; }
        </style>
        </head>
        <body>
          <header>
            <h1>Parity Batch Diff</h1>
            <div class="meta">\(passed) passed · \(failed) failed · ΔE ≥ \(String(format: "%.1f", thresholdDeltaE)) · \(escapeHTML(gateText))</div>
          </header>
          <table>
            <thead><tr><th>Status</th><th>Screen</th><th>Match</th><th>Mean ΔE</th><th>SSIM</th><th>Defects</th><th>Viewer</th></tr></thead>
            <tbody>\(rows)</tbody>
          </table>
        </body>
        </html>
        """
    }

    private static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
