import Cocoa

// What both test programs share: the real window over a temporary database, and hands for its keys and its pointer.
// With a folder as argument it also writes a picture of each state there.
let folder = CommandLine.arguments.dropFirst().first.flatMap { $0.isEmpty ? nil : $0 }
let home = NSTemporaryDirectory() + "logbook-test-\(getpid())", file = home + "/logbook.sqlite3"
let store = try! Store(file), other = try! Store(file)
var vaultRead = false
// Wednesday, 16 December 2026, 11:20.
var time = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 11, minute: 20))!
func at(_ day: Int, _ hour: Double) -> Int64 { When.midnight(store.now, plus: day) + Int64(hour * 3600) }

let calendars = Calendars()
/// Each test program has a name of its own, so its settings do not meet those of the other.
let app: App = {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    store.clock = { time }
    other.clock = { time }
    calendars.all = [Event(id: "a", tag: nil, title: "Team call", start: at(0, 9), stop: at(0, 10), calendar: "work"), Event(id: "b", tag: nil, title: "Lunch with Mara", start: at(1, 12), stop: at(1, 13)), Event(id: "c", tag: nil, title: "Dentist", start: at(2, 9), stop: at(2, 10.5))]
    for key in ["blocksIn", "hiddenCalendars", "detached", "focus", "break", "longBreak", "silent", "days", "keys", "giver"] { UserDefaults.standard.removeObject(forKey: key) }
    let app = App(store, Vault(load: { vaultRead = true; return nil }, save: { _ in }), calendars)
    app.play = { heard.append($0) }
    return app
}()
var core: Switch { app.core }
var heard: [Sound] = []
var failures = 0

func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
func send(_ characters: String, _ code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = []) {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: app.window.windowNumber,
                                 context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    app.window.sendEvent(event)
}
func keys(_ names: String) {
    for name in names.split(separator: " ") {
        switch name {
        case "enter": send("\r", 36)
        case "tab": send("\t", 48)
        case "backtab": send("\u{19}", 48, .shift)
        case "esc": send("\u{1B}", 53)
        case "up": send("\u{F700}", 126, [.numericPad, .function])
        case "down": send("\u{F701}", 125, [.numericPad, .function])
        case "alt-up": send("\u{F700}", 126, [.option, .numericPad, .function])
        case "alt-down": send("\u{F701}", 125, [.option, .numericPad, .function])
        case "shift-up": send("\u{F700}", 126, [.shift, .numericPad, .function])
        case "shift-down": send("\u{F701}", 125, [.shift, .numericPad, .function])
        case "left": send("\u{F702}", 123, [.numericPad, .function])
        case "right": send("\u{F703}", 124, [.numericPad, .function])
        case "alt-left": send("\u{F702}", 123, [.option, .numericPad, .function])
        case "alt-right": send("\u{F703}", 124, [.option, .numericPad, .function])
        case "delete": send("\u{7F}", 51)
        case "Z": send("Z", 6, .shift)
        case "C": send("C", 8, .shift)
        case "space": send(" ", 49)
        case "newline": send("\r", 36, .shift)
        default: send(String(name))
        }
    }
}
func type(_ text: String) { (app.window.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
/// The open list in one line: "Inbox: a, b | Project: [x] c".
func list() -> String {
    let items = try! store.open()
    func tasks(_ parent: Int64?) -> String { items.filter { !$0.heading && $0.parent == parent }.map { ($0.done == nil ? "" : "[x] ") + $0.text }.joined(separator: ", ") }
    return (["Inbox: " + tasks(nil)] + items.filter(\.heading).map { "\($0.text): " + tasks($0.id) }).joined(separator: " | ")
}
func picture(_ name: String) {
    guard let folder, let view = app.window.contentView else { return }
    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        app.window.appearance = NSAppearance(named: appearance)
        view.layoutSubtreeIfNeeded()
        view.appearance = NSAppearance(named: appearance)
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
            app.window.backgroundColor.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        view.cacheDisplay(in: view.bounds, to: image)
        try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name)-\(suffix).png"))
    }
}

func row(_ title: String) -> Int? { core.rows.firstIndex { $0.title == title } }
func select(_ title: String) { core.show(try! store.open().first { $0.text == title }!.id); app.reload() }
var said: String { if case .said(let text, _) = core.news { return text } else { return "" } }
func find<T: NSView>(_ view: NSView, _ type: T.Type) -> T? { view as? T ?? view.subviews.lazy.compactMap { find($0, type) }.first }
func every<T: NSView>(_ view: NSView, _ type: T.Type) -> [T] { (view as? T).map { [$0] } ?? view.subviews.flatMap { every($0, type) } }
func hint() -> String { every(app.window.contentView!, Hint.self).filter { !$0.isHidden }.compactMap { $0.accessibilityLabel() }.joined(separator: " | ") }
func window(_ day: Int, _ hour: Double) -> NSPoint { app.days.convert(NSPoint(x: DaysView.left + CGFloat(day) * app.days.column + 60, y: DaysView.high + CGFloat(hour - app.days.top) * DaysView.hour), to: nil) }
// The same through the window, as the pointer does it.
func drag(_ from: NSPoint, _ to: NSPoint, drop: Bool = true) {
    if app.grabs(from) { return check(false, "a drag from \(from) moves the window") }
    // A window that is not in use drops clicks, so this does what it would do: the view that was hit gets the whole drag.
    let view = app.window.contentView!.hitTest(from)!
    func send(_ kind: NSEvent.EventType, _ at: NSPoint) {
        let event = NSEvent.mouseEvent(with: kind, location: at, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        switch kind { case .leftMouseDown: view.mouseDown(with: event); case .leftMouseDragged: view.mouseDragged(with: event); default: view.mouseUp(with: event) }
    }
    send(.leftMouseDown, from)
    for step in 1...5 { send(.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * CGFloat(step) / 5, y: from.y + (to.y - from.y) * CGFloat(step) / 5)) }
    if drop { send(.leftMouseUp, to) }
}
func line(_ title: String) -> NSPoint { let table = app.window.initialFirstResponder as? NSTableView ?? find(app.window.contentView!)!; let box = table.rect(ofRow: row(title)!); return table.convert(NSPoint(x: 180, y: box.minY + 20), to: nil) }
func find(_ view: NSView) -> NSTableView? { view as? NSTableView ?? view.subviews.lazy.compactMap(find).first }
func press(_ point: NSPoint, _ clicks: Int) {
    for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        if kind == .leftMouseDown { app.days.mouseDown(with: event) } else { app.days.mouseUp(with: event) }
    }
}
/// The lower end of a block that stops at this hour, where the pointer takes it.
func edge(_ day: Int, _ hour: Double) -> NSPoint { let at = window(day, hour); return NSPoint(x: at.x, y: at.y + 5) }
func finish() -> Never {
    for key in ["blocksIn", "hiddenCalendars", "keys", "days", "giver"] { UserDefaults.standard.removeObject(forKey: key) }
    try? FileManager.default.removeItem(atPath: home)
    print(failures == 0 ? "all passed" : "\(failures) failed")
    exit(failures == 0 ? 0 : 1)
}
