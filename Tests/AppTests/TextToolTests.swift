import XCTest
import SceneKit
import simd
@testable import SwipeAndSketch

/// The Text tool through the session, canvas, and kernel.
@MainActor final class TextToolTests: CanvasTestCase {
    /// Text is a sketch (November 27, 2026): placed on a face, made into one sketch of lines and
    /// arcs selected whole, then extruded like any sketch (its letters, not their insides).
    func testTextMakesASketchThatExtrudesLikeAnyOther() async throws {
        let (session, controller) = boxScene()
        let box = session.workspace.bodies[0], boxVolume = try SolidKernel.solid(for: box).volume
        tap(controller, SIMD3(5, 3, 20))
        XCTAssertNotNil(session.selectedFace)
        session.chooseTool(.text)
        XCTAssertNotNil(session.sketchMode?.face, "Text starts on the selected face")
        controller.refresh()
        tap(controller, SIMD3(0.3, -0.2, 20))
        let draft = try XCTUnwrap(session.textDraft)
        XCTAssertTrue(draft.makesSketch)
        XCTAssertEqual(draft.center, .zero, "Snapped to the face's center dot")
        XCTAssertEqual(session.helpTopic, .text)
        XCTAssertEqual(Set(controller.dimensionAnnotations().map(\.target)), [.textHeight, .textAngle, .textGap(0), .textGap(1)],
                       "No depth: a sketch has none until it is extruded")
        session.setText("PLA 0.8")
        XCTAssertTrue(session.applyDimension(6, target: .textHeight))
        XCTAssertFalse(session.applyDimension(0.1, target: .textHeight))
        await session.textPreviewSettled()
        XCTAssertNotNil(session.textPreview)
        attach(controller, "Text sketch being placed")

        session.confirmText()
        XCTAssertNil(session.textDraft)
        XCTAssertNil(session.sketchMode, "Out of the sketch, with the text sketch selected")
        let sketch = try XCTUnwrap(session.workspace.sketches.first { $0.text != nil })
        XCTAssertEqual(session.selection, .sketch(sketch.id))
        XCTAssertEqual(sketch.text?.text, "PLA 0.8")
        XCTAssertEqual(sketch.name, "PLA 0.8")
        XCTAssertEqual(session.workspace.bodies, [box], "The solid is unchanged until the text is extruded")
        XCTAssertGreaterThan(session.workspace.shapes(in: sketch.id).count, 20)
        XCTAssertTrue(session.workspace.shapes(in: sketch.id).allSatisfy { $0.kind == .line || $0.kind == .arc || $0.kind == .circle })
        XCTAssertTrue(session.canEditTextSketch(sketch.id))
        XCTAssertTrue(session.hint.hasPrefix("Text sketch."), session.hint)
        controller.refresh()
        attach(controller, "Text sketch selected whole")

        // Extrude takes the letters: P, L, A, 0, the point, and 8, not the insides of P, A, 0, or 8.
        XCTAssertTrue(session.canExtrude)
        session.beginExtrusion()
        XCTAssertEqual(session.extrusionProfiles.count, 6)
        session.extrusionDepth = 1
        await session.cutPreviewSettled()
        session.confirmExtrusion()
        XCTAssertEqual(session.workspace.bodies.count, 1, "Raised letters join the solid they stand on")
        let raised = try SolidKernel.solid(for: session.workspace.bodies[0])
        XCTAssertEqual(raised.bounds.max.z, 21, accuracy: 1e-6)
        // The same letters as text that is a step of the solid, to within the fitting.
        let spec = try XCTUnwrap(sketch.text?.spec)
        var reference = box
        reference.cuts.append(try XCTUnwrap(ExtrusionCut.text(spec, on: sketch.plane, depth: 1)))
        let expected = try SolidKernel.solid(for: reference).volume - boxVolume
        XCTAssertEqual(raised.volume - boxVolume, expected, accuracy: expected * 0.01)
        session.undo()
        XCTAssertEqual(session.workspace.bodies, [box], "One undo step")

        // Sunk instead, then the same letters again as a solid of their own: an inlay for a
        // second filament, filling the sunk letters exactly.
        session.select(.sketch(sketch.id))
        session.beginExtrusion()
        session.extrusionDepth = -1
        await session.cutPreviewSettled()
        session.confirmExtrusion()
        XCTAssertEqual(session.workspace.bodies.count, 1, "Sinking cuts the solid")
        XCTAssertEqual(try SolidKernel.solid(for: session.workspace.bodies[0]).volume, boxVolume - expected, accuracy: expected * 0.01)
        session.select(.sketch(sketch.id))
        session.beginExtrusion()
        session.chooseExtrusionMode(.newBody)
        session.extrusionDepth = -1
        await session.cutPreviewSettled()
        session.confirmExtrusion()
        XCTAssertEqual(session.workspace.bodies.count, 7, "A solid for each letter (they don't touch)")
        let host = try SolidKernel.solid(for: session.workspace.bodies[0])
        let letters = try session.workspace.bodies.dropFirst().map { try SolidKernel.solid(for: $0) }
        XCTAssertEqual(host.volume + letters.reduce(0) { $0 + $1.volume }, boxVolume, accuracy: expected * 0.01, "Together they are the box")
        XCTAssertTrue(letters.allSatisfy { abs($0.bounds.max.z - 20) < 1e-6 && abs($0.bounds.min.z - 19) < 1e-6 }, "Flush with the face")
        controller.refresh()
        attach(controller, "Sunk text and its letters as a second solid")
        session.undo()
        session.undo()
        session.undo()
        XCTAssertTrue(session.workspace.sketches.allSatisfy { $0.text == nil }, "Making the sketch was one step too")
        XCTAssertEqual(session.workspace.bodies, [box])
    }

