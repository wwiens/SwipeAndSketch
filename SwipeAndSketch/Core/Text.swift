import Foundation
import CoreGraphics
import CoreText
import SSKernel
import simd

// Text embossed onto (raised from) or debossed into (sunk into) a flat face: labels, version
// numbers, names. The glyph outlines are saved with the text, so it rebuilds exactly on any
// device, whatever fonts that device has; the string, font, and size are kept for editing. Saved
// as a `text` entry in a solid's ordered `cuts` list.
//
// Embedded text (November 22, 2026) is sunk text plus an inlay: a solid of its own holding just
// the letters, flush with the face and filling the sunk text exactly, so it can be printed in
// another color. The inlay is a box over the text, from the face down to the text's floor, with
// an `inlay` text step that keeps only the letters; both use the same letter tool, so they match.

/// One stretch of a glyph outline after the point before it: a line (one point), a quadratic
/// curve (control point, end), or a cubic curve (two control points, end).
struct TextSegment: Codable, Equatable, Sendable {
    var points: [Point2]
}

/// A closed glyph outline, on the text entry's plane. A glyph's `filled` loops are its shapes;
/// its other loops are holes (the inside of an "o").
struct TextLoop: Codable, Equatable, Sendable {
    var glyph: Int
    var filled: Bool
    var start: Point2
    var segments: [TextSegment]
}

/// Which point of the text its `center` is (November 27, 2026): the anchor stays put while the
/// words, font, or size change, and is the point that snaps when the text is placed or dragged.
/// Across the line it is the start, middle, or end of the line's width; up the letters the top,
/// middle, or foot (baseline) of the capitals.
struct TextAnchor: Codable, Hashable, Sendable {
    enum Horizontal: String, Codable, CaseIterable, Sendable {
        case left, center, right
        var title: String { rawValue.capitalized }
    }
    enum Vertical: String, Codable, CaseIterable, Sendable {
        case top, middle, baseline
        var title: String { rawValue.capitalized }
    }
    var horizontal: Horizontal
    var vertical: Vertical

    static let center = TextAnchor(horizontal: .center, vertical: .middle)

    /// "Center", "Top Left", "Baseline Right", …
    var title: String {
        if self == .center { return "Center" }
        if vertical == .middle { return horizontal.title }
        return vertical.title + (horizontal == .center ? "" : " " + horizontal.title)
    }

    /// Where the anchor is on a line `width` wide with capitals `capHeight` tall, from the start of its baseline.
    func offset(width: Double, capHeight: Double) -> Point2 {
        Point2(x: width * [0, 0.5, 1][Horizontal.allCases.firstIndex(of: horizontal)!],
               y: capHeight * [1, 0.5, 0][Vertical.allCases.firstIndex(of: vertical)!])
    }

    /// The side of the letters an edge distance is measured on, along the text's line (axis 0) or up
    /// it (axis 1): -1 behind (left, below), +1 ahead (right, above), nil whichever edge is nearer.
    func side(axis: Int) -> Int? {
        if axis == 0 { return horizontal == .left ? -1 : horizontal == .right ? 1 : nil }
        return vertical == .baseline ? -1 : vertical == .top ? 1 : nil
    }

    /// Read from text such as "top left", "baseline", "center" (the assistant's words).
    init?(words: String) {
        let parts = Set(words.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
        guard !parts.isEmpty else { return nil }
        let known: Set<String> = ["left", "right", "center", "centre", "middle", "top", "baseline", "bottom"]
        guard parts.isSubset(of: known) else { return nil }
        horizontal = parts.contains("left") ? .left : parts.contains("right") ? .right : .center
        vertical = parts.contains("top") ? .top : parts.contains("baseline") || parts.contains("bottom") ? .baseline : .middle
    }

    init(horizontal: Horizontal, vertical: Vertical) {
        self.horizontal = horizontal
        self.vertical = vertical
    }
}

/// The box around text's letters (their ink, descenders included), in the text's own directions
/// measured from its anchor: along the line, and up the letters.
struct TextBox: Equatable, Sendable {
    var along: ClosedRange<Double>
    var up: ClosedRange<Double>
}

/// The clear distance from text's letters to a straight edge of the face beside them, square to
/// the edge, along one of the text's own directions.
struct TextEdgeGap: Equatable, Sendable {
    /// 0 along the line, 1 up the letters.
    var axis: Int
    /// -1: the edge is behind the letters (left of them, or below); +1: ahead (right, or above).
    var side: Int
    var distance: Double
    /// From the letters' box to the edge, on the plane.
    var from: Point2
    var to: Point2
}

struct TextSpec: Codable, Equatable, Sendable {
    var text: String
    /// The font's PostScript name, such as "Helvetica-Bold".
    var font: String
    /// Capital-letter height in millimeters.
    var height: Double
    /// Where the text's anchor is on the plane (its center unless `anchor` says otherwise; the
    /// stored name stays `center`), and its turn about the plane's normal (degrees).
    var center: Point2
    var angle: Double
    var loops: [TextLoop]
    /// The point of the text `center` is; nil is the center (files before November 27, 2026).
    var anchor: TextAnchor? = nil

