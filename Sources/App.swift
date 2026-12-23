import Carbon.HIToolbox
import Cocoa
import QuickLookUI

// MARK: List

/// Holds the keyboard while the bar acts on lines. Every point of it answers a click.
private final class List: NSTableView {
    weak var app: App?
    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        // A command without a menu item is no letter.
        if event.modifierFlags.contains(.command) { return super.keyDown(with: event) }
        let option = event.modifierFlags.contains(.option), shift = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 36, 76: app?.press(.enter)
        case 48: app?.press(shift ? .backtab : .tab)
        case 53: app?.press(.escape)
        case 126: app?.press(option ? .optionUp : shift ? .shiftUp : .up)
        case 125: app?.press(option ? .optionDown : shift ? .shiftDown : .down)
        case 123: app?.press(option ? .optionLeft : .left)
        case 124: app?.press(option ? .optionRight : .right)
        case 51, 117: app?.press(.delete)
        default:
            guard let letter = event.characters?.first else { return }
            app?.press(.letter("ZC".contains(letter) && shift ? letter : Character(letter.lowercased())))
        }
    }
    /// A drag draws the rows anew. The list stays, so it takes the pointer itself, or the rest of the drag would go to a row that is gone.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if super.hitTest(point) == nil { return nil }
        if let app, !app.pencil.isHidden, app.pencil.frame.contains(convert(point, from: superview)) { return app.pencil }
        return self
    }
    override func resetCursorRects() { app?.texts().forEach { addCursorRect($0, cursor: .iBeam) } }
    private var taken: Int?, from = NSPoint.zero, pulls = false
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil), at = row(at: point)
        taken = at < 0 ? nil : at
        from = event.locationInWindow
        pulls = false
        // With the calendar open a task can be drawn to its time, so a click waits for the button to come up.
        if app?.pullable(taken) != true { taken = nil; click(event) }
    }
    private func click(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil), at = row(at: point)
        app?.click(at < 0 ? nil : at, box: app?.isPoint(at, point.x) == true, twice: event.clickCount == 2, at: point)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let taken else { return }
        if !pulls {
            guard hypot(event.locationInWindow.x - from.x, event.locationInWindow.y - from.y) > 4 else { return }
            pulls = true
            app?.pull(row: taken)
        }
        app?.pull(to: event.locationInWindow)
    }
    override func mouseUp(with event: NSEvent) {
        guard taken != nil else { return }
        taken = nil
        if pulls { app?.letGo() } else { click(event) }
    }
    @objc func undo(_ sender: Any?) { app?.undo(sender) }
    @objc func redo(_ sender: Any?) { app?.redo(sender) }
    @objc func copy(_ sender: Any?) { app?.press(.letter("c")) }
    @objc func paste(_ sender: Any?) { app?.paste() }

    /// The task that would take a dropped file.
    var goal: Int? { didSet { if goal != oldValue { needsDisplay = true; over.needsDisplay = true } } }
    private let over = Underline()
    override func layout() {
        super.layout()
        if over.superview == nil { over.list = self; addSubview(over, positioned: .above, relativeTo: nil) }
        over.frame = bounds
    }
    /// The place of the sheet while a task is open.
    var sheet: NSRect? {
        guard let app, app.core.rows.first?.kind == .crumb, numberOfRows == app.core.rows.count, numberOfRows > 1 else { return nil }
        let top = rect(ofRow: 1).minY, low = rect(ofRow: numberOfRows - 1).maxY
        return NSRect(x: Paper.left, y: top - 2, width: bounds.width - Paper.left - Paper.right, height: low - top - 10)
    }
    /// The sheet as it was drawn last. A sheet that leaves is drawn once more for its picture, when its task is already closed.
    private(set) var shown: (sheet: NSRect, first: CGFloat)?
    var leaving = false
    /// The rows of an open task stand on one sheet.
    override func drawBackground(inClipRect clip: NSRect) {
        super.drawBackground(inClipRect: clip)
        if !leaving {
            shown = nil
            guard let app, let sheet else { return }
            let top = rect(ofRow: 1)
            shown = (sheet, top.minY + RowView.height(app.core.rows[1], max(top.width, 300), paging: false))
        }
        if let shown { Paper.draw(shown.sheet, first: shown.first) }
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { super.draggingExited(sender); goal = nil }
    override func draggingEnded(_ sender: NSDraggingInfo) { super.draggingEnded(sender); goal = nil }
    private final class Underline: NSView {
        weak var list: List?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draw(_ dirty: NSRect) {
            guard let list, let goal = list.goal, goal < list.numberOfRows else { return }
            let box = list.rect(ofRow: goal)
            Pen.stroke(Pen.line(RowView.text, box.maxY - 8, box.width - RowView.text - 40), 2, Tone.ink)
        }
    }

    // The Finder preview asks the view with the keyboard for its files.
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = app; panel.delegate = app }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil; panel.delegate = nil; app?.takeKeyboard() }
}

// MARK: Bar

/// The bottom of the window: paper while the user writes, ink while keys act.
private final class Bar: NSView {
    static let left: CGFloat = 112
    /// What the bar takes, as a sign before the text. None while the line of the pen runs there.
    var icon: Pen.Icon? { didSet { if icon != oldValue { needsDisplay = true } } }
    /// What the empty bar waits for.
    var hint = "" { didSet { if hint != oldValue { needsDisplay = true } } }
    var acting = false { didSet { if acting != oldValue { needsDisplay = true } } }
    @objc dynamic var progress: CGFloat = 1 { didSet { needsDisplay = true } }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? { key == "progress" ? CABasicAnimation() : super.defaultAnimation(forKey: key) }
    var clicked: () -> Void = {}
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        Tone.paper.setFill(); bounds.fill()
        let amount = acting ? progress : 1 - progress, w = bounds.width, h = bounds.height
        if let icon, amount < 1 { Pen.icon(icon, at: NSPoint(x: 97, y: h - 32), 20, 1.6, Tone.soft) }
        if amount == 0 { return Pen.text(hint, Tone.soft).draw(Self.left + 4, h - 32) }
        // The ink rises and falls.
        let y = (1 - amount) * h, plane = NSBezierPath()
        plane.move(to: NSPoint(x: 0, y: y + 3))
        plane.curve(to: NSPoint(x: w * 0.6, y: y + 2), controlPoint1: NSPoint(x: w * 0.2, y: y), controlPoint2: NSPoint(x: w * 0.4, y: y + 5))
        plane.curve(to: NSPoint(x: w, y: y + 2), controlPoint1: NSPoint(x: w * 0.8, y: y), controlPoint2: NSPoint(x: w * 0.9, y: y + 4))
        plane.line(to: NSPoint(x: w, y: h + 1)); plane.line(to: NSPoint(x: 0, y: h + 1)); plane.close()
        Tone.ink.setFill(); plane.fill()
    }
    override func mouseDown(with event: NSEvent) { clicked() }
}
/// Who gets a task, or the calendars to save blocks in. One of them is underlined.
private final class ChoiceView: NSView {
    var names: [String] = []
    var question = "" { didSet { needsDisplay = true } }
    var at = 0 { didSet { needsDisplay = true } }
    var picked: (Int) -> Void = { _ in }
    private var boxes: [NSRect] = []
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        boxes = []
        let ask = Pen.text(question, Tone.soft)
        ask.draw(0, 12)
        let start = ask.width(0) + 10
        // The chosen one stays in sight, however many calendars there are.
        func wide(_ name: String) -> CGFloat { Pen.text(name, bold: true).width(0) + 18 }
        var first = 0
        while first < at && names[first...at].reduce(start, { $0 + wide($1) }) > bounds.width { first += 1 }
        var x = start
        for (index, name) in names.enumerated() {
            if index < first { boxes.append(.zero); continue }
            let text = Pen.text(name, bold: index == at)
            if x + text.width(0) > bounds.width { break }
            text.draw(x, 12)
            if index == at { Pen.stroke(Pen.line(x, 25, text.width(0)), 1.6, Tone.ink) }
            boxes.append(NSRect(x: x - 6, y: 0, width: text.width(0) + 12, height: 28))
            x += text.width(0) + 18
        }
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let at = boxes.firstIndex(where: { $0.contains(point) }) { picked(at) }
    }
}
/// Opens the days next to the list.
private final class CalendarButton: NSButton {
    var on = false { didSet { if on != oldValue { needsDisplay = true } } }
    var offer: () -> NSMenu? = { nil }
    override func menu(for event: NSEvent) -> NSMenu? { offer() }
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        let middle = NSPoint(x: bounds.midX, y: bounds.midY), color = on ? Tone.ink : Tone.soft
        Pen.icon(Pen.calendar, at: middle, bold: on, color)
        color.setFill(); Pen.circle(middle, 2.5).fill()
    }
}
private final class Root: NSView {
    var arrange: () -> Void = {}
    override var isFlipped: Bool { true }
    override func layout() { super.layout(); arrange() }
}

// MARK: App

