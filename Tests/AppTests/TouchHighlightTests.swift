import XCTest
@testable import SwipeAndSketch

/// Show Touches: which contacts are drawn, for how long, and their tails. Touch delivery itself needs real touches.
@MainActor final class TouchHighlightTests: XCTestCase {
    private final class Contact {}
    private var contacts: [Contact] = []
    private func key() -> ObjectIdentifier { let contact = Contact(); contacts.append(contact); return ObjectIdentifier(contact) }
    private let origin = CGPoint(x: 100, y: 100)

    func testFingerTapStaysReadableThenFades() {
        var model = TouchHighlightModel()
        let finger = key()
        XCTAssertNotNil(model.began(key: finger, kind: .finger, point: origin, radius: 10, time: 0))
        model.ended(key: finger, cancelled: false, time: 0.1)
        XCTAssertEqual(model.marks.count, 1)
        let mark = model.marks[0]
        XCTAssertEqual(mark.ending, .lifted)
        XCTAssertEqual(model.opacity(of: mark, at: 0.29), 1)
        let fading = model.opacity(of: mark, at: 0.40)
        XCTAssertGreaterThan(fading, 0)
        XCTAssertLessThan(fading, 1)
        XCTAssertFalse(model.tick(time: 0.60))
        XCTAssertTrue(model.marks.isEmpty)
    }

    func testLongPressFadesFromLiftNotMinimum() {
        var model = TouchHighlightModel()
        let finger = key()
        model.began(key: finger, kind: .finger, point: origin, radius: 10, time: 0)
        XCTAssertTrue(model.tick(time: 1.0))
        model.ended(key: finger, cancelled: false, time: 2.0)
        let mark = model.marks[0]
        XCTAssertEqual(model.opacity(of: mark, at: 2.0), 1)
        XCTAssertLessThan(model.opacity(of: mark, at: 2.1), 1)
        XCTAssertTrue(model.tick(time: 2.1))
        XCTAssertFalse(model.tick(time: 2.3))
    }

    func testPencilIsAlwaysShown() {
        var model = TouchHighlightModel()
        XCTAssertNotNil(model.began(key: key(), kind: .pencil, point: origin, radius: 80, time: 0))
        XCTAssertEqual(model.marks.map(\.kind), [.pencil])
    }

