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
    public var useCIEDE2000: Bool
    public var ignoreAntialiasing: Bool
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
        useCIEDE2000: Bool = false,
        ignoreAntialiasing: Bool = false,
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
        self.useCIEDE2000 = useCIEDE2000
        self.ignoreAntialiasing = ignoreAntialiasing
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
        let isWebTarget: Bool = {
            switch (context.sourceA.kind, context.sourceB.kind) {
            case (.webURL, _), (.htmlFile, _), (_, .webURL), (_, .htmlFile): return true
            default: return false
            }
        }()
        if isWebTarget {
            lines.append("- **Web Viewport:** \(context.devicePreset.title) (\(context.devicePreset.summary))")
        }
        let metricName = context.useCIEDE2000 ? "ΔE00" : "ΔE"
        lines.append(String(
            format: "- **Overall Match:** %.2f%% (%.2f%% pixels changed at %@ ≥ %.1f · mean ΔE %.2f · max ΔE %.1f · PSNR %.1f dB · MSSIM %.3f)",
            context.globalSummary.matchPercentage,
            context.globalSummary.diffPercentage,
            metricName,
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
                        let hasNamedToken = (m.tokenNameA != nil || m.tokenNameB != nil)
                        let tokenLabel = hasNamedToken
                            ? "Changed Color Token"
                            : ((m.dominantChangedColorA != nil) ? "Changed Color" : "Average Color")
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
                // Avoid burning LLM tokens by duplicating auto-generated metric boilerplate already listed above.
                let isRedundantAutoNote = item.metrics != nil && (
                    trimmedNote.hasPrefix("Shifted ")
                    || trimmedNote.hasPrefix("Build B element shifted ")
                    || trimmedNote.hasPrefix("Token ")
                    || trimmedNote.hasPrefix("Color ")
                )
                if !trimmedNote.isEmpty && !isRedundantAutoNote {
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
                        "version": "1.1.0" // x-release-please-version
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

    /// Generates a truly standalone interactive HTML report (inline base64 images, direct Split drag,
    /// Overlay/Onion, Diff/Heatmap, Side-by-Side, wheel/button Zoom & Pan, Light/Dark toggle, per-defect A/B crops,
    /// and optional Engineer AI prompt copy).
    public static func renderInteractiveHTML(
        _ context: DiffExportContext,
        markdownPrompt: String,
        embeddedReferencePNG: Data? = nil,
        embeddedBuildPNG: Data? = nil,
        embeddedHeatmapPNG: Data? = nil,
        embeddedCrops: [UUID: (a: Data?, b: Data?)] = [:],
        workspaceMode: WorkspaceMode = .engineer
    ) -> String {
        let isEng = workspaceMode.isEngineer
        let refSize = context.sourceA.pixelSize.isEmpty ? context.globalSummary.sizeA : context.sourceA.pixelSize
        let contentSize = context.transform.contentPixelSize(referenceSize: refSize)

        func pngURI(_ data: Data?, fallback: String) -> String {
            guard let data, !data.isEmpty else { return fallback }
            return "data:image/png;base64," + data.base64EncodedString()
        }

        let srcA = pngURI(embeddedReferencePNG, fallback: "full-reference.png")
        let srcB = pngURI(embeddedBuildPNG, fallback: "full-build.png")
        let srcDiff = pngURI(embeddedHeatmapPNG, fallback: "full-diff-heatmap.png")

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
            let cropHTML: String = {
                guard let pair = embeddedCrops[item.id], (pair.a != nil || pair.b != nil) else { return "" }
                let labelA = isEng ? "A" : "Before"
                let labelB = isEng ? "B" : "After"
                let thumbA = pair.a.map { "<div class=\"thumb\"><span>\(labelA)</span><img src=\"data:image/png;base64,\($0.base64EncodedString())\" alt=\"\(labelA)\"/></div>" } ?? ""
                let thumbB = pair.b.map { "<div class=\"thumb\"><span>\(labelB)</span><img src=\"data:image/png;base64,\($0.base64EncodedString())\" alt=\"\(labelB)\"/></div>" } ?? ""
                return "<div class=\"crops\">\(thumbA)\(thumbB)</div>"
            }()

            let metaHTML: String
            if isEng {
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
                metaHTML = "<div class=\"meta\">\(shiftBadge)\(radiusBadge)\(tokenBadge)\(wcagBadge)\(matchBadge)<span class=\"coords\">\(escapeHTML(pr.formatted))</span></div>"
            } else {
                let chips = item.metrics.map { HumanTelemetryFormatter.detailChips(for: $0) } ?? []
                let chipSpans = chips.map { "<span class=\"chip\">\(escapeHTML($0))</span>" }.joined()
                metaHTML = chipSpans.isEmpty ? "" : "<div class=\"meta\">\(chipSpans)</div>"
            }
            let noteHTML = item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? ""
                : "<p class=\"note\">\(escapeHTML(item.note))</p>"
            defectCards += """
            <div class="card" data-idx="\(item.index)" onclick="highlightBox(this,\(item.rect.x),\(item.rect.y),\(item.rect.width),\(item.rect.height))">
              <div class="card-head">
                <span class="idx" style="background:\(badgeColor)">\(item.index)</span>
                <span class="title">\(escapeHTML(item.title))</span>
              </div>
              \(cropHTML)
              \(metaHTML)
              \(noteHTML)
            </div>
            """
        }
        if defectCards.isEmpty {
            defectCards = isEng
                ? "<p class=\"empty\">No visual defects detected above ΔE \(String(format: "%.1f", context.thresholdDeltaE)).</p>"
                : "<p class=\"empty\">No notable visual differences detected.</p>"
        }

        let escapedPrompt = escapeHTML(markdownPrompt)
        let matchText = isEng
            ? String(format: "%.2f%%", context.globalSummary.matchPercentage)
            : HumanTelemetryFormatter.formattedVisualMatchPercentage(context.globalSummary.matchPercentage)
        let meanDE = String(format: "%.2f", context.globalSummary.meanDeltaE)
        let ssimText = String(format: "%.3f", context.globalSummary.ssim)
        let statTitle = isEng ? "PARITY MATCH" : "VISUAL MATCH"
        let statRightHTML = isEng
            ? "<div class=\"sub\">Mean ΔE \(meanDE)<br/>MSSIM \(ssimText)</div>"
            : "<div class=\"sub\">\(escapeHTML(HumanTelemetryFormatter.matchStatusLine(matchPercentage: context.globalSummary.matchPercentage, defectCount: context.annotations.count)))</div>"
        let headerCTAHTML = isEng ? "<button class=\"cta\" onclick=\"copyPrompt(this)\">Copy AI Diff Prompt</button>" : ""
        let promptDataHTML = isEng ? "<textarea id=\"promptData\" style=\"position:fixed;left:-9999px;top:0\">\(escapedPrompt)</textarea>" : ""
        let pageTitle = isEng
            ? "Parity Diff Report · \(escapeHTML(context.sourceA.displayName)) vs \(escapeHTML(context.sourceB.displayName))"
            : "Parity Visual Report · \(escapeHTML(context.sourceA.displayName)) vs \(escapeHTML(context.sourceB.displayName))"
        let brandTitle = isEng ? "Parity Report" : "Parity Visual Report"
        let tabOnionLabel = isEng ? "Onion (2)" : "Overlay (2)"
        let tabDiffLabel = isEng ? "Heatmap (3)" : "Differences (3)"
        let sbsLabelA = isEng ? "A · Reference" : "A · Original"
        let sbsLabelB = isEng ? "B · Build" : "B · Updated"

        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width,initial-scale=1" />
        <title>\(pageTitle)</title>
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
          .tabs button { background:transparent; color:var(--mut); border:0; padding:5px 10px; border-radius:6px; cursor:pointer; font:inherit; font-size:12px; }
          .tabs button.active { background:var(--tab-act); color:var(--txt); font-weight:500; }
          .icon-btn { background:var(--card); color:var(--txt); border:1px solid var(--border); border-radius:6px; padding:5px 9px; font:500 11.5px ui-monospace,monospace; cursor:pointer; }
          .cta { background:var(--cta-bg); color:var(--cta-fg); border:0; border-radius:6px; padding:6px 12px; font-weight:600; font-size:12px; cursor:pointer; }
          .main { flex:1; display:flex; min-height:0; }
          .stage { flex:1; position:relative; display:flex; align-items:center; justify-content:center; padding:20px; overflow:hidden; }
          .zoom-wrap { transform-origin:center center; transition:transform .04s linear; }
          .frame { position:relative; max-width:100%; max-height:100%; line-height:0; border:1px solid var(--border); border-radius:8px; overflow:hidden; user-select:none; cursor:ew-resize; touch-action:none; }
          .frame.pan-ready { cursor:grab; }
          .frame.panning { cursor:grabbing; }
          .frame img { display:block; max-width:calc(100vw - 400px); max-height:calc(100vh - 125px); object-fit:contain; pointer-events:none; }
          #imgA, #imgDiff { position:absolute; inset:0; width:100%; height:100%; }
          #imgDiff { display:none; }
          #sbsWrap { display:none; gap:10px; align-items:center; justify-content:center; }
          .sbs-pane { position:relative; border:1px solid var(--border); border-radius:8px; overflow:hidden; line-height:0; }
          .sbs-pane img { display:block; max-width:calc((100vw - 420px) * 0.5); max-height:calc(100vh - 135px); object-fit:contain; pointer-events:none; }
          .sbs-lbl { position:absolute; top:8px; left:8px; background:var(--pill-bg); border:1px solid var(--border); border-radius:99px; padding:2px 8px; font:600 10px ui-monospace,monospace; }
          #curtain { position:absolute; top:0; bottom:0; left:50%; width:1.5px; background:var(--curtain); pointer-events:none; box-shadow:0 0 0 1px rgba(0,0,0,.22); }
          #curtain::after { content:"A ↔ B"; position:absolute; top:50%; left:50%; transform:translate(-50%,-50%); background:var(--pill-bg); color:var(--txt); border:1px solid var(--border); border-radius:99px; padding:3px 8px; font:600 9.5px ui-monospace,monospace; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,.25); }
          #box { position:absolute; border:2px solid #f87171; border-radius:4px; display:none; pointer-events:none; box-shadow:0 0 0 2000px rgba(0,0,0,.18); }
          .hud-bottom { position:absolute; bottom:14px; left:14px; right:14px; display:flex; align-items:center; justify-content:space-between; pointer-events:none; }
          .slider-bar, .zoom-bar { pointer-events:auto; background:var(--pill-bg); border:1px solid var(--border); border-radius:99px; padding:5px 12px; display:flex; align-items:center; gap:8px; font-size:11px; color:var(--mut); }
          .zoom-bar button { background:transparent; border:0; color:var(--txt); cursor:pointer; font:600 12px ui-monospace,monospace; padding:0 4px; }
          aside { width:340px; background:var(--panel); border-left:1px solid var(--border); display:flex; flex-direction:column; overflow:auto; padding:14px; gap:10px; }
          .stat { background:var(--card); border:1px solid var(--border); border-radius:10px; padding:12px; display:flex; justify-content:space-between; align-items:baseline; }
          .stat .pct { font:600 22px ui-monospace,SFMono-Regular,monospace; color:var(--b); }
          .stat .sub { font:11px ui-monospace,SFMono-Regular,monospace; color:var(--mut); text-align:right; }
          .card { background:var(--card); border:1px solid var(--border); border-radius:9px; padding:10px; cursor:pointer; transition:border-color .12s; }
          .card:hover, .card.selected { border-color:var(--a); }
          .card-head { display:flex; align-items:center; gap:7px; margin-bottom:6px; }
          .idx { color:#fff; font:700 10px ui-monospace,monospace; width:18px; height:18px; border-radius:4px; display:inline-flex; align-items:center; justify-content:center; flex-shrink:0; }
          .title { font-weight:600; font-size:12px; }
          .crops { display:grid; grid-template-columns:1fr 1fr; gap:4px; margin-bottom:6px; }
          .thumb { position:relative; background:var(--bg); border:1px solid var(--border); border-radius:5px; height:44px; display:flex; align-items:center; justify-content:center; overflow:hidden; }
          .thumb img { max-width:100%; max-height:100%; object-fit:contain; }
          .thumb span { position:absolute; top:3px; left:4px; font:700 8px ui-monospace,monospace; color:var(--mut); background:var(--pill-bg); padding:0 4px; border-radius:3px; }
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
          <div class="brand"><span class="bars"><span style="background:var(--a)"></span><span style="background:var(--b)"></span></span>\(brandTitle)</div>
          <div class="tabs">
            <button id="tab-split" class="active" onclick="setMode('split')">Split (1)</button>
            <button id="tab-onion" onclick="setMode('onion')">\(tabOnionLabel)</button>
            <button id="tab-diff" onclick="setMode('diff')">\(tabDiffLabel)</button>
            <button id="tab-sbs" onclick="setMode('sbs')">Side-by-Side (4)</button>
          </div>
          <button class="icon-btn" id="themeBtn" onclick="toggleTheme()" title="Toggle Light / Dark theme (T)">Light</button>
          \(headerCTAHTML)
        </header>
        <div class="main">
          <div class="stage" id="stage">
            <div class="zoom-wrap" id="zoomWrap">
              <div class="frame" id="frame">
                <img id="imgB" src="\(srcB)" alt="\(sbsLabelB)" />
                <img id="imgA" src="\(srcA)" alt="\(sbsLabelA)" />
                <img id="imgDiff" src="\(srcDiff)" alt="\(tabDiffLabel)" />
                <div id="curtain"></div>
                <div id="box"></div>
              </div>
              <div id="sbsWrap">
                <div class="sbs-pane"><span class="sbs-lbl" style="color:var(--a)">\(sbsLabelA)</span><img src="\(srcA)" alt="\(sbsLabelA)" /></div>
                <div class="sbs-pane"><span class="sbs-lbl" style="color:var(--b)">\(sbsLabelB)</span><img src="\(srcB)" alt="\(sbsLabelB)" /></div>
              </div>
            </div>
            <div class="hud-bottom">
              <div class="slider-bar" id="sliderBar">
                <span id="sliderLabel">Split A ↔ B</span>
                <input id="slider" type="range" min="0" max="100" value="50" oninput="updateSlider(this.value)" />
                <span id="sliderVal" style="font-family:ui-monospace,monospace;min-width:30px;text-align:right">50%</span>
              </div>
              <div class="zoom-bar">
                <button onclick="setZoom(zoom / 1.25)" title="Zoom Out (-)">−</button>
                <span id="zoomVal" style="font-family:ui-monospace,monospace;min-width:36px;text-align:center">100%</span>
                <button onclick="setZoom(zoom * 1.25)" title="Zoom In (+)">+</button>
                <button onclick="resetView()" title="Fit (0)">Fit</button>
              </div>
            </div>
          </div>
          <aside>
            <div class="stat">
              <div><div style="font:600 9px ui-monospace,monospace;color:var(--mut)">\(statTitle)</div><div class="pct">\(matchText)</div></div>
              \(statRightHTML)
            </div>
            \(defectCards)
            <div class="hint">Drag to scrub · Wheel/± zoom · Keys 1-4 · T theme · 0 fit</div>
          </aside>
        </div>
        \(promptDataHTML)
        <script>
        let mode = 'split', activeCard = null, draggingSplit = false, panning = false;
        let zoom = 1, panX = 0, panY = 0, lastX = 0, lastY = 0;
        const stage = document.getElementById('stage'), zoomWrap = document.getElementById('zoomWrap');
        const frame = document.getElementById('frame'), sbsWrap = document.getElementById('sbsWrap'), slider = document.getElementById('slider');
        function applyTransform() {
          zoomWrap.style.transform = `translate(${panX}px, ${panY}px) scale(${zoom})`;
          document.getElementById('zoomVal').textContent = Math.round(zoom * 100) + '%';
          frame.classList.toggle('pan-ready', mode !== 'split' || zoom > 1.02);
        }
        function setZoom(next) {
          zoom = Math.max(1, Math.min(8, next));
          if (zoom <= 1.01) { zoom = 1; panX = 0; panY = 0; }
          applyTransform();
        }
        function resetView() { zoom = 1; panX = 0; panY = 0; applyTransform(); }
        function setMode(m) {
          mode = m;
          document.querySelectorAll('.tabs button').forEach(b => b.classList.remove('active'));
          document.getElementById('tab-' + m).classList.add('active');
          const a = document.getElementById('imgA'), d = document.getElementById('imgDiff'), c = document.getElementById('curtain'), lbl = document.getElementById('sliderLabel');
          const bar = document.getElementById('sliderBar');
          frame.style.display = (m === 'sbs') ? 'none' : 'block';
          sbsWrap.style.display = (m === 'sbs') ? 'flex' : 'none';
          if (m === 'split') { d.style.display='none'; a.style.opacity='1'; c.style.display='block'; bar.style.visibility='visible'; lbl.textContent='Split A ↔ B'; updateSlider(slider.value); }
          else if (m === 'onion') { d.style.display='none'; a.style.clipPath='none'; c.style.display='none'; bar.style.visibility='visible'; lbl.textContent='\(isEng ? "Onion Opacity" : "Overlay Opacity")'; updateSlider(slider.value); }
          else { d.style.display=(m === 'diff' ? 'block' : 'none'); c.style.display='none'; bar.style.visibility='hidden'; }
          applyTransform();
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
          const r = frame.getBoundingClientRect();
          if (r.width <= 0) return;
          let pct = ((e.clientX - r.left) / r.width) * 100;
          if (Math.abs(pct - 50) < 1.2) pct = 50;
          updateSlider(pct);
        }
        stage.addEventListener('wheel', e => {
          e.preventDefault();
          const factor = e.deltaY < 0 ? 1.15 : 1 / 1.15;
          setZoom(zoom * factor);
        }, { passive: false });
        stage.addEventListener('pointerdown', e => {
          if (e.target.closest('.hud-bottom')) return;
          if (mode === 'split' && e.target.closest('#frame') && !e.altKey && zoom <= 1.02) {
            draggingSplit = true; frame.setPointerCapture(e.pointerId); scrubPointer(e);
          } else if (zoom > 1.01) {
            panning = true; lastX = e.clientX; lastY = e.clientY; frame.classList.add('panning');
          } else if (mode === 'split' && e.target.closest('#frame')) {
            draggingSplit = true; frame.setPointerCapture(e.pointerId); scrubPointer(e);
          }
        });
        window.addEventListener('pointermove', e => {
          if (draggingSplit) { scrubPointer(e); return; }
          if (panning) { panX += e.clientX - lastX; panY += e.clientY - lastY; lastX = e.clientX; lastY = e.clientY; applyTransform(); }
        });
        window.addEventListener('pointerup', () => { draggingSplit = false; panning = false; frame.classList.remove('panning'); });
        window.addEventListener('pointercancel', () => { draggingSplit = false; panning = false; frame.classList.remove('panning'); });
        function highlightBox(card, x, y, w, h) {
          if (mode === 'sbs') setMode('split');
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
        \(isEng ? """
        function copyPrompt(btn) {
          const area = document.getElementById('promptData');
          const finish = ok => { btn.textContent = ok ? 'Copied ✓' : 'Select & ⌘C'; setTimeout(() => btn.textContent = 'Copy AI Diff Prompt', 1800); };
          const fallback = () => {
            try { area.focus(); area.select(); const ok = document.execCommand('copy'); finish(ok); }
            catch (_) { finish(false); }
          };
          if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(area.value).then(() => finish(true)).catch(fallback);
          } else {
            fallback();
          }
        }
        """ : "")
        window.addEventListener('keydown', e => {
          if (e.metaKey || e.ctrlKey || e.altKey) return;
          if (e.key === '1') setMode('split');
          else if (e.key === '2') setMode('onion');
          else if (e.key === '3') setMode('diff');
          else if (e.key === '4') setMode('sbs');
          else if (e.key === '+' || e.key === '=') setZoom(zoom * 1.25);
          else if (e.key === '-') setZoom(zoom / 1.25);
          else if (e.key === '0') resetView();
          else if (e.key.toLowerCase() === 't') toggleTheme();
          else if (e.key === 'Escape') clearBox();
        });
        updateSlider(50); applyTransform();
        </script>
        </body>
        </html>
        """
    }

    /// Writes a complete AI-ready folder bundle containing DIFF_REPORT.md, diff-report.json,
    /// standalone base64 interactive report.html, full reference/build/heatmap PNGs, and cropped A/B/diff pairs per annotation.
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

        let refSize = reference?.size ?? context.sourceA.pixelSize
        var heatmapBuffer: PixelBuffer?
        let fullUnit = NormalizedRect(x: 0, y: 0, width: 1, height: 1)

        var fullRefPNG: Data? = nil
        var fullBuildPNG: Data? = nil
        var fullHeatmapPNG: Data? = nil

        if let reference {
            let alignedFullA = context.transform.trimA.isZero
                ? reference
                : (reference.extractAlignedRegion(rect: fullUnit, slot: .reference, referenceSize: refSize, transform: context.transform) ?? reference)
            if let data = alignedFullA.encodePNG() {
                fullRefPNG = data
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
                fullBuildPNG = data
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
                ignoreRegions: context.ignoreRegions,
                ignoreAntialiasing: context.ignoreAntialiasing,
                useCIEDE2000: context.useCIEDE2000
            )
            heatmapBuffer = heatmap
            if let data = heatmap.encodePNG() {
                fullHeatmapPNG = data
                let url = directoryURL.appendingPathComponent("full-diff-heatmap.png")
                try data.write(to: url, options: .atomic)
                exported.append(url)
            }
        }

        var embeddedCrops: [UUID: (a: Data?, b: Data?)] = [:]
        if !context.annotations.isEmpty {
            let cropsDir = directoryURL.appendingPathComponent("crops", isDirectory: true)
            try fm.createDirectory(at: cropsDir, withIntermediateDirectories: true)

            let sorted = context.annotations.sorted(by: { $0.index < $1.index })
            for (ordinal, item) in sorted.enumerated() {
                let prefix = cropPrefix(itemIndex: item.index, ordinal: ordinal)
                var cropAData: Data? = nil
                var cropBData: Data? = nil
                if let reference,
                   let cropA = reference.extractAlignedRegion(rect: item.rect, slot: .reference, referenceSize: refSize, transform: context.transform),
                   let png = cropA.encodePNG() {
                    cropAData = png
                    let url = cropsDir.appendingPathComponent("\(prefix)-reference.png")
                    try png.write(to: url, options: .atomic)
                    exported.append(url)
                }
                if let build,
                   let cropB = build.extractAlignedRegion(rect: item.rect, slot: .build, referenceSize: refSize, transform: context.transform),
                   let png = cropB.encodePNG() {
                    cropBData = png
                    let url = cropsDir.appendingPathComponent("\(prefix)-build.png")
                    try png.write(to: url, options: .atomic)
                    exported.append(url)
                }
                if cropAData != nil || cropBData != nil {
                    embeddedCrops[item.id] = (cropAData, cropBData)
                }
                if let heatmapBuffer, let cropD = heatmapBuffer.cropNormalized(item.rect), let png = cropD.encodePNG() {
                    let url = cropsDir.appendingPathComponent("\(prefix)-diff.png")
                    try png.write(to: url, options: .atomic)
                    exported.append(url)
                }
            }
        }

        var htmlURL: URL? = nil
        if includeInteractiveHTML {
            let html = renderInteractiveHTML(
                context,
                markdownPrompt: markdown,
                embeddedReferencePNG: fullRefPNG,
                embeddedBuildPNG: fullBuildPNG,
                embeddedHeatmapPNG: fullHeatmapPNG,
                embeddedCrops: embeddedCrops
            )
            let url = directoryURL.appendingPathComponent("report.html")
            try html.write(to: url, atomically: true, encoding: .utf8)
            exported.append(url)
            htmlURL = url
        }

        return ExportedBundleResult(
            directoryURL: directoryURL,
            markdownURL: mdURL,
            jsonURL: jsonURL,
            htmlURL: htmlURL,
            exportedFiles: exported
        )
    }

    /// Writes a single self-contained Visual Comparison HTML file (inline base64 images & crops,
    /// plain-language verdicts, zero AI prompt or engineering jargon, zero folder clutter).
    public static func writeStandaloneHTMLReport(
        to fileURL: URL,
        context: DiffExportContext,
        reference: PixelBuffer?,
        build: PixelBuffer?,
        workspaceMode: WorkspaceMode = .visual
    ) throws {
        let refSize = reference?.size ?? build?.size ?? context.globalSummary.sizeA
        let fullRefPNG: Data? = reference.flatMap { ref in
            let aligned = context.transform.trimA != .zero
                ? (ref.extractAlignedRegion(rect: NormalizedRect(x: 0, y: 0, width: 1, height: 1), slot: .reference, referenceSize: refSize, transform: context.transform) ?? ref)
                : ref
            return aligned.encodePNG()
        }
        let fullBuildPNG: Data? = build.flatMap { b in
            let aligned = (context.transform.trimB != .zero || context.transform.buildOffsetPixels != .zero || abs(context.transform.buildScale - 1.0) > 1e-4)
                ? (b.extractAlignedRegion(rect: NormalizedRect(x: 0, y: 0, width: 1, height: 1), slot: .build, referenceSize: refSize, transform: context.transform) ?? b)
                : b
            return aligned.encodePNG()
        }
        let fullHeatmapPNG: Data? = {
            guard let reference, let build else { return nil }
            return DiffAnalyzer.renderHeatmapBuffer(
                reference: reference,
                build: build,
                thresholdDeltaE: context.thresholdDeltaE,
                amplification: context.diffAmplification,
                transform: context.transform,
                ignoreRegions: context.ignoreRegions,
                ignoreAntialiasing: context.ignoreAntialiasing,
                useCIEDE2000: context.useCIEDE2000
            ).encodePNG()
        }()

        var embeddedCrops: [UUID: (a: Data?, b: Data?)] = [:]
        for item in context.annotations.sorted(by: { $0.index < $1.index }) {
            let cropA = reference?.extractAlignedRegion(rect: item.rect, slot: .reference, referenceSize: refSize, transform: context.transform)?.encodePNG()
            let cropB = build?.extractAlignedRegion(rect: item.rect, slot: .build, referenceSize: refSize, transform: context.transform)?.encodePNG()
            if cropA != nil || cropB != nil {
                embeddedCrops[item.id] = (cropA, cropB)
            }
        }

        let markdown = workspaceMode.isEngineer ? renderMarkdown(context, includeRelativeCropPaths: false) : ""
        let html = renderInteractiveHTML(
            context,
            markdownPrompt: markdown,
            embeddedReferencePNG: fullRefPNG,
            embeddedBuildPNG: fullBuildPNG,
            embeddedHeatmapPNG: fullHeatmapPNG,
            embeddedCrops: embeddedCrops,
            workspaceMode: workspaceMode
        )
        try html.write(to: fileURL, atomically: true, encoding: .utf8)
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