    static let heightRange = 0.5...500.0
    static let maximumLength = 200

    var isValid: Bool {
        let points = loops.flatMap { [$0.start] + $0.segments.flatMap(\.points) }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= Self.maximumLength &&
            Self.heightRange.contains(height) && center.isValid && angle.isFinite && !loops.isEmpty && loops.contains(where: \.filled) &&
            loops.allSatisfy { !$0.segments.isEmpty && $0.segments.allSatisfy { (1...3).contains($0.points.count) } } &&
            points.count <= 200_000 && points.allSatisfy { $0.isValid && abs($0.x) <= 100_000 && abs($0.y) <= 100_000 }
    }
}

/// Fonts that print well and that every iPad has. Outlines are saved, so a font missing later only
/// matters when the text is edited.
enum TextFonts {
    static let choices: [(name: String, title: String)] = [
        ("Helvetica-Bold", "Helvetica Bold"), ("AvenirNext-Bold", "Avenir Next Bold"), ("ArialRoundedMTBold", "Arial Rounded"),
        ("Futura-Bold", "Futura Bold"), ("GillSans-Bold", "Gill Sans Bold"), ("Courier-Bold", "Courier Bold"),
        ("Menlo-Bold", "Menlo Bold"), ("Georgia-Bold", "Georgia Bold"), ("AmericanTypewriter-Bold", "American Typewriter"),
        ("MarkerFelt-Wide", "Marker Felt")]
    static let defaultFont = "Helvetica-Bold"

    /// The fonts this device has (a missing font would silently fall back to another).
    static var available: [(name: String, title: String)] {
        choices.filter { isInstalled($0.name) }
    }

    /// Whether this device has the font with this PostScript name.
    static func isInstalled(_ name: String) -> Bool {
        CTFontCopyPostScriptName(CTFontCreateWithName(name as CFString, 12, nil)) as String == name
    }

    /// A suggested font's short title, another installed font's full name ("Baskerville SemiBold
    /// Italic"), or the PostScript name of a font this device lacks.
    static func title(for name: String) -> String {
        if let choice = choices.first(where: { $0.name == name }) { return choice.title }
        guard isInstalled(name) else { return name }
        return CTFontCopyFullName(CTFontCreateWithName(name as CFString, 12, nil)) as String
    }

    /// One face of an installed font.
    struct Face: Hashable, Sendable, Identifiable {
        /// The PostScript name, as saved in `TextSpec.font`.
        var name: String
        var family: String
        /// "Bold", "Condensed Medium", …
        var style: String
        var fullName: String
        var weight: Double
        var italic: Bool
        var id: String { name }
    }

