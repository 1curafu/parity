import Foundation
import ParityCore
import Testing

@Suite("Difference report")
struct DifferenceReportTests {
    private let size = PixelSize(width: 400, height: 800)
    private let orange = RGBAColor(r: 232, g: 98, b: 61, a: 255)
    private let red = RGBAColor(r: 196, g: 67, b: 31, a: 255)

    private func metrics(
        a: RGBAColor, b: RGBAColor, dx: Int? = nil, dy: Int? = nil, max: Double = 30,
        contrast: (Double, Double)? = nil, radius: (Int, Int)? = nil,
        bounds: (PixelRect, PixelRect)? = nil
    ) -> RegionDiffMetrics {
        RegionDiffMetrics(
            matchPercentage: 50, changedPixels: 10, totalPixels: 20, meanDeltaE: 3, maxDeltaE: max,
            averageColorA: a, averageColorB: b, dominantChangedColorA: a, dominantChangedColorB: b,
            estimatedShiftX: dx, estimatedShiftY: dy,
            contrastRatioA: contrast?.0, contrastRatioB: contrast?.1,
            tokenNameA: a == orange ? "accent" : nil, tokenNameB: b == red ? "accent-pressed" : nil,
            cornerRadiusA: radius?.0, cornerRadiusB: radius?.1,
            contentBoundsA: bounds?.0, contentBoundsB: bounds?.1
        )
    }

    private func item(y: Double, metrics: RegionDiffMetrics?, a: String? = nil, b: String? = nil, ignored: Bool? = nil, note: Bool? = nil) -> AnnotationItem {
        AnnotationItem(
            index: 1, title: "", severity: .visual,
            rect: NormalizedRect(x: 0.1, y: y, width: 0.4, height: 0.05), metrics: metrics,
            textA: a, textB: b, isIgnored: ignored, isNote: note
        )
    }

    private func report(_ items: [AnnotationItem], sensitivity: Double = 2.5, motion: MotionDifference? = nil, unit: MeasureUnit = .pixels) -> DifferenceReport {
        .build(items: items, motion: motion, sensitivity: sensitivity, contentSize: size, unit: unit)
    }

    @Test("Hidden and ignored differences stay counted, numbered and named")
    func countsAgree() {
        let weak = RGBAColor(r: 236, g: 104, b: 68, a: 255)
        let r = report([
            item(y: 0.7, metrics: metrics(a: orange, b: red), a: "Pay", b: "Pay"),
            item(y: 0.1, metrics: metrics(a: orange, b: weak, max: 5), a: "On time", b: "On time"),
            item(y: 0.4, metrics: metrics(a: orange, b: red, dx: 6), a: "Seat", b: "Seat", ignored: true),
        ], sensitivity: 6)
        #expect(r.all.map(\.name) == ["On time", "Seat", "Pay"])
        #expect(r.all.map(\.number) == [1, 2, 3])
        #expect(r.headline == "1 difference, 1 hidden, 1 ignored")
        let text = FixInstructions.render(r, context: .init(designName: "Figma", buildName: "iPhone Simulator"))
        #expect(text.contains("Weaker color changes, not listed: \"On time\"."))
        #expect(text.contains("Ignored on purpose, do not change: \"Seat\"."))
        #expect(!text.contains("2. "))
    }

    @Test("The ruler never hides a move, a text change or a changed picture")
    func onlyColorIsFiltered() {
        let r = report([
            item(y: 0.1, metrics: metrics(a: orange, b: orange, dx: 3)),
            item(y: 0.3, metrics: metrics(a: orange, b: orange), a: "Pay", b: "Pay now"),
            item(y: 0.5, metrics: metrics(a: orange, b: orange, max: 60)),
        ], sensitivity: 90)
        #expect(r.shown.count == 3)
        #expect(r.all[1].summary == "Says \u{201C}Pay now\u{201D} instead of \u{201C}Pay\u{201D}.")
        #expect(r.all[2].summary == "Looks different.")
    }

    @Test("No text means coordinates, never an invented name")
    func unnamedAreas() {
        let r = report([item(y: 0.5, metrics: metrics(a: orange, b: red), a: "", b: "")])
        #expect(r.all[0].name == "Area at 40, 400")
        #expect(!r.all[0].isNamedByText)
    }

