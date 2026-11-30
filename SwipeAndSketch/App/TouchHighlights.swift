import UIKit
import UIKit.UIGestureRecognizerSubclass
import CoreImage

/// Show Touches: a mark at every finger contact and a drawn Apple Pencil at every Pencil contact, leaning the way the
/// real one leans, drawn inside the app's own windows so that screen recordings show where the screen was touched.
/// Off by default; Settings → Workspace turns it on.

/// Every size, color strength, and duration in one place, so they can be tuned after watching a recording.
enum TouchHighlightStyle {
    static let fingerDiameter: CGFloat = 44
    static let fingerFillAlpha: CGFloat = 0.18
    static let fingerStrokeAlpha: CGFloat = 0.95
    static let fingerStrokeWidth: CGFloat = 2.5
    static let fingerHaloOpacity: Float = 0.35
    static let fingerHaloRadius: CGFloat = 3
    static let fingerTailAlpha: CGFloat = 0.28
    static let fingerTailWidth: CGFloat = 10
    static let fingerTailDuration: TimeInterval = 0.30

    static let pencilDiameter: CGFloat = 24
    static let pencilCasingAlpha: CGFloat = 0.95
    static let pencilCasingWidth: CGFloat = 5.5
    static let pencilRingWidth: CGFloat = 3
    static let pencilTailEnabled = true
    static let pencilTailAlpha: CGFloat = 0.45
    static let pencilTailWidth: CGFloat = 4
    static let pencilTailDuration: TimeInterval = 0.20

    // The drawn Pencil: life-size, tip on the contact, barrel toward the cap end, drawn flat at full length.
    /// Points per millimeter on the glass (264 pixels per inch at 2 pixels per point, most iPads).
    static let pointsPerMillimeter: CGFloat = 132 / 25.4
    /// 166 mm long and 8.9 mm across, like Apple Pencil Pro.
    static let pencilLength: CGFloat = 166 * pointsPerMillimeter
    static let pencilWidth: CGFloat = 8.9 * pointsPerMillimeter
    /// The nib: its length, its width at the seam, and the rounding of its point.
    static let pencilNibLength: CGFloat = 8 * pointsPerMillimeter
    static let pencilNibWidth: CGFloat = 4.4 * pointsPerMillimeter
    static let pencilNibPointRadius: CGFloat = 0.9 * pointsPerMillimeter
    /// The barrel's width just past the seam, and where its curved taper reaches full width (from the tip).
    static let pencilTaperStartWidth: CGFloat = 5 * pointsPerMillimeter
    static let pencilConeLength: CGFloat = 30 * pointsPerMillimeter
    /// The flat side: where it starts and stops along the barrel (from the tip, and short of the cap end), and its
    /// edges across the barrel as fractions of the width from the shaded rim.
    static let pencilFlatStart: CGFloat = 20 * pointsPerMillimeter
    static let pencilFlatEndInset: CGFloat = 3.2 * pointsPerMillimeter
    static let pencilFlatEdges: (CGFloat, CGFloat) = (0.36, 0.84)
    static let pencilOutlineAlpha: CGFloat = 0.14
    static let pencilOutlineWidth: CGFloat = 0.8
    static let pencilNibAlpha: CGFloat = 0.1
    static let pencilSeamAlpha: CGFloat = 0.28
    /// The whole Pencil is drawn this strongly, so the model shows through it.
    static let pencilBodyOpacity: Float = 0.82
    /// Viewing distance for the slight growth of a raised (hovering or withdrawing) Pencil.
    static let pencilPerspective: CGFloat = 2300
    /// Where the person holding the Pencil looks from, in points: this high above the glass, above a spot this far
    /// beyond the screen's bottom edge, centered left to right (about 45 cm up and 25 cm in front, an iPad on a desk).
    /// The raised barrel is drawn as seen from there, so it lies along the real Pencil instead of the view from
    /// straight above the tip, which would point well toward the bottom of the screen.
    static let viewerHeight: CGFloat = 2300
    static let viewerForward: CGFloat = 1300
    /// A Pencil steeper than this is drawn at this angle: an upright one would be seen end-on and vanish.
    static let pencilMaximumTilt: CGFloat = 63 * .pi / 180
    static let pencilMinimumTilt: CGFloat = 8 * .pi / 180
    /// Above this altitude the reported direction is unsteady, so the last steady one is kept.
    static let pencilSteadyAltitude: CGFloat = 80 * .pi / 180
    /// The fraction of each change in direction taken at once, which smooths jitter without visible lag.
    static let pencilAzimuthFollow: CGFloat = 0.5
    /// The shadow on the glass: offset per point of height, its fall (down and slightly right), strength, and blur.
    static let pencilShadowLength: CGFloat = 0.3
    static let pencilShadowDirection = CGVector(dx: 0.24, dy: 0.97)
    static let pencilShadowOpacity: Float = 0.28
    static let pencilShadowBlur: CGFloat = 6
    /// The shadow shows only once the Pencil is off the glass, reaching full strength this high.
    static let pencilShadowFullHeight: CGFloat = 30
    /// After lifting, the Pencil stays this long (so a quick tap reads on video), then withdraws along its own axis
    /// by `pencilWithdrawDistance` while it fades. On iPads with Pencil hover, the hovering Pencil takes over instead.
    static let pencilMinimumVisible: TimeInterval = 0.50
    static let pencilFadeOut: TimeInterval = 0.30
    static let pencilWithdrawDistance: CGFloat = 15 * pointsPerMillimeter
    /// How the Pencil leans when nothing has reported its angles yet (debug mouse input): a right-handed hold.
    static let pencilDefaultPose = TouchHighlightModel.Pose(azimuth: 40 * .pi / 180, altitude: 55 * .pi / 180)

    /// Hover (iPads with Pencil hover): how high the Pencil is drawn above the glass at the top of the hover range,
    /// its strength just above the glass and at the top of the range, how quickly it fades after leaving the range,
    /// and the dot marking where it will land, which grows stronger as it nears the glass.
    static let hoverHeight: CGFloat = 12 * pointsPerMillimeter
    static let hoverNearOpacity: CGFloat = 0.9
    static let hoverFarOpacity: CGFloat = 0.4
    static let hoverFadeOut: TimeInterval = 0.25
    static let hoverDotDiameter: CGFloat = 10
    static let hoverDotCasingWidth: CGFloat = 2.5
    static let hoverDotAlpha: CGFloat = 0.85
    /// While the Pencil hovers, a finger landing within this reach of the landing point, on the hand's side (no more
    /// than `palmHoverBehind` the other way along the barrel), is the palm and is not drawn.
    static let palmHoverReach: CGFloat = 600
    static let palmHoverBehind: CGFloat = 60

    static let rippleScale: CGFloat = 2
    static let rippleOpacity: Float = 0.6
    static let rippleDuration: TimeInterval = 0.45

    static let tailThreshold: CGFloat = 10
    static let maximumTailSamples = 60
    static let minimumVisible: TimeInterval = 0.30
    static let fadeOut: TimeInterval = 0.25
    static let cancelledFade: TimeInterval = 0.10
    static let suppressedFade: TimeInterval = 0.08

    /// Contacts wider than this are palms, the same limit the canvas's tap-away uses.
    static let palmRadius: CGFloat = 45
    /// Fingers that land this soon after the Pencil lifts are the palm shifting between strokes.
    static let palmAfterPencil: TimeInterval = 0.30
}