    /// Every font family this device can draw text with, faces lightest first, uprights before
    /// italics. Leaves out the system's hidden fonts and color fonts (emoji), which have no outlines
    /// to cut. Fonts the user installed are included where the system shares them with the app.
    static func installedFamilies() -> [(family: String, faces: [Face])] {
        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        // The system's list can leave out fonts that still load by name (Courier on a Mac), so the
        // suggested ones are added by name.
        let descriptors = ((CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor]) ?? []) +
            available.map { CTFontCopyFontDescriptor(CTFontCreateWithName($0.name as CFString, 12, nil)) }
        var faces: [String: Face] = [:]
        for descriptor in descriptors {
            guard let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String, !name.hasPrefix("."),
                  let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String, !family.hasPrefix(".") else { continue }
            let traits = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute) as? [String: Any] ?? [:]
            let symbolic = (traits[kCTFontSymbolicTrait as String] as? NSNumber)?.uint32Value ?? 0
            guard symbolic & CTFontSymbolicTraits.traitColorGlyphs.rawValue == 0 else { continue }
            let style = CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) as? String ?? "Regular"
            let fullName = CTFontDescriptorCopyAttribute(descriptor, kCTFontDisplayNameAttribute) as? String ?? name
            faces[name] = Face(name: name, family: family, style: style, fullName: fullName,
                               weight: (traits[kCTFontWeightTrait as String] as? NSNumber)?.doubleValue ?? 0,
                               italic: symbolic & CTFontSymbolicTraits.traitItalic.rawValue != 0)
        }
        return Dictionary(grouping: faces.values, by: \.family)
            .map { family, faces in
                (family, faces.sorted { ($0.italic ? 1 : 0, $0.weight, $0.style) < ($1.italic ? 1 : 0, $1.weight, $1.style) })
            }
            .sorted { $0.family.localizedStandardCompare($1.family) == .orderedAscending }
    }

    /// The width of `text`'s line in `font` with capitals `height` tall, and that height, in
    /// millimeters. Nil when the font is missing.
    static func lineSize(_ text: String, font name: String, height: Double) -> (width: Double, capHeight: Double)? {
        guard let (_, line, capHeight, scale) = layout(text, font: name, height: height) else { return nil }
        return (CTLineGetTypographicBounds(line, nil, nil, nil) * scale, Double(capHeight) * scale)
    }

    private static func layout(_ text: String, font name: String, height: Double) -> (CTFont, CTLine, CGFloat, Double)? {
        let font = CTFontCreateWithName(name as CFString, 100, nil)
        guard CTFontCopyPostScriptName(font) as String == name else { return nil }
        let capHeight = CTFontGetCapHeight(font)
        guard capHeight > 0, height > 0 else { return nil }
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        return (font, CTLineCreateWithAttributedString(attributed), capHeight, height / Double(capHeight))
    }

    /// The outlines of `text` in `font`, capitals `height` tall, with its `anchor` at `center` and
    /// turned `angle` degrees about it. Nil when the text has no visible glyphs or the font is missing.
    static func outlines(_ text: String, font name: String, height: Double, center: Point2, angle: Double,
                         anchor: TextAnchor = .center) -> [TextLoop]? {
        guard let (font, line, capHeight, scale) = layout(text, font: name, height: height) else { return nil }
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let turn = angle * .pi / 180, c = cos(turn), s = sin(turn)
        // The anchor (by default the middle of the line's width and of the capitals' height) on `center`.
        let origin = anchor.offset(width: width, capHeight: Double(capHeight))
        func place(_ p: CGPoint) -> Point2 {
            let x = (Double(p.x) - origin.x) * scale, y = (Double(p.y) - origin.y) * scale
            return Point2(x: center.x + x * c - y * s, y: center.y + x * s + y * c)
        }
        var loops: [TextLoop] = [], glyphIndex = 0
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = (attributes[kCTFontAttributeName as String] as! CTFont?) ?? font
            var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for index in 0..<count {
                guard let path = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) else { continue }
                let origin = positions[index]
                var glyphLoops: [TextLoop] = [], current: TextLoop?, last = CGPoint.zero
                func shifted(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + origin.x, y: p.y + origin.y) }
                func finish() {
                    if let loop = current, !loop.segments.isEmpty { glyphLoops.append(loop) }
                    current = nil
                }
                path.applyWithBlock { element in
                    let e = element.pointee
                    switch e.type {
                    case .moveToPoint:
                        finish()
                        last = shifted(e.points[0])
                        current = TextLoop(glyph: glyphIndex, filled: true, start: place(last), segments: [])
                    case .addLineToPoint:
                        last = shifted(e.points[0])
                        current?.segments.append(TextSegment(points: [place(last)]))
                    case .addQuadCurveToPoint:
                        last = shifted(e.points[1])
                        current?.segments.append(TextSegment(points: [place(shifted(e.points[0])), place(last)]))
                    case .addCurveToPoint:
                        last = shifted(e.points[2])
                        current?.segments.append(TextSegment(points: [place(shifted(e.points[0])), place(shifted(e.points[1])), place(last)]))
                    case .closeSubpath:
                        finish()
                    @unknown default:
                        break
                    }
                }
                finish()
                guard !glyphLoops.isEmpty else { continue }
                // The font's outer contours all turn one way and its holes the other; the largest loop is outer.
                let areas = glyphLoops.map(signedArea)
                let outer = areas.max { abs($0) < abs($1) }!.sign
                for (i, area) in areas.enumerated() { glyphLoops[i].filled = area.sign == outer }
                loops += glyphLoops
                glyphIndex += 1
            }
        }
        return loops.isEmpty ? nil : loops
    }

    /// The area a loop's control polygon encloses (positive counterclockwise), to tell outer loops from holes.
    static func signedArea(_ loop: TextLoop) -> Double {
        let points = [loop.start] + loop.segments.flatMap(\.points)
        return Geometry.signedArea(points)
    }
}