/// Lives in the menu bar. The window drops down under the icon, or detaches into a free window.
final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate, NSTextViewDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate, NSTableViewDataSource, NSTableViewDelegate {
    /// The width of the list next to the calendar, and what the calendar adds to the window.
    static let listWidth: CGFloat = 440
    private var daysWidth: CGFloat { [300, 366, 500][days.days - 1] }
    let core: Switch
    let window: NSWindow
    private let defaults = UserDefaults.standard
    private var status: NSStatusItem?, icon: NSImage?, marked = ""
    private let poco: Poco, diary: Diary
    private let root = Root(), list = List(), scroll = NSScrollView(), bar = Bar(), slides = Slides(), sheets = Sheets(), margin = MarginView(), line = LineView(), opener = CalendarButton(), choices = ChoiceView(), focusView = FocusView(), sheet = KeysView(), strip = Strip()
    let days = DaysView()
    /// The task whose sheet was drawn last.
    private var laid: Int64?
    private var drawn: [String: Row] = [:], searched = false, acted = false, planned = false
    private let field = NSTextField(), label = NSTextField(wrappingLabelWithString: "")
    private var detached: Bool { get { defaults.bool(forKey: "detached") } set { defaults.set(newValue, forKey: "detached") } }
    private var sticky: Bool { get { defaults.bool(forKey: "sticky") } set { defaults.set(newValue, forKey: "sticky") } }
    private var placing = false, width: CGFloat = 0
    /// The way to a new width while the calendar opens or closes. `narrow` is the width without the days.
    private struct Slide { let from: NSRect, to: NSRect, narrow: CGFloat, began: Double, timer: Timer, turns: Bool }
    private var slide: Slide?
    /// The pull of the menu bar icon. Nil while nobody drags the window.
    private var magnet: Magnet?, moved = CACurrentMediaTime()
    private lazy var bridge = Bridge()
    /// Leaving the Dock makes macOS deactivate the app, up to twice and a moment later. The window must not close for that.
    private var leavesDock = false
    private let area = Area(), areaScroll = NSScrollView()
    /// Writes a text of the list where it stands.
    fileprivate let pencil = Area()
    private var penned: Switch.Field?
    private var choosing = false, clock: Timer?, rounds: Timer?, minutes = ""
    /// Where C puts a task.
    var pasteboard = NSPasteboard.general

    init(_ store: Store, _ vault: Vault, _ outside: Outside) {
        core = Switch(store)
        poco = Poco(store, vault)
        diary = Diary(store, outside, .standard)
        window = Panel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        buildWindow()
        readLengths()
        if let giver = defaults.string(forKey: "giver"), Switch.givers.contains(giver) { core.giver = giver }
        core.diary = diary
        core.offers = { [unowned self] in diary.offers }
        core.chose = { [unowned self] at in do { try diary.choose(at) } catch { core.error = error.localizedDescription } }
        render()
        // The command line announces its writes.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(announced), name: Store.changed, object: nil, suspensionBehavior: .deliverImmediately)
        poco.changed = { [unowned self] in reload(); compareSoon() }
        poco.watched = { [unowned self] in window.isVisible && window.occlusionState.contains(.visible) }
        poco.failed = { [unowned self] in core.error = $0; render() }
        diary.changed = { [unowned self] in compareSoon() }
        store.wrote = { [unowned self] in poco.syncSoon(); compareSoon() }
        try? store.sweep { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
        poco.start()
        compareSoon()
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "checklist", accessibilityDescription: nil)
        icon?.isTemplate = true
        icon?.accessibilityDescription = "Logbook"
        item.button?.image = icon
        self.icon = icon
        item.button?.target = self
        item.button?.action = #selector(statusClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        status = item
        applyMode()
        registerShortcut()
        mark()
        Crumple.prepare()
        DispatchQueue.main.async { [self] in _ = bridge }
        // An agent that went silent stops pulsing.
        clock = .scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in if let self, core.working || core.planning, window.isVisible, !core.takesText, pulling == nil, sowing == nil { reload() } }
        clock?.tolerance = 20
    }

    /// Control-Command-L in every app. A Carbon hot key needs no accessibility permission.
    private func registerShortcut() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, app in
            Unmanaged<App>.fromOpaque(app!).takeUnretainedValue().toggle()
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), nil)
        var key: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_L), UInt32(controlKey | cmdKey), EventHotKeyID(signature: 0x4C4F4742, id: 1), GetApplicationEventTarget(), 0, &key)
        if result != noErr { NSLog("Logbook cannot register Control-Command-L: error %d", result) }
    }

    private func buildWindow() {
        window.title = "Logbook"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width: 380, height: 320)
        window.backgroundColor = Tone.paper
        window.delegate = self

        list.app = self
        days.app = self
        days.days = max(1, min(3, defaults.integer(forKey: "days")))
        list.addTableColumn(NSTableColumn(identifier: .init("row")))
        list.headerView = nil
        list.style = .plain
        list.selectionHighlightStyle = .none
        list.focusRingType = .none
        list.intercellSpacing = .zero
        list.backgroundColor = .clear
        list.draggingDestinationFeedbackStyle = .none
        list.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        list.dataSource = self
        list.delegate = self
        list.setAccessibilityLabel("Tasks")
        list.registerForDraggedTypes([.fileURL])
        scroll.documentView = list
        scroll.automaticallyAdjustsContentInsets = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: nil) { [unowned self] _ in draw(animated: false) }

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Pen.font(16)
        field.textColor = Tone.ink
        field.cell?.isScrollable = true
        field.cell?.usesSingleLineMode = true
        field.delegate = self
        label.font = Pen.font(16, bold: true)
        label.maximumNumberOfLines = 2
        label.cell?.truncatesLastVisibleLine = true
        for area in [area, pencil] {
            area.app = self
            area.delegate = self
            area.drawsBackground = false
            area.isRichText = false
            area.allowsUndo = true
            area.textContainerInset = .zero
            area.textContainer?.lineFragmentPadding = 0
            area.insertionPointColor = Tone.ink
        }
        area.autoresizingMask = .width
        pencil.isVerticallyResizable = false
        pencil.isHidden = true
        pencil.placeholder = area.placeholder
        list.addSubview(pencil)
        areaScroll.documentView = area
        areaScroll.drawsBackground = false
        areaScroll.hasVerticalScroller = true
        areaScroll.autohidesScrollers = true
        opener.isBordered = false
        opener.title = ""
        opener.refusesFirstResponder = true
        opener.target = self
        opener.action = #selector(toggleDays)
        opener.setAccessibilityLabel("Calendar")
        opener.offer = { [unowned self] in daysMenu() }
        choices.picked = { [unowned self] at in act { core.pick(choice: at) } }
        margin.clicked = { [unowned self] page in act { core.open(page) } }
        margin.missed = { [unowned self] in act { core.leave() } }
        margin.scrolled = { [unowned self] in draw(animated: false) }
        margin.offer = { [unowned self] in iconMenu($0) }
        bar.clicked = { [unowned self] in if core.field != nil { click(nil, box: false, twice: false) } else if !core.takesText { press(.escape) } else { window.makeFirstResponder(core.takesLines ? area : field) } }

        root.wantsLayer = true
        slides.clipsToBounds = true
        for view in [scroll, slides, sheets, margin, days, opener, focusView, sheet, bar, line, days.card] as [NSView] { root.addSubview(view) }
        days.card.hide()
        for view in [field, label, areaScroll, choices, strip] as [NSView] { bar.addSubview(view) }
        root.arrange = { [unowned self] in arrange() }
        window.contentView = root
        root.frame = NSRect(x: 0, y: 0, width: 440, height: 640)
        root.layoutSubtreeIfNeeded()
    }

    private var barHeight: CGFloat {
        if core.takesLines { return min(root.bounds.height * 0.6, Area.height(core.text, root.bounds.width - Bar.left - 60)) + 40 }
        return core.takesText && core.field == nil && core.error != nil && !core.helping ? 92 : 64
    }
    private func arrange() {
        let w = root.bounds.width, h = root.bounds.height, low = barHeight, high = h - low
        var wide = core.planning ? min(Self.listWidth, w) : w, rest = max(0, w - wide)
        if let slide, slide.turns {
            // More or fewer days. They stand at once and the edge of the window follows.
            wide = min(Self.listWidth, slide.to.width)
            rest = slide.to.width - wide
        } else if let slide {
            // The edge of the window uncovers the days, which keep their width. The list only changes if it is not as wide as next to them.
            let share = max(0, min(1, (w - slide.narrow) / daysWidth)), beside = min(Self.listWidth, slide.narrow + daysWidth)
            wide = slide.narrow + (beside - slide.narrow) * share
            rest = slide.narrow + daysWidth - beside
        }
        days.isHidden = !core.planning && slide == nil
        scroll.frame = NSRect(x: 0, y: 0, width: wide, height: high)
        slides.frame = scroll.frame
        sheets.frame = scroll.frame
        margin.frame = NSRect(x: 0, y: 0, width: MarginView.width, height: high)
        line.frame = root.bounds
        days.frame = NSRect(x: wide, y: 0, width: rest, height: high)
        opener.frame = NSRect(x: w - 58, y: 38, width: 28, height: 28)
        focusView.frame = NSRect(x: 0, y: 0, width: w, height: high)
        sheet.frame = focusView.frame
        bar.frame = NSRect(x: 0, y: high, width: w, height: low)
        let text = NSRect(x: Bar.left, y: 20, width: w - Bar.left - 60, height: low - 40)
        field.frame = NSRect(x: text.minX - 2, y: low - 43, width: text.width, height: 24)
        areaScroll.frame = text
        area.frame.size.width = text.width
        choices.frame = NSRect(x: Bar.left, y: 20, width: w - Bar.left - 60, height: 30)
        fitHints()
    }

    // MARK: Input

    /// Runs what the user did, plays what it changed and draws it.
    private func act(_ body: () -> Void) {
        let before = core.state, giver = core.giver
        body()
        if core.giver != giver { defaults.set(core.giver, forKey: "giver") }
        if let text = core.passed { core.passed = nil; pasteboard.clearContents(); pasteboard.setString(text, forType: .string) }
        if !defaults.bool(forKey: "silent"), let sound = Sound.between(before, core.state) { play(sound) }
        render()
    }
    var play: (Sound) -> Void = { $0.play() }

    func press(_ key: Switch.Key) {
        days.leave()
        if pulling != nil || sowing != nil { if key == .escape { endDrag(); render() }; return }
        count(key)
        if !outside(key) { act { core.key(key) } }
    }
    func show(_ item: Int64) { act { core.show(item) } }
    /// Whether a place in a line is its point.
    func isPoint(_ index: Int, _ x: CGFloat) -> Bool { core.rows.indices.contains(index) && abs(x - RowView.point(core.rows[index])) < 14 }
    /// The boxes of the texts in sight that a click writes in.
    fileprivate func texts() -> [NSRect] {
        let shown = list.rows(in: list.visibleRect)
        return (shown.lowerBound..<shown.upperBound).compactMap(box)
    }
    private func isBold(_ index: Int) -> Bool { core.listed && index == core.selectedIndex && !core.rows[index].large && !core.rows[index].written }
    private func box(_ index: Int) -> NSRect? {
        if case .moving = core.mode { return nil }
        guard core.rows.indices.contains(index), index < list.numberOfRows else { return nil }
        let place = list.rect(ofRow: index)
        return RowView.box(core.rows[index], width, bold: isBold(index))?.offsetBy(dx: place.minX, dy: place.minY)
    }
    /// What a click at a point of the list writes in, and the letter it hit.
    private func text(at point: NSPoint, _ index: Int) -> (field: Switch.Field, letter: Int)? {
        let row = core.rows[index]
        if let box = box(index), box.contains(point), let field = Switch.field(row), let style = RowView.style(row, width, bold: isBold(index)) {
            // The letter counts in the text as it is drawn, before the editor takes its place.
            let probe = Area()
            probe.textContainerInset = .zero
            probe.textContainer?.lineFragmentPadding = 0
            let text: String = if case .note(let note) = row.detail { note } else { row.title }
            probe.stand(in: row, style, text)
            return (field, probe.characterIndexForInsertion(at: NSPoint(x: point.x - box.minX - 4, y: point.y - box.minY)))
        }
        // The empty lines of a sheet take its description.
        if case .moving = core.mode { return nil }
        guard let task = core.inside, index == core.rows.count - 1, point.x > Paper.left, point.y > list.rect(ofRow: index).maxY - Paper.end,
              !core.rows.contains(where: { Switch.field($0) == .note(task) }) else { return nil }
        return (.note(task), 0)
    }
    func click(_ index: Int?, box: Bool, twice: Bool, at point: NSPoint? = nil) {
        // Left of the sheet is as blank as the margin.
        if core.inside != nil, let point, point.x < Paper.left { return act { core.leave() } }
        let row = index.map { core.rows[$0] }
        if !box || row?.large == true, !(twice && row?.opens == true), let index, let point, let (field, letter) = text(at: point, index) {
            act { core.write(field) }
            pencil.fresh = row?.opens == true
            if core.field == field { pencil.setSelectedRange(NSRange(location: min(letter, (pencil.string as NSString).length), length: 0)) }
            return
        }
        if twice, let file = row?.file { NSWorkspace.shared.open(file.url); return }
        act { if let row, row.kind == .task, !row.large, box { core.tick(row) } else { core.click(row, twice: twice) } }
    }
    @objc func hint(_ sender: Hint) {
        guard let key = sender.press else { return }
        // While the user writes, the keys would be letters.
        if key == .letter("?") { core.help(); render() } else { press(key) }
    }
    @objc private func toggleDays() { act { core.openCalendar(!core.planning) } }
    @objc func reload() { core.reload(); render() }
    @objc private func announced() { reload(); poco.syncSoon(); compareSoon() }

    private var editor: NSTextView? { core.field != nil ? pencil : field.currentEditor() as? NSTextView }
    @objc func undo(_ sender: Any?) {
        if let editor = editor, editor.undoManager?.canUndo == true { editor.undoManager?.undo() } else { act(core.undo) }
    }
    @objc func redo(_ sender: Any?) {
        if let editor = editor, editor.undoManager?.canRedo == true { editor.undoManager?.redo() } else { act(core.redo) }
    }

    func controlTextDidChange(_ note: Notification) {
        let searching = core.searching, naming = core.naming
        core.text = field.stringValue
        fillHint()
        if naming != core.naming || searching || core.searching || core.error != nil || core.mode != .writing { if core.mode != .writing { core.error = nil }; render() }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): press(.enter)
        case #selector(NSResponder.insertTab(_:)): press(.tab)
        case #selector(NSResponder.insertBacktab(_:)): press(.backtab)
        case #selector(NSResponder.cancelOperation(_:)): press(.escape)
        case #selector(NSResponder.moveUp(_:)): press(.up)
        default: return false
        }
        return true
    }

    // MARK: Time

    private var pulling: Pull?
    func pullable(_ row: Int?) -> Bool { row.map { core.planning && core.rows[$0].kind == .task && core.rows[$0].item?.done == nil && core.rows[$0].item?.archived == nil } ?? false }
    func pull(row: Int) {
        guard let item = core.rows[row].item else { return }
        core.show(item.id)
        pull(Pull(item: item.id, block: core.block(item.id), part: .whole, listed: true))
    }
    func pull(_ new: Pull) {
        if new.event != nil { core.act() } else if core.selected != new.item || core.mode != .acting { core.show(new.item) }
        pulling = new
    }
    /// Where an appointment lands in the list to become a task. Nil outside of the list.
    private struct Place: Equatable { let group: Int64?, name: String }
    private var landing: Place?
    /// Quarter hours. A new time is an hour long.
    func pull(to point: NSPoint) {
        guard var pull = pulling else { return }
        let here = days.convert(point, from: nil), old = pull.old
        pull.pointer = root.convert(point, from: nil)
        if pull.event?.free != false, let time = days.time(here) {
            switch pull.part {
            case .whole: let start = When.snap(time - pull.grip); pull.time = start..<start + (old.map { $0.upperBound - $0.lowerBound } ?? When.hour)
            case .start: if let old { pull.time = min(When.snap(time), old.upperBound - When.quarter)..<old.upperBound }
            case .stop: if let old { pull.time = old.lowerBound..<max(When.snap(time), old.lowerBound + When.quarter) }
            }
        } else if pull.part == .whole { pull.time = nil }
        pulling = pull
        if pull.event != nil && pull.part == .whole { landing = place(point) }
        render(animated: false)
        guard let event = pull.event, pull.time == nil else { return days.leave() }
        let at = pull.pointer, time = When.text(Block(id: 0, item: 0, start: event.start, stop: event.stop), now: core.store.now)
        days.card.show(.init(title: event.title, time: time, box: NSRect(x: at.x + 4, y: at.y, width: 1, height: 1)), in: NSRect(x: 8, y: 8, width: root.bounds.width - 16, height: high - 16), of: root)
    }
    func letGo() {
        guard let pull = pulling else { return }
        let landing = landing
        endDrag()
        act {
            if let event = pull.event, let landing { core.adopt(event.title.isEmpty ? "No title" : event.title, to: landing.group, named: landing.name) }
            // From the list to nowhere changes nothing. From the days back to the list takes the time away.
            else if pull.time != nil || pull.block != nil && !pull.listed && pull.pointer.x < Self.listWidth { core.drop(pull) }
        }
    }
    /// Ends a drag without its outcome.
    private func endDrag() {
        pulling = nil
        sowing = nil
        landing = nil
        list.goal = nil
        days.leave()
    }
    /// Free time that the pointer marks for a new entry.
    var sowing: Range<Int64>? { didSet { if sowing != nil { core.act(); render(animated: false) } } }
    func sow(_ time: Range<Int64>? = nil) {
        guard let time = time ?? sowing else { return }
        endDrag()
        act { core.new(time) }
    }
    func pick(_ spot: Spot) { act { core.pick(spot) } }
    /// The project under the pointer, in the margin or as a line of All. Otherwise the open page.
    private func place(_ point: NSPoint) -> Place? {
        let at = root.convert(point, from: nil)
        guard at.x < scroll.frame.width, (0..<high).contains(at.y) else { list.goal = nil; return nil }
        let row = list.row(at: list.convert(point, from: nil)), line = core.rows.indices.contains(row) && core.rows[row].kind == .project ? row : nil
        list.goal = line
        var group = line.map { core.rows[$0].item?.id } ?? core.destination
        if case .group(let id) = margin.page(at: point) { group = id }
        return Place(group: group, name: core.projects.first { $0.id == group }?.text ?? "Inbox")
    }
    private var high: CGFloat { scroll.frame.height }
    /// A double click in the days shows the event in the calendar app.
    func open(_ event: Event?, _ block: Block?) {
        if !diary.open(event, block) { core.error = "This is not in the calendar app"; render() }
    }
    /// The days were turned by hand.
    func turned() {
        core.look(days.midnight(0)..<days.midnight(days.days))
        days.content.spot = core.spot
        if !(filled.lowerBound <= days.midnight(0) && filled.upperBound >= days.midnight(days.days + 1)) { fillDays() }
        draw(animated: false)
    }
    /// The time whose appointments are at hand. A week on both sides, so a swipe does not wait for the calendar.
    private var filled: Range<Int64> = 0..<0

    private var comparing: DispatchWorkItem?
    /// Compares with the calendar of the Mac once the writing is over.
    private func compareSoon() {
        comparing?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.compare() }
        comparing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
    func compare() {
        if pulling != nil || sowing != nil { return compareSoon() }
        do {
            let moved = try diary.sync()
            for (old, new) in moved { core.followed(old, new) }
            if moved.isEmpty { core.reload() }
        } catch { core.error = error.localizedDescription }
        render()
    }
    private func fillDays() {
        guard core.planning else { return }
        let now = core.store.now, items = Dictionary(uniqueKeysWithValues: core.blocks.keys.compactMap { id in (try? core.store.item(id)).map { (id, $0.text) } })
        days.titles = items
        if let pull = pulling { days.titles[pull.item] = (try? core.store.item(pull.item))?.text }
        let proposal = sowing ?? core.proposal.map { $0.start..<$0.stop }
        if core.mode == .visiting {
            let time = core.spot?.time ?? core.moment..<core.moment + When.hour
            if time != visited && pulling == nil { days.reveal(time) }
            visited = time
        } else if let proposal { if sowing == nil { days.reveal(proposal) } } else if pulling == nil, core.mode != .writing, let selected = core.selected, core.file == nil, let block = core.block(selected), shownBlock != block { days.reveal(block.start..<block.stop) }
        shownBlock = core.selected.flatMap(core.block)
        filled = days.midnight(-7)..<days.midnight(days.days + 8)
        days.content = DaysView.Content(events: diary.events(filled.lowerBound, filled.upperBound), mine: core.blocks.values.joined().compactMap { block in items[block.item].map { .init(block: block, title: $0) } }.sorted { $0.block.id < $1.block.id },
                                        freed: core.freed, proposal: proposal, now: now, spot: core.spot, pull: pulling)
    }
    private var shownBlock: Block?, visited: Range<Int64>?
    /// Makes room for the days, or takes it back.
    private func stretch() {
        planned = core.planning
        if status != nil && !detached { placeUnderIcon(smoothly: true) } else {
            // A slide that is turned around has not arrived yet.
            var frame = slide?.to ?? window.frame
            frame.size.width += planned ? daysWidth : -daysWidth
            if let area = window.screen?.visibleFrame, planned { frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width)) }
            place(frame, smoothly: true)
        }
        guard planned else { return }
        days.rewind(core.store.now)
        shownBlock = nil
        if diary.allowed == nil {
            // The question of macOS takes the keyboard, so the window waits for it.
            choosing = true
            diary.ask { [weak self] in self?.compare(); self?.takeKeyboard() }
        }
    }

    /// One, two or three days next to the list. The window makes the room.
    func show(days count: Int) {
        guard count != days.days, (1...3).contains(count) else { return }
        arrive()
        let before = daysWidth
        days.days = count
        defaults.set(count, forKey: "days")
        guard planned else { return }
        if status != nil && !detached { placeUnderIcon(smoothly: true, turns: true) } else {
            var frame = window.frame
            frame.size.width += daysWidth - before
            if let area = window.screen?.visibleFrame { frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width)) }
            place(frame, smoothly: true, turns: true)
        }
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        render(animated: false)
    }
    /// Gives the window its place and size, at once or on a slide. Either way a slide on its way ends.
    private func place(_ frame: NSRect, smoothly: Bool = false, turns: Bool = false) {
        let slid = slide != nil
        slide?.timer.invalidate()
        slide = nil
        if smoothly && Motion.isOn(window) && frame != window.frame {
            window.minSize.width = 380
            let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.glide() }
            slide = Slide(from: window.frame, to: frame, narrow: frame.width - (planned ? daysWidth : 0), began: CACurrentMediaTime(), timer: timer, turns: turns)
            RunLoop.main.add(timer, forMode: .common)
            return
        }
        window.minSize.width = planned ? 380 + daysWidth : 380
        put(frame)
        if slid { resized() }
    }
    private func glide() {
        guard let slide else { return }
        let time = (CACurrentMediaTime() - slide.began) / Motion.slide
        if time >= 1 { return place(slide.to) }
        let share = Motion.spring(time)
        func mix(_ value: (NSRect) -> CGFloat) -> CGFloat { (value(slide.from) + (value(slide.to) - value(slide.from)) * share).rounded() }
        // Both edges are rounded, so an edge that stays does not tremble.
        let left = mix(\.minX), low = mix(\.minY)
        put(NSRect(x: left, y: low, width: mix(\.maxX) - left, height: mix(\.maxY) - low))
    }
    private func put(_ frame: NSRect) {
        let before = placing
        placing = true
        window.setFrame(frame, display: true)
        placing = before
    }
    /// Ends a slide before the user takes hold of the window.
    func arrive() { if let slide { place(slide.to) } }

    // MARK: Focus

    private func readLengths() { core.lengths = .read(defaults) }
    /// Runs once a second during a focus and only draws what moves.
    func second() {
        guard core.focus != nil else { rounds?.invalidate(); rounds = nil; return mark() }
        if let ended = core.pulse() {
            if !defaults.bool(forKey: "silent") {
                play(ended == .round ? .tick : .untick)
                NSSound(named: "Glass")?.play()
            }
            return render()
        }
        focusView.focus = core.focus
        focusView.now = core.store.clock()
        focusView.needsDisplay = true
        mark()
        guard window.isVisible else { return }
        if let at = core.rows.firstIndex(where: { $0.kind == .task && $0.item?.id == core.focus?.item }) { list.reloadData(forRowIndexes: [at], columnIndexes: [0]) }
        if core.planning, let focus = core.focus, focus.minutes(core.store.clock()) != minutes { render(animated: false) }
    }

    // MARK: Files and agents

    /// Keys that reach outside the list: files, the Finder preview and the clipboard.
    private func outside(_ key: Switch.Key) -> Bool {
        if core.mode == .visiting, !core.helping {
            switch key {
            case .letter("v"): show(days: days.days % 3 + 1)
            case .letter("o"): if let spot = core.spot { open(spot.event, spot.block) }
            default: return false
            }
            return true
        }
        guard core.mode == .acting, !core.helping else { return false }
        if previewing {
            switch key {
            case .letter(" "), .escape: closePreview(); return true
            case .up, .down:
                act { core.walk(key == .up ? -1 : 1) }
                QLPreviewPanel.shared().reloadData()
                return true
            default: closePreview()
            }
        }
        let file = core.selectedFile
        switch key {
        case .letter("v") where core.planning: show(days: days.days % 3 + 1)
        case .letter(" ") where file != nil: preview()
        case .enter where file != nil: NSWorkspace.shared.open(file!.url)
        case .letter("f"): choose()
        case .letter("c"):
            var text: String?
            act { text = core.brief() }
            if let text { pasteboard.clearContents(); pasteboard.setString(text, forType: .string) }
        case .letter("C"):
            let files = core.selectedFiles.filter { !$0.result }
            if files.isEmpty { return true }
            pasteboard.clearContents()
            pasteboard.writeObjects(files.map { $0.url as NSURL })
            act { core.copiedFiles(files.count) }
        default: return false
        }
        return true
    }
    private func choose() {
        guard let item = core.selectedItem, !item.heading else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        choosing = true
        panel.beginSheetModal(for: window) { [self] answer in
            if answer == .OK { attach(panel.urls, to: item.id) }
            takeKeyboard()
        }
    }
    /// The keyboard comes back once the panel is really gone.
    fileprivate func takeKeyboard() {
        choosing = true
        // The preview fades out and drops the keyboard only then.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if !previewing && NSApp.isActive && window.isVisible { window.makeKeyAndOrderFront(nil) }
            choosing = false
        }
    }
    func attach(_ urls: [URL], to item: Int64) { act { core.attach(urls, to: item) } }
    func paste() {
        guard core.mode == .acting, let item = core.selectedItem, !item.heading else { return }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return attach(urls, to: item.id) }
        // A picture without a file, such as a screenshot.
        guard let image = NSImage(pasteboard: pasteboard)?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]) else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Pasted image.png")
        guard (try? image.write(to: file)) != nil else { return }
        attach([file], to: item.id)
        try? FileManager.default.removeItem(at: file)
    }
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        let at = list.row(at: list.convert(info.draggingLocation, from: nil))
        guard core.rows.indices.contains(at), let item = core.rows[at].owner ?? (core.rows[at].kind == .task ? core.rows[at].item?.id : nil),
              let line = core.rows.firstIndex(where: { $0.item?.id == item }) else { list.goal = nil; return [] }
        list.goal = line
        list.setDropRow(line, dropOperation: .on)
        return .copy
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        list.goal = nil
        guard core.rows.indices.contains(row), let item = core.rows[row].item,
              let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        attach(urls, to: item.id)
        return core.error == nil
    }

    private var previewing: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }
    private func preview() {
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.makeKeyAndOrderFront(nil)
        // The dropdown floats above normal windows and would cover it.
        panel.level = window.level
        panel.orderFront(nil)
        render()
    }
    private func closePreview() {
        QLPreviewPanel.shared().orderOut(nil)
        takeKeyboard()
        render()
    }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { core.selectedFile == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { core.selectedFile?.url as NSURL? }
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        if event.type == .keyDown { list.keyDown(with: event) }
        return event.type == .keyDown
    }

    /// The menu bar shows the running round, and a dot while a question or a new result waits.
    private func mark() {
        guard let button = status?.button else { return }
        let calls = (try? core.store.calls()) ?? false, now = core.store.clock()
        var key = "\(calls)", image = icon
        if let focus = core.focus {
            let share = (focus.passed(now) * 60).rounded() / 60, rests = focus.phase != .round, from = rests ? share : 0, to = focus.phase == .ready ? 0 : rests ? 1 : share, faint = focus.paused != nil
            key += " \(from) \(to) \(faint)"
            image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { box in
                let middle = NSPoint(x: box.midX, y: box.midY)
                Pen.stroke(Pen.circle(middle, 6.5), 1.5, .black)
                NSColor.black.withAlphaComponent(faint ? 0.4 : 1).setFill()
                if to > from { Pen.pie(middle, 6.5, from, to, flipped: false).fill() }
                return true
            }
            image?.isTemplate = true
        }
        if key == marked { return }
        marked = key
        button.image = calls ? image.map(Self.dotted) : image
        button.image?.accessibilityDescription = calls ? "Logbook, an agent needs you" : core.focus.map { "Logbook, \($0.minutes(now)) left" } ?? "Logbook"
    }
    private static func dotted(_ icon: NSImage) -> NSImage {
        let image = NSImage(size: icon.size, flipped: false) { box in
            icon.draw(in: box)
            let dot = NSRect(x: box.maxX - 7, y: box.maxY - 7, width: 7, height: 7)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard view === pencil, pencil.isName, let text, text.contains(where: \.isNewline) else { return true }
        view.insertText(text.split(whereSeparator: \.isNewline).joined(separator: " "), replacementRange: range)
        return false
    }
    /// Only the written row changes, so a letter never waits for the rest of the list.
    private func penChanged() {
        core.text = pencil.string
        if core.error != nil { core.error = nil; fillHints() }
        guard let at = core.written, at < list.numberOfRows else { return }
        list.reloadData(forRowIndexes: [at], columnIndexes: [0])
        if tableView(list, heightOfRow: at) != list.rect(ofRow: at).height {
            NSAnimationContext.runAnimationGroup { $0.duration = 0; list.noteHeightOfRows(withIndexesChanged: [at]) }
            list.needsDisplay = true
            list.layoutSubtreeIfNeeded()
            slides.settle(list, core.rows.map(\.name))
        }
        placePencil()
        draw(animated: false)
    }
    /// Puts the editor on the text it writes.
    private func placePencil() {
        guard !core.helping, let at = core.written, at < list.numberOfRows, let style = RowView.style(core.rows[at], width) else {
            pencil.isHidden = true
            penned = nil
            return
        }
        let row = core.rows[at], place = list.rect(ofRow: at), new = penned != core.field
        pencil.placeholder = row.detail == nil ? "" : "Links, notes, what done means"
        pencil.setAccessibilityLabel(row.detail == nil ? "Name" : "Description")
        pencil.stand(in: row, style, core.text)
        pencil.setFrameOrigin(NSPoint(x: place.minX + style.x, y: place.minY + RowView.middle(row) - Area.rise(style)))
        pencil.isHidden = false
        penned = core.field
        if window.firstResponder !== pencil { window.makeFirstResponder(pencil) }
        if new {
            pencil.undoManager?.removeAllActions()
            pencil.setSelectedRange(NSRange(location: (core.text as NSString).length, length: 0))
        }
        pencil.scrollRangeToVisible(pencil.selectedRange())
    }
    func textDidChange(_ note: Notification) {
        if note.object as? NSTextView === pencil { return penChanged() }
        core.text = area.string
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        area.scrollRangeToVisible(area.selectedRange())
        draw(animated: false)
    }
    /// Puts the editor for several lines into the bar.
    private func placeArea() {
        areaScroll.isHidden = !core.takesLines || core.helping
        guard core.takesLines, !core.helping else { return }
        switch core.mode {
        case .answering: area.placeholder = "Your answer"
        default: area.placeholder = "What should change?"
        }
        area.set(core.text)
        if window.firstResponder !== area { window.makeFirstResponder(area) }
        area.scrollRangeToVisible(area.selectedRange())
    }

    // MARK: Output

    private func render(animated: Bool = true) {
        if core.planning != planned { stretch() }
        // A search rebuilds the list on every letter, so it stays still.
        let moves = animated && Motion.isOn(window) && !searched && !core.searching
        var before = moves ? slides.before(list) : nil
        let left = laid, turned = core.inside != left
        laid = core.inside
        // A subtask lies on the sheet of its task, so going back to that closes one too.
        let closes = left.map { left in core.inside == nil || (try? core.store.item(left).parent) == core.inside } ?? false
        if turned { sheets.stop() }
        list.leaving = true
        let leaving = turned && closes && moves ? sheets.picture(list, list.shown?.sheet) : nil
        list.leaving = false
        // The lines of a sheet go with it.
        if leaving != nil { before?.views = [:] }
        searched = core.searching
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        width = list.bounds.width
        list.reloadData()
        list.needsDisplay = true
        let acting = !core.takesText || core.field != nil || core.helping
        bar.acting = acting && core.mode != .choosing || core.helping
        if bar.acting != acted && moves {
            bar.progress = 0
            Motion.run(Motion.quick) { bar.animator().progress = 1 }
        }
        acted = bar.acting
        field.isHidden = acting || core.takesLines
        choices.isHidden = core.mode != .choosing || core.helping
        choices.names = core.choices
        choices.question = core.handing == nil ? "Save blocks in" : "Give it to"
        choices.at = core.choice
        sheet.calendar = core.mode == .visiting
        sheet.isHidden = !core.helping
        let focusing = core.mode == .focusing && !core.helping
        focusView.isHidden = !focusing
        focusView.focus = core.focus
        focusView.now = core.store.clock()
        focusView.title = core.focus.flatMap { try? core.store.item($0.item).text } ?? ""
        focusView.needsDisplay = true
        opener.isHidden = focusing || core.helping
        opener.on = core.planning
        if core.takesLines && !core.helping {} else if !acting {
            if field.stringValue != core.text {
                field.stringValue = core.text
                (field.currentEditor() as? NSTextView)?.undoManager?.removeAllActions()
            }
            if window.firstResponder !== field.currentEditor() || field.currentEditor() == nil {
                window.makeFirstResponder(field)
                field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
            }
            (field.currentEditor() as? NSTextView)?.insertionPointColor = Tone.ink
        } else if core.field == nil || core.helping, window.firstResponder !== list { window.makeFirstResponder(list) }
        fillHint()
        fillHints()
        placeArea()
        mark()
        if core.focus != nil && rounds == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.second() }
            RunLoop.main.add(timer, forMode: .common)
            rounds = timer
        }

        list.layoutSubtreeIfNeeded()
        if let target = core.selectedIndex, core.listed {
            // The first line takes the head of the page along.
            if target <= 1 { list.scrollRowToVisible(0) }
            list.scrollRowToVisible(target)
        } else if core.mode == .writing, let item = core.selected, let at = core.rows.firstIndex(where: { $0.item?.id == item }), before != nil { list.scrollRowToVisible(at) }
        let names = core.rows.map(\.name)
        slides.settle(list, names)
        placePencil()
        window.invalidateCursorRects(for: list)
        fillDays()
        fillMargin()
        draw(animated: animated && Motion.isOn(window))
        if let before {
            slides.play(list, from: before, selected: nil)
            func ball(_ top: CGFloat?, _ sheet: NSRect) -> NSPoint { top.map { NSPoint(x: RowView.text, y: min(max($0, 0), sheets.bounds.height) + 20) } ?? NSPoint(x: sheet.midX, y: sheet.midY) }
            if let leaving, let left {
                let top = core.rows.firstIndex { $0.item?.id == left }.map { list.rect(ofRow: $0).minY - list.visibleRect.minY }
                sheets.play(leaving, ball: ball(top, leaving.place), over: list)
            } else if turned, let task = core.inside, let sheet = list.sheet, let picture = sheets.picture(list, sheet) {
                sheets.play(picture, ball: ball(before.tops["\(task)"], picture.place), over: list, below: sheet.minY - 2)
            }
            let shown = list.rows(in: list.visibleRect)
            for index in shown.lowerBound..<shown.upperBound {
                if let old = drawn[names[index]] { (list.view(atColumn: 0, row: index, makeIfNecessary: false) as? RowView)?.change(from: old) }
            }
        }
        drawn = Dictionary(zip(names, core.rows), uniquingKeysWith: { first, _ in first })
    }

    private func fillHint() {
        let empty = core.text.isEmpty && core.takesText && !core.takesLines
        bar.hint = !empty ? "" : core.mode == .writing ? (core.state.items.isEmpty ? "New task" : core.inside != nil ? "New subtask" : "") : core.mode == .titling ? "New in \(core.destinationName)" : "fri 13 to 15"
        bar.icon = switch core.mode {
        case .writing: core.searching || core.naming != nil ? nil : .new
        case .titling: .new
        case .answering, .returning: .rename
        case .timing, .retiming: .time
        case .choosing: core.handing == nil ? .plan : .hand
        default: nil
        }
    }
    private func fillMargin() {
        margin.isHidden = false
        margin.marks = [.init(page: .all, name: "All", path: Pen.all), .init(page: .group(nil), name: "Inbox", path: Pen.inbox)]
            + core.projects.map { project in .init(page: .group(project.id), name: project.text, path: core.icons[project.id].flatMap { name in Pen.icons.first { $0.name == name }?.path }) }
        margin.active = core.naming != nil ? nil : core.searching ? (core.mode == .writing ? .all : nil) : core.page == .archive ? .all : core.page
        margin.next = core.naming
        if core.naming != nil { margin.reveal(margin.marks.count) } else if core.page != .all { margin.reveal(core.page) }
    }
    /// The line of the pen. It only says where the next key lands.
    private func draw(animated: Bool) {
        // Folded projects stand next to their icons, so both scroll together.
        if core.page == .all, core.inside == nil, !core.searching, core.naming == nil, core.rows.dropFirst().first?.kind == .project, core.rows.allSatisfy({ $0.folded != false }) { margin.shift = max(0, list.visibleRect.minY) }
        guard core.mode != .focusing, !core.helping, !core.rows.isEmpty, list.numberOfRows == core.rows.count else { return line.show([], animated: false) }
        let origin = list.visibleRect.minY, high = scroll.frame.height
        line.floor = high
        // With a # or a / the line runs to the bar, from where the text will land or look.
        if core.mode == .writing, core.naming != nil || core.searching {
            line.floor = line.bounds.height
            return line.show([LineView.fromMargin(margin.middle(core.naming == nil ? 0 : margin.marks.count), to: NSPoint(x: 101, y: line.bounds.height - 31))], animated: animated)
        }
        func middle(_ at: Int) -> CGFloat { list.rect(ofRow: at).minY - origin + RowView.middle(core.rows[at]) }
        func seen(_ y: CGFloat) -> Bool { y > 30 && y < high }
        let icon = core.searching ? nil : margin.middle(core.page == .archive ? .all : core.page)
        var paths: [LineView.Path] = []
        if case .moving = core.mode {} else if core.inside != nil {
            let crumb = middle(0)
            if seen(crumb) {
                if let icon { paths.append(LineView.fromMargin(icon, to: NSPoint(x: 101, y: crumb))) }
                if let at = core.file == nil ? 1 : core.selectedIndex, core.rows.indices.contains(at), seen(middle(at)) { paths.append(LineView.fromCrumb(to: middle(at))) }
            }
        } else if !core.listed {
            if case .group = core.page, let icon, seen(middle(0)) { paths.append(LineView.fromMargin(icon, to: NSPoint(x: 101, y: middle(0) + 1))) }
        } else if let at = core.selectedIndex, seen(middle(at)) {
            let row = core.rows[at], from = row.kind == .project ? margin.middle(.group(row.item?.id)) : icon
            if let from { paths.append(LineView.fromMargin(from, to: NSPoint(x: row.kind == .task ? 103 : 101, y: middle(at)))) }
        }
        if core.planning, core.listed, pulling?.event == nil, let at = core.selectedIndex, let item = core.selectedItem, core.file == nil, core.rows[at].kind == .task {
            let end = RowView.end(core.rows[at], width, bold: true), start = NSPoint(x: end.x + 10, y: list.rect(ofRow: at).minY - origin + end.y)
            var target: NSPoint?
            if let pull = pulling {
                let box = pull.time.flatMap { days.boxes($0).first }
                target = box.map { NSPoint(x: days.frame.minX + $0.minX - 4, y: $0.midY) } ?? pull.pointer
            } else if let block = core.spot?.block ?? core.block(item.id), let box = days.box(block), box.midY > 80 { target = NSPoint(x: days.frame.minX + box.minX - 4, y: min(box.midY, box.minY + 20)) }
            if let target, seen(start.y), target.y < high { paths.append(LineView.toBlock(start, target)) }
        }
        line.show(paths, animated: animated)
    }

    // MARK: Hints

    typealias Key = (String, String, Switch.Key?)
    private var lead: String?, hints: [Hint] = [], tail: Hint?
    /// What the bar offers now, which is what counts when a key is pressed.
    private var offered: [Key] = []
    /// How often each key was used, the latest weighing most. The list and the calendar learn apart.
    private var used: [String: Double] { get { defaults.dictionary(forKey: "keys") as? [String: Double] ?? [:] } set { defaults.set(newValue, forKey: "keys") } }
    private func name(_ key: String) -> String { (core.mode == .visiting ? "calendar " : "list ") + key }
    private func count(_ key: Switch.Key) {
        guard core.mode == .acting || core.mode == .visiting, !core.helping else { return }
        // Space ticks and Enter edits too.
        let same: Switch.Key = key == .letter(" ") ? .letter("x") : key == .enter ? .letter("e") : key
        guard let hint = offered.first(where: { $0.2 == key }) ?? offered.first(where: { $0.2 == same }) else { return }
        used = used.mapValues { $0 * 0.98 }.merging([name(hint.0): 1], uniquingKeysWith: +)
    }
    /// The most used first. Without a difference they keep their order.
    private func ranked(_ keys: [Key]) -> [Key] {
        let used = used
        return keys.enumerated().sorted { (used[name($0.element.0)] ?? 0, -$0.offset) > (used[name($1.element.0)] ?? 0, -$1.offset) }.map(\.element)
    }
    private func fillHints() {
        var keys: [Key] = []
        lead = nil
        let help: Key = ("?", "", .letter("?"))
        if core.helping { keys = [("esc", "close", .escape)] } else {
            switch core.mode {
            case .writing where core.naming != nil: keys = [core.naming == "" ? ("", "new project", nil) : ("enter", "new project", .enter)]
            case .writing where core.searching:
                keys = [core.afterSign.isEmpty ? ("", "search everything", nil) : core.rows.contains { $0.kind == .task } ? ("enter", "select", .enter) : ("", "nothing found", nil)]
            case .editing, .describing: keys = [("enter", "keep", .enter), ("tab", "next text", .tab), ("esc", "back", .escape)]
            case .writing, .answering, .returning, .timing, .titling, .retiming, .choosing: keys = [help]
            case .moving: keys = [("0 to \(min(9, core.projects.count))", "project", nil), ("esc", "back", .escape)]
            case .focusing: keys = focusKeys(false)
            case .acting:
                let (first, rest) = actingKeys(core.selectedItem)
                keys = first + ranked(rest.filter { key in !first.contains { $0.2 == key.2 } }) + [help]
            case .visiting:
                var first: [Key] = []
                if case .said(let text, let undone) = core.news { lead = text; if undone { first = [("Z", "undo", .letter("z"))] } else if core.asked != nil { first = [("delete", "delete", .delete)] } }
                keys = first + ranked(calendarKeys().filter { key in !first.contains { $0.2 == key.2 } }) + [help]
            }
            if let time = sowing ?? pulling?.time { lead = When.text(Block(id: 0, item: 0, start: time.lowerBound, stop: time.upperBound), now: core.store.now) }
            else if let pull = pulling { lead = landing.map { "New task in \($0.name)" } ?? (pull.block == nil || pull.listed ? nil : "No time") }
            if pulling != nil || sowing != nil { keys = [("esc", "back", .escape)] }
            if let error = core.error { lead = error; keys = [help] }
        }
        offered = keys
        func hint(_ key: Key) -> Hint { let hint = Hint(key.0, key.1, key.2, dark: bar.acting); hint.target = self; return hint }
        // The way to all keys stays at the end of the bar, the others scroll.
        tail?.removeFromSuperview()
        tail = !bar.acting || keys.last?.0 == "?" ? keys.popLast().map(hint) : nil
        if let tail { bar.addSubview(tail) }
        hints = keys.map(hint)
        strip.show(hints)
        label.stringValue = lead ?? ""
        label.isHidden = lead == nil
        label.textColor = bar.acting ? Tone.paper : Tone.ink
        fitHints()
    }
    private func fitHints() {
        let wide = bar.bounds.width, y = bar.bounds.height - 44, gap = Strip.gap
        strip.isHidden = !bar.acting
        if !bar.acting {
            if let tail {
                tail.setFrameOrigin(NSPoint(x: min(wide - 44, wide - 30 - tail.frame.width), y: y))
                field.frame.size.width = tail.frame.minX - field.frame.minX - 14
                // A new width sends the text back to its start.
                if let editor = field.currentEditor() { editor.scrollRangeToVisible(editor.selectedRange) }
            }
            label.frame = NSRect(x: Bar.left - 2, y: 20, width: wide - Bar.left - 30, height: 24)
            return
        }
        var x = Bar.left, end = wide - 20
        if let tail {
            end -= tail.frame.width
            tail.setFrameOrigin(NSPoint(x: end, y: y))
            end -= gap
        }
        if let lead {
            // The first hint keeps its place beside the words.
            let most = end - x - (hints.first.map { $0.frame.width + gap } ?? 0), text = Pen.text(lead, bold: true).width(0) + 6, wraps = text > most
            label.frame = NSRect(x: x - 2, y: wraps ? 12 : y + 1, width: min(text, most), height: wraps ? 46 : 24)
            x += min(text, most) + gap - 6
        }
        if core.mode == .focusing && !core.helping { x = max(x, (wide - strip.wide) / 2) }
        strip.frame = NSRect(x: x, y: y, width: max(0, end - x), height: 24)
    }
    /// What the keys do in the calendar. The bar and the menu of an entry share it.
    private func calendarKeys() -> [Key] {
        let around: [Key] = [("N", "new", .letter("n")), ("↓", "next", .down), ("↑", "before", .up), ("→", "next day", .right), ("←", "day before", .left), ("T", "today", .letter("t")), ("V", "days", .letter("v")), ("Z", "undo", .letter("z")), ("K", "close", .letter("k")), ("esc", "list", .escape)]
        return (core.spot.map(spotKeys) ?? []) + around
    }
    private func spotKeys(_ spot: Spot) -> [Key] {
        let open: Key = ("O", "open in Calendar", .letter("o"))
        let shape: [Key] = [("E", "rename", .letter("e")), ("B", "change time", .letter("b")), ("shift ↓", "longer", .shiftDown), ("shift ↑", "shorter", .shiftUp), ("option ↓", "later", .optionDown), ("option ↑", "earlier", .optionUp), ("option →", "a day later", .optionRight), ("option ←", "a day earlier", .optionLeft)]
        let double: Key = ("D", "duplicate", .letter("d"))
        guard let event = spot.event else {
            let done = (try? core.store.item(spot.block!.item))?.done != nil
            return [("delete", "remove time", .delete)] + shape + [double, ("X", done ? "reopen" : "done", .letter("x"))] + (done ? [] : [("P", "focus", .letter("p"))]) + [open]
        }
        let task: Key = ("M", "make a task", .letter("m"))
        if event.fixed { return [task, open] }
        return [("delete", "delete", .delete)] + (event.guests ? [] : shape) + [task, double, open]
    }
    /// The entry under a right click.
    func spotMenu() -> NSMenu? {
        guard let spot = core.spot else { return nil }
        let menu = NSMenu()
        for (key, label, press) in spotKeys(spot) where key.count == 1 || press == .delete {
            if press == .delete { continue }
            menu.addItem(item(label, key.lowercased(), press))
        }
        if spot.event?.fixed != true {
            menu.addItem(.separator())
            menu.addItem(item(spot.block == nil ? "delete" : "remove time", "\u{8}", .delete))
        }
        return menu
    }
    private func item(_ label: String, _ key: String, _ press: Switch.Key?) -> NSMenuItem {
        let item = NSMenuItem(title: label.prefix(1).uppercased() + label.dropFirst(), action: #selector(chooseKey), keyEquivalent: key)
        item.keyEquivalentModifierMask = []
        item.target = self
        item.representedObject = press
        item.image = Hint.icon(press, label).map { Pen.image($0.path) }
        return item
    }
    @objc func chooseKey(_ sender: NSMenuItem) { if let key = sender.representedObject as? Switch.Key { press(key) } }
    private func focusKeys(_ short: Bool) -> [Key] {
        guard let focus = core.focus else { return [] }
        let space: Key = ("space", focus.phase == .ready ? "next round" : focus.phase != .round ? "skip" : focus.paused != nil ? "go on" : "pause", .letter(" "))
        if focus.paused != nil { return [space, ("P", "stop", .letter("p"))] }
        return short ? [space] : [space, ("X", "done", .letter("x")), ("esc", "list", .escape)]
    }
    /// What answers the moment comes first and stays there. The rest is sorted by use.
    private func actingKeys(_ item: Item?) -> (first: [Key], rest: [Key]) {
        let done: Key = ("X", item?.archived != nil ? "restore" : item?.done != nil ? "reopen" : core.selectedAgent?.state == .result ? "accept" : "done", .letter("x")), edit: Key = ("E", item?.heading == true ? "name" : "edit", .letter("e")), undo: Key = ("Z", "undo", .letter("z"))
        let files = core.selectedFiles, agent = item?.done == nil ? core.selectedAgent.flatMap { $0.turn == .open ? nil : $0 } : nil
        let open: Key = ("→", "open", .right), close: Key = ("←", "close", .left), delete: Key = ("delete", "delete", .delete)
        var around: [Key] = [("K", core.planning ? "close calendar" : "calendar", .letter("k")), ("T", "to the calendar", .letter("t"))]
        if core.planning { around.append(("V", "days", .letter("v"))) }
        around += [undo, ("/", "search", .letter("/")), ("tab", core.inside == nil ? "next project" : "write", .tab)]
        if core.ticked > 0 { around.append(("A", "archive \(core.ticked)", .letter("a"))) }
        around += [("L", core.page == .archive ? "close archive" : "archive", .letter("l")), ("esc", "write", .escape)]
        if core.selectedFile != nil {
            return (previewing ? [("space", "close", .letter(" ")), ("↓", "next", .down)] : [("space", "see", .letter(" ")), ("enter", "open", .enter)], [("delete", "remove", .delete), ("←", "close", .left)])
        }
        var first: [Key] = []
        switch core.news {
        case .said(let text, let undone): lead = text; if undone { first = [undo] }
        case .moved(let text): lead = text; first = [("B", "change", .letter("b"))]
        case .copied: lead = "Copied"; if files.contains(where: { !$0.result }) { first = [("shift C", "files only", .letter("C"))] }
        case .ticked where core.ticked > 0: first = [("A", "archive \(core.ticked)", .letter("a")), undo]
        case .nudged: first = [("option ↑ ↓", "", nil), undo]
        default: break
        }
        guard let item else { return (first, (core.selected == nil ? [] : [open]) + around) }
        if item.heading { return (first, (core.page == .all ? [open, edit] : [edit]) + [("option ↑", "move up", .optionUp), ("option ↓", "move down", .optionDown), delete] + around) }
        if item.archived != nil { return (first, [done, edit, delete] + around) }
        if let focus = core.focus, focus.item == item.id, core.news == nil { minutes = focus.minutes(core.store.clock()); lead = focus.phase == .ready ? "Ready" : focus.phase == .round ? minutes : "Break"; first = focusKeys(true) }
        if agent?.state == .question { first.append(("R", "answer", .letter("r"))) }
        if agent?.state == .result, item.done == nil { first += [done, ("R", "send back", .letter("r"))] }
        if item.done != nil { return (first, [done, edit, delete] + around) }
        let time: Key = ("B", core.block(item.id) == nil ? "time" : "change time", .letter("b")), focus: Key = ("P", "focus", .letter("p")), describe: Key = ("D", "describe", .letter("d")), file: Key = ("F", "file", .letter("f"))
        let hand: Key = ("H", "hand over", .letter("h"))
        let copy: Key = ("C", agent == nil ? "for an agent" : "copy again", .letter("c"))
        // Without any use yet, the likely ones lead.
        var rest: [Key] = core.isOpen == true ? (agent == nil ? [hand, describe, file, close] : agent!.state == .result ? [] : [copy, close]) + (files.isEmpty ? [] : [("↓", "files", .down)])
            : core.planning ? [time, done, focus] : [hand, focus, done, edit]
        if core.isOpen == false { rest.append(open) }
        if core.block(item.id) != nil { rest += [("shift ↓", "longer", .shiftDown), ("shift ↑", "shorter", .shiftUp)] }
        for key in [done, edit, time, focus, ("M", "move", .letter("m")), describe, file, ("S", "subtasks", .letter("s")), hand, copy, ("option ↑", "move up", .optionUp), ("option ↓", "move down", .optionDown), delete] as [Key] where !rest.contains(where: { $0.2 == key.2 }) { rest.append(key) }
        return (first, rest + around)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { core.rows.count }
    private var paging: Bool { if case .group = core.page { if case .moving = core.mode { return false }; return core.inside == nil && !core.searching } else { return false } }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        // While the window changes its size the table may still ask for the rows it had.
        guard core.rows.indices.contains(row) else { return 24 }
        let end = row == core.rows.count - 1 && core.rows[0].kind == .crumb ? Paper.end : 0
        return RowView.height(core.rows[row], max(width, 300), paging: paging) + end
    }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row index: Int) -> NSView? {
        guard core.rows.indices.contains(index) else { return nil }
        let row = core.rows[index], selected: Bool = if case .moving = core.mode { index == 0 } else { core.listed && index == core.selectedIndex && !row.large }
        return RowView(row, selected: selected, focus: row.kind == .task && row.item?.id == core.focus?.item ? core.focus : nil, paging: paging, clock: core.store.clock)
    }

    // Rows leave their own bounds while they slide.
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) { rowView.clipsToBounds = false }

    // MARK: Window

    func show() {
        if !detached { placeUnderIcon() }
        core.reload()
        poco.sync()
        compareSoon()
        NSApp.activate(ignoringOtherApps: true)
        let opens = !window.isVisible && !detached
        render(animated: false)
        window.alphaValue = 1
        window.makeKeyAndOrderFront(nil)
        if opens && Motion.isOn(window) {
            window.alphaValue = 0
            Motion.run(Motion.quick) { window.animator().alphaValue = 1 }
        }
    }
    @objc private func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp { showStatusMenu() }
        else { toggle() }
    }
    @objc func toggle() {
        // Hiding the app, not only the window, gives the keyboard back to the previous app.
        if window.isVisible && (window.isKeyWindow || !detached) { window.orderOut(nil); NSApp.hide(nil) } else { show() }
    }
    private func showStatusMenu() {
        status?.menu = statusMenu()
        status?.button?.performClick(nil)
        status?.menu = nil
    }
    func statusMenu() -> NSMenu {
        let menu = NSMenu()
        let visibility = menu.addItem(withTitle: "Show or Hide", action: #selector(toggle), keyEquivalent: "l")
        visibility.target = self
        visibility.keyEquivalentModifierMask = [.control, .command]
        menu.addItem(withTitle: detached ? "Attach to Menu Bar" : "Detach Window", action: #selector(toggleDetached), keyEquivalent: "").target = self
        let top = menu.addItem(withTitle: "Keep on Top", action: #selector(toggleSticky), keyEquivalent: "")
        top.target = self
        top.state = sticky ? .on : .off
        let sounds = menu.addItem(withTitle: "Sounds", action: #selector(toggleSounds), keyEquivalent: "")
        sounds.target = self
        sounds.state = defaults.bool(forKey: "silent") ? .off : .on
        menu.addItem(.separator())
        addSync(to: menu)
        menu.addItem(.separator())
        addPlaces(to: menu)
        for (name, key, choices, length) in Focus.Lengths.choices {
            let now = core.lengths[keyPath: length]
            let item = menu.addItem(withTitle: "\(name), \(Int(now / 60)) minutes", action: nil, keyEquivalent: ""), lengths = NSMenu()
            for minutes in choices {
                let choice = lengths.addItem(withTitle: "\(minutes) minutes", action: #selector(setLength), keyEquivalent: "")
                choice.target = self
                choice.identifier = .init(key)
                choice.tag = minutes
                choice.state = Int(now / 60) == minutes ? .on : .off
            }
            item.submenu = lengths
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Logbook", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return menu
    }
    private func addSync(to menu: NSMenu) {
        let waiting = (try? core.store.waiting()) ?? 0, rest = waiting == 0 ? "" : ", \(waiting) waiting"
        let text: String? = switch poco.state {
        case .off: nil
        case .connecting: "Waiting for the browser"
        case .syncing: "Syncing with poco"
        case .synced(let date): "Saved in poco at \(date.formatted(date: .omitted, time: .shortened))\(rest)"
        case .offline: "poco is not reachable\(rest)"
        case .failed(let message): message
        }
        if let text { menu.addItem(withTitle: text, action: nil, keyEquivalent: "") }
        if let (id, part) = poco.leaving.first, let file = try? core.store.files().values.joined().first(where: { $0.id == id }) {
            menu.addItem(withTitle: "Uploading \(file.name), \(Int(part * 100)) %", action: nil, keyEquivalent: "")
        }
        if poco.connected { menu.addItem(withTitle: "Sync Now", action: #selector(syncNow), keyEquivalent: "").target = self }
        menu.addItem(withTitle: poco.connected ? "Disconnect from poco" : "Connect to poco…", action: #selector(toggleConnected), keyEquivalent: "").target = self
    }
    /// Where blocks are saved. Only offered once Logbook may see the calendars.
    private func addPlaces(to menu: NSMenu) {
        guard diary.allowed == true else { return }
        let places = diary.places, all = NSMenu()
        for (at, name) in (["New Calendar"] + places.map(\.name) + ["Nowhere"]).enumerated() {
            let item = all.addItem(withTitle: name, action: #selector(setPlace), keyEquivalent: "")
            item.target = self
            item.tag = at
            item.state = at > 0 && diary.place == (at <= places.count ? places[at - 1].id : "") ? .on : .off
        }
        menu.addItem(withTitle: "Save Blocks in", action: nil, keyEquivalent: "").submenu = all
        menu.addItem(withTitle: "Show Calendars", action: nil, keyEquivalent: "").submenu = calendarMenu()
    }
    /// How many days show, and below which calendars.
    func daysMenu(at time: Int64? = nil) -> NSMenu {
        let menu = calendarMenu() ?? NSMenu()
        defer {
            if let time {
                let new = NSMenuItem(title: "New at \(When.clock(time))", action: #selector(newHere), keyEquivalent: "")
                new.target = self
                new.representedObject = time
                menu.insertItem(new, at: 0)
                menu.insertItem(.separator(), at: 1)
            }
        }
        if !menu.items.isEmpty { menu.insertItem(.separator(), at: 0) }
        for (at, name) in ["One Day", "Two Days", "Three Days"].enumerated() {
            let item = NSMenuItem(title: name, action: #selector(setDays), keyEquivalent: "")
            item.target = self
            item.tag = at + 1
            item.state = days.days == at + 1 ? .on : .off
            menu.insertItem(item, at: at)
        }
        return menu
    }
    @objc func newHere(_ sender: NSMenuItem) { if let time = sender.representedObject as? Int64 { sow(time..<time + When.hour) } }
    @objc func setDays(_ sender: NSMenuItem) { show(days: sender.tag) }
    /// Which calendars the days show, under the names of their accounts.
    func calendarMenu() -> NSMenu? {
        let calendars = diary.calendars, menu = NSMenu(), several = Set(calendars.map(\.account)).count > 1
        var account: String?
        for calendar in calendars {
            if several && calendar.account != account {
                if account != nil { menu.addItem(.separator()) }
                menu.addItem(withTitle: calendar.account, action: nil, keyEquivalent: "")
                account = calendar.account
            }
            let item = menu.addItem(withTitle: calendar.name, action: #selector(toggleCalendar), keyEquivalent: "")
            item.target = self
            item.representedObject = calendar.id
            item.state = diary.shows(calendar.id) ? .on : .off
        }
        return calendars.isEmpty ? nil : menu
    }
    @objc func toggleCalendar(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        diary.show(id, !diary.shows(id))
        render(animated: false)
    }
    @objc private func setPlace(_ sender: NSMenuItem) { do { try diary.choose(sender.tag); compare() } catch { core.error = error.localizedDescription; render() } }
    @objc private func setLength(_ sender: NSMenuItem) { defaults.set(Double(sender.tag), forKey: sender.identifier!.rawValue); readLengths() }
    /// The icons that a project can have.
    private func iconMenu(_ page: Switch.Page) -> NSMenu? {
        guard case .group(let id?) = page else { return nil }
        let menu = NSMenu()
        for icon in [("First Letter", "")] + Pen.icons {
            let item = menu.addItem(withTitle: icon.0, action: #selector(setIcon), keyEquivalent: "")
            item.target = self
            item.tag = Int(id)
            item.state = (core.icons[id] ?? "First Letter") == icon.0 ? .on : .off
            if icon.1.isEmpty { continue }
            item.image = Pen.image(icon.1)
        }
        return menu
    }
    @objc func setIcon(_ sender: NSMenuItem) {
        try? core.store.draw(Int64(sender.tag), sender.title == "First Letter" ? nil : sender.title)
        reload()
    }
    @objc private func toggleSounds() { defaults.set(!defaults.bool(forKey: "silent"), forKey: "silent") }
    @objc private func syncNow() { poco.sync() }
    @objc private func toggleConnected() { if poco.connected { poco.disconnect() } else { poco.connect() } }
    @objc private func toggleDetached() { detached.toggle(); changeMode() }
    // Keeping it on top only makes sense for a free window, so it detaches too.
    @objc private func toggleSticky() { sticky.toggle(); if sticky { detached = true }; applyMode(); show() }

    private func changeMode() {
        leavesDock = !detached
        applyMode()
        show()
        guard leavesDock else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            leavesDock = false
            if !detached && window.isVisible && !window.isKeyWindow { show() }
        }
    }
    private var level: NSWindow.Level { detached && sticky ? .floating : detached ? .normal : .popUpMenu }
    private func applyMode() {
        placing = true
        defer { placing = false }
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(button)?.isHidden = !detached }
        window.level = level
        window.collectionBehavior = detached && !sticky ? [.managed] : [.canJoinAllSpaces, .fullScreenAuxiliary]
        NSApp.setActivationPolicy(detached ? .regular : .accessory)
        if !detached { placeUnderIcon() } else if let saved = defaults.string(forKey: "detachedFrame") { var frame = NSRectFromString(saved); if planned { frame.size.width += daysWidth }; place(frame) }
    }
    private func placeUnderIcon(smoothly: Bool = false, turns: Bool = false) {
        var size = defaults.string(forKey: "attachedSize").map(NSSizeFromString) ?? NSSize(width: 440, height: 640)
        size.width = max(380, size.width) + (planned ? daysWidth : 0)
        if let frame = dock(size) { place(frame, smoothly: smoothly, turns: turns) }
    }
    /// The place under the menu bar icon for a window of this size.
    private func dock(_ size: NSSize) -> NSRect? {
        guard let icon = status?.button?.window?.frame, let area = (status?.button?.window?.screen ?? NSScreen.main)?.visibleFrame else { return nil }
        let top = icon.minY - 6, width = min(size.width, area.width - 16), height = min(size.height, top - area.minY - 8)
        let x = min(max(icon.midX - width / 2, area.minX + 8), area.maxX - width - 8)
        return NSRect(x: x, y: top - height, width: width, height: height)
    }

    /// Whether a drag from here moves the window: blank space and headings, but nothing that answers to a drag itself.
    func grabs(_ point: NSPoint) -> Bool {
        if window.styleMask.contains(.fullScreen) || window.attachedSheet != nil { return false }
        // The edges change the size.
        guard NSRect(origin: .zero, size: window.frame.size).insetBy(dx: 5, dy: 5).contains(point) else { return false }
        if root.superview?.hitTest(point) is NSButton { return false }
        guard let hit = root.hitTest(root.superview?.convert(point, from: nil) ?? point) else { return true }
        if hit.isDescendant(of: list) {
            if hit is NSButton || hit === pencil { return false }
            let row = list.row(at: list.convert(point, from: nil))
            return !core.rows.indices.contains(row) || [.title, .day].contains(core.rows[row].kind)
        }
        if hit === margin { return margin.index(at: point) == nil }
        if hit === days { return days.convert(point, from: nil).y <= 76 }
        return hit === label || !(hit is NSControl || hit is NSText || hit === choices)
    }
    /// Moves the window to where the pointer takes it, while the menu bar icon pulls on it. Called on every beat of a drag.
    func dragWindow(to free: NSRect, pointer: NSPoint) {
        var free = free
        // Like every window it stays below the menu bar.
        if let area = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame { free.origin.y = min(free.minY, area.maxY - free.height) }
        var pull = magnet ?? Magnet(held: !detached)
        if magnet == nil {
            moved = CACurrentMediaTime()
            // Above other windows, but the bridge stays below the menu bar.
            window.level = .floating
        }
        let before = pull.held
        var point = NSPoint(x: free.midX, y: free.maxY)
        if let dock = dock(free.size) { point = pull.drag(point, dock: NSPoint(x: dock.midX, y: dock.maxY), time: beat(), still: calm) } else { pull.held = false }
        magnet = pull
        hang(point)
        if pull.held != before {
            status?.button?.highlight(pull.held)
            NSHapticFeedbackManager.defaultPerformer.perform(pull.held ? .alignment : .levelChange, performanceTime: .now)
        }
    }
    func letGoOfWindow() {
        // The way home takes about a quarter of a second. Keys typed meanwhile are kept.
        let end = Date(timeIntervalSinceNow: 0.6)
        while Date() < end, let dock = dock(window.frame.size), let point = magnet?.settle(NSPoint(x: window.frame.midX, y: window.frame.maxY), dock: NSPoint(x: dock.midX, y: dock.maxY), time: beat(), still: calm) {
            hang(point)
            RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 1 / 120))
        }
        let docks = magnet?.held ?? !detached, changes = docks == detached
        magnet = nil
        bridge?.hide()
        status?.button?.highlight(false)
        detached = !docks
        window.level = level
        // The window keeps its size, whichever way it goes.
        remember()
        if changes { changeMode() } else if docks { placeUnderIcon() }
    }
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The time since the last beat.
    private func beat() -> CGFloat { defer { moved = CACurrentMediaTime() }; return CGFloat(CACurrentMediaTime() - moved) }
    /// Puts the middle of the top edge at a point and draws the bridge to it.
    private func hang(_ point: NSPoint) {
        placing = true
        window.setFrameOrigin(NSPoint(x: point.x - window.frame.width / 2, y: point.y - window.frame.height))
        placing = false
        if let icon = status?.button?.window, let area = (icon.screen ?? NSScreen.main)?.visibleFrame { bridge?.show(NSPoint(x: icon.frame.midX, y: max(icon.frame.minY, area.maxY)), window, magnet?.bond ?? 0) }
    }
    private func remember() {
        if placing || status == nil { return }
        // The calendar comes on top of the remembered width.
        var frame = window.frame
        if planned { frame.size.width = max(380, frame.width - daysWidth) }
        if detached { defaults.set(NSStringFromRect(frame), forKey: "detachedFrame") }
        else { defaults.set(NSStringFromSize(frame.size), forKey: "attachedSize") }
    }
    func windowDidMove(_ note: Notification) { remember() }
    func windowDidResize(_ note: Notification) {
        remember()
        // On a slide the rows and the days stay as they are.
        if slide == nil { resized() } else { root.layoutSubtreeIfNeeded() }
    }
    func windowWillStartLiveResize(_ note: Notification) { arrive() }
    private func resized() {
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        width = list.bounds.width
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0
            list.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<list.numberOfRows))
        }
        slides.settle(list, core.rows.map(\.name))
        fillDays()
        draw(animated: false)
    }
    func windowDidResignKey(_ note: Notification) {
        days.leave()
        // A click on the icon itself is handled by statusClicked, which would reopen it.
        if choosing || previewing || leavesDock || window.attachedSheet != nil { return }
        if status != nil && !detached && NSApp.currentEvent?.window != status?.button?.window { window.orderOut(nil) }
    }
    func applicationDidResignActive(_ note: Notification) {
        guard previewing else { return }
        QLPreviewPanel.shared().orderOut(nil)
        if !detached { window.orderOut(nil) }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { window.orderOut(nil); return false }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }

    private func buildMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags, AnyObject?)]) {
            let menu = NSMenu(title: title)
            for (title, action, key, modifiers, target) in items {
                let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
                item.keyEquivalentModifierMask = modifiers
                item.target = target
            }
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        add("Logbook", [("Quit Logbook", #selector(NSApplication.terminate(_:)), "q", .command, nil)])
        add("Edit", [("Undo", #selector(undo(_:)), "z", .command, self), ("Redo", #selector(redo(_:)), "z", [.command, .shift], self),
                     ("Cut", #selector(NSText.cut(_:)), "x", .command, nil), ("Copy", #selector(NSText.copy(_:)), "c", .command, nil),
                     ("Paste", #selector(NSText.paste(_:)), "v", .command, nil), ("Select All", #selector(NSText.selectAll(_:)), "a", .command, nil)])
        add("Window", [("Detach or Attach", #selector(toggleDetached), "d", [.command, .shift], self), ("Keep on Top", #selector(toggleSticky), "t", [.command, .shift], self),
                       ("Minimize", #selector(NSWindow.miniaturize(_:)), "m", .command, nil), ("Close", #selector(NSWindow.performClose(_:)), "w", .command, nil)])
        NSApp.mainMenu = main
    }
}