/// Which contacts are shown, for how long, and their tails. No UIKit views and no clock: every call takes the time.
struct TouchHighlightModel {
    enum Kind: Equatable { case finger, pencil }
    enum Ending: Equatable { case lifted, cancelled, suppressed }
    struct Sample: Equatable { var point: CGPoint; var time: TimeInterval }
    /// Which way the Pencil leans, in radians as UITouch reports them: the azimuth points from the tip toward the cap
    /// end in window coordinates (0 along +x, growing clockwise on screen); the altitude is 0 lying flat, π/2 upright.
    struct Pose: Equatable, Sendable { var azimuth: CGFloat; var altitude: CGFloat }

    struct Mark: Identifiable, Equatable {
        let id: Int
        let kind: Kind
        var point: CGPoint
        var start: CGPoint
        var began: TimeInterval
        var ended: TimeInterval?
        var ending: Ending?
        var trailing = false
        var samples: [Sample] = []
        var pose: Pose?
        /// Whether this mark draws the Pencil itself. There is one Pencil, so a new contact or a hover takes it from a
        /// fading one.
        var showsPencil = false
    }

    /// The Pencil above the glass: the point it would land on, its lean, its height (0 at the glass, 1 at the top of the
    /// hover range), when it was last reported, and when it left the range.
    struct Hover: Equatable {
        var point: CGPoint
        var pose: Pose
        var height: CGFloat
        var updated: TimeInterval
        var ended: TimeInterval?
    }

    private(set) var marks: [Mark] = []
    private(set) var hover: Hover?
    private var live: [ObjectIdentifier: Int] = [:]
    private var suppressed: Set<ObjectIdentifier> = []
    private var pencils: Set<ObjectIdentifier> = []
    private var lastPencilEnd: TimeInterval?
    /// The last lean reported by a contact or a hover, for a hover that reports none.
    private var lastPose: Pose?
    /// Added to the hover's reported direction. In landscape, iPads have been seen reporting the hover direction a
    /// quarter turn from the touch direction for the same hold, so it is learned whenever the Pencil goes from hover
    /// to touch or back (`learnedCorrection`); the highlighter keeps one per interface orientation.
    var hoverAzimuthCorrection: CGFloat = 0
    private var lastRawHover: (pose: Pose, time: TimeInterval)?
    private var lastRawTouch: Pose?
    private var nextID = 1

    /// A contact came down. Returns the new mark's id, or nil when the contact is suppressed as a palm.
    @discardableResult
    mutating func began(key: ObjectIdentifier, kind: Kind, point: CGPoint, radius: CGFloat, time: TimeInterval, pose: Pose? = nil) -> Int? {
        if live[key] != nil || suppressed.contains(key) { ended(key: key, cancelled: true, time: time) }
        switch kind {
        case .pencil:
            for (other, id) in live where mark(id)?.kind == .finger { suppress(other, time: time) }
            for index in marks.indices where marks[index].kind == .pencil && marks[index].ended != nil {
                marks[index].showsPencil = false
            }
            pencils.insert(key)
        case .finger:
            let afterPencil = lastPencilEnd.map { time - $0 < TouchHighlightStyle.palmAfterPencil } ?? false
            if !pencils.isEmpty || afterPencil || radius > TouchHighlightStyle.palmRadius || nearHoveringPencil(point, time: time) {
                suppressed.insert(key)
                return nil
            }
        }
        let id = nextID
        nextID += 1
        var mark = Mark(id: id, kind: kind, point: point, start: point, began: time, samples: [Sample(point: point, time: time)])
        if kind == .pencil {
            if let pose {
                lastRawTouch = pose
                // The hover just before touching was the same hold.
                if let hovered = lastRawHover, time - hovered.time < Self.handoverWindow,
                   let correction = Self.learnedCorrection(hover: hovered.pose, touch: pose) {
                    correctHover(by: correction)
                }
            }
            mark.pose = pose ?? lastPose ?? TouchHighlightStyle.pencilDefaultPose
            mark.showsPencil = true
            lastPose = mark.pose
        }
        marks.append(mark)
        live[key] = id
        return id
    }

    mutating func moved(key: ObjectIdentifier, point: CGPoint, radius: CGFloat, time: TimeInterval, pose: Pose? = nil) {
        guard let id = live[key], let index = marks.firstIndex(where: { $0.id == id }) else { return }
        if marks[index].kind == .finger && radius > TouchHighlightStyle.palmRadius { suppress(key, time: time); return }
        marks[index].point = point
        if let pose, marks[index].kind == .pencil {
            lastRawTouch = pose
            marks[index].pose = Self.steadied(marks[index].pose, toward: pose)
            lastPose = marks[index].pose
        }
        let start = marks[index].start
        if !marks[index].trailing && hypot(point.x - start.x, point.y - start.y) > TouchHighlightStyle.tailThreshold {
            marks[index].trailing = true
        }
        marks[index].samples.append(Sample(point: point, time: time))
        let excess = marks[index].samples.count - TouchHighlightStyle.maximumTailSamples
        if excess > 0 { marks[index].samples.removeFirst(excess) }
    }

    mutating func ended(key: ObjectIdentifier, cancelled: Bool, time: TimeInterval) {
        if suppressed.remove(key) != nil { return }
        guard let id = live.removeValue(forKey: key) else { return }
        if pencils.remove(key) != nil { lastPencilEnd = time }
        guard let index = marks.firstIndex(where: { $0.id == id }) else { return }
        marks[index].ended = time
        marks[index].ending = cancelled ? .cancelled : .lifted
    }

    /// The Pencil was reported above the glass (`zOffset` as UIKit reports it: 0 at the glass, 1 at the top of the
    /// range; `pose` nil when this iPad reports no hover angles, which keeps the last lean).
    mutating func hovered(point: CGPoint, pose: Pose?, zOffset: CGFloat, time: TimeInterval) {
        if let pose {
            lastRawHover = (pose, time)
            // The first hover after lifting is the same hold as the last touch.
            if pencils.isEmpty, let lifted = lastPencilEnd, time - lifted < Self.handoverWindow, let touch = lastRawTouch,
               let correction = Self.learnedCorrection(hover: pose, touch: touch) {
                correctHover(by: correction)
            }
        }
        let corrected = pose.map { Pose(azimuth: $0.azimuth + hoverAzimuthCorrection, altitude: $0.altitude) }
        let previous = hover?.ended == nil ? hover?.pose : nil
        let resolved = corrected.map { Self.steadied(previous, toward: $0) } ?? previous ?? lastPose ?? TouchHighlightStyle.pencilDefaultPose
        hover = Hover(point: point, pose: resolved, height: min(1, max(0, zOffset)), updated: time)
        lastPose = resolved
        guard pencils.isEmpty else { return }
        // The Pencil lifted from the glass is now this one, so the lifted contact stops drawing it (its ring fades on).
        for index in marks.indices where marks[index].kind == .pencil && marks[index].ended != nil {
            marks[index].showsPencil = false
        }
        // A palm that came down before the Pencil approached.
        for (key, id) in live {
            if let finger = mark(id), finger.kind == .finger, nearHoveringPencil(finger.point, time: time) { suppress(key, time: time) }
        }
    }

    /// The Pencil left the hover range; it fades over `hoverFadeOut`.
    mutating func hoverEnded(time: TimeInterval) {
        guard hover != nil, hover?.ended == nil else { return }
        hover?.ended = time
    }

