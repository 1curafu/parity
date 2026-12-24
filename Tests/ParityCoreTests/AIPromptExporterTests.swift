import Foundation
import ParityCore
import Testing

@Suite("AIPromptExporter")
struct AIPromptExporterTests {
    @Test("Markdown report includes metrics, checklist, and numbered defect details")
    func markdownContainsStructuredDiff() {
        let ref = PixelBuffer.solid(width: 200, height: 100, color: RGBAColor(r: 56, g: 189, b: 248))
        let build = PixelBuffer.solid(width: 200, height: 100, color: RGBAColor(r: 37, g: 99, b: 235))
        let summary = DiffAnalyzer.analyze(reference: ref, build: build)
        let rect = NormalizedRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4)
        let regionMetrics = DiffAnalyzer.analyzeRegion(reference: ref, build: build, rect: rect)

        let context = DiffExportContext(
            sourceA: SourceDescriptor(slot: .reference, kind: .demo(name: "Proto"), displayName: "Prototype A", pixelSize: ref.size),
            sourceB: SourceDescriptor(slot: .build, kind: .demo(name: "Build"), displayName: "Build B", pixelSize: build.size),
            devicePreset: .iphonePro,
            globalSummary: summary,
            annotations: [
                AnnotationItem(
                    index: 1,
                    title: "CTA Color Drift",
                    note: "Use sky-400 token instead of blue-600.",
                    severity: .critical,
                    rect: rect,
                    metrics: regionMetrics
                )
            ],
            checklist: [
                ComponentCheckItem(name: "Layout & Spacing", verdict: .same),
                ComponentCheckItem(name: "Colors & Surfaces", verdict: .differs, note: "Primary CTA wrong fill"),
            ],
            transform: .identity
        )

        let md = AIPromptExporter.renderMarkdown(context, includeRelativeCropPaths: true)
        #expect(md.contains("# Parity Visual Diff Report"))
        #expect(md.contains("### #1 [CRITICAL] CTA Color Drift"))
        #expect(md.contains("#38BDF8"))
        #expect(md.contains("#2563EB"))
        #expect(md.contains("`SAME`"))
        #expect(md.contains("`DIFFERS`"))
        #expect(md.contains("crops/issue-01-reference.png"))

        let json = AIPromptExporter.renderJSON(context)
        #expect(json.contains("\"CTA Color Drift\""))
    }

    @Test("writeBundle creates markdown, JSON, full PNGs, and cropped defect PNGs")
    func writeBundleWritesAllArtifacts() throws {
        let ref = PixelBuffer.solid(width: 64, height: 64, color: RGBAColor(r: 56, g: 189, b: 248))
        let build = PixelBuffer.solid(width: 64, height: 64, color: RGBAColor(r: 245, g: 158, b: 11))
        let summary = DiffAnalyzer.analyze(reference: ref, build: build)
        let rect = NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)

        let context = DiffExportContext(
            sourceA: SourceDescriptor(slot: .reference, kind: .demo(name: "A"), displayName: "A", pixelSize: ref.size),
            sourceB: SourceDescriptor(slot: .build, kind: .demo(name: "B"), displayName: "B", pixelSize: build.size),
            devicePreset: .desktop1440,
            globalSummary: summary,
            annotations: [
                AnnotationItem(index: 1, title: "Center mismatch", rect: rect)
            ],
            checklist: [],
            transform: .identity
        )

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("parity-export-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let result = try AIPromptExporter.writeBundle(
            to: tempDir,
            context: context,
            reference: ref,
            build: build
        )

        #expect(FileManager.default.fileExists(atPath: result.markdownURL.path))
        #expect(FileManager.default.fileExists(atPath: result.jsonURL.path))
        #expect(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("full-reference.png").path))
        #expect(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("full-build.png").path))
        #expect(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("full-diff-heatmap.png").path))
        #expect(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("crops/issue-01-reference.png").path))
        #expect(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("crops/issue-01-build.png").path))
        #expect(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("crops/issue-01-diff.png").path))
    }
}