    /// A text sketch moves and copies like any sketch, and Edit Text redraws its letters where it is now.
    func testTextSketchMovesCopiesAndIsEditedWhereItIs() async throws {
        let (session, controller) = boxScene()
        tap(controller, SIMD3(5, 3, 20))
        session.chooseTool(.text)
        controller.refresh()
        tap(controller, SIMD3(0, 0, 20))
        session.setText("V1")
        await session.textPreviewSettled()
        session.confirmText()
        let id = try XCTUnwrap(session.workspace.sketches.first { $0.text != nil }?.id)

        // Moved 15 mm with the widget: its plane moves, its letters stay as they were made.
        let start = try XCTUnwrap(session.workspace.sketch(id)).plane.origin
        XCTAssertTrue(session.beginTransform(.move(0)))
        session.updateTransform(15)
        session.finishTransform(cancelled: false)
        let moved = try XCTUnwrap(session.workspace.sketch(id))
        XCTAssertEqual(simd_length(moved.plane.origin - start), 15, accuracy: 1e-6)
        XCTAssertTrue(session.canEditTextSketch(id), "Moving keeps the letters as they were made")

        // Duplicate: the copy is a text sketch of its own.
        session.duplicate(.sketch(id))
        let copies = session.workspace.sketches.filter { $0.text != nil }
        XCTAssertEqual(copies.count, 2)
        let copy = try XCTUnwrap(copies.first { $0.id != id })
        XCTAssertTrue(session.canEditTextSketch(copy.id))

        // Edit Text on the copy: V2, in the same place.
        session.editTextSketch(copy.id)
        let draft = try XCTUnwrap(session.textDraft)
        XCTAssertTrue(draft.editsSketch)
        XCTAssertEqual(draft.text, "V1")
        XCTAssertEqual(session.sketchMode?.plane, copy.plane)
        session.setText("V2")
        await session.textPreviewSettled()
        attach(controller, "Edit Text on a moved copy")
        session.confirmText()
        XCTAssertEqual(session.status, "Text changed")
        XCTAssertEqual(session.selection, .sketch(copy.id))
        XCTAssertEqual(session.workspace.sketch(copy.id)?.text?.text, "V2")
        XCTAssertEqual(session.workspace.sketch(id)?.text?.text, "V1", "The original is untouched")
        XCTAssertEqual(session.workspace.sketch(copy.id)?.plane, copy.plane)
        XCTAssertTrue(session.canEditTextSketch(copy.id))
        XCTAssertEqual(session.workspace.sketch(copy.id)?.name, copy.name, "Its name stays")

        // Cancel leaves the letters as they were.
        session.editTextSketch(copy.id)
        session.setText("V9")
        await session.textPreviewSettled()
        session.cancelText()
        XCTAssertEqual(session.workspace.sketch(copy.id)?.text?.text, "V2")
        XCTAssertEqual(session.selection, .sketch(copy.id))
    }