    /// How strongly the hovering Pencil is drawn: stronger nearer the glass, fading after it leaves the range, and not
    /// at all while the Pencil touches or until a hover is reported after it lifts (until then the lifted contact
    /// draws it).
    func hoverOpacity(at time: TimeInterval) -> CGFloat {
        guard let hover, pencils.isEmpty, lastPencilEnd.map({ hover.updated >= $0 }) ?? true else { return 0 }
        let style = TouchHighlightStyle.self
        let strength = style.hoverNearOpacity + (style.hoverFarOpacity - style.hoverNearOpacity) * hover.height
        guard let ended = hover.ended else { return strength }
        return strength * min(1, max(0, 1 - CGFloat((time - ended) / style.hoverFadeOut)))
    }

    /// Drops aged tail samples, finished marks, and a faded hover. Returns false when nothing is left to animate
    /// (a hovering Pencil held still needs no frames; each hover report redraws it).
    mutating func tick(time: TimeInterval) -> Bool {
        for index in marks.indices {
            let oldest = time - Self.tailDuration(marks[index].kind)
            marks[index].samples.removeAll { $0.time < oldest }
        }
        let model = self
        marks.removeAll { model.opacity(of: $0, at: time) <= 0 && $0.samples.isEmpty }
        if let ended = hover?.ended, time - ended >= TouchHighlightStyle.hoverFadeOut { hover = nil }
        return !marks.isEmpty || hover?.ended != nil
    }

    /// Ends everything at once (app resigning active, window going away, switch turned off).
    mutating func removeAll() {
        marks.removeAll()
        hover = nil
        live.removeAll()
        suppressed.removeAll()
        pencils.removeAll()
        lastPencilEnd = nil
        lastPose = nil
        lastRawHover = nil
        lastRawTouch = nil
    }

    /// 1 while down and during the minimum visible time, then falling to 0 over the fade.
    func opacity(of mark: Mark, at time: TimeInterval) -> CGFloat { 1 - withdrawal(of: mark, at: time) }

    /// 0 while down and during the minimum visible time, then rising to 1 over the fade: how far the Pencil has
    /// withdrawn from the glass, and how far any mark has faded.
    func withdrawal(of mark: Mark, at time: TimeInterval) -> CGFloat {
        guard let ended = mark.ended, let ending = mark.ending else { return 0 }
        let style = TouchHighlightStyle.self
        let progress: TimeInterval
        switch ending {
        case .lifted:
            let pencil = mark.kind == .pencil
            let hold = max(ended, mark.began + (pencil ? style.pencilMinimumVisible : style.minimumVisible))
            progress = (time - hold) / (pencil ? style.pencilFadeOut : style.fadeOut)
        case .cancelled: progress = (time - ended) / style.cancelledFade
        case .suppressed: progress = (time - ended) / style.suppressedFade
        }
        return min(1, max(0, CGFloat(progress)))
    }

    static func tailDuration(_ kind: Kind) -> TimeInterval {
        kind == .pencil ? TouchHighlightStyle.pencilTailDuration : TouchHighlightStyle.fingerTailDuration
    }

    /// Follows the reported lean, keeping the last direction while the Pencil is nearly upright (where the reported
    /// direction swings about) and taking only part of each change, so the drawn barrel does not jitter.
    static func steadied(_ old: Pose?, toward new: Pose) -> Pose {
        guard let old else { return new }
        guard new.altitude < TouchHighlightStyle.pencilSteadyAltitude else { return Pose(azimuth: old.azimuth, altitude: new.altitude) }
        let turn = remainder(new.azimuth - old.azimuth, 2 * .pi)
        return Pose(azimuth: old.azimuth + turn * TouchHighlightStyle.pencilAzimuthFollow, altitude: new.altitude)
    }

    /// How soon a touch follows a hover report (or a hover report follows a lift) for both to be the same hold.
    static let handoverWindow: TimeInterval = 0.2

    /// The correction that turns the hover's direction into the touch's, when both are from the same hold: a whole
    /// number of quarter turns (the difference seen comes from screen orientation), and only when both directions
    /// are steady and the difference is near a quarter turn, so a Pencil turned between the two teaches nothing.
    static func learnedCorrection(hover: Pose, touch: Pose) -> CGFloat? {
        let steady = TouchHighlightStyle.pencilSteadyAltitude
        guard hover.altitude > 0, hover.altitude < steady, touch.altitude < steady else { return nil }
        let quarter = CGFloat.pi / 2
        let difference = remainder(touch.azimuth - hover.azimuth, 2 * .pi)
        let turns = (difference / quarter).rounded()
        guard abs(difference - turns * quarter) < 25 * .pi / 180 else { return nil }
        return remainder(turns * quarter, 2 * .pi)
    }

    /// Adopts a learned correction, turning a hover already drawn so it does not swing over from the old one.
    private mutating func correctHover(by correction: CGFloat) {
        let change = remainder(correction - hoverAzimuthCorrection, 2 * .pi)
        guard abs(change) > 1e-6 else { return }
        hoverAzimuthCorrection = correction
        hover?.pose.azimuth += change
    }

    private func mark(_ id: Int) -> Mark? { marks.first { $0.id == id } }

    /// Whether a finger at this point is the palm of the hand holding a hovering Pencil (or one that just left the
    /// range): near the landing point and not well behind it along the barrel, where the other hand would be.
    private func nearHoveringPencil(_ point: CGPoint, time: TimeInterval) -> Bool {
        guard let hover, hover.ended.map({ time - $0 < TouchHighlightStyle.palmAfterPencil }) ?? true else { return false }
        let dx = point.x - hover.point.x, dy = point.y - hover.point.y
        guard hypot(dx, dy) < TouchHighlightStyle.palmHoverReach else { return false }
        return dx * cos(hover.pose.azimuth) + dy * sin(hover.pose.azimuth) > -TouchHighlightStyle.palmHoverBehind
    }

    /// A palm: never shown again, but tracked until it lifts so its later moves and end are ignored.
    private mutating func suppress(_ key: ObjectIdentifier, time: TimeInterval) {
        suppressed.insert(key)
        guard let id = live.removeValue(forKey: key), let index = marks.firstIndex(where: { $0.id == id }) else { return }
        marks[index].ended = time
        marks[index].ending = .suppressed
        marks[index].samples.removeAll()
    }
}

/// The drawn Pencil's geometry: tip at the origin, barrel along +x, in points. Pure, so tests can check where it lands.
enum PencilFigure {
    /// The lean on screen (toward the cap end), the tilt out of the glass after clamping, how far it has withdrawn
    /// along its own axis, and how high above the glass it is held (hover), in points.
    /// `viewer` is how far the viewer's eye is from straight above the tip, along the glass, per point of the eye's
    /// height: a raised point appears this much farther from the viewer per point it is raised. Zero is straight above.
    struct Placement: Equatable {
        var azimuth: CGFloat; var tilt: CGFloat; var lift: CGFloat; var height: CGFloat = 0; var viewer: CGVector = .zero
    }

    static func placement(pose: TouchHighlightModel.Pose, withdrawal: CGFloat, height: CGFloat = 0,
                          viewer: CGVector = .zero) -> Placement {
        let style = TouchHighlightStyle.self
        let tilt = min(style.pencilMaximumTilt, max(style.pencilMinimumTilt, pose.altitude))
        let eased = min(1, max(0, withdrawal))
        return Placement(azimuth: pose.azimuth, tilt: tilt, lift: eased * eased * style.pencilWithdrawDistance,
                         height: max(0, height), viewer: viewer)
    }

