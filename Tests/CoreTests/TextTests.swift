import XCTest
import simd
@testable import SwipeAndSketchCore

/// Text embossed onto and debossed into flat faces.
final class TextTests: XCTestCase {
    let top = SketchPlane.through(.init(0, 0, 20), normal: .init(0, 0, 1))!

    func spec(_ text: String = "A8o", height: Double = 8, at center: Point2 = .zero, angle: Double = 0) throws -> TextSpec {
        try XCTUnwrap(TextSpec.make(text, font: TextFonts.defaultFont, height: height, center: center, angle: angle))
    }

    func testOutlinesKnowLettersFromTheirHoles() throws {
        let text = try spec()
        let glyphs = Dictionary(grouping: text.loops, by: \.glyph)
        XCTAssertEqual(glyphs.count, 3)
        // A has one hole, 8 two, o one.
        XCTAssertEqual(glyphs.keys.sorted().map { key in glyphs[key]!.filter { !$0.filled }.count }, [1, 2, 1])
        XCTAssertEqual(glyphs.keys.sorted().map { key in glyphs[key]!.filter(\.filled).count }, [1, 1, 1])
        XCTAssertTrue(text.isValid)
        // Capitals are the height asked for, centered on the point.
        let points = text.loops.filter { $0.glyph == 0 }.flatMap { [$0.start] + $0.segments.flatMap(\.points) }
        XCTAssertEqual(points.map(\.y).max()! - points.map(\.y).min()!, 8, accuracy: 0.05)
        XCTAssertNil(TextSpec.make("   ", font: TextFonts.defaultFont, height: 8, center: .zero, angle: 0), "Nothing to draw")
        XCTAssertNil(TextSpec.make("A", font: "NoSuchFont-Bold", height: 8, center: .zero, angle: 0))
        XCTAssertFalse(TextFonts.available.isEmpty)
    }

