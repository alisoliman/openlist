import SwiftUI

/// The same small bird visits the empty pages. The drawings use a 240 × 158
/// artboard, in the page's own ink and paper in both appearances. No text
/// or control depends on the drawing.
struct PaperIllustration: View {
    enum Scene {
        case welcome(checked: Bool)
        case today, inbox, lists, calendar, search, trash
    }

    let scene: Scene

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 240, y: size.height / 158)
            switch scene {
            case .welcome(let checked): context.welcome(checked: checked)
            case .today: context.today()
            case .inbox: context.inbox()
            case .lists: context.lists()
            case .calendar: context.calendar()
            case .search: context.search()
            case .trash: context.trash()
            }
        }
        .aspectRatio(240 / 158, contentMode: .fit)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private enum Paint {
    #if os(iOS)
    static let ink = OL.ink
    static let paper = OL.onAccent
    #else
    static let ink = NX.ink
    static let paper = NX.onPrimary
    #endif
}

private extension GraphicsContext {
    func welcome(checked: Bool) {
        shadow()
        bird(x: 32, y: 21, size: 1.32, happy: checked)
        // The corner of the little note is in the beak.
        let note = placed(166, 62, tilt: -10)
        note.box(0, 0, 46, 61, radius: 5)
        note.dot(23, 23, radius: 12, fill: checked ? Paint.ink : Paint.paper, stroke: 2)
        if checked {
            note.line([(17, 23), (21, 27), (29, 18)], color: Paint.paper, weight: 3)
        }
        note.line([(11, 44), (35, 44)], weight: 2)
        note.line([(11, 50), (25, 50)], weight: 2)
        sparkle(42, 48, size: 9)
        sparkle(189, 26, size: 7)
        if checked {
            sparkle(29, 75, size: 5)
            sparkle(212, 43, size: 4)
        }
        sprig(38, 130)
    }

    func today() {
        shadow()
        bird(x: 16, y: 37, size: 1.1)
        let page = placed(116, 99, tilt: -6)
        page.outline(points: [(10, 0), (93, 0), (102, 39), (0, 39)])
        page.line([(34, 12), (54, 12)], weight: 2)
        page.line([(32, 24), (58, 24)], weight: 2)
        page.line([(16, 20), (20, 25), (29, 14)], weight: 3)
        // A pencil held just above the page.
        let pencil = placed(113, 36, tilt: 52)
        pencil.box(0, -6, 90, 12, radius: 3, fill: Paint.ink)
        pencil.line([(8, -5), (8, 5)], color: Paint.paper, weight: 2)
        pencil.line([(15, -3), (83, -3)], color: Paint.paper, weight: 1.5)
        pencil.outline(points: [(90, -6), (107, 0), (90, 6)])
        pencil.line([(102, 0), (106, 0)], weight: 3)
        sparkle(161, 41, size: 8)
        sparkle(184, 67, size: 4)
        sprig(42, 132)
    }

    func inbox() {
        shadow()
        bird(x: 21, y: 49, size: 1)
        let letter = placed(117, 61, tilt: -16)
        letter.box(0, 0, 70, 46, radius: 5)
        letter.line([(2, 43), (28, 21)], weight: 2)
        letter.line([(68, 43), (42, 21)], weight: 2)
        letter.outline(points: [(1, 3), (35, 28), (69, 3)], close: false)
        line([(196, 39), (203, 30)])
        line([(203, 47), (217, 44)])
        outline(points: [(108, 108), (120, 87), (201, 87), (213, 108)], fill: Paint.ink)
        outline(Path { path in
            path.start(108, 108)
            path.to(142, 108)
            path.curve(146, 122, 175, 122, 179, 108)
            path.to(213, 108)
            path.to(213, 127)
            path.curve(213, 132, 211, 134, 206, 134)
            path.to(115, 134)
            path.curve(110, 134, 108, 132, 108, 127)
            path.closeSubpath()
        })
        sparkle(66, 26, size: 7)
    }