    /// The viewer's offset (see `Placement.viewer`) for a tip at this point of a window: the eye sits in front of the
    /// bottom edge, where the person holding the Pencil is.
    static func viewer(from tip: CGPoint, in bounds: CGRect) -> CGVector {
        let style = TouchHighlightStyle.self
        let eye = CGPoint(x: bounds.midX, y: bounds.maxY + style.viewerForward)
        return CGVector(dx: (eye.x - tip.x) / style.viewerHeight, dy: (eye.y - tip.y) / style.viewerHeight)
    }

    /// Which way the barrel lies on screen from the tip: along the lean as the viewer sees the raised barrel.
    static func direction(_ placement: Placement) -> CGVector {
        let (c, s) = (cos(placement.tilt), sin(placement.tilt))
        let (ca, sa) = (cos(placement.azimuth), sin(placement.azimuth))
        let g = placement.viewer
        let ax = c * ca - g.dx * s, ay = c * sa - g.dy * s
        let length = hypot(ax, ay)
        return length > 1e-6 ? CGVector(dx: ax / length, dy: ay / length) : CGVector(dx: ca, dy: sa)
    }

    /// The Pencil drawn flat at full length along `direction`, the way a life-size picture of it lies over the real
    /// one; when off the glass (withdrawing or hovering) it moves as the viewer sees the raised tip and grows slightly
    /// nearer. Written out in Core Animation's row-vector form so no rotation convention is assumed.
    static func bodyTransform(_ placement: Placement) -> CATransform3D {
        let (c, s) = (cos(placement.tilt), sin(placement.tilt))
        let (ca, sa) = (cos(placement.azimuth), sin(placement.azimuth))
        let d = TouchHighlightStyle.pencilPerspective, lift = placement.lift, g = placement.viewer
        let rise = lift * s + placement.height
        let along = direction(placement)
        var t = CATransform3DIdentity
        t.m11 = along.dx; t.m12 = along.dy
        t.m21 = -along.dy; t.m22 = along.dx
        t.m41 = lift * (c * ca - g.dx * s) - g.dx * placement.height
        t.m42 = lift * (c * sa - g.dy * s) - g.dy * placement.height
        t.m43 = rise; t.m44 = 1 - rise / d
        return t
    }

    /// Where a point of the figure appears relative to the contact, by the same mapping as `bodyTransform`.
    static func project(_ point: CGPoint, _ placement: Placement) -> CGPoint {
        let t = bodyTransform(placement)
        let x = point.x * t.m11 + point.y * t.m21 + t.m41
        let y = point.x * t.m12 + point.y * t.m22 + t.m42
        let w = point.x * t.m14 + point.y * t.m24 + t.m44
        return CGPoint(x: x / w, y: y / w)
    }

    /// How high the tip is above the glass.
    static func rise(_ placement: Placement) -> CGFloat { placement.lift * sin(placement.tilt) + placement.height }

    /// The Pencil's shadow on the glass, lying like the Pencil: under the tip while touching, cast away from the light
    /// by the tip's height as the Pencil withdraws or hovers higher.
    static func shadowTransform(_ placement: Placement) -> CGAffineTransform {
        let style = TouchHighlightStyle.self
        let c = cos(placement.tilt)
        let (ca, sa) = (cos(placement.azimuth), sin(placement.azimuth))
        let fall = style.pencilShadowDirection, k = style.pencilShadowLength, rise = rise(placement)
        let along = direction(placement)
        return CGAffineTransform(a: along.dx, b: along.dy, c: -along.dy, d: along.dx,
                                 tx: placement.lift * c * ca + fall.dx * k * rise, ty: placement.lift * c * sa + fall.dy * k * rise)
    }

    /// How strong the shadow is: none on the glass, full once the tip is `pencilShadowFullHeight` up.
    static func shadowStrength(_ placement: Placement) -> CGFloat {
        min(1, rise(placement) / TouchHighlightStyle.pencilShadowFullHeight)
    }

    /// The nib's rounded point and its straight sides, from the seam on one side round to the seam on the other.
    private static func addNib(to path: CGMutablePath) {
        let style = TouchHighlightStyle.self
        let seam = style.pencilNibLength, nib = style.pencilNibWidth / 2, radius = style.pencilNibPointRadius
        // The sides meet at an apex just ahead of the tip, placed so the point's rounding is centered `radius` behind
        // the contact (its front exactly on the contact): the distance from that center to each side is the radius.
        var ahead: CGFloat = -10 * seam, behind = radius
        for _ in 0..<60 {
            let a = (ahead + behind) / 2
            let distance = (radius - a) * nib / hypot(nib, seam - a)
            if distance > radius { ahead = a } else { behind = a }
        }
        let apex = CGPoint(x: (ahead + behind) / 2, y: 0)
        path.move(to: CGPoint(x: seam, y: nib))
        path.addArc(tangent1End: apex, tangent2End: CGPoint(x: seam, y: -nib), radius: radius)
        path.addLine(to: CGPoint(x: seam, y: -nib))
    }

    /// Nib, a curved taper into the barrel, and a round cap end.
    static var outline: CGPath {
        let style = TouchHighlightStyle.self
        let half = style.pencilWidth / 2, start = style.pencilTaperStartWidth / 2, length = style.pencilLength
        let seam = style.pencilNibLength, cone = style.pencilConeLength
        let path = CGMutablePath()
        addNib(to: path)
        path.addLine(to: CGPoint(x: seam, y: -start))
        path.addQuadCurve(to: CGPoint(x: cone, y: -half), control: CGPoint(x: seam + (cone - seam) * 0.45, y: -half))
        path.addArc(tangent1End: CGPoint(x: length, y: -half), tangent2End: CGPoint(x: length, y: half), radius: half)
        path.addArc(tangent1End: CGPoint(x: length, y: half), tangent2End: CGPoint(x: cone, y: half), radius: half)
        path.addLine(to: CGPoint(x: cone, y: half))
        path.addQuadCurve(to: CGPoint(x: seam, y: start), control: CGPoint(x: seam + (cone - seam) * 0.45, y: half))
        path.closeSubpath()
        return path
    }

    /// The nib, from its point to the seam.
    static var nib: CGPath {
        let path = CGMutablePath()
        addNib(to: path)
        path.closeSubpath()
        return path
    }

    /// The fine line where the nib meets the barrel.
    static var seam: CGPath {
        let style = TouchHighlightStyle.self
        let path = CGMutablePath()
        path.move(to: CGPoint(x: style.pencilNibLength, y: -style.pencilTaperStartWidth / 2))
        path.addLine(to: CGPoint(x: style.pencilNibLength, y: style.pencilTaperStartWidth / 2))
        return path
    }

    /// The flat side, a long rounded band from partway down the taper to just short of the cap end.
    static var flat: CGPath {
        let style = TouchHighlightStyle.self
        let width = style.pencilWidth, edges = style.pencilFlatEdges
        let top = -width / 2 + edges.0 * width, bottom = -width / 2 + edges.1 * width
        let rect = CGRect(x: style.pencilFlatStart, y: top,
                          width: style.pencilLength - style.pencilFlatEndInset - style.pencilFlatStart, height: bottom - top)
        let corner = rect.height / 2
        return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }
}