    func testFingerBeganWhilePencilDownNeverAppears() {
        var model = TouchHighlightModel()
        let pencil = key(), palm = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0)
        XCTAssertNil(model.began(key: palm, kind: .finger, point: CGPoint(x: 300, y: 300), radius: 20, time: 0.1))
        model.ended(key: pencil, cancelled: false, time: 0.5)
        model.moved(key: palm, point: CGPoint(x: 320, y: 300), radius: 20, time: 1.0)
        XCTAssertEqual(model.marks.map(\.kind), [.pencil])
        model.ended(key: palm, cancelled: false, time: 1.1)
        XCTAssertEqual(model.marks.map(\.kind), [.pencil])
    }

    func testFingerDownWhenPencilBeginsIsRemoved() {
        var model = TouchHighlightModel()
        let palm = key(), pencil = key()
        model.began(key: palm, kind: .finger, point: CGPoint(x: 300, y: 300), radius: 20, time: 0)
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0.05)
        let finger = model.marks.first { $0.kind == .finger }
        XCTAssertEqual(finger?.ending, .suppressed)
        XCTAssertEqual(model.opacity(of: finger!, at: 0.14), 0)
        model.moved(key: palm, point: CGPoint(x: 340, y: 300), radius: 20, time: 0.1)
        XCTAssertEqual(model.marks.first { $0.kind == .finger }?.point, CGPoint(x: 300, y: 300))
        model.ended(key: pencil, cancelled: false, time: 0.2)
        model.ended(key: palm, cancelled: false, time: 0.3)
        _ = model.tick(time: 0.3)
        XCTAssertFalse(model.marks.contains { $0.kind == .finger })
    }

    func testFingerSoonAfterPencilLiftIsPalm() {
        var model = TouchHighlightModel()
        let pencil = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0)
        model.ended(key: pencil, cancelled: false, time: 1.0)
        XCTAssertNil(model.began(key: key(), kind: .finger, point: origin, radius: 20, time: 1.2))
        XCTAssertNotNil(model.began(key: key(), kind: .finger, point: origin, radius: 20, time: 1.4))
    }

    func testWideContactIsPalm() {
        var model = TouchHighlightModel()
        XCTAssertNil(model.began(key: key(), kind: .finger, point: origin, radius: 60, time: 0))
        let growing = key()
        XCTAssertNotNil(model.began(key: growing, kind: .finger, point: origin, radius: 20, time: 0))
        model.moved(key: growing, point: origin, radius: 50, time: 0.05)
        XCTAssertEqual(model.marks.last?.ending, .suppressed)
        XCTAssertFalse(model.tick(time: 0.2))
    }

    func testTailStartsPastThresholdAndAgesOut() {
        var model = TouchHighlightModel()
        let finger = key()
        model.began(key: finger, kind: .finger, point: origin, radius: 10, time: 0)
        model.moved(key: finger, point: CGPoint(x: 109, y: 100), radius: 10, time: 0.02)
        XCTAssertFalse(model.marks[0].trailing)
        model.moved(key: finger, point: CGPoint(x: 111, y: 100), radius: 10, time: 0.04)
        XCTAssertTrue(model.marks[0].trailing)
        XCTAssertEqual(model.marks[0].samples.count, 3)
        _ = model.tick(time: 0.33)
        XCTAssertEqual(model.marks[0].samples.map(\.time), [0.04])
        _ = model.tick(time: 0.5)
        XCTAssertTrue(model.marks[0].samples.isEmpty, "Held still, the tail empties")
        XCTAssertEqual(model.marks.count, 1, "The mark stays while the finger is down")
    }

    func testTailKeepsAtMostSixtySamples() {
        var model = TouchHighlightModel()
        let pencil = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0)
        for step in 1...100 { model.moved(key: pencil, point: CGPoint(x: 100 + CGFloat(step), y: 100), radius: 1, time: Double(step) * 0.001) }
        XCTAssertEqual(model.marks[0].samples.count, 60)
        XCTAssertEqual(model.marks[0].point, CGPoint(x: 200, y: 100))
    }

    func testCancelledContactGoesQuickly() {
        var model = TouchHighlightModel()
        let finger = key()
        model.began(key: finger, kind: .finger, point: origin, radius: 10, time: 0)
        model.ended(key: finger, cancelled: true, time: 0.02)
        XCTAssertEqual(model.marks[0].ending, .cancelled)
        XCTAssertFalse(model.tick(time: 0.35))
    }

    func testTwoFingersMoveIndependently() {
        var model = TouchHighlightModel()
        let a = key(), b = key()
        model.began(key: a, kind: .finger, point: CGPoint(x: 100, y: 100), radius: 10, time: 0)
        model.began(key: b, kind: .finger, point: CGPoint(x: 300, y: 100), radius: 10, time: 0)
        model.moved(key: a, point: CGPoint(x: 80, y: 100), radius: 10, time: 0.05)
        model.moved(key: b, point: CGPoint(x: 330, y: 100), radius: 10, time: 0.05)
        XCTAssertEqual(model.marks.map(\.point), [CGPoint(x: 80, y: 100), CGPoint(x: 330, y: 100)])
        XCTAssertEqual(Set(model.marks.map(\.id)).count, 2)
    }

    func testRemoveAllLeavesNothing() {
        var model = TouchHighlightModel()
        let finger = key()
        model.began(key: finger, kind: .finger, point: origin, radius: 10, time: 0)
        model.began(key: key(), kind: .pencil, point: origin, radius: 1, time: 0)
        model.removeAll()
        XCTAssertTrue(model.marks.isEmpty)
        XCTAssertFalse(model.tick(time: 0))
        model.ended(key: finger, cancelled: false, time: 0.1)
        XCTAssertTrue(model.marks.isEmpty)
    }

    func testUnknownEndAndRepeatedBeginAreHarmless() {
        var model = TouchHighlightModel()
        model.ended(key: key(), cancelled: false, time: 0)
        XCTAssertTrue(model.marks.isEmpty)
        let finger = key()
        model.began(key: finger, kind: .finger, point: origin, radius: 10, time: 0)
        model.began(key: finger, kind: .finger, point: origin, radius: 10, time: 0.01)
        XCTAssertEqual(model.marks.map(\.ending), [.cancelled, nil])
        model.ended(key: finger, cancelled: false, time: 0.05)
        XCTAssertFalse(model.tick(time: 1))
    }

    // MARK: The drawn Pencil

    private let degrees = CGFloat.pi / 180

    func testPencilKeepsItsLeanAndDrawsItself() {
        var model = TouchHighlightModel()
        let pencil = key()
        let pose = TouchHighlightModel.Pose(azimuth: 40 * degrees, altitude: 55 * degrees)
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0, pose: pose)
        XCTAssertEqual(model.marks[0].pose, pose)
        XCTAssertTrue(model.marks[0].showsPencil)
        let finger = key()
        model.ended(key: pencil, cancelled: false, time: 0.1)
        model.began(key: finger, kind: .finger, point: CGPoint(x: 400, y: 400), radius: 10, time: 1)
        XCTAssertNil(model.marks.last?.pose, "Fingers have no lean")
        XCTAssertFalse(model.marks.last?.showsPencil ?? true)
    }

    func testPencilWithoutAnglesLeansRightHanded() {
        var model = TouchHighlightModel()
        model.began(key: key(), kind: .pencil, point: origin, radius: 1, time: 0)
        XCTAssertEqual(model.marks[0].pose, TouchHighlightStyle.pencilDefaultPose)
    }

    func testOnePencilAtATime() {
        var model = TouchHighlightModel()
        let first = key(), second = key()
        model.began(key: first, kind: .pencil, point: origin, radius: 1, time: 0)
        model.ended(key: first, cancelled: false, time: 0.05)
        model.began(key: second, kind: .pencil, point: CGPoint(x: 140, y: 100), radius: 1, time: 0.2)
        XCTAssertEqual(model.marks.map(\.showsPencil), [false, true], "The fading tap keeps its ring but gives up the Pencil")
        XCTAssertEqual(model.opacity(of: model.marks[0], at: 0.2), 1)
    }

    func testPencilHoldsLongerThenWithdraws() {
        var model = TouchHighlightModel()
        let pencil = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0)
        XCTAssertEqual(model.withdrawal(of: model.marks[0], at: 0.05), 0, "Down: on the glass")
        model.ended(key: pencil, cancelled: false, time: 0.1)
        let mark = model.marks[0]
        XCTAssertEqual(model.withdrawal(of: mark, at: 0.49), 0, "A quick tap stays readable for half a second")
        XCTAssertEqual(model.opacity(of: mark, at: 0.49), 1)
        let midway = model.withdrawal(of: mark, at: 0.65)
        XCTAssertGreaterThan(midway, 0.4)
        XCTAssertLessThan(midway, 0.6)
        XCTAssertEqual(model.opacity(of: mark, at: 0.65), 1 - midway, accuracy: 1e-9)
        XCTAssertEqual(model.withdrawal(of: mark, at: 0.8), 1)
        XCTAssertFalse(model.tick(time: 0.81))
    }

    func testLeanFollowsSmoothlyAndHoldsWhenUpright() {
        var model = TouchHighlightModel()
        let pencil = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0, pose: .init(azimuth: 10 * degrees, altitude: 50 * degrees))
        model.moved(key: pencil, point: origin, radius: 1, time: 0.01, pose: .init(azimuth: 30 * degrees, altitude: 52 * degrees))
        XCTAssertEqual(model.marks[0].pose?.azimuth ?? 0, 20 * degrees, accuracy: 1e-9, "Half of each turn at once")
        XCTAssertEqual(model.marks[0].pose?.altitude ?? 0, 52 * degrees, accuracy: 1e-9)
        model.moved(key: pencil, point: origin, radius: 1, time: 0.02, pose: .init(azimuth: 200 * degrees, altitude: 85 * degrees))
        XCTAssertEqual(model.marks[0].pose?.azimuth ?? 0, 20 * degrees, accuracy: 1e-9, "Nearly upright, the direction is held")
        XCTAssertEqual(model.marks[0].pose?.altitude ?? 0, 85 * degrees, accuracy: 1e-9)
    }

    func testLeanTurnsTheShortWayAcrossHalfTurn() {
        let turned = TouchHighlightModel.steadied(.init(azimuth: 170 * degrees, altitude: 0.8), toward: .init(azimuth: -170 * degrees, altitude: 0.8))
        XCTAssertEqual(turned.azimuth, 180 * degrees, accuracy: 1e-9)
    }

    func testPencilIsLifeSizeAndLiesTowardTheCapAtFullLength() {
        let style = TouchHighlightStyle.self
        XCTAssertEqual(style.pencilLength / style.pointsPerMillimeter, 166, accuracy: 1e-9)
        XCTAssertEqual(style.pencilWidth / style.pointsPerMillimeter, 8.9, accuracy: 1e-9)
        let length = style.pencilLength
        let cap = CGPoint(x: length, y: 0)
        let leaning = PencilFigure.placement(pose: .init(azimuth: 45 * degrees, altitude: 30 * degrees), withdrawal: 0)
        let steep = PencilFigure.placement(pose: .init(azimuth: 45 * degrees, altitude: 60 * degrees), withdrawal: 0)
        XCTAssertEqual(PencilFigure.project(.zero, leaning), .zero, "The tip stays on the contact")
        let low = PencilFigure.project(cap, leaning), high = PencilFigure.project(cap, steep)
        XCTAssertGreaterThan(low.y, 0, "The cap end lies toward the azimuth: lower right for a right-handed hold")
        XCTAssertEqual(low.x, low.y, accuracy: 1e-6)
        XCTAssertEqual(hypot(low.x, low.y), length, accuracy: 1e-6, "Drawn flat at full length")
        XCTAssertEqual(hypot(high.x, high.y), length, accuracy: 1e-6, "However it is tilted")
        let across = PencilFigure.project(CGPoint(x: 0, y: style.pencilWidth / 2), leaning)
        XCTAssertEqual(hypot(across.x, across.y), style.pencilWidth / 2, accuracy: 1e-6, "The same width all along")
        let left = PencilFigure.project(cap, PencilFigure.placement(pose: .init(azimuth: 135 * degrees, altitude: 30 * degrees), withdrawal: 0))
        XCTAssertLessThan(left.x, 0, "A left-handed hold leans the other way")
    }

    func testFigureStartsExactlyAtTheTip() {
        let box = PencilFigure.outline.boundingBoxOfPath
        XCTAssertEqual(box.minX, 0, accuracy: 0.01, "The nib's rounded point is on the contact")
        XCTAssertEqual(box.maxX, TouchHighlightStyle.pencilLength, accuracy: 0.01)
        XCTAssertEqual(box.height, TouchHighlightStyle.pencilWidth, accuracy: 0.01)
        XCTAssertTrue(PencilFigure.outline.boundingBoxOfPath.contains(PencilFigure.flat.boundingBoxOfPath), "The flat side is on the barrel")
    }

    func testPencilPicturesAreRenderedOnceAndCoverTheFigure() throws {
        let pencil = try XCTUnwrap(PencilArt.pencil(scale: 2))
        XCTAssertTrue(pencil === PencilArt.pencil(scale: 2), "Rendered once and shared")
        let frame = PencilArt.frame(padding: PencilArt.pencilPadding)
        XCTAssertEqual(pencil.width, Int(frame.width * 2))
        XCTAssertEqual(pencil.height, Int(frame.height * 2))
        XCTAssertTrue(frame.contains(PencilFigure.outline.boundingBoxOfPath), "Room for the whole figure and its edge")
        XCTAssertLessThan(frame.minX, 0, "The tip is inside the picture, not on its edge")
        let shadow = try XCTUnwrap(PencilArt.shadow(scale: 2, color: UIColor.black.cgColor))
        XCTAssertTrue(shadow === PencilArt.shadow(scale: 2, color: UIColor.black.cgColor))
        XCTAssertGreaterThan(shadow.width, pencil.width, "Room for the blur")
    }

    func testBarrelIsSeenFromThePersonHoldingIt() {
        let bounds = CGRect(x: 0, y: 0, width: 1376, height: 1032)
        let tip = CGPoint(x: bounds.midX, y: bounds.midY)
        let viewer = PencilFigure.viewer(from: tip, in: bounds)
        XCTAssertEqual(viewer.dx, 0, accuracy: 1e-9, "Centered, the eye is straight in front")
        XCTAssertGreaterThan(viewer.dy, 0, "The eye is beyond the bottom edge")
        let pose = TouchHighlightModel.Pose(azimuth: 40 * degrees, altitude: 55 * degrees)
        let cap = CGPoint(x: TouchHighlightStyle.pencilLength, y: 0)
        let above = PencilFigure.project(cap, PencilFigure.placement(pose: pose, withdrawal: 0))
        let seen = PencilFigure.project(cap, PencilFigure.placement(pose: pose, withdrawal: 0, viewer: viewer))
        XCTAssertEqual(PencilFigure.project(.zero, PencilFigure.placement(pose: pose, withdrawal: 0, viewer: viewer)), .zero,
                       "The tip on the glass stays on the contact")
        XCTAssertGreaterThan(above.y, 0, "Straight from above, a right-handed Pencil points toward the bottom")
        XCTAssertLessThan(atan2(seen.y, seen.x), atan2(above.y, above.x) - 30 * degrees,
                          "From in front, the raised cap end appears turned away from the viewer")
        XCTAssertGreaterThan(seen.x, 0, "It still leans to the right")
        let hovering = PencilFigure.project(.zero, PencilFigure.placement(pose: pose, withdrawal: 0, height: 80, viewer: viewer))
        XCTAssertLessThan(hovering.y, 0, "A hovering tip appears a little beyond its landing point, away from the viewer")
    }

    func testTiltIsClampedSoTheBarrelNeverVanishes() {
        let upright = PencilFigure.placement(pose: .init(azimuth: 0, altitude: .pi / 2), withdrawal: 0)
        XCTAssertEqual(upright.tilt, TouchHighlightStyle.pencilMaximumTilt)
        XCTAssertGreaterThan(PencilFigure.project(CGPoint(x: TouchHighlightStyle.pencilLength, y: 0), upright).x, 60)
        XCTAssertEqual(PencilFigure.placement(pose: .init(azimuth: 0, altitude: 0), withdrawal: 0).tilt, TouchHighlightStyle.pencilMinimumTilt)
    }

    func testWithdrawingLiftsTheTipAlongTheBarrelAndPartsTheShadow() {
        let pose = TouchHighlightModel.Pose(azimuth: 0, altitude: 45 * degrees)
        let down = PencilFigure.placement(pose: pose, withdrawal: 0), away = PencilFigure.placement(pose: pose, withdrawal: 1)
        XCTAssertEqual(away.lift, TouchHighlightStyle.pencilWithdrawDistance)
        let tip = PencilFigure.project(.zero, away)
        XCTAssertGreaterThan(tip.x, 0, "The tip rises back toward the cap end")
        XCTAssertEqual(tip.y, 0, accuracy: 1e-9)
        XCTAssertEqual(CGPoint.zero.applying(PencilFigure.shadowTransform(down)), .zero, "Touching, the shadow meets the tip")
        XCTAssertEqual(PencilFigure.shadowStrength(down), 0, "and is not drawn")
        let shadowTip = CGPoint.zero.applying(PencilFigure.shadowTransform(away))
        XCTAssertGreaterThan(shadowTip.y, 0, "Lifted, the shadow falls below the tip")
        XCTAssertGreaterThan(PencilFigure.shadowStrength(away), 0)
    }

    // MARK: Hover

    private let lean = TouchHighlightModel.Pose(azimuth: 40 * .pi / 180, altitude: 55 * .pi / 180)

    func testHoverIsStrongerNearTheGlassAndFadesAfterLeaving() {
        var model = TouchHighlightModel()
        model.hovered(point: origin, pose: lean, zOffset: 0.5, time: 0)
        XCTAssertEqual(model.hover?.height, 0.5)
        XCTAssertEqual(model.hoverOpacity(at: 0), 0.65, accuracy: 1e-9)
        model.hovered(point: origin, pose: lean, zOffset: 0, time: 0.1)
        XCTAssertEqual(model.hoverOpacity(at: 0.1), TouchHighlightStyle.hoverNearOpacity, accuracy: 1e-9)
        XCTAssertFalse(model.tick(time: 0.5), "A Pencil held still above the glass needs no frames")
        model.hoverEnded(time: 1.0)
        XCTAssertEqual(model.hoverOpacity(at: 1.125), TouchHighlightStyle.hoverNearOpacity / 2, accuracy: 1e-9)
        XCTAssertTrue(model.tick(time: 1.1))
        XCTAssertFalse(model.tick(time: 1.3))
        XCTAssertNil(model.hover)
    }

    func testHoverHidesWhileTouchingAndTakesOverAfterLifting() {
        var model = TouchHighlightModel()
        let pencil = key()
        model.hovered(point: origin, pose: lean, zOffset: 0.2, time: 0)
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0.1, pose: lean)
        XCTAssertEqual(model.hoverOpacity(at: 0.1), 0, "Touching, the contact draws the Pencil")
        model.ended(key: pencil, cancelled: false, time: 0.2)
        XCTAssertEqual(model.hoverOpacity(at: 0.25), 0, "Until hover is reported again, the lifted contact draws it")
        XCTAssertTrue(model.marks[0].showsPencil)
        model.hovered(point: CGPoint(x: 104, y: 98), pose: lean, zOffset: 0.1, time: 0.3)
        XCTAssertGreaterThan(model.hoverOpacity(at: 0.3), 0)
        XCTAssertFalse(model.marks[0].showsPencil, "One Pencil: the hovering one")
        XCTAssertEqual(model.opacity(of: model.marks[0], at: 0.3), 1, "The tap's ring stays readable")
    }

    func testHoverDirectionIsCorrectedByTheTouchThatFollows() {
        // As measured on an iPad in landscape: hover 124°, touch 34°, the same hold.
        var model = TouchHighlightModel()
        let reported = TouchHighlightModel.Pose(azimuth: 124 * degrees, altitude: 53 * degrees)
        model.hovered(point: origin, pose: reported, zOffset: 0.08, time: 0)
        let pencil = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0.05,
                    pose: .init(azimuth: 34 * degrees, altitude: 53 * degrees))
        XCTAssertEqual(model.hoverAzimuthCorrection, -90 * degrees, accuracy: 1e-9)
        model.ended(key: pencil, cancelled: false, time: 0.3)
        model.hovered(point: origin, pose: .init(azimuth: 130 * degrees, altitude: 53 * degrees), zOffset: 0.4, time: 2)
        // 130° reported is 40° corrected; steadied halfway from the earlier hover, itself turned to 34°.
        XCTAssertEqual(model.hover?.pose.azimuth ?? 0, 37 * degrees, accuracy: 1e-6,
                       "A later hover is turned to match, with no swing from the uncorrected one")
    }

    func testHoverDirectionIsCorrectedByTheLiftBeforeIt() {
        var model = TouchHighlightModel()
        let pencil = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 0, pose: .init(azimuth: 34 * degrees, altitude: 50 * degrees))
        model.ended(key: pencil, cancelled: false, time: 0.1)
        model.hovered(point: origin, pose: .init(azimuth: -56 * degrees, altitude: 50 * degrees), zOffset: 0.05, time: 0.15)
        XCTAssertEqual(model.hoverAzimuthCorrection, 90 * degrees, accuracy: 1e-9)
        XCTAssertEqual(model.hover?.pose.azimuth ?? 0, 34 * degrees, accuracy: 1e-6)
    }

    func testCorrectionIsOnlyLearnedFromAMatchingHold() {
        let touch = TouchHighlightModel.Pose(azimuth: 34 * degrees, altitude: 53 * degrees)
        XCTAssertEqual(TouchHighlightModel.learnedCorrection(hover: .init(azimuth: 34 * degrees, altitude: 53 * degrees), touch: touch), 0)
        XCTAssertNil(TouchHighlightModel.learnedCorrection(hover: .init(azimuth: 79 * degrees, altitude: 53 * degrees), touch: touch),
                     "Halfway between quarter turns: the Pencil turned in between")
        XCTAssertNil(TouchHighlightModel.learnedCorrection(hover: .init(azimuth: 124 * degrees, altitude: 85 * degrees), touch: touch),
                     "Nearly upright, the direction is unsteady")
        XCTAssertNil(TouchHighlightModel.learnedCorrection(hover: .init(azimuth: 124 * degrees, altitude: 0), touch: touch),
                     "No hover angles")
        var model = TouchHighlightModel()
        model.hovered(point: origin, pose: .init(azimuth: 124 * degrees, altitude: 53 * degrees), zOffset: 0.5, time: 0)
        model.began(key: key(), kind: .pencil, point: origin, radius: 1, time: 1, pose: touch)
        XCTAssertEqual(model.hoverAzimuthCorrection, 0, "A hover long before the touch teaches nothing")
    }

    func testPalmNearHoveringPencilIsHidden() {
        var model = TouchHighlightModel()
        model.hovered(point: CGPoint(x: 500, y: 500), pose: lean, zOffset: 0.3, time: 0)
        XCTAssertNil(model.began(key: key(), kind: .finger, point: CGPoint(x: 650, y: 620), radius: 20, time: 0.1), "The hand's side")
        XCTAssertNotNil(model.began(key: key(), kind: .finger, point: CGPoint(x: 200, y: 400), radius: 20, time: 0.1), "The other hand")
        XCTAssertNotNil(model.began(key: key(), kind: .finger, point: CGPoint(x: 1300, y: 500), radius: 20, time: 0.1), "Out of reach")
        model.hoverEnded(time: 1)
        XCTAssertNil(model.began(key: key(), kind: .finger, point: CGPoint(x: 650, y: 620), radius: 20, time: 1.2))
        XCTAssertNotNil(model.began(key: key(), kind: .finger, point: CGPoint(x: 650, y: 620), radius: 20, time: 1.4))
    }

    func testPalmDownBeforeThePencilApproachesIsRemoved() {
        var model = TouchHighlightModel()
        let palm = key(), other = key()
        model.began(key: palm, kind: .finger, point: CGPoint(x: 650, y: 620), radius: 20, time: 0)
        model.began(key: other, kind: .finger, point: CGPoint(x: 200, y: 400), radius: 20, time: 0)
        model.hovered(point: CGPoint(x: 500, y: 500), pose: lean, zOffset: 0.3, time: 0.1)
        XCTAssertEqual(model.marks.map(\.ending), [.suppressed, nil])
    }

    func testHoverWithoutAnglesKeepsTheLastLean() {
        var model = TouchHighlightModel()
        model.hovered(point: origin, pose: nil, zOffset: 0.5, time: 0)
        XCTAssertEqual(model.hover?.pose, TouchHighlightStyle.pencilDefaultPose)
        let pencil = key()
        model.began(key: pencil, kind: .pencil, point: origin, radius: 1, time: 1, pose: lean)
        model.ended(key: pencil, cancelled: false, time: 1.1)
        model.hovered(point: origin, pose: nil, zOffset: 0.5, time: 1.2)
        XCTAssertEqual(model.hover?.pose, lean)
    }

    func testHoveringPencilFloatsAboveItsShadow() {
        let placement = PencilFigure.placement(pose: lean, withdrawal: 0, height: 80)
        XCTAssertEqual(PencilFigure.project(.zero, placement), .zero, "Seen from above, the tip is over the landing point")
        let shadowTip = CGPoint.zero.applying(PencilFigure.shadowTransform(placement))
        XCTAssertGreaterThan(shadowTip.y, 20, "The higher it hovers, the further its shadow falls from the tip")
        let cap = CGPoint(x: TouchHighlightStyle.pencilLength, y: 0)
        let touching = PencilFigure.project(cap, PencilFigure.placement(pose: lean, withdrawal: 0))
        XCTAssertGreaterThan(hypot(PencilFigure.project(cap, placement).x, PencilFigure.project(cap, placement).y),
                             hypot(touching.x, touching.y), "Raised, it is nearer, so larger")
    }

    func testHoverObserverOnlyWatchesThePencil() {
        let hover = PencilHoverObserver()
        let other = UIPanGestureRecognizer()
        XCTAssertEqual(hover.allowedTouchTypes.map(\.intValue), [UITouch.TouchType.pencil.rawValue])
        XCTAssertFalse(hover.cancelsTouchesInView)
        XCTAssertFalse(hover.canPrevent(other))
        XCTAssertFalse(hover.canBePrevented(by: other))
        XCTAssertTrue(hover.gestureRecognizer(hover, shouldRecognizeSimultaneouslyWith: other))
    }

    func testInstallsOnceAndRemovesCompletely() throws {
        let highlighter = TouchHighlighter()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        func observers(_ name: String = TouchObserver.identifier) -> Int { window.gestureRecognizers?.filter { $0.name == name }.count ?? 0 }
        func hosts() -> Int { window.layer.sublayers?.filter { $0.name == TouchObserver.identifier }.count ?? 0 }
        XCTAssertEqual(observers(), 0)
        highlighter.setEnabled(true)
        highlighter.attach(to: window)
        highlighter.attach(to: window)
        XCTAssertEqual(observers(), 1)
        XCTAssertEqual(observers(PencilHoverObserver.identifier), 1)
        XCTAssertEqual(hosts(), 1)
        XCTAssertEqual(window.layer.sublayers?.first { $0.name == TouchObserver.identifier }?.zPosition, 100_000)
        highlighter.hovered(at: CGPoint(x: 50, y: 50), pose: nil, zOffset: 0.5, in: window)
        highlighter.setEnabled(false)
        XCTAssertEqual(observers(), 0)
        XCTAssertEqual(observers(PencilHoverObserver.identifier), 0)
        XCTAssertEqual(hosts(), 0)
        XCTAssertFalse(highlighter.isAnimating)
    }

    func testObserverNeverInterferes() {
        let observer = TouchObserver()
        let other = UIPanGestureRecognizer()
        XCTAssertFalse(observer.cancelsTouchesInView)
        XCTAssertFalse(observer.delaysTouchesBegan)
        XCTAssertFalse(observer.delaysTouchesEnded)
        XCTAssertFalse(observer.requiresExclusiveTouchType)
        XCTAssertFalse(observer.canPrevent(other))
        XCTAssertFalse(observer.canBePrevented(by: other))
        XCTAssertFalse(observer.shouldRequireFailure(of: other))
        XCTAssertFalse(observer.shouldBeRequiredToFail(by: other))
        XCTAssertEqual(Set(observer.allowedTouchTypes.map(\.intValue)), [UITouch.TouchType.direct.rawValue, UITouch.TouchType.pencil.rawValue])
    }

    func testFollowsTheSwitchAndLaunchArgument() {
        XCTAssertEqual(TouchHighlighter.shared.isEnabled, TouchHighlighter.wanted)
    }
}