    @Test("Copied text gives a direction, marks estimates and refuses a failing color")
    func fixText() {
        let bounds = (PixelRect(x: 48, y: 872, width: 300, height: 90), PixelRect(x: 60, y: 880, width: 300, height: 90))
        let r = report([
            item(y: 0.5, metrics: metrics(a: orange, b: red, dx: 12, dy: 8, contrast: (3.4, 5.6), radius: (28, 18), bounds: bounds), a: "Show ticket", b: "Show ticket"),
        ], unit: .points(scale: 2))
        let text = FixInstructions.render(r, context: .init(designName: "Figma", buildName: "Simulator"))
        #expect(text.contains("Position: set to 24, 436, now 30, 440"))
        #expect(text.contains("Color: do not change yet. Design #E8623D (token accent), build #C4431F (token accent-pressed)."))
        #expect(text.contains("contrast 3.4, below AA 4.5. Ask first."))
        #expect(text.contains("Corner radius: about 14 pt in the design, about 9 pt now. Estimated from pixels"))
        #expect(!text.contains("radius: set to"))
        #expect(text.contains("in points from the top left"))
        #expect(r.all[0].rows.filter(\.isEstimate).map(\.kind) == [.radius])
    }

    @Test("Swap turns every value around")
    func swap() {
        let bounds = (PixelRect(x: 40, y: 400, width: 100, height: 40), PixelRect(x: 46, y: 404, width: 120, height: 40))
        let original = item(y: 0.5, metrics: metrics(a: orange, b: red, dx: 6, dy: 4, contrast: (5.6, 3.4), radius: (14, 9), bounds: bounds), a: "Pay", b: "Pay now")
        let back = report([original.swapped()]).all[0]
        let row = { (kind: DifferenceRow.Kind) in back.rows.first { $0.kind == kind } }
        #expect(row(.text)?.design == "Pay now" && row(.text)?.build == "Pay")
        #expect(row(.position)?.design == "46, 404" && row(.position)?.build == "40, 400")
        #expect(row(.width)?.design == "120 px" && row(.width)?.build == "100 px")
        #expect(row(.color)?.design == "#C4431F" && row(.color)?.buildToken == "accent")
        #expect(row(.contrast)?.design == "3.4, too low" && row(.contrast)?.build == "5.6 AA" && row(.radius)?.design == "9 px")
        #expect(back.designContrastBelowAA == 3.4)
        #expect(original.swapped().swapped() == original)
        let motion = MotionDifference(designStart: 8, buildStart: 14, fps: 120)
        #expect(motion.delayMilliseconds == 50 && motion.swapped().delayMilliseconds == -50)
    }

    @Test("Motion counts as a difference and comes last")
    func motion() {
        let r = report([item(y: 0.5, metrics: metrics(a: orange, b: red))], motion: MotionDifference(designStart: 8, buildStart: 14, fps: 120))
        #expect(r.headline == "2 differences")
        #expect(r.all.last?.summary == "Starts 50 ms later than in the design.")
        #expect(r.all.last?.number == 2)
    }

    @Test("Notes are not differences but get their own number")
    func notes() {
        var note = item(y: 0.2, metrics: nil, note: true)
        note.note = "Is this price final?"
        let r = report([note, item(y: 0.5, metrics: metrics(a: orange, b: red))])
        #expect(r.headline == "1 difference")
        #expect(r.notes.map(\.number) == [2])
        #expect(FixInstructions.render(r, context: .init(designName: "A", buildName: "B")).contains("Is this price final?"))
    }

    @Test("Stepping follows the screen and moves on from an ignored one")
    func stepping() {
        let items = [0.1, 0.3, 0.5].map { item(y: $0, metrics: metrics(a: orange, b: red)) }
        var ignored = items
        ignored[1].isIgnored = true
        let r = report(ignored)
        #expect(r.neighbor(of: nil, step: 1)?.id == items[0].id)
        #expect(r.neighbor(of: items[1].id, step: 1)?.id == items[2].id)
        #expect(r.neighbor(of: items[2].id, step: 1)?.id == items[0].id)
        #expect(r.neighbor(of: items[0].id, step: -1)?.id == items[2].id)
    }

