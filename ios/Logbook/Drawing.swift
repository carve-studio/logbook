import SwiftUI

func tone(_ light: Int, _ dark: Int) -> Color {
    func color(_ hex: Int) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    return Color(uiColor: UIColor { color($0.userInterfaceStyle == .dark ? dark : light) })
}

extension Pen {
    static func font(_ size: CGFloat, bold: Bool, _ type: DynamicTypeSize) -> UIFont {
        func axis(_ name: String) -> Int { name.utf8.reduce(0) { $0 << 8 | Int($1) } }
        let hand = UIFontDescriptor(fontAttributes: [
            .family: "Shantell Sans",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [axis("wght"): bold ? 700 : 400, axis("BNCE"): 6, axis("INFM"): 30],
        ])
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont(descriptor: hand, size: size), compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type)))
    }

    /// A path of M, C, L and Z, as in SVG.
    static func path(_ text: String) -> Path {
        let words = text.split(separator: " ")
        var path = Path(), at = 0
        func point() -> CGPoint { defer { at += 2 }; return CGPoint(x: Double(words[at]) ?? 0, y: Double(words[at + 1]) ?? 0) }
        while at < words.count {
            let word = words[at]
            at += 1
            switch word {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "C": let one = point(), two = point(); path.addCurve(to: point(), control1: one, control2: two)
            default: path.closeSubpath()
            }
        }
        return path
    }
}

private struct Hand: ViewModifier {
    let size: CGFloat, bold: Bool
    @Environment(\.dynamicTypeSize) private var type
    func body(content: Content) -> some View { content.font(Font(Pen.font(size, bold: bold, type))) }
}
extension View {
    func hand(_ size: CGFloat = 17, bold: Bool = false) -> some View { modifier(Hand(size: size, bold: bold)) }
}

/// One pen line through each line of a text, from the point before the first. Trimmed, it shows how far the pen has come.
struct Strike: Shape {
    let seed: Int64, lines: [CGRect]
    func path(in _: CGRect) -> Path {
        var path = Path()
        for (at, box) in lines.enumerated() {
            let from = box.minX - (at == 0 ? 27 : 4)
            path.addLines(Pen.strike(UInt64(bitPattern: seed) << 8 | UInt64(at), from, box.midY, box.maxX + 6 - from))
        }
        return path
    }
}

/// The line of the pen, from an icon in the margin to what is open.
struct PenLine: Shape {
    var from: CGFloat, to: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(from, to) }
        set { from = newValue.first; to = newValue.second }
    }
    func path(in _: CGRect) -> Path {
        let way = to - from, side: CGFloat = way < 0 ? -1 : 1, turn = min(64, abs(way) / 2)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        var path = Path()
        path.move(to: at(46, from + 1))
        path.addCurve(to: at(62, from + side * turn), control1: at(57, from + 2), control2: at(61, from + side * turn * 0.45))
        path.addCurve(to: at(62, to - side * turn), control1: at(62.5, from + side * turn), control2: at(61.5, to - side * turn))
        path.addCurve(to: at(75, to), control1: at(62, to - side * turn * 0.35), control2: at(64, to + 1))
        return path
    }
}

/// The ink of the bar, with the edge of a brush.
struct Ink: Shape {
    func path(in box: CGRect) -> Path {
        let w = box.width
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 3))
        path.addCurve(to: CGPoint(x: w * 0.6, y: 2), control1: CGPoint(x: w * 0.2, y: 0), control2: CGPoint(x: w * 0.4, y: 5))
        path.addCurve(to: CGPoint(x: w, y: 2), control1: CGPoint(x: w * 0.8, y: 0), control2: CGPoint(x: w * 0.9, y: 4))
        path.addLine(to: CGPoint(x: w, y: box.maxY))
        path.addLine(to: CGPoint(x: 0, y: box.maxY))
        path.closeSubpath()
        return path
    }
}

extension Tone {
    static func agent(_ who: String?) -> Color { who == "claude" ? claudeInk : who == "codex" ? codexInk : ink }
}

/// A pen icon.
struct Mark: View {
    let icon: Pen.Icon
    var size: CGFloat = 26, width: CGFloat = 1.9
    init(_ icon: Pen.Icon, _ size: CGFloat = 26, _ width: CGFloat = 1.9) { self.icon = icon; self.size = size; self.width = width }
    var body: some View {
        Pen.path(icon.path).applying(CGAffineTransform(scaleX: size / 28, y: size / 28))
            .stroke(style: StrokeStyle(lineWidth: width * icon.weight, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}
extension Pen.Icon {
    /// For menus and swipes, which take pictures only.
    func image(_ color: Color? = nil, _ scheme: ColorScheme = .light, size: CGFloat = 24) -> Image {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            let path = Pen.path(path).applying(CGAffineTransform(scaleX: size / 28, y: size / 28)).cgPath, pen = context.cgContext
            pen.setLineWidth(1.9 * weight); pen.setLineCap(.round); pen.setLineJoin(.round)
            pen.setStrokeColor(UIColor(color ?? .black).resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)).cgColor)
            pen.addPath(path); pen.strokePath()
        }
        return Image(uiImage: picture.withRenderingMode(color == nil ? .alwaysTemplate : .alwaysOriginal))
    }
}
/// An action in a menu.
struct Choice: View {
    let name: String, icon: Pen.Icon
    var role: ButtonRole?
    let action: () -> Void
    init(_ name: String, _ icon: Pen.Icon, role: ButtonRole? = nil, _ action: @escaping () -> Void) { self.name = name; self.icon = icon; self.role = role; self.action = action }
    var body: some View { Button(role: role, action: action) { Label { Text(name) } icon: { icon.image() } } }
}

/// A sheet that was torn off at the bottom.
struct Torn: Shape {
    func path(in box: CGRect) -> Path {
        let w = box.width, h = box.height
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 1))
        path.addCurve(to: CGPoint(x: w, y: 0.4), control1: CGPoint(x: w * 0.3, y: -0.8), control2: CGPoint(x: w * 0.7, y: 1.8))
        path.addCurve(to: CGPoint(x: w, y: h - 4), control1: CGPoint(x: w + 0.8, y: h * 0.3), control2: CGPoint(x: w - 0.8, y: h * 0.7))
        for point in Pen.tear(w) { path.addLine(to: CGPoint(x: point.x, y: h - 5 + point.y)) }
        path.addLine(to: CGPoint(x: 0, y: h - 3))
        path.addCurve(to: CGPoint(x: 0, y: 1), control1: CGPoint(x: 0.9, y: h * 0.7), control2: CGPoint(x: -0.9, y: h * 0.3))
        path.closeSubpath()
        return path
    }
}
/// The ink between the days and the tasks.
struct Seam: Shape {
    func path(in box: CGRect) -> Path {
        let w = box.width, h = box.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w * x, y: y) }
        var path = Path()
        path.move(to: at(0, 3))
        path.addCurve(to: at(0.6, 2), control1: at(0.2, 0), control2: at(0.4, 5))
        path.addCurve(to: at(1, 2), control1: at(0.8, 0), control2: at(0.9, 4))
        path.addLine(to: at(1, h - 2))
        path.addCurve(to: at(0.48, h - 1), control1: at(0.84, h), control2: at(0.66, h - 4))
        path.addCurve(to: at(0, h - 2), control1: at(0.3, h + 1), control2: at(0.15, h - 4))
        path.closeSubpath()
        return path
    }
}