/// The drawn Pencil and its blurred shadow as pictures, rendered once per display scale and shared by every layer that
/// shows them. A drag only turns and moves them; drawn as shape, gradient, and mask layers instead, the life-size
/// Pencil was rendered again off screen on every frame, which made dragging over a busy canvas choppy.
@MainActor enum PencilArt {
    /// Room around the figure for its outline's antialiased edge, and for the shadow's blur.
    static let pencilPadding: CGFloat = 3
    static var shadowPadding: CGFloat { TouchHighlightStyle.pencilShadowBlur * 2 }
    private static var pencils: [CGFloat: CGImage] = [:]
    private static var shadows: [CGFloat: CGImage] = [:]

    /// The picture's frame in the figure's own coordinates (tip at the origin, barrel along +x).
    static func frame(padding: CGFloat) -> CGRect {
        PencilFigure.outline.boundingBoxOfPath.insetBy(dx: -padding, dy: -padding).integral
    }

    /// A white barrel, round in section (shaded toward one rim, a slight reflection on the other) with a brighter
    /// flat side, a frosted nib with a fine seam, a round cap end, and a faint outline. Neutral white and gray, like
    /// the real Pencil; the layer showing it is slightly see-through.
    static func pencil(scale: CGFloat) -> CGImage? {
        if let made = pencils[scale] { return made }
        let style = TouchHighlightStyle.self
        let shade = { (alpha: CGFloat) in UIColor.black.withAlphaComponent(alpha).cgColor }
        let image = render(frame: frame(padding: pencilPadding), scale: scale) { context in
            let width = style.pencilWidth
            context.addPath(PencilFigure.outline)
            context.setFillColor(UIColor.white.cgColor)
            context.fillPath()
            // Across the barrel from the shaded rim: soft shade easing off, the bright flat side, then a lighter rim.
            let alphas: [CGFloat] = [0.36, 0.27, 0.19, 0.11, 0.03, 0, 0, 0.03, 0.06, 0.16]
            let locations: [CGFloat] = [0, 0.07, 0.18, 0.28, 0.34, 0.4, 0.82, 0.88, 0.95, 1]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: alphas.map(shade) as CFArray, locations: locations) {
                context.saveGState()
                context.addPath(PencilFigure.outline)
                context.clip()
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -width / 2), end: CGPoint(x: 0, y: width / 2),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                context.restoreGState()
            }
            context.setLineWidth(style.pencilOutlineWidth)
            context.setLineJoin(.round)
            context.addPath(PencilFigure.flat)
            context.setFillColor(UIColor.white.withAlphaComponent(0.55).cgColor)
            context.setStrokeColor(shade(0.07))
            context.drawPath(using: .fillStroke)
            context.addPath(PencilFigure.nib)
            context.setFillColor(shade(style.pencilNibAlpha))
            context.fillPath()
            context.addPath(PencilFigure.seam)
            context.setLineWidth(style.pencilOutlineWidth * 1.4)
            context.setStrokeColor(shade(style.pencilSeamAlpha))
            context.strokePath()
            context.addPath(PencilFigure.outline)
            context.setLineWidth(style.pencilOutlineWidth)
            context.setStrokeColor(shade(style.pencilOutlineAlpha))
            context.strokePath()
        }
        pencils[scale] = image
        return image
    }

    /// The Pencil's silhouette in `color`, blurred by `pencilShadowBlur`.
    static func shadow(scale: CGFloat, color: CGColor) -> CGImage? {
        if let made = shadows[scale] { return made }
        let silhouette = render(frame: frame(padding: shadowPadding), scale: scale) { context in
            context.addPath(PencilFigure.outline)
            context.setFillColor(color)
            context.fillPath()
        }
        guard let silhouette else { return nil }
        let input = CIImage(cgImage: silhouette)
        let blurred = input.clampedToExtent()
            .applyingGaussianBlur(sigma: Double(TouchHighlightStyle.pencilShadowBlur * scale / 2))
            .cropped(to: input.extent)
        let image = CIContext().createCGImage(blurred, from: input.extent)
        shadows[scale] = image
        return image
    }

    /// Draws in the figure's coordinates into a transparent bitmap covering `frame`.
    private static func render(frame: CGRect, scale: CGFloat, draw: (CGContext) -> Void) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: frame.size, format: format).image { renderer in
            let context = renderer.cgContext
            context.translateBy(x: -frame.minX, y: -frame.minY)
            draw(context)
        }.cgImage
    }
}

/// Watches every touch in its window and never takes part in recognition: it stays in `.possible`,
/// so it cannot win, block, delay, or cancel anything.
@MainActor final class TouchObserver: UIGestureRecognizer {
    static let identifier = "touchHighlights"
    weak var highlighter: TouchHighlighter?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
        allowedTouchTypes = [UITouch.TouchType.direct, .pencil].map { NSNumber(value: $0.rawValue) }
        name = Self.identifier
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func shouldRequireFailure(of otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func shouldBeRequiredToFail(by otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        highlighter?.receive(touches, phase: .began, in: view as? UIWindow)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        highlighter?.receive(touches, phase: .moved, in: view as? UIWindow)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        highlighter?.receive(touches, phase: .ended, in: view as? UIWindow)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        highlighter?.receive(touches, phase: .cancelled, in: view as? UIWindow)
    }
    override func reset() {
        super.reset()
        if let window = view as? UIWindow { highlighter?.endContacts(in: window) }
    }
}

/// Watches Apple Pencil hover in its window (`allowedTouchTypes` leaves trackpad and mouse pointers out) and recognizes
/// alongside everything else, preventing nothing. Hover takes no part in touch handling.
@MainActor final class PencilHoverObserver: UIHoverGestureRecognizer, UIGestureRecognizerDelegate {
    static let identifier = "touchHighlights.hover"
    weak var highlighter: TouchHighlighter?

    init() {
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(hoverChanged))
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
        name = Self.identifier
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    @objc private func hoverChanged() {
        guard let window = view as? UIWindow else { return }
        switch state {
        case .began, .changed:
            // iPads that report no hover angles give an altitude of 0; the last lean is kept then.
            let pose = altitudeAngle > 0
                ? TouchHighlightModel.Pose(azimuth: azimuthAngle(in: window), altitude: altitudeAngle) : nil
            highlighter?.hovered(at: location(in: window), pose: pose, zOffset: zOffset, in: window)
        default:
            highlighter?.hoverEnded()
        }
    }
}

/// Reads the preference, installs and removes the observers, and draws the marks as Core Animation layers
/// in a host layer above each window's content (layers take no part in hit testing).
@MainActor final class TouchHighlighter: NSObject {
    static let shared = TouchHighlighter()
    /// Whether Settings offers the switch and the stored preference is honored. The launch argument works regardless.
    static let isAvailable = true
    static let defaultsKey = "showTouches"
    static let launchArgument = "--show-touches"
    #if DEBUG
    /// Debug only: draws finger and mouse contacts as the Pencil (the app still treats them as fingers), so the
    /// drawn Pencil can be seen in the simulator.
    static let fingersAsPencil = ProcessInfo.processInfo.arguments.contains("--show-touches-as-pencil")
    /// Debug only: pins a row of Pencils at several leans on screen, to check the drawing without touching.
    static let showsDemo = ProcessInfo.processInfo.arguments.contains("--show-touches-demo")
    /// Debug only: pins a Pencil hovering halfway up the hover range, to check the hover drawing without hardware.
    static let showsHoverDemo = ProcessInfo.processInfo.arguments.contains("--show-touches-hover-demo")
    /// Debug only: shows the angles the iPad reports for the hovering and the touching Pencil, as given (before any
    /// steadying), to compare the two on hardware.
    static let showsAngles = ProcessInfo.processInfo.arguments.contains("--show-touches-angles")
    #else
    static let fingersAsPencil = false
    static let showsDemo = false
    static let showsHoverDemo = false
    static let showsAngles = false
    #endif
    private var anglesLabel: CATextLayer?
    private var hoverReading = "Hover  –"
    private var touchReading = "Touch  –"