    @Test("Reload says what is fixed, left and new")
    func reload() {
        let before = report([0.1, 0.3, 0.5].map { item(y: $0, metrics: metrics(a: orange, b: red)) })
        let after = report([0.305, 0.8].map { item(y: $0, metrics: metrics(a: orange, b: red)) })
        let outcome = ReloadOutcome.compare(before: before, after: after)
        #expect(outcome.fixed.count == 2 && outcome.remaining.count == 1 && outcome.new.count == 1)
        #expect(outcome.sentence == "Reloaded: 2 fixed, 1 left, 1 new.")
    }

    @Test("Points only when the scale is known")
    func units() {
        let web = SourceDescriptor(slot: .build, kind: .webURL(url: "x", preset: .iphonePro), displayName: "", pixelSize: PixelSize(width: 1179, height: 2556))
        let file = SourceDescriptor(slot: .reference, kind: .imageFile(path: "x.png"), displayName: "", pixelSize: PixelSize(width: 1179, height: 2556))
        let other = SourceDescriptor(slot: .reference, kind: .imageFile(path: "y.png"), displayName: "", pixelSize: PixelSize(width: 393, height: 852))
        #expect(MeasureUnit.resolve(design: file, build: web) == .points(scale: 3))
        #expect(MeasureUnit.resolve(design: other, build: web) == .pixels)
        #expect(MeasureUnit.points(scale: 2).number(9) == "4.5")
    }

    @Test("Old sessions without the new fields still open, new fields survive")
    func sessionCompatibility() throws {
        var fresh = item(y: 0.1, metrics: metrics(a: orange, b: red), a: "Pay", b: "Pay", ignored: true)
        fresh.createdAt = Date(timeIntervalSince1970: 0)
        let data = try JSONEncoder().encode(fresh)
        #expect(try JSONDecoder().decode(AnnotationItem.self, from: data) == fresh)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["textA", "textB", "isIgnored", "isNote"] { object[key] = nil }
        let old = try JSONDecoder().decode(AnnotationItem.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.isIgnored == nil && old.textA == nil)
    }

    @Test("Twelve separate changes are all found, and a rescan keeps ignored ones ignored")
    func scanFindsMoreThanEight() {
        let gray = RGBAColor(r: 240, g: 240, b: 240, a: 255)
        func picture(_ color: RGBAColor) -> PixelBuffer {
            var bytes = PixelBuffer.solid(width: 400, height: 600, color: gray).bytes
            for row in 0..<4 { for column in 0..<3 {
                for y in 0..<30 { for x in 0..<60 {
                    let i = ((row * 140 + 40 + y) * 400 + column * 130 + 30 + x) * 4
                    bytes[i] = color.r; bytes[i + 1] = color.g; bytes[i + 2] = color.b
                } }
            } }
            return PixelBuffer(width: 400, height: 600, bytes: bytes)
        }
        let a = picture(orange), b = picture(RGBAColor(r: 40, g: 90, b: 200, a: 255))
        var found = DifferenceScanner.scan(reference: a, build: b, transform: .identity, sensitivity: 2.5)
        #expect(found.count == 12)
        #expect(found.allSatisfy { $0.metrics?.contentBoundsA?.width == 60 && $0.metrics?.contentBoundsB?.height == 30 })
        found[3].isIgnored = true
        let again = DifferenceScanner.merge(
            found: DifferenceScanner.scan(reference: a, build: b, transform: .identity, sensitivity: 2.5),
            previous: found, keepText: true
        )
        #expect(again.filter { $0.isIgnored == true }.map(\.id) == [found[3].id])
        #expect(Set(again.map(\.id)) == Set(found.map(\.id)))
    }

    @Test("A taller picture is cut at the bottom, never stretched")
    func fitToWidth() throws {
        let phone = PixelSize(width: 1000, height: 2000), page = PixelSize(width: 500, height: 1250)
        let fit = try #require(FitToWidth.trims(design: phone, build: page))
        #expect(fit.longer == .build && fit.design == .zero)
        #expect(abs(fit.build.bottom - 0.2) < 1e-9)
        #expect(FitToWidth.trims(design: phone, build: PixelSize(width: 500, height: 1000)) == nil)
    }