    func testEmptyTextCannotBeConfirmed() async throws {
        let (session, controller) = boxScene()
        tap(controller, SIMD3(5, 3, 20))
        session.chooseTool(.text)
        controller.refresh()
        tap(controller, SIMD3(0, 0, 20))
        session.setText("   ")
        XCTAssertNotNil(session.textError)
        XCTAssertNil(session.textPreview)
        session.confirmText()
        XCTAssertTrue(session.workspace.sketches.allSatisfy { $0.text == nil })
        session.cancelText()
        XCTAssertNil(session.textDraft)
    }

    /// Embedded text made before text sketches: Edit Text from its inlay still opens it raised,
    /// sunk, or embedded; a change rebuilds the inlay in place, and Sunk takes it away.
    func testOlderEmbeddedTextIsStillEditedWithItsInlay() async throws {
        var bench = AssistantWorkbench(workspace: Workspace(bodies: [try boxBody()]))
        let box = bench.workspace.bodies[0], boxVolume = try SolidKernel.solid(for: box).volume
        try bench.text(body: "Body 01", face: "top", text: "HI", height: 10, depth: -1, inlay: "red")
        let (session, controller) = try await openedScene(bench.workspace)
        XCTAssertEqual(session.workspace.bodies.count, 2)
        let host = session.workspace.bodies[0], inlay = session.workspace.bodies[1]
        XCTAssertEqual(inlay.color, .red)
        let hostSolid = try SolidKernel.solid(for: host), inlaySolid = try SolidKernel.solid(for: inlay)
        XCTAssertEqual(hostSolid.volume + inlaySolid.volume, boxVolume, accuracy: 1e-3)

        // The inlay's top is the text's: Edit Text opens the sunk text, embedded, in its color.
        let inside = try XCTUnwrap(inlaySolid.interiorPoint())
        session.select(.face(try XCTUnwrap(session.faceSelection(bodyID: inlay.id, near: [inside.x, inside.y, 20]))))
        controller.refresh()
        XCTAssertEqual(session.selectedFeature, .text(body: host.id, cut: host.cuts.count - 1))
        session.editSelectedFeature()
        let draft = try XCTUnwrap(session.textDraft)
        XCTAssertFalse(draft.makesSketch)
        XCTAssertEqual(draft.bodyID, host.id)
        XCTAssertEqual(draft.style, .embedded)
        XCTAssertEqual(draft.inlayColor, .red)
        XCTAssertEqual(draft.inlay, inlay.id)
        controller.refresh()
        XCTAssertEqual(Set(controller.dimensionAnnotations().map(\.target)), [.textHeight, .textDepth, .textAngle, .textGap(0), .textGap(1)])
        session.setText("HIT")
        await session.textPreviewSettled()
        session.confirmText()
        XCTAssertEqual(session.workspace.bodies.map(\.id), [host.id, inlay.id], "The inlay is changed in place")
        XCTAssertEqual(session.workspace.bodies[1].inlayStep?.text?.text, "HIT")
        XCTAssertEqual(session.workspace.bodies[1].color, .red)

        // Sunk again: the inlay goes, in the same step.
        session.editText(bodyID: host.id, cut: host.cuts.count - 1)
        session.setTextStyle(.sunk)
        await session.textPreviewSettled()
        session.confirmText()
        XCTAssertEqual(session.workspace.bodies.map(\.id), [host.id])
        session.undo()
        XCTAssertEqual(session.workspace.bodies.count, 2)
        session.undo()
        XCTAssertEqual(session.workspace.bodies[1].inlayStep?.text?.text, "HI", "One undo step each")
    }