extension TextSpec {
    /// A spec with outlines for these settings, or nil when the font cannot draw them.
    static func make(_ text: String, font: String, height: Double, center: Point2, angle: Double, anchor: TextAnchor = .center) -> TextSpec? {
        guard let loops = TextFonts.outlines(text, font: font, height: height, center: center, angle: angle, anchor: anchor) else { return nil }
        return TextSpec(text: text, font: font, height: height, center: center, angle: angle, loops: loops, anchor: anchor == .center ? nil : anchor)
    }

    /// The text's own directions on its plane: along its line, and up its letters.
    var axes: (along: Point2, up: Point2) {
        let turn = angle * .pi / 180
        return (Point2(x: cos(turn), y: sin(turn)), Point2(x: -sin(turn), y: cos(turn)))
    }

    /// The box around the letters (curves followed, not their control points), from the anchor.
    var box: TextBox? {
        let (along, up) = axes
        var minU = Double.infinity, maxU = -Double.infinity, minV = Double.infinity, maxV = -Double.infinity
        func add(_ p: Point2) {
            let d = p - center, u = Geometry.dot(d, along), v = Geometry.dot(d, up)
            minU = min(minU, u); maxU = max(maxU, u); minV = min(minV, v); maxV = max(maxV, v)
        }
        for loop in loops {
            var last = loop.start
            add(last)
            for segment in loop.segments {
                let p = segment.points
                if p.count > 1 {
                    for step in 1..<8 {
                        let t = Double(step) / 8, r = 1 - t
                        add(p.count == 2 ? last * (r * r) + p[0] * (2 * r * t) + p[1] * (t * t)
                            : last * (r * r * r) + p[0] * (3 * r * r * t) + p[1] * (3 * r * t * t) + p[2] * (t * t * t))
                    }
                }
                last = p[p.count - 1]
                add(last)
            }
        }
        guard minU <= maxU, minV <= maxV else { return nil }
        return TextBox(along: minU...maxU, up: minV...maxV)
    }

    /// A point given in the text's own directions from its anchor, on the plane.
    func point(along u: Double, up v: Double) -> Point2 {
        let (along, up) = axes
        return center + along * u + up * v
    }

    /// The corners of the letters' box on the plane, counterclockwise from the lower left.
    var boxCorners: [Point2] {
        guard let box else { return [] }
        return [(box.along.lowerBound, box.up.lowerBound), (box.along.upperBound, box.up.lowerBound),
                (box.along.upperBound, box.up.upperBound), (box.along.lowerBound, box.up.upperBound)].map { point(along: $0.0, up: $0.1) }
    }

    /// The middle of the letters' box on the plane, about which the text turns.
    var boxCenter: Point2? {
        box.map { point(along: ($0.along.lowerBound + $0.along.upperBound) / 2, up: ($0.up.lowerBound + $0.up.upperBound) / 2) }
    }

    /// Where `anchor` of these letters lies on the plane, so changing the anchor leaves the text in
    /// place. Nil when the font is missing.
    func anchorPoint(_ other: TextAnchor) -> Point2? {
        guard let size = TextFonts.lineSize(text, font: font, height: height) else { return nil }
        let from = (anchor ?? .center).offset(width: size.width, capHeight: size.capHeight)
        let to = other.offset(width: size.width, capHeight: size.capHeight)
        return point(along: to.x - from.x, up: to.y - from.y)
    }

    /// The anchor's place for the text turned to `degrees` about the middle of its letters, so it
    /// turns in place whatever its anchor.
    func centerTurned(to degrees: Double) -> Point2 {
        guard let box else { return center }
        let middle = Point2(x: (box.along.lowerBound + box.along.upperBound) / 2, y: (box.up.lowerBound + box.up.upperBound) / 2)
        var turned = self
        turned.angle = degrees
        return point(along: middle.x, up: middle.y) - (turned.point(along: middle.x, up: middle.y) - turned.center)
    }

