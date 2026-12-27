import Foundation

/// One web page for a person who does not have Parity: both pictures, every difference in plain
/// words, and numbers that lead from the sentence to its place in the build.
public enum ComparisonReport {
    public struct Content: Sendable {
        public var title: String
        public var designName: String
        public var buildName: String
        public var date: String
        public var report: DifferenceReport
        public var designPNG: Data?
        public var buildPNG: Data?
        public var aspectRatio: Double
        /// What a person wrote about the whole screen.
        public var comment: String

        public init(title: String, designName: String, buildName: String, date: String, report: DifferenceReport, designPNG: Data?, buildPNG: Data?, aspectRatio: Double, comment: String = "") {
            self.title = title
            self.designName = designName
            self.buildName = buildName
            self.date = date
            self.report = report
            self.designPNG = designPNG
            self.buildPNG = buildPNG
            self.comment = comment
            self.aspectRatio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1
        }
    }

    public static func html(_ content: Content) -> String {
        let report = content.report
        var left: [String] = []
        if !report.hidden.isEmpty { left.append("Weaker color changes, not listed: \(names(report.hidden)).") }
        if !report.ignored.isEmpty { left.append("Left as they are on purpose: \(names(report.ignored)).") }
        if !report.skippedAreas.isEmpty { left.append("\(report.skippedAreas.count == 1 ? "One area was" : "\(report.skippedAreas.count) areas were") not checked.") }

        let places = report.shown.compactMap { d in (d.buildRect ?? d.rect).map { (number: d.number, y: $0.minY + min($0.height / 2, 0.03)) } }
            + report.notes.map { (number: $0.number, y: $0.rect.minY + $0.rect.height / 2) }
        let wide = content.aspectRatio > 1.2
        // Heights are parts of the picture. A label needs about 18 points of the size it is usually shown at.
        let shownHeight = (wide ? 1000 : 460) / content.aspectRatio
        let marks = NumberMark.group(places, gap: 18 / shownHeight).map { mark in
            "<a class=\"mark\" href=\"#n\(mark.id)\" id=\"m\(mark.id)\" style=\"top:\(percent(mark.middle))\">\(mark.label)</a>"
        }.joined()
        let markOf = Dictionary(NumberMark.group(places, gap: 18 / shownHeight).flatMap { mark in mark.numbers.map { ($0, mark.id) } }, uniquingKeysWith: { a, _ in a })

        let items = report.shown.map { difference in
            item(number: difference.number, text: difference.sentence, note: difference.note, mark: markOf[difference.number])
        } + report.notes.map { item(number: $0.number, text: $0.text, note: "", mark: markOf[$0.number]) }

        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(escape(content.title))</title>
        <style>
        :root{color-scheme:light dark;--bg:#fff;--ink:#111;--soft:#5e5e5e;--line:#dcdcdc;--mark:#2457c5}
        @media(prefers-color-scheme:dark){:root{--bg:#222;--ink:#f3f3f3;--soft:#adadad;--line:#383838;--mark:#8fb4ff}}
        *{box-sizing:border-box}
        body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 -apple-system,system-ui,"Segoe UI",sans-serif;-webkit-font-smoothing:antialiased}
        main{max-width:1120px;margin:0 auto;padding:64px 28px 88px}
        h1{font-size:34px;line-height:1.1;font-weight:600;letter-spacing:-.025em;margin:0 0 10px;text-wrap:balance}
        p{margin:0}
        .soft{color:var(--soft)}
        .comment{margin-top:18px;max-width:640px;white-space:pre-line}
        .pictures{display:grid;grid-template-columns:\(wide ? "1fr" : "1fr 1fr");gap:44px 72px;margin:44px 0 52px;padding-left:44px;align-items:start}
        figure{margin:0;position:relative}
        figure .frame{position:relative}
        figure img{display:block;width:100%;height:auto;outline:1px solid var(--line)}
        figcaption{margin:0 0 12px;color:var(--soft);font-size:14px}
        figcaption b{color:var(--ink);font-weight:600}
        .mark{position:absolute;right:calc(100% + 12px);transform:translateY(-50%);color:var(--soft);font-size:14px;line-height:1;padding:3px 0;font-variant-numeric:tabular-nums;white-space:nowrap;text-decoration:none}
        .mark:hover,.mark:target{color:var(--mark);font-weight:600}
        ol{list-style:none;margin:0;padding:0;max-width:720px}
        li{display:grid;grid-template-columns:32px 1fr;padding:12px 0;border-top:1px solid var(--line);scroll-margin-top:20px}
        li:target a{color:var(--mark);font-weight:600}
        li a{color:var(--soft);text-decoration:none;font-variant-numeric:tabular-nums}
        .rest{margin-top:28px;color:var(--soft);max-width:720px}
        :focus-visible{outline:2px solid var(--mark);outline-offset:3px}
        @media(max-width:620px){main{padding:32px 18px 56px}.pictures{grid-template-columns:1fr}h1{font-size:28px}}
        @media print{:root{--bg:#fff;--ink:#000;--soft:#444;--mark:#2457c5}main{padding:0}li{break-inside:avoid}}
        </style></head><body><main>
        <h1>\(escape(content.title))</h1>
        <p class="soft">\(escape(report.headline)). \(escape(content.date)).</p>
        \(content.comment.isEmpty ? "" : "<p class=\"comment\">\(escape(content.comment))</p>")
        <div class="pictures">
        \(figure(side: "Design", name: content.designName, png: content.designPNG, marks: ""))
        \(figure(side: "Build", name: content.buildName, png: content.buildPNG, marks: marks))
        </div>
        \(items.isEmpty ? "<p>The build matches the design.</p>" : "<ol>\(items.joined())</ol>")
        \(left.isEmpty ? "" : "<p class=\"rest\">\(escape(left.joined(separator: " ")))</p>")
        </main></body></html>
        """
    }

    private static func item(number: Int, text: String, note: String, mark: Int?) -> String {
        let extra = note.isEmpty ? "" : "<p class=\"soft\">\(escape(note))</p>"
        return "<li id=\"n\(number)\"><a href=\"#m\(mark ?? number)\">\(number)</a><div><p>\(escape(text))</p>\(extra)</div></li>"
    }

    private static func figure(side: String, name: String, png: Data?, marks: String) -> String {
        guard let png else { return "" }
        let caption = "\(side), \(name)"
        return "<figure><figcaption><b>\(side)</b>, \(escape(name))</figcaption><div class=\"frame\"><img alt=\"\(escape(caption))\" src=\"data:image/png;base64,\(png.base64EncodedString())\">\(marks)</div></figure>"
    }

    private static func names(_ differences: [Difference]) -> String {
        differences.map { $0.isNamedByText ? "\u{201C}\($0.name)\u{201D}" : $0.name }.joined(separator: ", ")
    }

    private static func percent(_ value: Double) -> String { String(format: "%.2f%%", min(max(value, 0), 1) * 100) }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