    /// Placing text exactly (November 27, 2026): distances to the face's edges typed on the canvas,
    /// an anchor that keeps the letters in place, a Pencil drag, and any turn or one along an edge.
    func testTextIsPlacedExactlyByEdgeDistancesAnchorDragAndTurn() async throws {
        let (session, controller) = boxScene()
        tap(controller, SIMD3(5, 3, 20))
        session.chooseTool(.text)
        controller.refresh()
        tap(controller, SIMD3(0.3, -0.2, 20))
        session.setText("PLA")
        XCTAssertTrue(session.applyDimension(6, target: .textHeight))
        controller.refresh()
        XCTAssertEqual(Set(controller.dimensionAnnotations().map(\.target)), [.textHeight, .textAngle, .textGap(0), .textGap(1)])
        attach(controller, "Text with its distances to the edges")

        // Left, Baseline: the anchor moves to the start of the line; the letters stay put.
        let before = try XCTUnwrap(session.textDraft?.spec?.boxCorners)
        session.setTextAnchor(TextAnchor(horizontal: .left, vertical: .baseline))
        let after = try XCTUnwrap(session.textDraft?.spec?.boxCorners)
        for (a, b) in zip(before, after) { XCTAssertEqual(a.distance(to: b), 0, accuracy: 1e-9) }
        XCTAssertEqual(session.textEdgeGaps.map(\.side), [-1, -1], "Measured from the left and bottom edges")

        // Typed distances: 4 mm in from the left edge, 3 mm up from the bottom.
        XCTAssertTrue(session.applyDimension(4, target: .textGap(0)))
        XCTAssertTrue(session.applyDimension(3, target: .textGap(1)))
        XCTAssertEqual(try XCTUnwrap(session.dimensionValue(.textGap(0))), 4, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(session.dimensionValue(.textGap(1))), 3, accuracy: 1e-9)
        let corner = try XCTUnwrap(session.textDraft?.spec?.boxCorners.first)
        XCTAssertEqual(corner.x, -26, accuracy: 1e-9)
        XCTAssertEqual(corner.y, -17, accuracy: 1e-9)
        XCTAssertFalse(session.applyDimension(-1, target: .textGap(0)))
        await session.textPreviewSettled()
        XCTAssertNotNil(session.textPreview)
        attach(controller, "Text 4 mm from the left and 3 mm from the bottom")

        // Dragged with the Pencil: picked up where it is (no jump), and the preview built at lift.
        let anchor = try XCTUnwrap(session.textDraft?.center)
        let middle = try XCTUnwrap(session.textDraft?.spec?.boxCenter)
        let plane = try XCTUnwrap(session.textDraft?.plane)
        let down = controller.project(SIMD3<Float>(plane.world(middle)))
        controller.pencilBegan(at: down)
        XCTAssertEqual(session.textDraft?.center, anchor, "Touching the text does not move it")
        for step in 1...6 { controller.pencilMoved(to: CGPoint(x: down.x + CGFloat(step) * 12, y: down.y)) }
        XCTAssertNil(session.textPreview, "No solid is built while dragging")
        controller.pencilEnded(at: CGPoint(x: down.x + 72, y: down.y), cancelled: false)
        let dragged = try XCTUnwrap(session.textDraft?.center)
        XCTAssertGreaterThan(dragged.x, anchor.x + 1)
        await session.textPreviewSettled()
        XCTAssertNotNil(session.textPreview)

        // Any angle, typed; it turns about the middle of the letters and no edge is square to it.
        let box = try XCTUnwrap(session.textDraft?.spec?.boxCenter)
        XCTAssertTrue(session.applyDimension(30, target: .textAngle))
        XCTAssertEqual(session.textDraft?.angle, 30)
        XCTAssertEqual(try XCTUnwrap(session.textDraft?.spec?.boxCenter).distance(to: box), 0, accuracy: 1e-9)
        XCTAssertTrue(session.textEdgeGaps.isEmpty)

        // Parallel to an Edge: the next tap on a straight edge turns the text along it.
        session.beginTextEdgePick()
        XCTAssertTrue(session.isPickingTextEdge)
        controller.refresh()
        attach(controller, "Picking an edge to turn the text along")
        tap(controller, SIMD3(30, 5, 20))
        XCTAssertFalse(session.isPickingTextEdge)
        XCTAssertEqual(session.textDraft?.angle, 90, "Along the right edge, reading upward")
        session.beginTextEdgePick()
        tap(controller, SIMD3(0, 0, 20))
        XCTAssertFalse(session.isPickingTextEdge, "A tap away from the edges keeps the angle")
        XCTAssertEqual(session.textDraft?.angle, 90)
        session.setTextAngle(0)
        XCTAssertTrue(session.applyDimension(4, target: .textGap(0)))
        XCTAssertTrue(session.applyDimension(3, target: .textGap(1)))

        // Kept with its anchor; Edit Text measures to the face's edges.
        await session.textPreviewSettled()
        session.confirmText()
        let sketch = try XCTUnwrap(session.workspace.sketches.first { $0.text != nil })
        let saved = try XCTUnwrap(sketch.text)
        XCTAssertEqual(saved.anchor, TextAnchor(horizontal: .left, vertical: .baseline))
        session.editTextSketch(sketch.id)
        XCTAssertEqual(session.textDraft?.anchor, saved.anchor)
        XCTAssertEqual(session.textEdgeGaps.map(\.distance).map { ($0 * 1e6).rounded() / 1e6 }, [4, 3])
        session.cancelText()
    }