    /// The distance from the letters to the nearest straight edge beside them (among `lines`, on
    /// the text's plane) along each of the text's directions: on the side its anchor names, or that
    /// `prefer` names for an axis, else the nearer one. Only edges square to that direction count,
    /// and only those beside the letters (overlapping their box across it).
    func edgeGaps(to lines: [(Point2, Point2)], prefer: [Int: Int] = [:]) -> [TextEdgeGap] {
        guard let box else { return [] }
        let (along, up) = axes
        var result: [TextEdgeGap] = []
        for axis in 0..<2 {
            let direction = axis == 0 ? along : up, across = axis == 0 ? up : along
            let range = axis == 0 ? box.along : box.up, acrossRange = axis == 0 ? box.up : box.along
            var nearest: [Int: TextEdgeGap] = [:]
            for (a, b) in lines {
                let d = b - a, length = d.length
                guard length > 1e-6, abs(Geometry.dot(d * (1 / length), direction)) < 1e-6 else { continue }
                let position = Geometry.dot(a - center, direction)
                let ends = [Geometry.dot(a - center, across), Geometry.dot(b - center, across)]
                let low = max(ends.min()!, acrossRange.lowerBound), high = min(ends.max()!, acrossRange.upperBound)
                guard high >= low - 1e-9 else { continue }
                // The dimension line runs square to the edge, through the middle of what they share.
                let middle = (low + high) / 2
                for side in [-1, 1] {
                    let face = side < 0 ? range.lowerBound : range.upperBound
                    let distance = (face - position) * Double(-side)
                    guard distance >= -1e-6, distance < (nearest[side]?.distance ?? .infinity) else { continue }
                    let from = axis == 0 ? point(along: face, up: middle) : point(along: middle, up: face)
                    let to = from + direction * (Double(side) * max(distance, 0))
                    nearest[side] = TextEdgeGap(axis: axis, side: side, distance: max(distance, 0), from: from, to: to)
                }
            }
            let wanted = prefer[axis] ?? (anchor ?? .center).side(axis: axis)
            if let wanted, let gap = nearest[wanted] ?? nearest[-wanted] {
                result.append(gap)
            } else if let gap = [nearest[-1], nearest[1]].compactMap({ $0 }).min(by: { $0.distance < $1.distance }) {
                result.append(gap)
            }
        }
        return result
    }

    /// The anchor's place for `gap` to become `distance`, moving the text square to that edge.
    func center(for gap: TextEdgeGap, at distance: Double) -> Point2 {
        let direction = gap.axis == 0 ? axes.along : axes.up
        return center + direction * ((distance - gap.distance) * Double(-gap.side))
    }

    /// The angle that turns the text parallel to the line from `a` to `b`: of its two directions,
    /// the one nearer the text's angle now (reading left to right, or upward, on a tie).
    func angleParallel(to a: Point2, _ b: Point2) -> Double? {
        let d = b - a
        guard d.length > 1e-9 else { return nil }
        let forward = TextSpec.normalized(atan2(d.y, d.x) * 180 / .pi), backward = TextSpec.normalized(forward + 180)
        func apart(_ x: Double) -> Double { abs(TextSpec.normalized(x - angle)) }
        func readable(_ x: Double) -> Bool { x > -90 && x <= 90 }
        return [forward, backward].min { a, b in
            abs(apart(a) - apart(b)) > 1e-6 ? apart(a) < apart(b) : readable(a) && !readable(b)
        }
    }

    /// An angle in degrees, from -180 (excluded) to 180.
    static func normalized(_ degrees: Double) -> Double {
        var a = degrees.truncatingRemainder(dividingBy: 360)
        if a <= -180 { a += 360 } else if a > 180 { a -= 360 }
        return abs(a) < 1e-9 ? 0 : a
    }

    /// The text on the mirror image of its solid's plane: the plane's y axis flips.
    var mirrored: TextSpec {
        var image = self
        image.center = Reflection.flip(center)
        image.angle = -angle
        // Up the letters flips too: a top anchor becomes the foot of the reflected capitals.
        if var anchor, anchor.vertical != .middle {
            anchor.vertical = anchor.vertical == .top ? .baseline : .top
            image.anchor = anchor
        }
        image.loops = loops.map { loop in
            var flipped = loop
            flipped.start = Reflection.flip(loop.start)
            flipped.segments = loop.segments.map { TextSegment(points: $0.points.map(Reflection.flip)) }
            return flipped
        }
        return image
    }
}

extension ExtrusionCut {
    /// Text on `plane`, raised `depth` mm along its normal (embossed), or sunk `-depth` mm into the
    /// solid (debossed). The profile is a placeholder circle that carries the plane.
    static func text(_ spec: TextSpec, on plane: SketchPlane, depth: Double) -> ExtrusionCut? {
        let circle = SketchShape(kind: .circle, plane: plane, start: spec.center, end: spec.center + Point2(x: max(spec.height, 1) / 2, y: 0))
        guard let profile = Geometry.profiles(in: [circle], on: plane).first else { return nil }
        var operation = ExtrusionCut(profile: profile, depth: depth)
        operation.text = spec
        return operation
    }
}