    func testEveryInstalledFontIsListedAndCanDrawText() throws {
        let families = TextFonts.installedFamilies()
        let faces = families.flatMap(\.faces)
        XCTAssertGreaterThan(families.count, 20, "The iPad's own fonts")
        XCTAssertEqual(families.map(\.family), families.map(\.family).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        XCTAssertEqual(Set(faces.map(\.name)).count, faces.count, "Each face once")
        XCTAssertFalse(faces.contains { $0.name.hasPrefix(".") || $0.family.hasPrefix(".") }, "No hidden system fonts")
        XCTAssertFalse(faces.contains { $0.family == "Apple Color Emoji" }, "Color fonts have no outlines to cut")
        for choice in TextFonts.available { XCTAssertTrue(faces.contains { $0.name == choice.name }, choice.name) }
        // Uprights before italics.
        let helvetica = try XCTUnwrap(families.first { $0.family == "Helvetica" }?.faces)
        XCTAssertEqual(helvetica.firstIndex { $0.italic }.map { idx in helvetica[idx...].allSatisfy(\.italic) }, true)

        // A font outside the suggested ones works like any other.
        let baskerville = try XCTUnwrap(faces.first { $0.name == "Baskerville-SemiBoldItalic" })
        XCTAssertTrue(TextFonts.isInstalled(baskerville.name))
        XCTAssertEqual(TextFonts.title(for: baskerville.name), "Baskerville SemiBold Italic")
        let text = try XCTUnwrap(TextSpec.make("Ag", font: baskerville.name, height: 8, center: .zero, angle: 0))
        XCTAssertTrue(text.isValid)
        XCTAssertEqual(text.font, baskerville.name)

        XCTAssertEqual(TextFonts.title(for: "Helvetica-Bold"), "Helvetica Bold")
        XCTAssertFalse(TextFonts.isInstalled("NoSuchFont-Bold"))
        XCTAssertEqual(TextFonts.title(for: "NoSuchFont-Bold"), "NoSuchFont-Bold")
    }

    func testEmbossRaisesAndDebossSinksTheLetters() throws {
        let block = try box(depth: 20)
        var raised = block
        raised.cuts.append(try XCTUnwrap(ExtrusionCut.text(try spec(), on: top, depth: 1.5)))
        XCTAssertTrue(raised.isValid)
        let start = Date()
        let raisedSolid = try SolidKernel.solid(for: raised)
        print("[text timing] emboss 3 letters: \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        XCTAssertTrue(raisedSolid.isValidSolid)
        XCTAssertEqual(raisedSolid.bounds.max.z, 21.5, accuracy: 1e-6)
        XCTAssertGreaterThan(raisedSolid.volume, 48_000 + 10)
        let added = raisedSolid.volume - 48_000

        var sunk = block
        sunk.cuts.append(try XCTUnwrap(ExtrusionCut.text(try spec(), on: top, depth: -1.5)))
        let sunkSolid = try SolidKernel.solid(for: sunk)
        XCTAssertTrue(sunkSolid.isValidSolid)
        XCTAssertEqual(sunkSolid.bounds.max.z, 20, accuracy: 1e-6)
        XCTAssertEqual(48_000 - sunkSolid.volume, added * 1.5 / 1.52, accuracy: added * 0.02, "The same letters, sunk instead of raised")
    }

    func testTextOffTheFaceIsRefusedAndTurningWorks() throws {
        var floating = try box(depth: 20)
        floating.cuts.append(try XCTUnwrap(ExtrusionCut.text(try spec(at: Point2(x: 200, y: 0)), on: top, depth: 1)))
        XCTAssertThrowsError(try SolidKernel.solid(for: floating))

        var turned = try box(depth: 20)
        turned.cuts.append(try XCTUnwrap(ExtrusionCut.text(try spec("HI", height: 10, angle: 90), on: top, depth: 1)))
        let bounds = try SolidKernel.solid(for: turned).bounds
        XCTAssertEqual(bounds.max.z, 21, accuracy: 1e-6)
        XCTAssertEqual(bounds.max.x, 30, accuracy: 1e-6, "Still inside the block")
    }

    func testMirroredMovedAndSavedTextKeepsItsLetters() throws {
        var block = try box(depth: 20)
        block.cuts.append(try XCTUnwrap(ExtrusionCut.text(try spec("R"), on: top, depth: -1)))
        let volume = try SolidKernel.solid(for: block).volume
        let image = try XCTUnwrap(block.mirrored(by: try XCTUnwrap(Reflection(across: .right))))
        XCTAssertEqual(try SolidKernel.solid(for: image).volume, volume, accuracy: 1e-3)
        let moved = try XCTUnwrap(block.transformed(by: .rotate(degrees: 90, about: .init(0, 1, 0), through: .zero)))
        XCTAssertEqual(try SolidKernel.solid(for: moved).volume, volume, accuracy: 1e-3)
        let data = try ProjectCodec.encode(Project(workspace: Workspace(bodies: [block])))
        XCTAssertEqual(try ProjectCodec.decode(data).workspace.bodies, [block])
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"font\":\"Helvetica-Bold\""))
    }

    func testEveryOfferedFontBuildsRaisedAndSunkText() throws {
        for font in TextFonts.available {
            let text = try XCTUnwrap(TextSpec.make("Ag8&%R", font: font.name, height: 6, center: .zero, angle: 0), font.name)
            for depth in [1.0, -1.0] {
                var block = try box(depth: 20)
                block.cuts.append(try XCTUnwrap(ExtrusionCut.text(text, on: top, depth: depth)))
                let solid = try SolidKernel.solid(for: block)
                XCTAssertTrue(solid.isValidSolid, "\(font.name) \(depth)")
                XCTAssertEqual(solid.volume > 48_000, depth > 0, font.name)
            }
        }
        let long = try spec("Swipe & Sketch v1.2", height: 4)
        var label = try box(-60, -20, 60, 20, depth: 20)
        label.cuts.append(try XCTUnwrap(ExtrusionCut.text(long, on: top, depth: -0.6)))
        let start = Date()
        XCTAssertTrue(try SolidKernel.solid(for: label).isValidSolid)
        print("[text timing] 19-character label: \(Int(Date().timeIntervalSince(start) * 1000)) ms")
    }