    /// Dragging a text sketch with the widget moves only its own nodes: the scene is not rebuilt on
    /// each step, so the solid under it stays put instead of flashing (November 27, 2026).
    func testDraggingATextSketchMovesOnlyItsNodes() async throws {
        let (session, controller) = boxScene()
        tap(controller, SIMD3(5, 3, 20))
        session.chooseTool(.text)
        controller.refresh()
        tap(controller, SIMD3(0, 0, 20))
        session.setText("Swipe & Sketch v1.2")
        XCTAssertTrue(session.applyDimension(3, target: .textHeight))
        await session.textPreviewSettled()
        session.confirmText()
        let id = try XCTUnwrap(session.selectedSketch?.id)
        controller.refresh()
        let renders = controller.solidRenderBuilds
        let bodyNode = try XCTUnwrap(controller.content.childNode(withName: "body|" + session.workspace.bodies[0].id.uuidString, recursively: false))
        XCTAssertTrue(session.beginTransform(.move(1)))
        var rebuilds = 0
        var times: [Double] = []
        for step in 1...10 {
            session.updateTransform(Double(step) * 0.5)
            let start = CACurrentMediaTime()
            controller.refresh()
            times.append((CACurrentMediaTime() - start) * 1000)
            if step == 1 { rebuilds = controller.contentRebuilds }
        }
        print("[drag timing] refresh ms: \(times.map { Int($0.rounded()) })")
        XCTAssertEqual(controller.contentRebuilds, rebuilds, "After the first step only the sketch's nodes move")
        XCTAssertEqual(controller.solidRenderBuilds, renders)
        XCTAssertTrue(bodyNode.parent === controller.content, "The solid's node stays in the scene throughout")
        // Its letters are drawn where the moved sketch is.
        let preview = try XCTUnwrap(session.editPreview)
        let moved = try XCTUnwrap(preview.sketch(id))
        let shape = try XCTUnwrap(preview.shapes(in: id).first)
        let node = try XCTUnwrap(controller.content.childNode(withName: "shape|" + shape.id.uuidString, recursively: false))
        XCTAssertEqual(simd_distance(node.simdPosition, moved.plane.position(height: 0.035)), 0, accuracy: 1e-4)
        session.finishTransform(cancelled: false)
        controller.refresh()
        XCTAssertEqual(session.workspace.sketch(id)?.plane, moved.plane)
        attach(controller, "Text sketch after a widget drag")
    }
}