extension SolidKernel {
    /// The letters as solids on the cut's plane: embossed ones reach a hair into the face so they
    /// join it; debossed ones start above it so the cut never shares a face with the solid.
    static func textTool(for operation: ExtrusionCut) throws -> KernelSolid {
        guard let spec = operation.text else { throw Failure(message: "Missing text") }
        var xy: [Double] = [], degrees: [Int32] = [], counts: [Int32] = [], groups: [Int32] = [], filled: [Bool] = []
        for loop in spec.loops {
            xy += [loop.start.x, loop.start.y]
            for segment in loop.segments {
                degrees.append(Int32(segment.points.count))
                for p in segment.points { xy += [p.x, p.y] }
            }
            counts.append(Int32(loop.segments.count))
            groups.append(Int32(loop.glyph))
            filled.append(loop.filled)
        }
        let emboss = operation.depth > 0
        let offset = emboss ? -0.02 : 0.5, depth = emboss ? operation.depth + 0.02 : operation.depth - 0.5
        guard let tool = ssk_extrude_outlines(operation.profile.plane.kernelPlane, xy, degrees, counts, groups, filled, Int32(spec.loops.count), offset, depth) else {
            throw Failure(message: ssk_last_error().map { String(cString: $0) } ?? "Text failed")
        }
        return KernelSolid(adopting: tool)
    }

    static func applyText(_ operation: ExtrusionCut, to solid: KernelSolid) throws -> KernelSolid {
        do {
            return try applyLetters(operation, to: solid)
        } catch {
            // Letters a font kerns into each other (Georgia's "Al") are separate solids that
            // overlap, which one boolean can't take: apply them a letter at a time instead.
            guard let spec = operation.text else { throw error }
            let glyphs = Array(Set(spec.loops.map(\.glyph))).sorted()
            guard glyphs.count > 1 else { throw error }
            let letters = glyphs.map { glyph in
                var letter = operation
                letter.text?.loops = spec.loops.filter { $0.glyph == glyph }
                return letter
            }
            // An inlay is the letters within the solid: each letter's part of it, put together.
            if operation.inlay == true {
                let parts = try letters.map { try applyLetters($0, to: solid) }
                guard parts.count > 1 else { return parts[0] }
                return try boolean(parts[0], Array(parts.dropFirst()), .union)
            }
            var result = solid
            for letter in letters { result = try applyLetters(letter, to: result) }
            return result
        }
    }

    private static func applyLetters(_ operation: ExtrusionCut, to solid: KernelSolid) throws -> KernelSolid {
        let tool = try textTool(for: operation)
        if operation.inlay == true {
            let result = try boolean(solid, tool, .intersect)
            guard result.volume > 1e-9 else { throw Failure(message: "The letters are not in this solid") }
            return result
        }
        if operation.depth > 0 {
            let result = try boolean(solid, tool, .union)
            guard result.isValidSolid else { throw Failure(message: "Some letters are off the face; move the text onto it") }
            return result
        }
        let result = try boolean(solid, tool, .subtract)
        guard result.volume < solid.volume - 1e-9 else { throw Failure(message: "The text is not on this solid") }
        guard result.isValidSolid else { throw Failure(message: "The text cuts this solid apart; make it shallower") }
        return result
    }
}

extension SolidBody {
    /// The inlay for sunk text `operation` (negative depth): a solid of just the letters, from the
    /// face down to the text's floor, filling the sunk text exactly. Nil for raised text.
    static func textInlay(for operation: ExtrusionCut, color: BodyColor?, name: String?) -> SolidBody? {
        guard let spec = operation.text, operation.depth < 0, operation.inlay == nil else { return nil }
        let points = spec.loops.flatMap { [$0.start] + $0.segments.flatMap(\.points) }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
        let margin = 1.0
        let square = [Point2(x: minX - margin, y: minY - margin), Point2(x: maxX + margin, y: minY - margin),
                      Point2(x: maxX + margin, y: maxY + margin), Point2(x: minX - margin, y: maxY + margin)]
        let plane = operation.profile.plane
        var letters = operation
        letters.id = UUID()
        letters.inlay = true
        var body = SolidBody(profile: SketchProfile(id: "inlay", plane: plane, sourceIDs: [], outline: square), depth: operation.depth, cuts: [letters])
        body.color = color == .gray ? nil : color
        body.name = name.flatMap(ItemNames.cleaned)
        return body
    }