    func testAssistantAddsRaisedAndSunkText() throws {
        var bench = AssistantWorkbench(workspace: Workspace(bodies: [try box(depth: 20)]))
        let raised = try bench.text(body: "Body 01", face: "top", text: "V2", height: 6, depth: 1)
        XCTAssertTrue(raised.hasPrefix("Raised \"V2\" 1 mm"), raised)
        let sunk = try bench.text(body: "Body 01", face: "front", text: "OK", height: 5, depth: -0.6, font: "Courier Bold")
        XCTAssertTrue(sunk.hasPrefix("Sank \"OK\""), sunk)
        XCTAssertEqual(bench.workspace.bodies[0].cuts.last?.text?.font, "Courier-Bold")
        XCTAssertThrowsError(try bench.text(body: "Body 01", face: "top", text: "MUCH TOO LONG FOR THIS", height: 30, depth: 1))
        XCTAssertTrue(bench.summary().contains("debossed text \"OK\""), bench.summary())
    }

    /// Embedded text: the assistant's inlay fills the sunk letters as a solid of its own, follows
    /// an edit of the text, and goes when the text is raised.
    func testAssistantEmbedsTextWithAnInlayThatFollowsItsEdits() throws {
        var bench = AssistantWorkbench(workspace: Workspace(bodies: [try box(depth: 20)]))
        let boxVolume = try SolidKernel.solid(for: bench.workspace.bodies[0]).volume
        XCTAssertThrowsError(try bench.text(body: "Body 01", face: "top", text: "A1", height: 8, depth: 1, inlay: "white"), "An inlay needs sunk text")
        XCTAssertThrowsError(try bench.text(body: "Body 01", face: "top", text: "A1", height: 8, depth: -1, inlay: "plaid"))
        let made = try bench.text(body: "Body 01", face: "top", text: "A1", height: 8, depth: -1, inlay: "white")
        XCTAssertTrue(made.contains("white inlay solid, Body 01 Inlay"), made)
        XCTAssertEqual(bench.workspace.bodies.count, 2)
        let host = bench.workspace.bodies[0], inlay = bench.workspace.bodies[1]
        XCTAssertEqual(inlay.color, .white)
        let both = try SolidKernel.solid(for: host).volume + SolidKernel.solid(for: inlay).volume
        XCTAssertEqual(both, boxVolume, accuracy: 1e-3, "The inlay fills the letters exactly")
        XCTAssertTrue(bench.summary().contains("inlay filling text \"A1\""), bench.summary())

        let edited = try bench.editFeature(body: "Body 01", feature: "text", which: "last", text: "B2")
        XCTAssertTrue(edited.hasSuffix(", with its inlay."), edited)
        XCTAssertEqual(bench.workspace.bodies.map(\.id), [host.id, inlay.id])
        XCTAssertEqual(bench.workspace.bodies[1].inlayStep?.text?.text, "B2")
        XCTAssertEqual(bench.workspace.bodies[1].color, .white)
        XCTAssertThrowsError(try bench.editFeature(body: "Body 01 Inlay", feature: "text", which: "last", text: "C3"), "The inlay's own letters are not a text to edit")

        let raised = try bench.editFeature(body: "Body 01", feature: "text", which: "last", depth: 1)
        XCTAssertTrue(raised.hasSuffix(", and removed its inlay."), raised)
        XCTAssertEqual(bench.workspace.bodies.map(\.id), [host.id])
    }