    @Test("The shared report numbers every sentence and escapes what people typed")
    func reportPage() {
        var note = item(y: 0.2, metrics: nil, note: true)
        note.note = "<script>alert(1)</script>"
        let r = report([item(y: 0.5, metrics: metrics(a: orange, b: red), a: "Pay", b: "Pay"), note])
        let html = ComparisonReport.html(.init(title: "Ticket", designName: "Figma", buildName: "Simulator", date: "25 December 2026", report: r, designPNG: Data([1]), buildPNG: Data([2]), aspectRatio: 0.5))
        #expect(html.contains("id=\"n1\"") && html.contains("id=\"m1\"") && html.contains("id=\"n2\""))
        #expect(!html.contains("<script>"))
        for word in ["\u{0394}E", "WCAG", "token", "#E8623D"] { #expect(!html.contains(word)) }
    }

    @Test("The background around an element is found, and a filled shape is told from words")
    func surroundings() throws {
        let pair = ExamplePair.make()
        let a = try #require(pair.design.last).buffer, b = try #require(pair.build.last).buffer
        let items = DifferenceScanner.scan(reference: a, build: b, transform: .identity, sensitivity: 2.5).sorted { $0.rect.y < $1.rect.y }
        let found = items.map { AreaSurroundings.find(build: b, referenceSize: a.size, rect: $0.rect, transform: .identity) }
        #expect(found.count == 4 && found.allSatisfy { $0 != nil })
        // The status pill and the button are filled, the seat and the line of text are not.
        #expect(found.map { $0?.solid != nil } == [true, false, true, false])
        // An area that is empty in the build has to stay visible.
        let blank = PixelBuffer.solid(width: 200, height: 200, color: RGBAColor(r: 244, g: 241, b: 234, a: 255))
        #expect(AreaSurroundings.find(build: blank, referenceSize: blank.size, rect: NormalizedRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3), transform: .identity) == nil)
    }

    @Test("The example pair reads correctly end to end")
    func demoPair() {
        let demo = DemoPairGenerator.generateStaticPair()
        let found = DifferenceScanner.scan(reference: demo.referenceFrames[0].buffer, build: demo.buildFrames[0].buffer, transform: .identity, sensitivity: 2.5)
        let r = DifferenceReport.build(items: found, sensitivity: 2.5, contentSize: PixelSize(width: 960, height: 680), unit: .pixels)
        #expect(r.shown.contains { $0.summary.hasPrefix("Moved 6 px right and 4 px down") })
        #expect(!FixInstructions.render(r, context: .init(designName: "A", buildName: "B")).contains("%"))
    }

    @Test("Sentences read like a person wrote them")
    func sentences() {
        let green = RGBAColor(r: 210, g: 234, b: 213, a: 255), paler = RGBAColor(r: 220, g: 234, b: 221, a: 255), blue = RGBAColor(r: 36, g: 87, b: 197, a: 255)
        let r = report([
            item(y: 0.1, metrics: metrics(a: green, b: paler, max: 6), a: "On time", b: "On time"),
            item(y: 0.2, metrics: metrics(a: orange, b: orange), a: "41", b: "14"),
            item(y: 0.3, metrics: metrics(a: orange, b: red, dx: 6, dy: 4, radius: (28, 18)), a: "Pay", b: "Pay"),
            item(y: 0.4, metrics: metrics(a: red, b: blue), a: "Link", b: "Link"),
            item(y: 0.5, metrics: metrics(a: orange, b: orange), a: "Old", b: ""),
        ], motion: MotionDifference(designStart: 8, buildStart: 14, fps: 120))
        #expect(r.all[0].summary == "The green is slightly different.")
        #expect(r.all[0].sentence == "The green of \u{201C}On time\u{201D} is slightly different.")
        #expect(r.all[1].sentence == "\u{201C}14\u{201D} should say \u{201C}41\u{201D}.")
        #expect(r.all[2].sentence == "\u{201C}Pay\u{201D} moved 6 px right and 4 px down. It is darker and has sharper corners.")
        #expect(r.all[3].summary == "Blue instead of red.")
        #expect(r.all[4].sentence == "\u{201C}Old\u{201D} is missing from the build.")
        #expect(r.all[5].sentence == "The movement starts 50 ms later than in the design.")
        for difference in r.all { #expect(!difference.sentence.contains(":") && difference.sentence.hasSuffix(".")) }
    }

    @Test("What a person said survives a scan that did not find the place")
    func waiting() {
        var noted = item(y: 0.4, metrics: metrics(a: orange, b: red), a: "Pay", b: "Pay"), ignored = item(y: 0.7, metrics: metrics(a: orange, b: red), ignored: true)
        noted.note = "Use the token"
        noted.isNote = false
        let plain = item(y: 0.1, metrics: metrics(a: orange, b: red)), before = [noted, ignored, plain]
        let empty = DifferenceScanner.merge(found: [], previous: before, keepText: true)
        let waiting = DifferenceScanner.waiting(before: before, after: empty)
        #expect(empty.isEmpty && Set(waiting.map(\.id)) == [noted.id, ignored.id])
        let found = [item(y: 0.4, metrics: noted.metrics), item(y: 0.7, metrics: ignored.metrics)]
        let back = DifferenceScanner.merge(found: found, previous: empty + waiting, keepText: true)
        #expect(back.first { $0.id == noted.id }?.note == "Use the token" && back.first { $0.id == ignored.id }?.isIgnored == true)
        #expect(DifferenceScanner.waiting(before: empty + waiting, after: back).isEmpty)
    }

    @Test("Texts the scan of earlier versions wrote are not taken for notes")
    func migration() {
        func old(_ note: String) -> AnnotationItem { AnnotationItem(index: 1, title: "Text", note: note, rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1)).migrated() }
        #expect(old("Text: \"a\" \u{2192} \"b\" \u{00B7} ").isNote == nil && old("Text: \"a\" \u{2192} \"b\" \u{00B7} ").note.isEmpty)
        #expect(old("Text: \"a\" \u{2192} \"b\" \u{00B7} Ask Anna").note == "Ask Anna" && old("Text: \"a\" \u{2192} \"b\" \u{00B7} Ask Anna").isNote == true)
        #expect(old("Mine").isNote == true && old("").isNote == nil)
        var new = AnnotationItem(index: 1, title: "", note: "On a difference", rect: NormalizedRect(x: 0, y: 0, width: 0.1, height: 0.1))
        new.isNote = false
        #expect(new.migrated() == new)
    }

    @Test("The moving part is found on every frame")
    func movingBounds() throws {
        let pair = ExamplePair.make()
        let bounds = MotionTimeline.movingBounds(in: pair.design)
        #expect(bounds.count == pair.design.count && bounds[0] == nil)
        // The card ends 24 points from both sides and 124 from the top of 620.
        let end = try #require(bounds.last ?? nil)
        #expect(abs(end.minX - 24.0 / 390) < 0.02 && abs(end.minY - 124.0 / 620) < 0.02 && abs(end.maxX - 366.0 / 390) < 0.02)
        let middle = try #require(bounds[14])
        #expect(middle.minY > end.minY && abs(middle.height - end.height) < 0.03)
    }

    @Test("Each difference has one short value for the end of its line")
    func shortValues() {
        let r = report([
            item(y: 0.1, metrics: metrics(a: orange, b: red, dx: 6, dy: -4)),
            item(y: 0.3, metrics: metrics(a: orange, b: orange), a: "41", b: "14"),
            item(y: 0.5, metrics: metrics(a: orange, b: red)),
        ], motion: MotionDifference(designStart: 8, buildStart: 14, fps: 120))
        #expect(r.all[0].shortValue == "+6, \u{2212}4 px")
        #expect(r.all[1].shortValue == "41, now 14")
        #expect(r.all[2].shortValue.hasPrefix("\u{0394}E "))
        #expect(r.all[3].shortValue == "+50 ms")
        #expect(r.all.map(\.topic) == [.position, .text, .color, .movement])
    }

    @Test("The chosen formula decides what the ruler hides")
    func formula() {
        let weak = item(y: 0.1, metrics: metrics(a: orange, b: red))
        let both = ColorFormula.allCases.map {
            DifferenceReport.build(items: [weak], sensitivity: 1, contentSize: size, unit: .pixels, formula: $0).all[0].colorStrength ?? 0
        }
        #expect(abs(both[1] - ColorMath.deltaE2000(orange, red)) < 0.001)
        #expect(both[0] > both[1])
    }

    @Test("Notes and importance stay with a difference through a new scan, the text and the report")
    func notesOnDifferences() {
        var first = item(y: 0.4, metrics: metrics(a: orange, b: red, dx: 6), a: "Pay", b: "Pay")
        first.note = "Use the <token>"
        first.isNote = false
        first.isImportant = true
        let again = DifferenceScanner.merge(found: [item(y: 0.4, metrics: first.metrics)], previous: [first], keepText: true)
        let r = DifferenceReport.build(
            items: again, motion: MotionDifference(designStart: 8, buildStart: 14, fps: 120), motionNote: "Start together", isMotionImportant: true,
            sensitivity: 2.5, contentSize: size, unit: .pixels
        )
        #expect(r.notes.isEmpty && r.all.map(\.note) == ["Use the <token>", "Start together"])
        let areImportant = r.all.map(\.isImportant)
        #expect(areImportant == [true, true])
        #expect(FixInstructions.render(r, context: .init(designName: "a", buildName: "b")).contains("   Note: Use the <token>"))
        let html = ComparisonReport.html(.init(title: "T", designName: "a", buildName: "b", date: "d", report: r, designPNG: nil, buildPNG: Data([1]), aspectRatio: 0.5))
        #expect(html.contains("Use the &lt;token&gt;") && html.contains("Start together"))
    }

    @Test("Numbers beside a picture never lie on top of each other")
    func numberMarks() {
        let far = NumberMark.group([(1, 10), (2, 60), (12, 61), (3, 90)], gap: 18)
        #expect(far.map(\.label) == ["1", "2, 12", "3"])
        // Two columns of ten at the same heights, and one alone at the top.
        var places: [(number: Int, y: Double)] = [(1, 0)]
        for number in 2...21 {
            let row = number > 11 ? number - 10 : number
            places.append((number, Double(row) * 12 + 40))
        }
        let close: [NumberMark] = NumberMark.group(places, gap: 18)
        let labels: [String] = close.map { $0.label }
        #expect(labels == ["1", "2\u{2013}21"])
        #expect(close[1].from == 64 && close[1].to == 172)
        #expect(NumberMark.group([(10, 5), (11, 5), (12, 5)], gap: 18).map(\.label) == ["10\u{2013}12"])
        #expect(NumberMark.group([], gap: 18).isEmpty)
    }
}

@Suite("Example in the app")
struct ExamplePairTests {
    @Test("Every planted mistake is found, and nothing else")
    func scan() throws {
        let pair = ExamplePair.make()
        let a = try #require(pair.design.last).buffer, b = try #require(pair.build.last).buffer
        let items = DifferenceScanner.scan(reference: a, build: b, transform: .identity, sensitivity: 2.5)
        let source = SourceDescriptor(slot: .reference, kind: .demo(name: ExamplePair.name), displayName: "Example", pixelSize: a.size)
        let timeline = MotionTimeline(framesA: pair.design, framesB: pair.build, fps: ExamplePair.fps)
        let motion = try #require(MotionDifference.measure(in: timeline))
        #expect(motion.delayMilliseconds == 50)
        let report = DifferenceReport.build(items: items, motion: motion, sensitivity: 2.5, contentSize: a.size, unit: .resolve(design: source, build: source))
        #expect(report.shown.count == 5)
        #expect(report.shown[1].summary == "Shows something else.")
        #expect(report.shown[1].rows.isEmpty)
        let button = report.shown[2]
        #expect(button.summary == "Moved 6 pt right and 4 pt down. Darker, with sharper corners.")
        #expect(button.sentence == "The area at 24, 436 moved 6 pt right and 4 pt down. It is darker and has sharper corners.")
        #expect(button.rows.first { $0.kind == .position }?.build == "30, 440")
        #expect(report.shown[0].colorStrength != nil && report.shown[3].colorStrength != nil)
    }
}