    func lists() {
        shadow()
        bird(x: 83, y: 9, size: 1.16)
        let folder = placed(39, 43, tilt: 6)
        folder.outline(Path { path in
            path.start(0, 76)
            path.to(0, 7)
            path.curve(0, 2, 2, 0, 7, 0)
            path.to(42, 0)
            path.to(55, 12)
            path.to(105, 12)
            path.to(105, 76)
            path.closeSubpath()
        }, fill: Paint.ink)
        folder.box(5, 18, 92, 54, radius: 3)
        folder.outline(points: [(-5, 26), (104, 26), (107, 76), (0, 76)])
        let front = placed(79, 74, tilt: -5)
        front.box(0, 0, 103, 63, radius: 5, fill: Paint.ink)
        front.box(4, 5, 96, 52, radius: 3)
        front.outline(Path { path in
            path.start(0, 58)
            path.to(5, 18)
            path.to(60, 18)
            path.to(70, 10)
            path.to(111, 10)
            path.to(104, 58)
            path.curve(104, 62, 102, 64, 98, 64)
            path.to(6, 64)
            path.curve(2, 64, 0, 62, 0, 58)
        })
        front.box(16, 29, 29, 8, radius: 2, stroke: 2)
        sparkle(69, 29, size: 7)
        sprig(205, 132)
    }

    func calendar() {
        shadow()
        bird(x: 117, y: 37, size: 1.14, mirrored: true)
        let page = placed(36, 48, tilt: -3)
        page.outline(points: [(0, 4), (77, 4), (94, 89), (12, 89)], fill: Paint.ink)
        page.box(-5, 0, 81, 89, radius: 6)
        page.line([(-4, 21), (75, 21)])
        for x in [12, 35, 58] as [CGFloat] {
            page.box(x - 3, -6, 6, 15, radius: 3, fill: Paint.ink)
        }
        for y in [37, 55, 73] as [CGFloat] {
            for x in [9, 27, 45, 63] as [CGFloat] {
                if x == 45 && y == 55 {
                    page.dot(x, y, radius: 7, fill: Paint.paper, stroke: 2)
                } else {
                    page.dot(x, y, radius: 2.5)
                }
            }
        }
        sparkle(142, 19, size: 8)
    }

    func search() {
        shadow()
        bird(x: 31, y: 31, size: 1.21)
        line([(160, 94), (194, 128)], weight: 14)
        line([(163, 94), (193, 124)], color: Paint.paper, weight: 2)
        dot(131, 65, radius: 39, fill: Paint.paper.opacity(0.08), stroke: 7)
        line([(171, 33), (180, 23)])
        line([(179, 46), (193, 43)])
        sprig(43, 132)
    }

    func trash() {
        shadow()
        bird(x: 22, y: 45, size: 1.06)
        let bin = placed(133, 57, tilt: -3)
        bin.outline(points: [(3, 0), (74, 0), (64, 77), (13, 77)])
        bin.box(-1, -3, 79, 10, radius: 5, fill: Paint.ink)
        for x in [19, 38, 57] as [CGFloat] {
            bin.line([(x, 21), (x + (38 - x) / 5, 61)], weight: 3)
        }
        sparkle(161, 26, size: 8)
        sparkle(190, 33, size: 4)
    }

