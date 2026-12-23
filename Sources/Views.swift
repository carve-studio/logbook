import Cocoa

func tone(_ light: Int, _ dark: Int) -> NSColor {
    func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    return NSColor(name: nil) { color($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) }
}
extension Tone {
    static func agent(_ who: String?) -> NSColor { who == "claude" ? claude : who == "codex" ? codex : soft }
    static func agentInk(_ who: String?) -> NSColor { who == "claude" ? claudeInk : who == "codex" ? codexInk : ink }
}

extension Pen {
    private static let family: String? = {
        let file = Bundle.main.url(forResource: "ShantellSans", withExtension: "ttf") ?? URL(fileURLWithPath: "assets/fonts/ShantellSans.ttf")
        guard let all = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor], let first = all.first else { return nil }
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        return CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String
    }()
    private static var fonts: [String: NSFont] = [:]
    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        if let font = fonts["\(size) \(bold)"] { return font }
        func axis(_ name: String) -> Int { name.utf8.reduce(0) { $0 << 8 | Int($1) } }
        let hand = family.flatMap {
            NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: $0, .variation: [axis("wght"): bold ? 700 : 400, axis("BNCE"): 6, axis("INFM"): 30]]), size: size)
        }
        let font = hand ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
        fonts["\(size) \(bold)"] = font
        return font
    }

    /// A text broken into lines, so a line can be drawn through each of them and a mark set after the last.
    struct Text {
        var lines: [NSAttributedString], pitch: CGFloat
        var height: CGFloat { CGFloat(lines.count) * pitch }
        func width(_ line: Int) -> CGFloat { ceil(lines[line].size().width) }
        /// `middle` is the height of the middle of the first line.
        func draw(_ x: CGFloat, _ middle: CGFloat) {
            for (at, line) in lines.enumerated() { line.draw(at: NSPoint(x: x, y: middle + CGFloat(at) * pitch - line.size().height / 2)) }
        }
    }
    static func text(_ text: String, _ size: CGFloat = 16, bold: Bool = false, _ color: NSColor = Tone.ink, width: CGFloat = .greatestFiniteMagnitude, pitch: CGFloat = 24, most: Int = .max) -> Text {
        let whole = NSAttributedString(string: text, attributes: [.font: font(size, bold: bold), .foregroundColor: color])
        if width == .greatestFiniteMagnitude || text.isEmpty { return Text(lines: [whole], pitch: pitch) }
        let setter = CTTypesetterCreateWithAttributedString(whole), all = whole.length
        var lines: [NSAttributedString] = [], at = 0
        while at < all {
            let count = max(1, CTTypesetterSuggestLineBreak(setter, at, Double(max(20, width)))), last = lines.count == most - 1
            let part = NSMutableAttributedString(attributedString: whole.attributedSubstring(from: NSRange(location: at, length: last ? all - at : count)))
            while let end = part.string.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(end) { part.deleteCharacters(in: NSRange(location: part.length - 1, length: 1)) }
            if last && at + count < all {
                while part.length > 1 && part.size().width + 8 > width { part.deleteCharacters(in: (part.string as NSString).rangeOfComposedCharacterSequence(at: part.length - 1)) }
                part.append(NSAttributedString(string: "…", attributes: whole.attributes(at: 0, effectiveRange: nil)))
            }
            lines.append(part)
            at += count
            if last { break }
        }
        return Text(lines: lines, pitch: pitch)
    }

    static func text(_ text: String, bold: Bool = false, _ color: NSColor, width: CGFloat = .greatestFiniteMagnitude, most: Int = .max) -> Text {
        self.text(text, 16, bold: bold, color, width: width, most: most)
    }

    /// A path of M, C, L and Z, as in SVG.
    static func path(_ text: String) -> NSBezierPath {
        let path = NSBezierPath(), words = text.split(separator: " ")
        var at = 0
        func point() -> NSPoint { defer { at += 2 }; return NSPoint(x: Double(words[at]) ?? 0, y: Double(words[at + 1]) ?? 0) }
        while at < words.count {
            let word = words[at]
            at += 1
            switch word {
            case "M": path.move(to: point())
            case "L": path.line(to: point())
            case "C": let one = point(), two = point(); path.curve(to: point(), controlPoint1: one, controlPoint2: two)
            case "O": let middle = point(); path.appendOval(in: NSRect(x: middle.x - 2, y: middle.y - 2, width: 4, height: 4))
            default: path.close()
            }
        }
        return path
    }
    static func stroke(_ path: NSBezierPath, _ width: CGFloat, _ color: NSColor) {
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }
    /// A rectangle with the small faults of a hand.
    static func box(_ box: NSRect) -> NSBezierPath {
        let w = box.width, h = box.height, path = NSBezierPath()
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: box.minX + x, y: box.minY + y) }
        path.move(to: at(1, 1.6))
        path.curve(to: at(w - 1, 0.8), controlPoint1: at(w * 0.3, 0.4), controlPoint2: at(w * 0.7, 2))
        path.curve(to: at(w - 0.8, h - 1), controlPoint1: at(w - 0.2, h * 0.35), controlPoint2: at(w - 1.6, h * 0.7))
        path.curve(to: at(1, h - 0.6), controlPoint1: at(w * 0.7, h - 0.2), controlPoint2: at(w * 0.3, h - 1.8))
        path.curve(to: at(1, 1.6), controlPoint1: at(0.4, h * 0.65), controlPoint2: at(1.8, h * 0.35))
        path.close()
        return path
    }
    static func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: y + 0.5))
        path.curve(to: NSPoint(x: x + width, y: y - 0.4), controlPoint1: NSPoint(x: x + width * 0.3, y: y - 0.9), controlPoint2: NSPoint(x: x + width * 0.7, y: y + 0.9))
        return path
    }
    static func circle(_ middle: NSPoint, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)) }
    /// The part of a circle between two shares of its round, clockwise from the top. The view is flipped.
    static func pie(_ middle: NSPoint, _ radius: CGFloat, _ from: Double, _ to: Double, flipped: Bool = true) -> NSBezierPath {
        if to - from >= 1 { return circle(middle, radius) }
        let path = NSBezierPath(), sign: Double = flipped ? 1 : -1
        path.move(to: middle)
        path.appendArc(withCenter: middle, radius: radius, startAngle: sign * (from * 360 - 90), endAngle: sign * (to * 360 - 90), clockwise: !flipped)
        path.close()
        return path
    }

    static func icon(_ path: String, at middle: NSPoint, bold: Bool, _ color: NSColor) {
        let path = self.path(path)
        path.transform(using: AffineTransform(translationByX: middle.x - 14, byY: middle.y - 14))
        stroke(path, bold ? 2.4 : 1.5, color)
    }
    /// The same as a small sign beside a word.
    static func icon(_ icon: Icon, at middle: NSPoint, _ size: CGFloat, _ width: CGFloat, _ color: NSColor) {
        let path = self.path(icon.path)
        path.transform(using: AffineTransform(scale: size / 28))
        path.transform(using: AffineTransform(translationByX: middle.x - size / 2, byY: middle.y - size / 2))
        stroke(path, width * icon.weight, color)
    }
    /// For a menu, which gives it its color.
    static func image(_ path: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: true) { _ in
            let path = Pen.path(path)
            path.transform(using: AffineTransform(scale: 22 / 28))
            Pen.stroke(path, 1.4, .black)
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The sheet under an open task, with rules to write on and a margin for the signs.
enum Paper {
    static let left: CGFloat = 100, margin: CGFloat = 132, right: CGFloat = 16, pitch: CGFloat = 24
    /// What hangs below the last line: two empty ones and the torn edge.
    static let end: CGFloat = 62
    private static func sheet(_ box: NSRect) -> NSBezierPath {
        let path = NSBezierPath(), w = box.width, low = box.maxY - 7
        path.move(to: NSPoint(x: box.minX + 0.6, y: box.minY + 1))
        path.curve(to: NSPoint(x: box.maxX - 0.6, y: box.minY + 0.4), controlPoint1: NSPoint(x: box.minX + w * 0.3, y: box.minY - 0.6), controlPoint2: NSPoint(x: box.minX + w * 0.7, y: box.minY + 1.4))
        path.line(to: NSPoint(x: box.maxX, y: low + 3))
        for point in Pen.tear(w) { path.line(to: NSPoint(x: box.minX + point.x, y: low + point.y)) }
        path.line(to: NSPoint(x: box.minX, y: low + 2))
        path.close()
        return path
    }
    /// `first` is where the lines begin below the title.
    static func draw(_ box: NSRect, first: CGFloat) {
        func fill(_ tone: NSColor, turned angle: CGFloat, down: CGFloat, _ shade: CGFloat, _ blur: CGFloat) {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let turn = NSAffineTransform(), shadow = NSShadow()
            turn.translateX(by: box.midX, yBy: box.midY + down)
            // A long sheet turns less, so it stays in the window.
            turn.rotate(byRadians: min(abs(angle), 7 / box.height) * (angle < 0 ? -1 : 1))
            turn.translateX(by: -box.midX, yBy: -box.midY)
            turn.concat()
            shadow.shadowColor = NSColor.black.withAlphaComponent(shade)
            shadow.shadowBlurRadius = blur
            shadow.shadowOffset = .zero
            shadow.set()
            tone.setFill()
            sheet(box).fill()
        }
        fill(Tone.under, turned: -0.019, down: 4, 0.14, 3)
        fill(Tone.sheet, turned: 0.004, down: 0, 0.12, 8)
        for y in stride(from: first + 21, to: box.maxY - 14, by: pitch) { Pen.stroke(Pen.line(box.minX + 8, y, box.width - 16), 1, Tone.rule) }
        let line = NSBezierPath()
        line.move(to: NSPoint(x: margin, y: box.minY + 8))
        line.curve(to: NSPoint(x: margin, y: box.maxY - 12), controlPoint1: NSPoint(x: margin - 0.6, y: box.minY + box.height * 0.3), controlPoint2: NSPoint(x: margin + 0.6, y: box.minY + box.height * 0.6))
        Pen.stroke(line, 1, Tone.claude.withAlphaComponent(0.45))
    }
}

/// One thing a key does, for the bar. A click does the same.
final class Hint: NSButton {
    private let key: String, label: String, dark: Bool, icon: Pen.Icon?
    let press: Switch.Key?
    init(_ key: String, _ label: String, _ press: Switch.Key?, dark: Bool) {
        self.key = key; self.label = label; self.press = press; self.dark = dark
        icon = dark && !label.isEmpty ? Self.icon(press, label) : nil
        super.init(frame: .zero)
        isBordered = false
        title = ""
        refusesFirstResponder = true
        setAccessibilityLabel(key == "?" ? "All keys" : label.isEmpty ? key : key.isEmpty ? label : "\(label), key \(key)")
        action = #selector(App.hint(_:))
        isEnabled = press != nil
        setFrameSize(NSSize(width: label.isEmpty ? cap.width(0) : start + name.width(0), height: 24))
    }
    /// The sign for what a key does. Keys that only move around have none.
    static func icon(_ press: Switch.Key?, _ label: String) -> Pen.Icon? {
        switch press {
        case .letter("x"): label == "reopen" || label == "restore" ? .undo : .done
        case .letter("h"): .hand
        case .letter("e"): .rename
        case .letter("d"): label == "duplicate" ? .new : .note
        case .letter("f"): .file
        case .letter("s"): .steps
        case .letter("c"): .agent
        case .letter("r"): label == "answer" ? .send : .undo
        case .letter("p"): label == "stop" ? .stop : .focus
        case .letter("b"): .time
        case .letter("m"): label == "make a task" ? .new : .move
        case .letter("k"): label.hasPrefix("close") ? .close : .plan
        case .letter("n"): .new
        case .letter("t"): .today
        case .letter("v"): .days
        case .letter("z"): .undo
        case .letter("/"): .search
        case .letter(" "): label == "pause" ? .pause : label == "go on" || label == "next round" ? .focus : nil
        case .delete: .delete
        default: nil
        }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    private var cap: Pen.Text { Pen.text(key, bold: dark || !label.isEmpty, dark ? Tone.paper : label.isEmpty ? Tone.soft : Tone.ink) }
    private var lead: CGFloat { icon == nil ? 0 : 24 }
    private var start: CGFloat { key.isEmpty ? 0 : lead + cap.width(0) + 6 }
    private var name: Pen.Text { Pen.text(label, dark ? Tone.pebble : Tone.soft) }
    override func draw(_ dirty: NSRect) {
        if let icon { Pen.icon(icon, at: NSPoint(x: 9, y: 12), 18, 1.6, Tone.paper) }
        cap.draw(lead, 12)
        if !label.isEmpty { name.draw(start, 12) }
    }
}

/// Hints side by side. More than fit scroll sideways, by swipe or by wheel, and fade out where they go on.
final class Strip: NSView {
    static let gap: CGFloat = 22
    private var hints: [Hint] = []
    private(set) var offset: CGFloat = 0 { didSet { place() } }
    var wide: CGFloat { hints.reduce(-Self.gap) { $0 + $1.frame.width + Self.gap } }
    private var most: CGFloat { max(0, wide - bounds.width) }
    override var isFlipped: Bool { true }
    init() { super.init(frame: .zero); wantsLayer = true; clipsToBounds = true }
    required init?(coder: NSCoder) { nil }
    /// Other hints start at the front, the same ones stay where they are.
    func show(_ new: [Hint]) {
        let same = new.map { $0.accessibilityLabel() } == hints.map { $0.accessibilityLabel() }
        hints.forEach { $0.removeFromSuperview() }
        hints = new
        hints.forEach(addSubview)
        offset = same ? min(offset, most) : 0
    }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); offset = min(offset, most) }
    private func place() {
        var x = -offset
        for hint in hints { hint.setFrameOrigin(NSPoint(x: x, y: 0)); x += hint.frame.width + Self.gap }
        guard bounds.width > 0 else { return }
        let fade = CAGradientLayer(), edge = min(0.5, 28 / bounds.width), clear = CGColor(gray: 0, alpha: 0), full = CGColor(gray: 0, alpha: 1)
        fade.frame = bounds
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.locations = [0, edge as NSNumber, 1 - edge as NSNumber, 1]
        fade.colors = [offset > 0 ? clear : full, full, full, offset < most ? clear : full]
        layer?.mask = most > 0 ? fade : nil
    }
    override func scrollWheel(with event: NSEvent) {
        let x = event.scrollingDeltaX, y = event.scrollingDeltaY, way = abs(x) > abs(y) ? x : y
        offset = min(most, max(0, offset - way * (event.hasPreciseScrollingDeltas ? 1 : 24)))
    }
}