    func testLetteringAddsNoSnapDots() throws {
        let block = try box(depth: 20)
        let plain = SketchGuides.guides(on: top, bodies: [block])
        var lettered = block
        lettered.cuts.append(try XCTUnwrap(ExtrusionCut.text(try spec("PLA 0.2", height: 5), on: top, depth: -1)))
        XCTAssertEqual(SketchGuides.guides(on: top, bodies: [lettered]).count, plain.count)
    }

    // MARK: Placement (November 27, 2026)

    /// The 60 × 40 box's top face edges, on the top plane.
    func topEdges() throws -> [(Point2, Point2)] {
        SketchGuides.lines(on: top, bodies: [try box(depth: 20)])
    }

    func testAnchorsPlaceThatPointOfTheTextAndKeepItInPlace() throws {
        let centered = try spec("HI", height: 10)
        let box = try XCTUnwrap(centered.box)
        XCTAssertEqual(box.up.lowerBound, -5, accuracy: 0.05, "Capitals centered on the point")
        XCTAssertEqual(box.up.upperBound, 5, accuracy: 0.05)
        XCTAssertEqual(box.along.lowerBound, -box.along.upperBound, accuracy: 0.5)
        XCTAssertNil(centered.anchor, "Centered text saves no anchor")

        let topLeft = TextAnchor(horizontal: .left, vertical: .top)
        let placed = try XCTUnwrap(TextSpec.make("HI", font: TextFonts.defaultFont, height: 10, center: Point2(x: -25, y: 15), angle: 0, anchor: topLeft))
        XCTAssertEqual(placed.anchor, topLeft)
        let placedBox = try XCTUnwrap(placed.box)
        XCTAssertEqual(placedBox.up.upperBound, 0, accuracy: 0.05, "The capitals hang from the anchor")
        XCTAssertEqual(placedBox.up.lowerBound, -10, accuracy: 0.05)
        XCTAssertGreaterThanOrEqual(placedBox.along.lowerBound, 0, "The line starts at the anchor")
        XCTAssertLessThan(placedBox.along.lowerBound, 1.5)

        // Changing the anchor leaves the letters where they are.
        let point = try XCTUnwrap(placed.anchorPoint(.center))
        let again = try XCTUnwrap(TextSpec.make("HI", font: TextFonts.defaultFont, height: 10, center: point, angle: 0))
        for (a, b) in zip(placed.boxCorners, again.boxCorners) { XCTAssertEqual(a.distance(to: b), 0, accuracy: 1e-9) }
        let turned = try XCTUnwrap(TextSpec.make("HI", font: TextFonts.defaultFont, height: 10, center: .zero, angle: 37, anchor: topLeft))
        let back = try XCTUnwrap(TextSpec.make("HI", font: TextFonts.defaultFont, height: 10, center: try XCTUnwrap(turned.anchorPoint(.center)), angle: 37))
        for (a, b) in zip(turned.boxCorners, back.boxCorners) { XCTAssertEqual(a.distance(to: b), 0, accuracy: 1e-9) }

        // Saved with the text; files without one read as centered.
        let data = try JSONEncoder().encode(placed)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"anchor\":{"))
        XCTAssertEqual(try JSONDecoder().decode(TextSpec.self, from: data), placed)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(centered), as: UTF8.self).contains("anchor"))

        XCTAssertEqual(TextAnchor(words: "top left"), topLeft)
        XCTAssertEqual(TextAnchor(words: "Baseline"), TextAnchor(horizontal: .center, vertical: .baseline))
        XCTAssertEqual(TextAnchor(words: "center"), .center)
        XCTAssertNil(TextAnchor(words: "somewhere"))
        XCTAssertEqual(topLeft.title, "Top Left")
        XCTAssertEqual(TextAnchor.center.title, "Center")
    }

    func testEdgeGapsMeasureFromTheLettersAndMoveThemExactly() throws {
        let edges = try topEdges()
        XCTAssertEqual(edges.count, 4)
        let anchor = TextAnchor(horizontal: .left, vertical: .baseline)
        var text = try XCTUnwrap(TextSpec.make("HI", font: TextFonts.defaultFont, height: 8, center: Point2(x: -24, y: -15), angle: 0, anchor: anchor))
        var gaps = text.edgeGaps(to: edges)
        XCTAssertEqual(gaps.map(\.axis), [0, 1])
        XCTAssertEqual(gaps.map(\.side), [-1, -1], "A left, baseline anchor measures from the left and bottom edges")
        let box = try XCTUnwrap(text.box)
        XCTAssertEqual(gaps[0].distance, 6 + box.along.lowerBound, accuracy: 1e-9)
        XCTAssertEqual(gaps[1].distance, 5, accuracy: 0.05)
        XCTAssertEqual(gaps[0].to.x, -30, accuracy: 1e-9)
        XCTAssertEqual(gaps[1].to.y, -20, accuracy: 1e-9)

        // Typed distances move the letters so they are exactly that far from the edge.
        text = try XCTUnwrap(TextSpec.make("HI", font: TextFonts.defaultFont, height: 8, center: text.center(for: gaps[0], at: 3), angle: 0, anchor: anchor))
        gaps = text.edgeGaps(to: edges)
        text = try XCTUnwrap(TextSpec.make("HI", font: TextFonts.defaultFont, height: 8, center: text.center(for: gaps[1], at: 2.5), angle: 0, anchor: anchor))
        gaps = text.edgeGaps(to: edges)
        XCTAssertEqual(gaps[0].distance, 3, accuracy: 1e-9)
        XCTAssertEqual(gaps[1].distance, 2.5, accuracy: 1e-9)
        XCTAssertEqual(text.boxCorners[0].x, -27, accuracy: 1e-9)
        XCTAssertEqual(text.boxCorners[0].y, -17.5, accuracy: 1e-9)

        // Centered text measures to the nearer edges, or the sides asked for.
        let middle = try spec("HI", height: 8, at: Point2(x: 10, y: 4))
        XCTAssertEqual(middle.edgeGaps(to: edges).map(\.side), [1, 1])
        XCTAssertEqual(middle.edgeGaps(to: edges, prefer: [0: -1]).map(\.side), [-1, 1])
        // Turned a quarter, along and up are the face's y and x.
        let quarter = try spec("HI", height: 8, angle: 90)
        let quarterGaps = quarter.edgeGaps(to: edges)
        XCTAssertEqual(quarterGaps.count, 2)
        XCTAssertEqual(quarterGaps[0].to.y.magnitude, 20, accuracy: 1e-9, "Along the line is up the face")
        XCTAssertEqual(quarterGaps[1].to.x.magnitude, 30, accuracy: 1e-9)
        // At an angle no edge is square to the text, and there is nothing beside letters off the face.
        XCTAssertTrue(try spec("HI", height: 8, angle: 30).edgeGaps(to: edges).isEmpty)
        XCTAssertEqual(try spec("HI", height: 8, at: Point2(x: 0, y: 60)).edgeGaps(to: edges).map(\.axis), [1], "Off the face: no edge beside it across")
    }

    func testTextTurnsInPlaceAndParallelToAnEdge() throws {
        let anchor = TextAnchor(horizontal: .left, vertical: .baseline)
        let text = try XCTUnwrap(TextSpec.make("LABEL", font: TextFonts.defaultFont, height: 6, center: Point2(x: -20, y: -10), angle: 0, anchor: anchor))
        let middle = try XCTUnwrap(text.boxCenter)
        let center = text.centerTurned(to: 90)
        let turned = try XCTUnwrap(TextSpec.make("LABEL", font: TextFonts.defaultFont, height: 6, center: center, angle: 90, anchor: anchor))
        XCTAssertEqual(try XCTUnwrap(turned.boxCenter).distance(to: middle), 0, accuracy: 1e-9, "Turned about the middle of its letters")

        XCTAssertEqual(text.angleParallel(to: .zero, Point2(x: 0, y: 10)), 90, "Reads upward")
        XCTAssertEqual(text.angleParallel(to: Point2(x: 10, y: 0), .zero), 0, "Reads left to right")
        XCTAssertEqual(text.angleParallel(to: .zero, Point2(x: 10, y: 10))!, 45, accuracy: 1e-9)
        var upsideDown = text
        upsideDown.angle = 170
        XCTAssertEqual(upsideDown.angleParallel(to: .zero, Point2(x: 10, y: 0)), 180, "The direction nearer its turn now")
        XCTAssertEqual(TextSpec.normalized(270), -90)
        XCTAssertEqual(TextSpec.normalized(-180), 180)

        // A mirror keeps the letters on the same side of the anchor.
        let image = text.mirrored
        XCTAssertEqual(image.anchor, TextAnchor(horizontal: .left, vertical: .top))
        let remade = try XCTUnwrap(TextSpec.make("LABEL", font: TextFonts.defaultFont, height: 6, center: image.center, angle: image.angle, anchor: try XCTUnwrap(image.anchor)))
        let imageBox = try XCTUnwrap(image.box), remadeBox = try XCTUnwrap(remade.box)
        XCTAssertEqual(imageBox.up.lowerBound, remadeBox.up.lowerBound, accuracy: 0.05)
        XCTAssertEqual(imageBox.up.upperBound, remadeBox.up.upperBound, accuracy: 0.05)
    }

    func testAssistantPlacesTextByItsAnchor() throws {
        var bench = AssistantWorkbench(workspace: Workspace(bodies: [try box(depth: 20)]))
        try bench.text(body: "Body 01", face: "top", text: "V2", height: 6, depth: 1, at: SIMD3(-27, 17, 20), anchor: "top left")
        let spec = try XCTUnwrap(bench.workspace.bodies[0].cuts.last?.text)
        XCTAssertEqual(spec.anchor, TextAnchor(horizontal: .left, vertical: .top))
        let gaps = spec.edgeGaps(to: try topEdges())
        XCTAssertEqual(gaps[1].distance, 3, accuracy: 0.05, "3 mm below the top edge")
        XCTAssertLessThan(gaps[0].distance, 3.8)
        XCTAssertThrowsError(try bench.text(body: "Body 01", face: "top", text: "V2", height: 6, depth: 1, anchor: "upside"))
        _ = try bench.editFeature(body: "Body 01", feature: "text", which: "last", text: "V3")
        XCTAssertEqual(bench.workspace.bodies[0].cuts.last?.text?.anchor, spec.anchor, "Editing keeps the anchor")
        XCTAssertEqual(bench.workspace.bodies[0].cuts.last?.text?.center, spec.center)
    }

    // MARK: Text sketches (November 27, 2026)

    func textSketch(_ words: String = "o8A", height: Double = 8, on plane: SketchPlane? = nil) throws -> (Workspace, UUID) {
        let id = UUID()
        let record = SketchText(text: words, font: TextFonts.defaultFont, height: height, center: .zero, angle: 0, anchor: nil)
        let made = try XCTUnwrap(Workspace().placingTextSketch(record, plane: plane ?? top, sketchID: id, name: words))
        return (made, id)
    }

    func testTextSketchIsLinesAndArcsThatKnowTheirLetters() throws {
        let (workspace, id) = try textSketch()
        XCTAssertTrue(workspace.isValid)
        let sketch = try XCTUnwrap(workspace.sketch(id))
        XCTAssertEqual(sketch.name, "o8A")
        XCTAssertEqual(sketch.text?.text, "o8A")
        let shapes = workspace.shapes(in: id)
        XCTAssertTrue(shapes.allSatisfy { [.line, .arc, .circle].contains($0.kind) && $0.isValid })
        XCTAssertEqual(workspace.textShapes(of: id)?.count, shapes.count)

        // Letters, not their insides: o, 8, and A, each one region with its holes.
        let regions = workspace.profiles(in: sketch).filter(\.isSolidProfile)
        let letters = workspace.letterRegions(regions, in: id)
        XCTAssertEqual(letters.count, 3)
        XCTAssertEqual(letters.map { $0.holes?.count ?? 0 }.sorted(), [1, 1, 2])
        XCTAssertGreaterThan(regions.count, letters.count, "The counters are regions too")
        // The letters' area is the font's, to within the fitting.
        let spec = try XCTUnwrap(sketch.text?.spec)
        var block = try box(depth: 20)
        block.cuts.append(try XCTUnwrap(ExtrusionCut.text(spec, on: top, depth: 1)))
        let fontArea = try SolidKernel.solid(for: block).volume - 48_000
        XCTAssertEqual(letters.reduce(0) { $0 + $1.area }, fontArea, accuracy: fontArea * 0.01)

        // Saved and read back.
        let data = try ProjectCodec.encode(Project(workspace: workspace))
        XCTAssertEqual(try ProjectCodec.decode(data).workspace, workspace)
    }

    func testTextSketchKeepsItsLettersThroughMovesAndCopiesUntilTheyAreChanged() throws {
        var (workspace, id) = try textSketch("HI", height: 10)
        // A frame drawn around the letters in the same sketch: still a text sketch, and its region
        // around the letters is not a letter.
        var frame = SketchShape(kind: .rectangle, plane: top, start: Point2(x: -20, y: -10), end: Point2(x: 20, y: 10))
        frame.sketch = id
        workspace.shapes.append(frame)
        XCTAssertNotNil(workspace.textShapes(of: id))
        let sketch = try XCTUnwrap(workspace.sketch(id))
        XCTAssertEqual(workspace.letterRegions(workspace.profiles(in: sketch).filter(\.isSolidProfile), in: id).count, 2)

        let moved = try XCTUnwrap(workspace.transformingSketch(id, by: .rotate(degrees: 90, about: [1, 0, 0], through: .zero), copy: false))
        XCTAssertNotNil(moved.workspace.textShapes(of: id), "A moved sketch's letters are as they were made")
        let copied = try XCTUnwrap(moved.workspace.transformingSketch(id, by: .move([0, 30, 0]), copy: true))
        XCTAssertNotEqual(copied.sketchID, id)
        XCTAssertEqual(copied.workspace.sketch(copied.sketchID)?.text, sketch.text)
        XCTAssertNotNil(copied.workspace.textShapes(of: copied.sketchID))

        // Redrawn: new letters in the same sketch, the frame kept.
        var record = try XCTUnwrap(sketch.text)
        record.text = "HIT"
        let edited = try XCTUnwrap(copied.workspace.placingTextSketch(record, plane: top, sketchID: copied.sketchID, name: nil))
        XCTAssertEqual(edited.sketch(copied.sketchID)?.text?.text, "HIT")
        XCTAssertEqual(edited.sketch(copied.sketchID)?.plane, copied.workspace.sketch(copied.sketchID)?.plane, "Redrawn where it is")
        XCTAssertTrue(edited.shapes(in: copied.sketchID).contains { $0.kind == .rectangle }, "The frame stays")
        XCTAssertNotNil(edited.textShapes(of: copied.sketchID))

        // A letter changed by hand: plain lines and arcs now, which Edit Text leaves alone.
        var trimmed = edited
        let letter = try XCTUnwrap(edited.textShapes(of: copied.sketchID)?.first)
        trimmed.shapes.removeAll { $0.id == letter.id }
        XCTAssertNil(trimmed.textShapes(of: copied.sketchID))
        XCTAssertNil(trimmed.placingTextSketch(record, plane: top, sketchID: copied.sketchID, name: nil))
    }
}