    /// Whether this solid is the inlay of sunk text `operation`: its letters, on the same plane,
    /// as deep. An inlay moved since stays a solid of its own, no longer this text's.
    func isInlay(of operation: ExtrusionCut) -> Bool {
        guard operation.inlay == nil, let spec = operation.text, operation.depth < 0 else { return false }
        return cuts.contains { $0.inlay == true && $0.text == spec && $0.depth == operation.depth && $0.profile.plane == operation.profile.plane }
    }

    /// The step of the inlay's letters, when this solid is an inlay.
    var inlayStep: ExtrusionCut? { cuts.first { $0.inlay == true } }
}

extension Workspace {
    /// The solids that are the inlay of sunk text `operation`.
    func inlays(of operation: ExtrusionCut) -> [UUID] {
        bodies.filter { $0.isInlay(of: operation) }.map(\.id)
    }

    /// The sunk text an inlay fills: its solid and step, when it is still there unmoved.
    func textFilled(by inlay: SolidBody) -> (body: UUID, cut: Int)? {
        guard let step = inlay.inlayStep else { return nil }
        for body in bodies where body.id != inlay.id {
            if let index = body.cuts.firstIndex(where: { inlay.isInlay(of: $0) && $0.text == step.text }) { return (body.id, index) }
        }
        return nil
    }

    /// Whether any solid holds an inlay step, which readers before schema version 3 would misread.
    var hasTextInlays: Bool {
        func holds(_ body: SolidBody) -> Bool { body.cuts.contains { $0.inlay == true || ($0.nestedSolid.map(holds) ?? false) } }
        return bodies.contains(where: holds)
    }
}

// MARK: Text sketches (November 27, 2026)

/// What a text sketch was made from: its words, font, size, and place on the sketch's plane. The
/// letters themselves are the sketch's own lines and arcs, which move, copy, and extrude like any
/// sketch's; this record lets Edit Text redraw them while they are still as they were made.
/// Sketches move by moving their plane, so the place stays right however the sketch is moved.
struct SketchText: Codable, Hashable, Sendable {
    var text: String
    var font: String
    var height: Double
    /// Where the anchor is on the sketch's plane, and the turn of the line (degrees).
    var center: Point2
    var angle: Double
    var anchor: TextAnchor?

    /// The fitted letters stay within this of the font's curves (millimeters).
    static let tolerance = 0.005
    /// The most lines and arcs one text sketch may hold.
    static let maximumShapes = 5_000

    var isValid: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= TextSpec.maximumLength && !font.isEmpty &&
            TextSpec.heightRange.contains(height) && center.isValid && angle.isFinite
    }

    /// The letters' outlines, when this device has the font.
    var spec: TextSpec? {
        TextSpec.make(text, font: font, height: height, center: center, angle: angle, anchor: anchor ?? .center)
    }

    init(text: String, font: String, height: Double, center: Point2, angle: Double, anchor: TextAnchor?) {
        self.text = text; self.font = font; self.height = height; self.center = center; self.angle = angle
        self.anchor = anchor == .center ? nil : anchor
    }

    init(_ spec: TextSpec) {
        self.init(text: spec.text, font: spec.font, height: spec.height, center: spec.center, angle: spec.angle, anchor: spec.anchor)
    }

    /// The letters as sketch shapes on `plane` (ids new each time), or nil when the font is
    /// missing, nothing is drawn, or there would be too many.
    func shapes(on plane: SketchPlane) -> [SketchShape]? {
        guard let geometry = TextSketchCache.shared.geometry(for: self) else { return nil }
        return geometry.map { var shape = $0; shape.id = UUID(); shape.plane = plane; return shape }
    }

    /// A shape's geometry, whatever its id or plane, for finding the letters in their sketch.
    static func key(_ shape: SketchShape) -> String {
        func r(_ p: Point2) -> String { String(format: "%.6f,%.6f", p.x, p.y) }
        return "\(shape.kind.rawValue)|\(r(shape.start))|\(r(shape.end))|\(shape.arcCenter.map(r) ?? "")"
    }
}