/// Every key in two columns, over everything else.
final class KeysView: NSView {
    private static let columns: [[(String, String)]] = [
        [("X", "done"), ("E", "edit"), ("D", "describe"), ("M", "move"), ("B", "block time"), ("shift ↑", "duration"), ("P", "focus"), ("H", "hand over"), ("option ↑", "reorder"), ("delete", "delete"), ("right", "look inside"), ("left", "close"),
         ("F", "add a file"), ("down", "to the files"), ("space", "preview"), ("enter", "open")],
        [("C", "for an agent"), ("shift C", "files only"), ("R", "answer, send back"), ("S", "subtasks"), ("W", "subtask waits"), ("#", "new project"), ("1 to 9", "select"), ("tab", "next project"), ("option ←", "fold all"), ("option →", "unfold all"), ("/", "search"), ("K", "calendar"), ("T", "to the calendar"), ("V", "1 to 3 days"), ("A", "archive done"), ("L", "archive"),
         ("Z", "undo"), ("shift Z", "redo"), ("esc", "write")],
    ]
    private static let days: [[(String, String)]] = [
        [("↑ ↓", "entries"), ("← →", "days"), ("N", "new"), ("E", "rename"), ("B", "change time"), ("option ↑ ↓", "move"), ("option ← →", "other day"), ("shift ↑ ↓", "duration"), ("D", "duplicate"), ("delete", "delete")],
        [("M", "make a task"), ("X", "done"), ("P", "focus"), ("O", "open in Calendar"), ("T", "today"), ("V", "1 to 3 days"), ("Z", "undo"), ("shift Z", "redo"), ("K", "close"), ("esc", "list")],
    ]
    /// Whether the keys act on the calendar.
    var calendar = false { didSet { if calendar != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        Tone.paper.setFill(); bounds.fill()
        let step = min(34, (bounds.height - 60) / 18), wide = min(bounds.width, 440)
        for (at, keys) in (calendar ? Self.days : Self.columns).enumerated() {
            let left = 36 + CGFloat(at) * (wide - 40) / 2
            for (row, (key, label)) in keys.enumerated() where !key.isEmpty {
                let y = 52 + CGFloat(row) * step
                Pen.text(key, 15, bold: true).draw(left, y)
                Pen.text(label, 15, Tone.soft).draw(left + (calendar ? 92 : 80), y)
            }
        }
    }
    override func mouseDown(with event: NSEvent) { (window?.delegate as? App)?.press(.escape) }
}

/// An editor for text with line breaks. Enter hands it over, Shift-Enter starts a new line.
final class Area: NSTextView {
    weak var app: App?
    var placeholder = "" { didSet { needsDisplay = true } }
    /// Whether it stands in a line of the list. Tab then goes to the next text, and files fall through to the task.
    private(set) var inList = false
    /// A name has no line breaks.
    private(set) var isName = false
    private lazy var attributes = Self.attributes
    /// Whether the click that began the writing can still become a double click, which opens the task.
    var fresh = false
    override func mouseDown(with event: NSEvent) {
        let opens = fresh && event.clickCount == 2
        fresh = false
        if opens, let app, let row = app.core.written { app.click(row, box: false, twice: true) } else { super.mouseDown(with: event) }
    }