    private(set) var isEnabled = false

    private final class Attachment {
        weak var window: UIWindow?
        let observer: TouchObserver
        let hover: PencilHoverObserver
        let host: CALayer
        init(window: UIWindow, observer: TouchObserver, hover: PencilHoverObserver, host: CALayer) {
            self.window = window; self.observer = observer; self.hover = hover; self.host = host
        }
    }

    /// The hovering Pencil: one at most, built in the host of the window it hovers over.
    private struct HoverLayers {
        let container: CALayer
        let shadow: CALayer
        let dot: CAShapeLayer
        let pencil: CALayer
        weak var host: CALayer?
    }
    private var hoverLayers: HoverLayers?

    private struct MarkLayers {
        let container: CALayer
        let tail: CAShapeLayer
        let ripple: CAShapeLayer
        var pencil: CALayer? = nil
        var shadow: CALayer? = nil
    }

    private var started = false
    private var model = TouchHighlightModel()
    private var attachments: [Attachment] = []
    private var hosts: [Int: CALayer] = [:]
    private var layers: [Int: MarkLayers] = [:]
    private var contactWindows: [ObjectIdentifier: ObjectIdentifier] = [:]
    private var displayLink: CADisplayLink?
    private var observers: [NSObjectProtocol] = []
    private var demoContacts: [NSObject] = []

    private lazy var ink = UIColor(named: "ss-ink") ?? UIColor(red: 0x25 / 255, green: 0x21 / 255, blue: 0x37 / 255, alpha: 1)
    private lazy var paper = UIColor(named: "ss-paper") ?? UIColor(red: 0xFF / 255, green: 0xF9 / 255, blue: 0xF0 / 255, alpha: 1)
    private lazy var violet = UIColor(named: "ss-violet") ?? UIColor(red: 0x6D / 255, green: 0x3D / 255, blue: 0xF5 / 255, alpha: 1)