extension TextSpec {
    /// The letters' outlines as a path (filled by the nonzero rule, as fonts are).
    var path: CGPath {
        let path = CGMutablePath()
        func p(_ point: Point2) -> CGPoint { CGPoint(x: point.x, y: point.y) }
        for loop in loops {
            path.move(to: p(loop.start))
            for segment in loop.segments {
                let q = segment.points
                switch q.count {
                case 1: path.addLine(to: p(q[0]))
                case 2: path.addQuadCurve(to: p(q[1]), control: p(q[0]))
                default: path.addCurve(to: p(q[2]), control1: p(q[0]), control2: p(q[1]))
                }
            }
            path.closeSubpath()
        }
        return path
    }
}

/// The fitted letters of each text, made once: fitting a long label takes a moment, and Edit Text
/// and the selection check them again.
final class TextSketchCache: @unchecked Sendable {
    static let shared = TextSketchCache()
    private let lock = NSLock()
    private var entries: [SketchText: [SketchShape]?] = [:]

    /// The letters on the top plane (their 2D geometry is the same on any plane).
    func geometry(for text: SketchText) -> [SketchShape]? {
        lock.lock()
        if let cached = entries[text] { lock.unlock(); return cached }
        lock.unlock()
        var made: [SketchShape]?
        if text.isValid, let spec = text.spec {
            // Letters a font kerns into each other become one outline, so no slivers or crossings.
            let area = spec.path.normalized(using: .winding)
            let loops = CurveFitting.loops(of: area, tolerance: SketchText.tolerance, gap: nil)
            let shapes = SVGImport.deduplicated(CurveFitting.shapes(loops, plane: .top))
            made = shapes.isEmpty || shapes.count > SketchText.maximumShapes ? nil : shapes
        }
        lock.lock()
        if entries.count > 200 { entries.removeAll() }
        entries[text] = made
        lock.unlock()
        return made
    }
}

extension Workspace {
    /// A text sketch's letters, when they are all still in it exactly as they were made (other
    /// shapes drawn in the sketch beside them don't matter). Nil once any was trimmed, moved within
    /// the sketch, mirrored, or scaled: the sketch is then plain lines and arcs.
    func textShapes(of sketchID: UUID) -> [SketchShape]? {
        guard let sketch = sketch(sketchID), let text = sketch.text, let geometry = TextSketchCache.shared.geometry(for: text) else { return nil }
        var wanted: [String: Int] = [:]
        for shape in geometry { wanted[SketchText.key(shape), default: 0] += 1 }
        var found: [SketchShape] = []
        for shape in shapes(in: sketchID) {
            let key = SketchText.key(shape)
            if let count = wanted[key], count > 0 { wanted[key] = count - 1; found.append(shape) }
        }
        return found.count == geometry.count ? found : nil
    }

    /// Of a text sketch's regions, the letters: not the insides of an "o" or an "A", nor a region
    /// of other shapes drawn around them. A letter region's outline runs along letters only, and
    /// lies inside an odd number of such outlines (its own, and an island's in a counter).
    func letterRegions(_ profiles: [SketchProfile], in sketchID: UUID) -> [SketchProfile] {
        let letters = Set((textShapes(of: sketchID) ?? shapes(in: sketchID)).map(\.id))
        let lettered = profiles.filter { Set($0.sourceIDs).isSubset(of: letters) }
        return lettered.filter { profile in
            let inside = profile.insidePoint
            return lettered.filter { Geometry.contains(inside, in: $0.outline) }.count % 2 == 1
        }
    }

    /// The workspace with the text sketch `sketchID` added (with `name`) or, when it is there,
    /// its letters redrawn from `text`. Nil when the font cannot draw the text.
    func placingTextSketch(_ text: SketchText, plane: SketchPlane, sketchID: UUID, name: String?, group: UUID? = nil) -> Workspace? {
        guard let letters = text.shapes(on: plane) else { return nil }
        var next = self
        if let index = next.sketches.firstIndex(where: { $0.id == sketchID }) {
            guard let old = textShapes(of: sketchID) else { return nil }
            let gone = Set(old.map(\.id))
            next.shapes.removeAll { gone.contains($0.id) }
            next.sketches[index].text = text
            next.shapes += letters.map { var shape = $0; shape.plane = next.sketches[index].plane; shape.sketch = sketchID; return shape }
        } else {
            var sketch = Sketch(id: sketchID, plane: plane, name: name.flatMap(ItemNames.cleaned), group: group)
            sketch.text = text
            next.sketches.append(sketch)
            next.shapes += letters.map { var shape = $0; shape.sketch = sketchID; return shape }
        }
        next.pruneKeptDimensions()
        return next
    }
}