    /// Takes the place of a drawn text, letter on letter.
    func stand(in row: Row, _ style: RowView.Style, _ text: String) {
        inList = true
        isName = row.detail == nil
        let shape = NSMutableParagraphStyle(), font = Pen.font(style.size, bold: style.bold)
        shape.minimumLineHeight = style.pitch
        shape.maximumLineHeight = style.pitch
        attributes = [.font: font, .paragraphStyle: shape, .foregroundColor: style.color]
        if frame.width != style.width { setFrameSize(NSSize(width: style.width, height: frame.height)) }
        set(text)
        if let storage = textStorage, storage.length > 0, storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont != font || storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor != style.color { storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length)) }
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        setFrameSize(NSSize(width: style.width, height: max(style.pitch, ceil(layoutManager.usedRect(for: textContainer).height))))
    }
    /// From the middle of a drawn first line to the top of the editor.
    static func rise(_ style: RowView.Style) -> CGFloat {
        let font = Pen.font(style.size, bold: style.bold), tall = NSAttributedString(string: "x", attributes: [.font: font]).size().height
        // AppKit puts both baselines on whole points.
        return (style.pitch + font.descender).rounded() - font.ascender.rounded() + tall / 2
    }
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { inList ? [] : super.acceptableDragTypes }

    private static var attributes: [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 24
        style.maximumLineHeight = 24
        return [.font: Pen.font(16), .paragraphStyle: style, .foregroundColor: Tone.ink, .baselineOffset: 2]
    }
    static func height(_ text: String, _ width: CGFloat) -> CGFloat {
        // The space gives a last empty line its height.
        ceil(NSAttributedString(string: text + " ", attributes: attributes).boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height)
    }
    func set(_ text: String) {
        typingAttributes = attributes
        if string == text { return }
        textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        undoManager?.removeAllActions(withTarget: textStorage as Any)
        setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
    }
    override func draw(_ dirty: NSRect) {
        super.draw(dirty)
        if string.isEmpty { NSAttributedString(string: placeholder, attributes: typingAttributes.merging([.foregroundColor: Tone.soft]) { $1 }).draw(at: NSPoint(x: inList ? 0 : 4, y: 0)) }
    }
    override func keyDown(with event: NSEvent) {
        if hasMarkedText() { return super.keyDown(with: event) }
        let shift = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 48 where inList: app?.press(shift ? .backtab : .tab)
        case 36 where isName, 76 where isName: app?.press(.enter)
        case 36 where event.modifierFlags.contains(.shift), 76 where event.modifierFlags.contains(.shift): insertText("\n", replacementRange: selectedRange())
        case 36, 76: app?.press(.enter)
        case 53: app?.press(.escape)
        default: super.keyDown(with: event)
        }
    }
}