    /// The feet land at y = 84 and the beak ends at (104, 31).
    func bird(x: CGFloat, y: CGFloat, size: CGFloat, mirrored: Bool = false, happy: Bool = false) {
        var bird = placed(mirrored ? x + 104 * size : x, y)
        bird.scaleBy(x: mirrored ? -size : size, y: size)
        for foot in [44, 64] as [CGFloat] {
            bird.line([(foot, 67), (foot, 84), (foot + 8, 84)], weight: 3)
            bird.line([(foot, 82), (foot - 4, 84)], weight: 2)
        }
        bird.outline(points: [(32, 54), (0, 45), (9, 58), (4, 60), (30, 66)], fill: Paint.ink)
        bird.outline(points: [(90, 27), (104, 31), (88, 36)], fill: Paint.ink)
        bird.outline(Path { path in
            path.start(15, 51)
            path.curve(34, 44, 29, 8, 61, 5)
            path.curve(81, 3, 93, 16, 92, 38)
            path.curve(91, 60, 78, 75, 55, 75)
            path.curve(32, 75, 21, 64, 15, 51)
            path.closeSubpath()
        }, stroke: 2.7)
        bird.outline(Path { path in
            path.start(62, 40)
            path.curve(53, 27, 40, 35, 30, 46)
            path.curve(24, 53, 16, 53, 11, 53)
            path.curve(25, 71, 66, 66, 62, 40)
        }, fill: Paint.ink)
        bird.line([(27, 55), (36, 51)], color: Paint.paper, weight: 1.8)
        bird.line([(35, 57), (42, 54)], color: Paint.paper, weight: 1.8)
        if happy {
            bird.outline(Path { path in
                path.start(69, 28)
                path.curve(70, 22, 77, 22, 78, 28)
            }, fill: nil, stroke: 2.8)
        } else {
            bird.dot(74, 26, radius: 4.2)
            bird.dot(75, 25, radius: 1.15, fill: Paint.paper)
        }
        bird.line([(66, 35), (64, 38)], weight: 1.5)
        bird.line([(71, 35), (69, 38)], weight: 1.5)
        bird.line([(54, 6), (48, 0)])
        bird.line([(55, 6), (54, 0)])
    }

    func shadow() {
        fill(Path(ellipseIn: CGRect(x: 23, y: 127, width: 194, height: 15)), with: .color(Paint.ink.opacity(0.09)))
    }

    func sprig(_ x: CGFloat, _ y: CGFloat) {
        line([(x - 6, y - 10), (x, y)])
        line([(x, y), (x + 3, y - 15)])
    }

    func sparkle(_ x: CGFloat, _ y: CGFloat, size: CGFloat) {
        let star = placed(x, y)
        star.outline(points: [(0, -size), (size / 4, -2), (size, 0), (size / 4, 2),
                              (0, size), (-size / 4, 2), (-size, 0), (-size / 4, -2)], fill: Paint.ink, stroke: 1)
    }

    // MARK: Ink and paper

    func placed(_ x: CGFloat, _ y: CGFloat, tilt: Double = 0) -> GraphicsContext {
        var copy = self
        copy.translateBy(x: x, y: y)
        copy.rotate(by: .degrees(tilt))
        return copy
    }

    func dot(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, fill: Color = Paint.ink, stroke: CGFloat = 0) {
        outline(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                fill: fill, stroke: stroke)
    }

    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat,
             fill: Color = Paint.paper, stroke: CGFloat = 2.5) {
        outline(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius),
                fill: fill, stroke: stroke)
    }

    func line(_ points: [(CGFloat, CGFloat)], color: Color = Paint.ink, weight: CGFloat = 2.5) {
        outline(points: points, fill: nil, stroke: weight, color: color, close: false)
    }

    func outline(points: [(CGFloat, CGFloat)], fill: Color? = Paint.paper, stroke: CGFloat = 2.5,
                 color: Color = Paint.ink, close: Bool = true) {
        let path = Path { path in
            for (index, point) in points.enumerated() {
                if index == 0 { path.start(point.0, point.1) } else { path.to(point.0, point.1) }
            }
            if close { path.closeSubpath() }
        }
        outline(path, fill: fill, stroke: stroke, color: color)
    }

    func outline(_ path: Path, fill: Color? = Paint.paper, stroke: CGFloat = 2.5, color: Color = Paint.ink) {
        if let fill { self.fill(path, with: .color(fill)) }
        if stroke > 0 {
            self.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
        }
    }
}

private extension Path {
    mutating func start(_ x: CGFloat, _ y: CGFloat) { move(to: CGPoint(x: x, y: y)) }
    mutating func to(_ x: CGFloat, _ y: CGFloat) { addLine(to: CGPoint(x: x, y: y)) }
    mutating func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
    }
}