    /// Called once from the app's `init()`, before any window exists; windows arrive as they become visible.
    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.preferenceChanged() }
            },
            center.addObserver(forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? UIWindow
                MainActor.assumeIsolated {
                    guard let self, self.isEnabled, let window, Self.eligible(window) else { return }
                    self.attach(to: window)
                }
            },
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.clearMarks() }
            },
        ]
        setEnabled(Self.wanted)
    }

    static var wanted: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
            || (isAvailable && UserDefaults.standard.bool(forKey: defaultsKey))
    }

    private func preferenceChanged() {
        let wanted = Self.wanted
        if wanted != isEnabled { setEnabled(wanted) }
    }

    /// Installs on every app window, or removes everything so nothing of the feature remains.
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled {
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            for window in windows where Self.eligible(window) { attach(to: window) }
        } else {
            clearMarks()
            for attachment in attachments {
                attachment.window?.removeGestureRecognizer(attachment.observer)
                attachment.window?.removeGestureRecognizer(attachment.hover)
                attachment.host.removeFromSuperlayer()
            }
            attachments.removeAll()
        }
    }

    /// Only the app's own windows; UIKit's text-effects and keyboard windows sit at higher levels.
    private static func eligible(_ window: UIWindow) -> Bool { window.windowLevel == .normal }

    func attach(to window: UIWindow) {
        attachments.removeAll { $0.window == nil }
        if window.gestureRecognizers?.contains(where: { $0.name == TouchObserver.identifier }) == true { return }
        let observer = TouchObserver()
        observer.highlighter = self
        let host = CALayer()
        host.name = TouchObserver.identifier
        host.zPosition = 100_000
        host.frame = window.bounds
        host.contentsScale = window.traitCollection.displayScale
        host.actions = Self.noActions
        let hover = PencilHoverObserver()
        hover.highlighter = self
        window.layer.addSublayer(host)
        window.addGestureRecognizer(observer)
        window.addGestureRecognizer(hover)
        attachments.append(Attachment(window: window, observer: observer, hover: hover, host: host))
        if Self.showsDemo && demoContacts.isEmpty { showDemo(in: window, host: host) }
        if Self.showsHoverDemo && model.hover == nil {
            hovered(at: CGPoint(x: window.bounds.midX, y: window.bounds.midY), pose: nil, zOffset: 0.5, in: window)
        }
    }

    // MARK: Hover

    func hovered(at point: CGPoint, pose: TouchHighlightModel.Pose?, zOffset: CGFloat, in window: UIWindow) {
        guard isEnabled, let attachment = attachments.first(where: { $0.window === window }) else { return }
        if hoverLayers?.host !== attachment.host {
            hoverLayers?.container.removeFromSuperlayer()
            hoverLayers = makeHoverLayers(in: attachment.host)
        }
        let now = CACurrentMediaTime()
        let correction = hoverCorrection(in: window)
        model.hoverAzimuthCorrection = correction
        model.hovered(point: point, pose: pose, zOffset: zOffset, time: now)
        keepHoverCorrection(in: window, was: correction)
        if Self.showsAngles {
            hoverReading = "Hover  " + (pose.map(Self.reading) ?? "no angles") + String(format: "  z %.2f", zOffset)
                + String(format: "  fix %.0f°", model.hoverAzimuthCorrection * 180 / .pi)
            showAngles(in: attachment.host)
        }
        scheduleRedraw()
    }

    /// The learned hover direction corrections, one per interface orientation, kept between launches so the first
    /// hover is right too.
    static let hoverCorrectionsKey = "showTouches.hoverAzimuthCorrections"

    private static func orientationKey(_ window: UIWindow) -> String {
        String(window.windowScene?.effectiveGeometry.interfaceOrientation.rawValue ?? 0)
    }

    /// Read from user defaults once, not on every touch and hover event.
    private lazy var hoverCorrections: [String: Double] =
        UserDefaults.standard.dictionary(forKey: Self.hoverCorrectionsKey) as? [String: Double] ?? [:]

    private func hoverCorrection(in window: UIWindow) -> CGFloat {
        CGFloat(hoverCorrections[Self.orientationKey(window)] ?? 0)
    }

    private func keepHoverCorrection(in window: UIWindow, was previous: CGFloat) {
        guard model.hoverAzimuthCorrection != previous else { return }
        hoverCorrections[Self.orientationKey(window)] = Double(model.hoverAzimuthCorrection)
        UserDefaults.standard.set(hoverCorrections, forKey: Self.hoverCorrectionsKey)
    }

    private static func reading(_ pose: TouchHighlightModel.Pose) -> String {
        let degrees = 180 / CGFloat.pi
        return String(format: "az %4.0f°  alt %3.0f°", remainder(pose.azimuth, 2 * .pi) * degrees, pose.altitude * degrees)
    }

    private func showAngles(in host: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let label = anglesLabel ?? CATextLayer()
        if anglesLabel == nil {
            label.actions = Self.noActions
            label.font = "Menlo-Regular" as CFString
            label.fontSize = 17
            label.foregroundColor = ink.cgColor
            label.backgroundColor = paper.withAlphaComponent(0.92).cgColor
            label.cornerRadius = 8
            label.contentsScale = host.contentsScale
            label.zPosition = 1
            anglesLabel = label
        }
        if label.superlayer !== host { host.addSublayer(label) }
        label.frame = CGRect(x: host.bounds.midX - 190, y: 110, width: 380, height: 52)
        label.string = " " + hoverReading + "\n " + touchReading
        CATransaction.commit()
    }

    func hoverEnded() {
        guard isEnabled else { return }
        model.hoverEnded(time: CACurrentMediaTime())
        scheduleRedraw()
    }

    // MARK: Touches

    func receive(_ touches: Set<UITouch>, phase: UITouch.Phase, in window: UIWindow?) {
        guard isEnabled, let window, let attachment = attachments.first(where: { $0.window === window }) else { return }
        let windowID = ObjectIdentifier(window)
        if phase == .began {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            attachment.host.frame = window.bounds
            if attachment.host.superlayer !== window.layer { window.layer.addSublayer(attachment.host) }
            CATransaction.commit()
        }
        let correction = hoverCorrection(in: window)
        model.hoverAzimuthCorrection = correction
        defer { keepHoverCorrection(in: window, was: correction) }
        for touch in touches {
            let kind: TouchHighlightModel.Kind
            switch touch.type {
            case .direct: kind = Self.fingersAsPencil ? .pencil : .finger
            case .pencil: kind = .pencil
            default: continue
            }
            let key = ObjectIdentifier(touch), point = touch.preciseLocation(in: window), time = touch.timestamp
            let pose = touch.type == .pencil
                ? TouchHighlightModel.Pose(azimuth: touch.azimuthAngle(in: window), altitude: touch.altitudeAngle) : nil
            if Self.showsAngles, let pose, phase == .began || phase == .moved {
                touchReading = "Touch  " + Self.reading(pose)
                showAngles(in: attachment.host)
            }
            switch phase {
            case .began:
                contactWindows[key] = windowID
                if let id = model.began(key: key, kind: kind, point: point, radius: touch.majorRadius, time: time, pose: pose) {
                    hosts[id] = attachment.host
                }
            case .moved:
                model.moved(key: key, point: point, radius: touch.majorRadius, time: time, pose: pose)
            case .ended, .cancelled:
                contactWindows[key] = nil
                model.ended(key: key, cancelled: phase == .cancelled, time: time)
            default: break
            }
        }
        scheduleRedraw()
    }

    /// Ends contacts the window's observer no longer tracks (it reset without delivering their end).
    func endContacts(in window: UIWindow) {
        let windowID = ObjectIdentifier(window)
        let stale = contactWindows.filter { $0.value == windowID }.map(\.key)
        guard !stale.isEmpty else { return }
        let now = CACurrentMediaTime()
        for key in stale {
            contactWindows[key] = nil
            model.ended(key: key, cancelled: true, time: now)
        }
        scheduleRedraw()
    }

    private func clearMarks() {
        model.removeAll()
        contactWindows.removeAll()
        hosts.removeAll()
        demoContacts.removeAll()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in layers.values { layer.container.removeFromSuperlayer() }
        hoverLayers?.container.removeFromSuperlayer()
        anglesLabel?.removeFromSuperlayer()
        CATransaction.commit()
        layers.removeAll()
        hoverLayers = nil
        stopDisplayLink()
    }

    /// Debug only (`showsDemo`): life-size Pencils held down at fixed leans: right-handed held up, right-handed held
    /// low, and left-handed. They stay until the app resigns active.
    private func showDemo(in window: UIWindow, host: CALayer) {
        let degrees = CGFloat.pi / 180
        let leans: [(azimuth: CGFloat, altitude: CGFloat, x: CGFloat, y: CGFloat)] =
            [(40, 60, 0.2, 0.62), (40, 25, 0.42, 0.3), (140, 55, 0.88, 0.72)]
        let size = window.bounds.size, now = CACurrentMediaTime()
        for lean in leans {
            let contact = NSObject()
            demoContacts.append(contact)
            let point = CGPoint(x: size.width * lean.x, y: size.height * lean.y)
            let pose = TouchHighlightModel.Pose(azimuth: lean.azimuth * degrees, altitude: lean.altitude * degrees)
            if let id = model.began(key: ObjectIdentifier(contact), kind: .pencil, point: point, radius: 1, time: now, pose: pose) {
                hosts[id] = host
            }
        }
        redraw(at: now)
    }

    // MARK: Drawing

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    var isAnimating: Bool { displayLink != nil }

    /// Touch and hover events only update the model; the marks are drawn once per frame here. Drawing on every event
    /// as well committed the layer tree to the render server twice a frame during a drag. The link keeps running
    /// briefly after the last event, so a moving hover does not start and stop it every frame.
    private func scheduleRedraw() {
        lastActivity = CACurrentMediaTime()
        startDisplayLink()
    }

    private var lastActivity: TimeInterval = 0
    private static let idleLinger: TimeInterval = 0.3

    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let animating = model.tick(time: now)
        redraw(at: now)
        if !animating && now - lastActivity > Self.idleLinger { stopDisplayLink() }
    }

    private func redraw(at time: TimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let current = Set(model.marks.map(\.id))
        for (id, layer) in layers where !current.contains(id) {
            layer.container.removeFromSuperlayer()
            layers[id] = nil
            hosts[id] = nil
        }
        for mark in model.marks {
            guard let layer = layers[mark.id] ?? makeLayers(for: mark) else { continue }
            layer.container.position = mark.point
            layer.container.opacity = Float(model.opacity(of: mark, at: time))
            if mark.ending == .suppressed { layer.ripple.removeAllAnimations(); layer.ripple.removeFromSuperlayer() }
            layer.tail.path = tailPath(for: mark)
            if let pencil = layer.pencil, let shadow = layer.shadow {
                pencil.isHidden = !mark.showsPencil
                shadow.isHidden = !mark.showsPencil
                if mark.showsPencil {
                    let bounds = hosts[mark.id]?.bounds ?? .zero
                    let placement = PencilFigure.placement(pose: mark.pose ?? TouchHighlightStyle.pencilDefaultPose,
                                                           withdrawal: model.withdrawal(of: mark, at: time),
                                                           viewer: PencilFigure.viewer(from: mark.point, in: bounds))
                    pencil.transform = PencilFigure.bodyTransform(placement)
                    shadow.setAffineTransform(PencilFigure.shadowTransform(placement))
                    shadow.opacity = TouchHighlightStyle.pencilShadowOpacity * Float(PencilFigure.shadowStrength(placement))
                }
            }
        }
        if let hoverLayers {
            let opacity = model.hoverOpacity(at: time)
            hoverLayers.container.opacity = Float(opacity)
            if opacity > 0, let hover = model.hover {
                let style = TouchHighlightStyle.self
                hoverLayers.container.position = hover.point
                let bounds = hoverLayers.host?.bounds ?? .zero
                let placement = PencilFigure.placement(pose: hover.pose, withdrawal: 0, height: hover.height * style.hoverHeight,
                                                       viewer: PencilFigure.viewer(from: hover.point, in: bounds))
                hoverLayers.pencil.transform = PencilFigure.bodyTransform(placement)
                hoverLayers.shadow.setAffineTransform(PencilFigure.shadowTransform(placement))
                hoverLayers.shadow.opacity = style.pencilShadowOpacity * Float(PencilFigure.shadowStrength(placement))
                hoverLayers.dot.opacity = Float((1 - hover.height) * style.hoverDotAlpha)
            }
        }
        CATransaction.commit()
    }

    /// The shadow and the landing dot on the glass, the Pencil above them.
    private func makeHoverLayers(in host: CALayer) -> HoverLayers {
        let style = TouchHighlightStyle.self
        let container = CALayer()
        container.actions = Self.noActions
        container.bounds = .zero
        // Its strength applies to each part on its own, so fading or hovering needs no off-screen pass.
        container.allowsGroupOpacity = false
        container.opacity = 0
        let shadow = makePencilShadow(scale: host.contentsScale)
        let dot = CAShapeLayer()
        dot.actions = Self.noActions
        dot.path = Self.circle(diameter: style.hoverDotDiameter)
        dot.fillColor = violet.cgColor
        dot.strokeColor = paper.withAlphaComponent(style.pencilCasingAlpha).cgColor
        dot.lineWidth = style.hoverDotCasingWidth
        let pencil = makePencil(scale: host.contentsScale)
        for layer in [shadow, dot, pencil] { container.addSublayer(layer) }
        host.addSublayer(container)
        return HoverLayers(container: container, shadow: shadow, dot: dot, pencil: pencil, host: host)
    }

    private func tailPath(for mark: TouchHighlightModel.Mark) -> CGPath? {
        guard mark.trailing, mark.kind == .finger || TouchHighlightStyle.pencilTailEnabled, mark.samples.count > 1 else { return nil }
        let path = CGMutablePath()
        let offset = CGPoint(x: -mark.point.x, y: -mark.point.y)
        path.addLines(between: mark.samples.map { CGPoint(x: $0.point.x + offset.x, y: $0.point.y + offset.y) })
        return path
    }

    private func makeLayers(for mark: TouchHighlightModel.Mark) -> MarkLayers? {
        guard let host = hosts[mark.id] else { return nil }
        let style = TouchHighlightStyle.self
        let container = CALayer()
        container.actions = Self.noActions
        container.bounds = .zero
        // Its strength applies to each part on its own, so fading or hovering needs no off-screen pass.
        container.allowsGroupOpacity = false

        let tail = CAShapeLayer()
        tail.actions = Self.noActions
        tail.fillColor = nil
        tail.lineCap = .round
        tail.lineJoin = .round
        container.addSublayer(tail)

        let ripple = CAShapeLayer()
        ripple.fillColor = nil

        var made = MarkLayers(container: container, tail: tail, ripple: ripple)
        switch mark.kind {
        case .finger:
            container.addSublayer(ripple)
            tail.strokeColor = ink.withAlphaComponent(style.fingerTailAlpha).cgColor
            tail.lineWidth = style.fingerTailWidth
            let circle = Self.circle(diameter: style.fingerDiameter)
            let dot = CAShapeLayer()
            dot.actions = Self.noActions
            dot.path = circle
            dot.fillColor = ink.withAlphaComponent(style.fingerFillAlpha).cgColor
            dot.strokeColor = paper.withAlphaComponent(style.fingerStrokeAlpha).cgColor
            dot.lineWidth = style.fingerStrokeWidth
            dot.shadowColor = ink.cgColor
            dot.shadowOpacity = style.fingerHaloOpacity
            dot.shadowRadius = style.fingerHaloRadius
            dot.shadowOffset = .zero
            dot.shadowPath = circle
            container.addSublayer(dot)
            ripple.path = circle
            ripple.strokeColor = paper.cgColor
            ripple.lineWidth = style.fingerStrokeWidth
        case .pencil:
            tail.strokeColor = violet.withAlphaComponent(style.pencilTailAlpha).cgColor
            tail.lineWidth = style.pencilTailWidth
            // On the glass: the shadow, then the ripple and the ring at the contact; the Pencil stands above them.
            let shadow = makePencilShadow(scale: host.contentsScale)
            container.addSublayer(shadow)
            container.addSublayer(ripple)
            // The ring's outer edge is the diameter, so each stroke is inset by half its width.
            let casing = CAShapeLayer(), ring = CAShapeLayer()
            casing.path = Self.circle(diameter: style.pencilDiameter - style.pencilCasingWidth)
            casing.strokeColor = paper.withAlphaComponent(style.pencilCasingAlpha).cgColor
            casing.lineWidth = style.pencilCasingWidth
            ring.path = Self.circle(diameter: style.pencilDiameter - style.pencilCasingWidth)
            ring.strokeColor = violet.cgColor
            ring.lineWidth = style.pencilRingWidth
            for layer in [casing, ring] {
                layer.actions = Self.noActions
                layer.fillColor = nil
                container.addSublayer(layer)
            }
            ripple.path = ring.path
            ripple.strokeColor = violet.cgColor
            ripple.lineWidth = style.pencilRingWidth
            let pencil = makePencil(scale: host.contentsScale)
            container.addSublayer(pencil)
            made.pencil = pencil
            made.shadow = shadow
        }

        // The ripple runs once from the touch-down; its final values are invisible, so it needs no cleanup.
        ripple.opacity = 0
        ripple.transform = CATransform3DMakeScale(style.rippleScale, style.rippleScale, 1)
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1
        grow.toValue = style.rippleScale
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = style.rippleOpacity
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = style.rippleDuration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ripple.add(group, forKey: "ripple")

        host.addSublayer(container)
        layers[mark.id] = made
        return made
    }

    /// The drawn Pencil: one layer showing the shared pre-rendered picture (`PencilArt`), its anchor on the tip so
    /// `bodyTransform` turns and raises it about the contact. Turning a picture costs the compositor next to nothing.
    private func makePencil(scale: CGFloat) -> CALayer {
        let frame = PencilArt.frame(padding: PencilArt.pencilPadding)
        let pencil = Self.artLayer(frame: frame, scale: scale)
        pencil.contents = PencilArt.pencil(scale: scale)
        pencil.opacity = TouchHighlightStyle.pencilBodyOpacity
        return pencil
    }

    /// The Pencil's shadow: the shared pre-blurred picture, its strength set by height on each redraw.
    private func makePencilShadow(scale: CGFloat) -> CALayer {
        let shadow = Self.artLayer(frame: PencilArt.frame(padding: PencilArt.shadowPadding), scale: scale)
        shadow.contents = PencilArt.shadow(scale: scale, color: ink.cgColor)
        shadow.opacity = 0
        return shadow
    }

    /// A layer sized to a picture of the figure, anchored on the tip (the figure's origin).
    private static func artLayer(frame: CGRect, scale: CGFloat) -> CALayer {
        let layer = CALayer()
        layer.actions = noActions
        layer.bounds = CGRect(origin: .zero, size: frame.size)
        layer.anchorPoint = CGPoint(x: -frame.minX / frame.width, y: -frame.minY / frame.height)
        layer.position = .zero
        layer.contentsScale = scale
        return layer
    }

    private static func circle(diameter: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: -diameter / 2, y: -diameter / 2, width: diameter, height: diameter), transform: nil)
    }

    private static let noActions: [String: any CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "path": NSNull(), "hidden": NSNull(),
        "contents": NSNull(), "transform": NSNull(), "sublayers": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull(),
    ]
}