// MARK: Rows

final class RowView: NSView {
    /// Where things stand: points, the text after them, the inside of a task.
    static let point: CGFloat = 116, text: CGFloat = 136, title: CGFloat = 112, inside: CGFloat = 140
    /// Subtasks stand on the sheet, right of its margin.
    static func point(_ row: Row) -> CGFloat { row.inner ? 145 : point }
    static func text(_ row: Row) -> CGFloat { row.large ? inside : row.inner ? 162 : text }
    /// What the agent says stands below its task.
    private static func hint(_ row: Row, _ width: CGFloat) -> Pen.Text? {
        guard !row.hint.isEmpty, !row.large, let agent = row.agent else { return nil }
        return Pen.text(row.hint, 14, Tone.agentInk(agent.who), width: width - (row.inner ? 40 : 24) - text(row), pitch: row.inner ? Paper.pitch : 20, most: agent.turn == .yours ? 2 : 1)
    }
    let row: Row, selected: Bool, lit: Bool, focus: Focus?, paging: Bool
    private let clock: () -> Date
    /// `paging` is true on the page of one project.
    init(_ row: Row, selected: Bool, lit: Bool = false, focus: Focus? = nil, paging: Bool = false, clock: @escaping () -> Date = { Date() }) {
        self.row = row; self.selected = selected; self.lit = lit; self.focus = focus; self.paging = paging; self.clock = clock
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(row.kind == .task ? .checkBox : .staticText)
        setAccessibilityLabel(spoken)
        if row.kind == .task { setAccessibilityValue(row.item?.done == nil ? 0 : 1) }
        setAccessibilitySelected(selected)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    private var spoken: String {
        switch row.detail {
        case .note(let text): return "Description, \(text)"
        case .file(let file, _): return "File \(file.name)"
        case .step(let report, _, _): return report.text
        case .question(let report, let agent): return "Question from \(agent.name), \(report.text)"
        case .result(let report, let agent): return "Result from \(agent.name), \(report.text)"
        case nil: break
        }
        let parts: [String?] = [row.number.map(String.init), row.title, row.points.isEmpty ? nil : "\(row.points.count) open", row.timed && row.kind == .task ? "has a time" : nil, row.full ? "has details" : nil, row.later ? "waits for the subtasks before it" : nil,
                                row.agent.map { "\($0.name) \($0.shown().rawValue)" }, focus == nil ? nil : "in focus", row.folded.map { $0 ? "folded" : "open" }]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var before: Row?
    /// How far the line through a task has come.
    @objc dynamic var progress: CGFloat = 1 { didSet { needsDisplay = true } }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? { key == "progress" ? CABasicAnimation() : super.defaultAnimation(forKey: key) }
    func change(from old: Row) {
        guard (old.item?.done == nil) != (row.item?.done == nil) else { return }
        before = old
        progress = 0
        if row.item?.done == nil { Motion.run(Motion.fast) { animator().progress = 1 } } else { Motion.run(Motion.strike, Motion.hand) { animator().progress = 1 } }
    }

    // MARK: Measures

    /// How a text of the user is written, for the pen and for the editor in its place.
    struct Style { var size: CGFloat = 16; var bold = false; var color = Tone.ink; var x: CGFloat; var width: CGFloat; var pitch: CGFloat = 24; var most = Int.max }
    static func style(_ row: Row, _ width: CGFloat, bold: Bool = false) -> Style? {
        let end = width - (row.isOnSheet ? 40 : 24), done = row.item?.done != nil
        switch row.kind {
        case .title: return Style(size: 26, bold: bold, x: title, width: end - title - 50, pitch: 34, most: row.written ? .max : 1)
        case .task where row.large: return Style(size: 26, color: done ? Tone.soft : Tone.ink, x: inside, width: end - inside, pitch: 34)
        case .task: return Style(bold: bold, color: done || row.later ? Tone.soft : Tone.ink, x: text(row), width: end - text(row) - (row.agent != nil ? 46 : row.full ? 26 : 0))
        case .project: return Style(bold: bold, color: row.folded == true ? Tone.ink : Tone.soft, x: title, width: row.folded == true && !row.written ? 88 : end - title, most: row.written ? .max : 1)
        case .detail:
            guard case .note = row.detail else { return nil }
            return Style(color: Tone.soft, x: inside, width: end - inside)
        default: return nil
        }
    }
    /// Where a text stands that a click can write in, from the top of its row.
    static func box(_ row: Row, _ width: CGFloat, bold: Bool) -> NSRect? {
        guard row.kind != .project, Switch.field(row) != nil, let style = style(row, width, bold: bold) else { return nil }
        let words = words(row, width, bold: bold)
        return NSRect(x: style.x - 4, y: middle(row) - style.pitch / 2, width: (words.lines.indices.map(words.width).max() ?? 0) + 12, height: words.height)
    }
    private static func words(_ row: Row, _ width: CGFloat, bold: Bool = false) -> Pen.Text {
        let end = width - (row.isOnSheet ? 40 : 24)
        if let style = style(row, width, bold: bold) {
            let text: String = if case .note(let note) = row.detail { note } else { row.title }
            return Pen.text(text, style.size, bold: style.bold, style.color, width: style.width, pitch: style.pitch, most: style.most)
        }
        switch row.kind {
        case .crumb: return Pen.text(row.title, 16, width: end - title - 50, most: 1)
        case .target: return Pen.text(row.title, row.timed ? Tone.soft : Tone.ink, width: end - text, most: 1)
        case .log, .day: return Pen.text(row.title, bold: bold, Tone.soft)
        case .detail:
            switch row.detail {
            case .file(let file, _): return Pen.text(file.name, bold: bold, width: end - inside, most: 1)
            case .step(let report, _, let last): return Pen.text((report.kind == .answer ? "You: " : report.kind == .question ? "Asked: " : "") + report.text, last ? Tone.ink : Tone.soft, width: end - inside - 50)
            case .question(let report, let agent), .result(let report, let agent): return Pen.text(report.text, Tone.agentInk(agent.who), width: end - inside)
            case .note, nil: return Pen.text("")
            }
        case .title, .task, .project: return Pen.text("")
        }
    }
    static func height(_ row: Row, _ width: CGFloat, paging: Bool) -> CGFloat {
        let words = words(row, width, bold: true), tall = words.height, more = tall - words.pitch
        switch row.kind {
        case .title: return (paging ? 94 : 84) + more
        case .crumb: return 68
        case .task: return tall + (hint(row, width)?.height ?? 0) + (row.large ? 32 : row.inner ? 0 : row.tight ? 10 : 20)
        case .project: return (row.folded == true ? 64 : 52) + more
        case .day: return 52
        case .target, .log: return 64
        case .detail:
            switch row.detail {
            case .file(_, let last): return last ? 48 : 24
            case .step(_, _, let last): return tall + (last ? 24 : 0)
            default: return tall + 24
            }
        }
    }
    /// The middle of the first line.
    static func middle(_ row: Row) -> CGFloat {
        switch row.kind {
        case .title, .crumb: 52
        case .task: row.large ? 28 : row.inner ? 12 : row.tight ? 17 : 22
        case .project: row.folded == true ? 32 : 35
        case .day: 35
        case .target, .log: 32
        case .detail: 12
        }
    }
    /// Where the last line of a task ends, with its marks.
    static func end(_ row: Row, _ width: CGFloat, bold: Bool) -> NSPoint {
        let words = words(row, width, bold: bold && !row.written), last = words.lines.count - 1
        return NSPoint(x: text(row) + words.width(last) + (row.agent != nil && !row.large ? 46 : row.full && !row.large ? 28 : 0), y: middle(row) + CGFloat(last) * words.pitch)
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        let words = Self.words(row, bounds.width, bold: selected && !row.written), middle = Self.middle(row)
        // On the selected line the pen takes the place of the digit.
        if let number = row.number, row.kind != .target, !selected { Pen.text("\(number)", 13, Tone.soft).draw(92, middle) }
        switch row.kind {
        case .title where row.written, .project where row.written: break
        case .title: (selected ? Pen.text(row.title, row.item?.heading == false ? 16 : 26, bold: true, width: bounds.width - 186, pitch: 34, most: 1) : words).draw(Self.title, middle)
        case .crumb, .day, .log: words.draw(Self.title, middle)
        case .project:
            words.draw(Self.title, middle)
            let most = Int((bounds.width - 230) / 20)
            for (at, timed) in row.points.prefix(most).enumerated() { draw(point: NSPoint(x: 206 + CGFloat(at) * 20, y: middle), filled: timed) }
        case .target:
            if let number = row.number { Pen.text("\(number)", bold: true).draw(Self.title, middle) }
            words.draw(Self.text, middle)
        case .task: drawTask(words, middle)
        case .detail: drawDetail(words, middle)
        }
    }
    private func draw(point: NSPoint, filled: Bool, _ color: NSColor = Tone.ink) {
        let ring = Pen.circle(point, filled ? 4.5 : 3.7)
        if filled { color.setFill(); ring.fill() } else { Pen.stroke(ring, 1.6, color) }
    }
    private func drawTask(_ words: Pen.Text, _ middle: CGFloat) {
        let left = Self.text(row), at = Self.point(row)
        if !row.large {
            let point = NSPoint(x: at, y: middle)
            if let focus {
                let now = clock(), rests = focus.phase != .round
                Pen.stroke(Pen.circle(point, 6.2), 1.6, Tone.ink)
                (focus.paused == nil ? Tone.ink : Tone.pebble).setFill()
                Pen.pie(point, 6.2, rests ? focus.passed(now) : 0, rests ? (focus.phase == .ready ? 0 : 1) : focus.passed(now)).fill()
            } else { draw(point: point, filled: row.timed, row.item?.done == nil ? Tone.ink : Tone.soft) }
        }
        if !row.written { words.draw(left, middle) }
        let done = !row.written && row.item?.done != nil, was = before.map { $0.item?.done != nil } ?? done
        let amount = done == was ? (done ? 1 : 0) : done ? progress : 1 - progress
        if amount > 0, let item = row.item {
            let lines = words.lines.indices.map { line in
                let from = line == 0 && !row.large ? at - 8 : left - 4
                return Pen.strike(UInt64(bitPattern: item.id) << 8 | UInt64(line), from, middle + CGFloat(line) * words.pitch, left + words.width(line) + 6 - from)
            }
            // One pen goes through the lines one after the other.
            var ink = Int((CGFloat(lines.joined().count) * amount).rounded(.up))
            for line in lines where ink > 1 {
                let path = NSBezierPath()
                path.move(to: line[0])
                for point in line.prefix(ink).dropFirst() { path.line(to: point) }
                Pen.stroke(path, 1.4, Tone.soft)
                ink -= line.count
            }
        }
        if row.large { return }
        let last = words.lines.count - 1, end = left + words.width(last), y = middle + CGFloat(last) * words.pitch
        if row.full || row.agent != nil { Pen.stroke(Pen.line(end + 9, y, 16), 1.6, Tone.ink) }
        if let agent = row.agent { Sign.draw(agent, at: NSPoint(x: end + 37, y: y), still: !pulses) }
        Self.hint(row, bounds.width)?.draw(left, y + (row.inner ? Paper.pitch : 22))
    }
    private func drawDetail(_ words: Pen.Text, _ middle: CGFloat) {
        let sign = NSPoint(x: 120, y: middle)
        switch row.detail {
        case .note where row.written: break
        case .file where lit: words.draw(Self.inside, middle)
        case .step(let report, let agent, _):
            Pen.text(Self.clock.string(from: Date(timeIntervalSince1970: Double(report.created))), Tone.soft).draw(Self.inside, middle)
            words.draw(Self.inside + 50, middle)
            if let agent { Sign.draw(agent, at: sign, still: !pulses) }
        case .question(_, let agent), .result(_, let agent):
            words.draw(Self.inside, middle)
            Sign.draw(agent, at: sign, still: true)
        default: words.draw(Self.inside, middle)
        }
    }
    private static let clock: DateFormatter = { let clock = DateFormatter(); clock.dateFormat = "HH:mm"; return clock }()

    private var pulses: Bool { layer?.sublayers?.contains { $0.name == "halo" } == true }
    override func viewDidMoveToWindow() { needsLayout = true }
    override func layout() {
        super.layout()
        layer?.sublayers?.filter { $0.name == "halo" }.forEach { $0.removeFromSuperlayer() }
        var agent = row.agent, at = NSPoint(x: 120, y: 12)
        if case .step(_, let who, _) = row.detail { agent = who } else if row.kind == .task { let end = Self.end(row, bounds.width, bold: selected); at = NSPoint(x: end.x - 9, y: end.y) }
        guard !row.large, let agent, agent.shown() == .working, let window, Motion.isOn(window) else { return }
        let halo = Sign.halo(agent, at: at)
        halo.name = "halo"
        layer?.addSublayer(halo)
        needsDisplay = true
    }
}

/// One sign for the agent on a task: the shape shows the state, the color the agent.
enum Sign {
    static let pulse = 1.6
    static func draw(_ agent: Agent, at middle: NSPoint, still: Bool) {
        let color = Tone.agent(agent.who)
        switch agent.shown() {
        case .waiting: Pen.stroke(Pen.circle(middle, 3.7), 1.5, color)
        case .working:
            if still { color.withAlphaComponent(0.35).setFill(); Pen.circle(middle, 8).fill() }
            color.setFill(); Pen.circle(middle, 4).fill()
        case .question: Pen.text("?", 18, bold: true, color).draw(middle.x - 5, middle.y)
        case .result: Pen.stroke(Pen.path("M \(middle.x - 6) \(middle.y) C \(middle.x - 4) \(middle.y + 2) \(middle.x - 3) \(middle.y + 4) \(middle.x - 2) \(middle.y + 5) C \(middle.x) \(middle.y + 1) \(middle.x + 3) \(middle.y - 3) \(middle.x + 6.5) \(middle.y - 6)"), 2, color)
        }
    }
    /// The halo grows and fades. All rows and redraws share one beat.
    static func halo(_ agent: Agent, at middle: NSPoint) -> CALayer {
        let halo = CALayer()
        halo.bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
        halo.cornerRadius = 4
        halo.position = middle
        halo.backgroundColor = Tone.agent(agent.who).cgColor
        halo.opacity = 0
        let grow = CABasicAnimation(keyPath: "transform.scale"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        grow.fromValue = 1; grow.toValue = 2.2
        fade.fromValue = 0.5; fade.toValue = 0
        both.animations = [grow, fade]
        both.duration = pulse
        both.repeatCount = .infinity
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let now = CACurrentMediaTime()
        both.beginTime = now - now.truncatingRemainder(dividingBy: pulse)
        halo.add(both, forKey: "pulse")
        return halo
    }
}

// MARK: Margin

/// The projects as icons in the left margin.
final class MarginView: NSView {
    struct Mark: Equatable { var page: Switch.Page, name: String, path: String? }
    static let width: CGFloat = 84
    var marks: [Mark] = [] { didSet { if marks != oldValue { needsDisplay = true } } }
    /// The icon that is drawn bold. A line of All that is selected has no page of its own yet.
    var active: Switch.Page? { didSet { if active != oldValue { needsDisplay = true } } }
    /// With many projects the icons move under the first one.
    var shift: CGFloat = 0 { didSet { if shift != oldValue { needsDisplay = true; scrolled() } } }
    var clicked: (Switch.Page) -> Void = { _ in }, missed: () -> Void = {}, scrolled: () -> Void = {}
    var offer: (Switch.Page) -> NSMenu? = { _ in nil }
    /// The project that is being named, at the place it will take. Without a name it is a point.
    var next: String? { didSet { if next != oldValue { needsDisplay = true } } }
    private var pointed: Int? { didSet { if pointed != oldValue { needsDisplay = true; name() } } }
    private let flag = TagView()

    override var isFlipped: Bool { true }
    func middle(_ index: Int) -> CGFloat { index == 0 ? 52 : 52 + CGFloat(index) * 64 - shift }
    func middle(_ page: Switch.Page) -> CGFloat? { marks.firstIndex { $0.page == page }.map(middle) }
    private var most: CGFloat { max(0, CGFloat(marks.count + (next == nil ? 0 : 1)) * 64 + 20 - bounds.height) }
    func reveal(_ page: Switch.Page) {
        if let at = marks.firstIndex(where: { $0.page == page }) { reveal(at) }
    }
    func reveal(_ at: Int) {
        guard at > 0 else { return }
        let y = 52 + CGFloat(at) * 64
        shift = min(max(shift, y + 40 - bounds.height), max(0, y - 116), most)
    }
    override func draw(_ dirty: NSRect) {
        for (at, mark) in marks.enumerated() {
            let y = middle(at), bold = mark.page == active, color = bold || pointed == at ? Tone.ink : Tone.soft
            if at > 0 && (y < 90 || y > bounds.height + 14) { continue }
            if let path = mark.path { Pen.icon(path, at: NSPoint(x: 44, y: y), bold: bold, color) }
            else {
                let letter = Pen.text(String(mark.name.prefix(1)), 20, bold: bold, color)
                letter.draw(44 - letter.width(0) / 2, y)
            }
        }
        guard let next else { return }
        let y = middle(marks.count), letter = Pen.text(String(next.prefix(1)), 20, bold: true, Tone.ink)
        if next.isEmpty { Pen.stroke(Pen.circle(NSPoint(x: 44, y: y), 3.7), 1.6, Tone.ink) } else { letter.draw(44 - letter.width(0) / 2, y) }
    }
    private func index(_ event: NSEvent) -> Int? { index(at: event.locationInWindow) }
    /// The icon at a point of the window.
    func index(at point: NSPoint) -> Int? {
        let point = convert(point, from: nil)
        return point.x < 70 ? marks.indices.first { abs(middle($0) - point.y) < 26 && ($0 == 0 || middle($0) > 90) } : nil
    }
    func page(at point: NSPoint) -> Switch.Page? { index(at: point).map { marks[$0].page } }
    override func mouseDown(with event: NSEvent) { if let at = index(event) { clicked(marks[at].page) } else { missed() } }
    override func rightMouseDown(with event: NSEvent) { if let at = index(event), let menu = offer(marks[at].page) { NSMenu.popUpContextMenu(menu, with: event, for: self) } }
    override func scrollWheel(with event: NSEvent) { shift = min(most, max(0, shift - event.scrollingDeltaY)) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { pointed = index(event) }
    override func mouseExited(with event: NSEvent) { pointed = nil }
    /// The name of the icon under the pointer, in ink.
    private func name() {
        flag.removeFromSuperview()
        guard let pointed, marks.indices.contains(pointed), let superview else { return }
        flag.text = marks[pointed].name
        flag.setFrameOrigin(convert(NSPoint(x: 66, y: middle(pointed) - 14), to: superview))
        superview.addSubview(flag)
    }
    // The icons are drawn, so each gets an element of its own for VoiceOver.
    override func accessibilityChildren() -> [Any]? {
        marks.indices.map { at in
            let element = NSAccessibilityElement.element(withRole: .button, frame: window?.convertToScreen(convert(NSRect(x: 30, y: middle(at) - 14, width: 28, height: 28), to: nil)) ?? .zero, label: marks[at].name, parent: self)
            return element
        }
    }
}
final class TagView: NSView {
    var text = "" { didSet { setFrameSize(NSSize(width: Pen.text(text).width(0) + 20, height: 28)); needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirty: NSRect) {
        Tone.ink.setFill(); Pen.box(bounds).fill()
        Pen.text(text, Tone.paper).draw(10, 14)
    }
}

/// The line of the pen: from the project to what is selected, and from a task to its time.
final class LineView: NSView {
    /// Every path has as many points as the one before, so one can turn into the next.
    typealias Path = [NSPoint]
    private var paths: [Path] = [], before: [Path] = []
    /// Where the page ends. Only the line to the bar goes below it.
    var floor: CGFloat = 0 { didSet { if floor != oldValue { needsDisplay = true } } }
    @objc dynamic var progress: CGFloat = 1 { didSet { needsDisplay = true } }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? { key == "progress" ? CABasicAnimation() : super.defaultAnimation(forKey: key) }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ new: [Path], animated: Bool) {
        if new == paths { return }
        before = current
        paths = new
        if animated && before.count == new.count { progress = 0; Motion.run(Motion.quick) { animator().progress = 1 } } else { Motion.run(0) { animator().progress = 1 }; progress = 1 }
        needsDisplay = true
    }
    private var current: [Path] {
        guard progress < 1, before.count == paths.count else { return paths }
        return zip(before, paths).map { zip($0, $1).map { NSPoint(x: $0.x + ($1.x - $0.x) * progress, y: $0.y + ($1.y - $0.y) * progress) } }
    }
    override func draw(_ dirty: NSRect) {
        NSRect(x: 0, y: 0, width: bounds.width, height: floor).clip()
        for points in current where points.count > 3 {
            let path = NSBezierPath()
            path.move(to: points[0])
            for at in stride(from: 1, to: points.count - 2, by: 3) { path.curve(to: points[at + 2], controlPoint1: points[at], controlPoint2: points[at + 1]) }
            Pen.stroke(path, 2, Tone.ink)
        }
    }
    /// From an icon in the margin, down or up beside the text, to a line of it.
    static func fromMargin(_ from: CGFloat, to end: NSPoint) -> Path {
        let way = end.y - from, side: CGFloat = way < 0 ? -1 : 1, turn = min(64, abs(way) / 2)
        return [NSPoint(x: 64, y: from + 1), NSPoint(x: 78, y: from + 2), NSPoint(x: 83, y: from + side * turn * 0.45), NSPoint(x: 84, y: from + side * turn),
                NSPoint(x: 84.5, y: from + side * turn), NSPoint(x: 83.5, y: end.y - side * turn), NSPoint(x: 84, y: end.y - side * turn),
                NSPoint(x: 84, y: end.y - side * turn * 0.35), NSPoint(x: 86, y: end.y + 1), end]
    }
    /// From the name of the project to what is open inside it.
    static func fromCrumb(to end: CGFloat) -> Path {
        // A long one keeps clear of the signs beside the text.
        let side: CGFloat = end > 130 ? 94 : 116
        return [NSPoint(x: 118, y: 67), NSPoint(x: side, y: 67 + (end - 67) * 0.4), NSPoint(x: side, y: end + 1), NSPoint(x: 133, y: end)]
    }
    static func toBlock(_ from: NSPoint, _ to: NSPoint) -> Path {
        let way = max(60, (to.x - from.x) * 0.5)
        return [from, NSPoint(x: from.x + way, y: from.y), NSPoint(x: to.x - way, y: to.y + 2), to]
    }
}

/// The running round: one big point that fills.
final class FocusView: NSView {
    var focus: Focus?, title = "", now = Date()
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        Tone.paper.setFill(); bounds.fill()
        guard let focus else { return }
        let middle = NSPoint(x: bounds.midX, y: bounds.height * 0.4), rests = focus.phase != .round
        Pen.stroke(Pen.circle(middle, 96), 2, Tone.ink)
        (focus.paused == nil ? Tone.ink : Tone.pebble).setFill()
        // A break empties what the round has filled.
        if focus.phase != .ready { Pen.pie(middle, 96, rests ? focus.passed(now) : 0, rests ? 1 : focus.passed(now)).fill() }
        func put(_ text: Pen.Text, _ y: CGFloat) { for (at, line) in text.lines.enumerated() { Pen.Text(lines: [line], pitch: 0).draw(middle.x - text.width(at) / 2, y + CGFloat(at) * text.pitch) } }
        let name = Pen.text(focus.phase == .rest ? "Break" : focus.phase == .long ? "Long break" : title, 26, width: bounds.width - 60, pitch: 34, most: 2)
        put(name, middle.y + 152)
        let low = middle.y + 152 + name.height
        put(Pen.text(focus.paused != nil ? "Paused" : focus.phase == .ready ? "Ready for the next round" : focus.minutes(now), Tone.soft), low)
        for round in 0..<Focus.rounds {
            let at = NSPoint(x: middle.x + (CGFloat(round) - 1.5) * 20, y: low + 42)
            Pen.stroke(Pen.circle(at, 3.7), 1.6, Tone.ink)
            let share = round < focus.done ? 1 : round == focus.done && !rests ? focus.passed(now) : 0
            Tone.ink.setFill()
            if share > 0 { Pen.pie(at, share == 1 ? 4.5 : 3.7, 0, share).fill() }
        }
    }
}
