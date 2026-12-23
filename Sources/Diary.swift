import Cocoa

// MARK: The days next to the list

/// A task, a block or an appointment on its way to another time.
struct Pull: Equatable {
    enum Part { case whole, start, stop }
    var item: Int64 = 0, block: Block?, event: Event?
    let part: Part
    /// From the start of the block to where it was taken.
    var grip: Int64 = 0
    /// Nil outside of the days.
    var time: Range<Int64>?
    var pointer = NSPoint.zero
    /// Whether it comes from the list and not from the days.
    var listed = false
    /// The time it had.
    var old: Range<Int64>? { block.map { $0.start..<$0.stop } ?? event.map { $0.start..<$0.stop } }
}

/// The whole title of an entry, next to it while the pointer rests there.
final class CardView: NSView {
    struct Content: Equatable { let title: String, time: String, box: NSRect }
    private(set) var content: Content?
    private var title = Pen.text(""), time = Pen.text("")
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Below the entry, or above it where the page ends. `page` is what the days may cover.
    func show(_ new: Content, in page: NSRect, of days: NSView) {
        content = new
        title = Pen.text(new.title.isEmpty ? "No title" : new.title, width: min(222, page.width - 28), pitch: 22)
        time = Pen.text(new.time, 13, Tone.soft)
        let wide = (title.lines.indices.map(title.width) + [time.width(0)]).max()! + 28, high = title.height + 40
        let box = new.box.intersection(page), below = box.maxY + 12, y = below + high <= page.maxY ? below : box.minY - 12 - high
        frame = days.convert(NSRect(x: max(page.minX, min(box.minX, page.maxX - wide)), y: max(page.minY, y), width: wide, height: high), to: superview)
        needsDisplay = true
        guard isHidden else { return }
        isHidden = false
        guard let window, Motion.isOn(window) else { alphaValue = 1; return }
        alphaValue = 0
        Motion.run(Motion.quick) { animator().alphaValue = 1 }
    }
    func hide() { content = nil; isHidden = true }
    override func draw(_ dirty: NSRect) {
        let path = Pen.box(bounds.insetBy(dx: 0.5, dy: 0.5))
        Tone.paper.setFill(); path.fill()
        Pen.stroke(path, 1.5, Tone.ink)
        title.draw(14, 21)
        time.draw(14, 21 + title.height)
    }
}

final class DaysView: NSView {
    struct Mine: Equatable { var block: Block, title: String }
    struct Content: Equatable { var events: [Event] = [], mine: [Mine] = [], freed: [Range<Int64>] = [], proposal: Range<Int64>?, now: Int64 = 0, spot: Spot?, pull: Pull? }
    var content = Content() { didSet { if content != oldValue { needsDisplay = true }; if content.events != oldValue.events || content.mine != oldValue.mine || content.pull != oldValue.pull { leave() } } }
    /// Midnight of the first day, and the hour at the top.
    var first: Int64 = 0 { didSet { if first != oldValue { needsDisplay = true; leave() } } }
    private(set) var top: Double = 8 { didSet { if top != oldValue { needsDisplay = true; leave() } } }
    weak var app: App?
    static let left: CGFloat = 76, high: CGFloat = 96, hour: CGFloat = 44

    override var isFlipped: Bool { true }
    /// How many days stand side by side. They share the width.
    var days = 1 { didSet { if days != oldValue { needsDisplay = true; leave() } } }
    var column: CGFloat { max(40, (bounds.width - Self.left - 22) / CGFloat(days)) }
    var wide: CGFloat { column - 12 }
    /// How much of the first day has gone past the left edge, from 0 to 1. It rests at 0.
    private(set) var shift: CGFloat = 0 { didSet { if shift != oldValue { needsDisplay = true } } }
    /// The days in sight, with the one that comes in on the right.
    private var seen: Int { shift > 0 ? days + 1 : days }
    private func x(_ day: Int) -> CGFloat { Self.left + (CGFloat(day) - shift) * column }
    /// Where days may show on their way past.
    private var gate: ClosedRange<CGFloat> { 66...max(66, bounds.width - 22) }
    func midnight(_ day: Int) -> Int64 { When.midnight(first, plus: day) }
    private func y(_ time: Int64, _ day: Int64) -> CGFloat { Self.high + CGFloat(Double(time - day) / 3600 - top) * Self.hour }
    /// The boxes of a stretch of time, one for each day it touches.
    func boxes(_ time: Range<Int64>) -> [NSRect] {
        (0..<seen).compactMap { at in
            let day = midnight(at), next = midnight(at + 1)
            guard time.lowerBound < next && time.upperBound > day else { return nil }
            let from = y(max(time.lowerBound, day), day), to = y(min(time.upperBound, next), day)
            return NSRect(x: x(at), y: from, width: wide, height: max(6, to - from - 3))
        }
    }
    func time(_ point: NSPoint) -> Int64? {
        let day = Int(floor((point.x - Self.left + 6) / column + shift))
        guard (0..<seen).contains(day), point.x > Self.left - 6, point.y > 60 else { return nil }
        return midnight(day) + Int64(min(24, max(0, Double((point.y - Self.high) / Self.hour) + top)) * 3600)
    }
    /// Turns to the day and the hour of a time that is out of sight.
    func reveal(_ time: Range<Int64>) {
        if !(midnight(0)..<midnight(days)).contains(time.lowerBound) { rest(); first = When.midnight(time.lowerBound) }
        let hours = Double(time.lowerBound - When.midnight(time.lowerBound)) / 3600, end = hours + min(3, Double(time.upperBound - time.lowerBound) / 3600), most = Double((bounds.height - Self.high) / Self.hour)
        if hours < top { top = floor(hours) } else if end > top + most { top = min(24 - most, (end - most + 0.5).rounded(.up)) }
    }
    /// A window that opens starts with today and the working day.
    func rewind(_ now: Int64) { rest(); first = When.midnight(now); top = 8 }

    private typealias Lane = (box: NSRect, title: String, mine: Block?, event: Event?)
    private var all: [(time: Range<Int64>, title: String, mine: Block?, event: Event?)] {
        content.events.filter { $0.stop > $0.start && (content.pull?.time == nil || $0 != content.pull?.event) }.map { ($0.start..<$0.stop, $0.title, nil, $0) } + content.mine.filter { $0.block.id != content.pull?.block?.id }.map { ($0.block.start..<$0.block.stop, $0.title, $0.block, nil) }
    }
    /// Overlapping times share the width of their day.
    private func lanes() -> [Lane] {
        var found: [Lane] = []
        let all = all.sorted { ($0.time.lowerBound, $1.time.upperBound) < ($1.time.lowerBound, $0.time.upperBound) }
        for day in 0..<seen {
            let today = midnight(day)..<midnight(day + 1)
            let entries = all.filter { $0.time.overlaps(today) }
            for (entry, place) in zip(entries, share(entries.map(\.time))) {
                let wide = (self.wide + 4) / CGFloat(place.of)
                for box in boxes(entry.time.clamped(to: today)) { found.append((NSRect(x: box.minX + CGFloat(place.lane) * wide, y: box.minY, width: wide - 4, height: box.height), entry.title, entry.mine, entry.event)) }
            }
        }
        return found
    }
    /// The part of a block that is in sight.
    func box(_ block: Block) -> NSRect? {
        let gate = NSRect(x: gate.lowerBound, y: -10_000, width: gate.upperBound - gate.lowerBound, height: 20_000)
        return lanes().first { $0.mine == block && $0.box.intersects(gate) }?.box.intersection(gate)
    }

    override func draw(_ dirty: NSRect) {
        let today = When.midnight(content.now)
        NSGraphicsContext.saveGraphicsState()
        // The icon of the calendar stands at the right.
        NSRect(x: gate.lowerBound, y: 0, width: bounds.width - 64 - gate.lowerBound, height: 76).clip()
        for day in 0..<seen {
            let time = midnight(day)
            Pen.text(Self.name.string(from: When.date(time)), time == today ? Tone.ink : Tone.soft).draw(x(day), 52)
        }
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 0, y: 76, width: bounds.width, height: bounds.height - 76).clip()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let shows = (midnight(0)..<midnight(seen)).contains(content.now), nowY = y(content.now, today)
        for hour in stride(from: 0, through: 24, by: 3) {
            let y = Self.high + CGFloat(Double(hour) - top) * Self.hour
            if y < 84 || shows && abs(y - nowY) < 16 { continue }
            let name = Pen.text("\(hour)", Tone.soft)
            name.draw(62 - name.width(0), y)
        }
        if shows {
            let label = Pen.text(When.full(content.now), 14, bold: true)
            label.draw(62 - label.width(0), nowY)
        }
        NSRect(x: gate.lowerBound, y: 76, width: gate.upperBound - gate.lowerBound, height: bounds.height - 76).clip()
        for time in content.freed { for box in boxes(time) { Pen.stroke(Pen.box(box), 1.2, Tone.soft) } }
        var black: [NSBezierPath] = []
        func fill(_ box: NSRect, _ title: String, mine: Bool) {
            let path = Pen.box(box)
            (mine ? Tone.ink : Tone.taken).setFill(); path.fill()
            if mine { black.append(path) }
            let small = box.height < 26, pitch: CGFloat = small ? 18 : 17
            // A word that is wider than the box would break in the middle.
            let cut = title.split(separator: " ").contains { Pen.text(String($0), 13).width(0) > box.width - 14 }
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            if box.height > 12 { Pen.text(title, small ? 12.5 : 13, mine ? Tone.paper : Tone.soft, width: box.width - 14, pitch: pitch, most: cut ? 1 : max(1, Int((box.height - 4) / pitch))).draw(box.minX + 8, box.minY + (small ? box.height / 2 : 12)) }
            NSGraphicsContext.restoreGraphicsState()
        }
        let lanes = lanes()
        for lane in lanes where lane.mine == nil { fill(lane.box, lane.title, mine: false) }
        for lane in lanes where lane.mine != nil { fill(lane.box, lane.title, mine: true) }
        // A ring around what the keys act on.
        if content.pull == nil, let spot = content.spot, let lane = lanes.first(where: { spot == Self.spot($0) }) { Pen.stroke(Pen.box(lane.box.insetBy(dx: -3.5, dy: -3.5)), 2, Tone.ink) }
        if let time = content.proposal { for box in boxes(time) { Pen.stroke(Pen.box(box), 2, Tone.ink) } }
        if let pull = content.pull, let time = pull.time { for box in boxes(time) { fill(box, pull.event?.title ?? title(pull.item), mine: pull.event == nil) } }
        if let edge = pointed ?? (content.pull.flatMap { $0.part == .whole ? nil : $0.time.flatMap { boxes($0).first } }) {
            for y in [edge.minY - 5, edge.maxY + 5] { Pen.stroke(Pen.line(edge.midX - 12, y, 24), 2, Tone.ink) }
        }
        guard shows else { return }
        let start = x(Int((Double(today - first) / 86400).rounded())), from = max(gate.lowerBound, start - 10)
        guard start + wide > from else { return }
        let line = Pen.line(from, nowY, start + wide + 4 - from)
        Pen.stroke(line, 1.5, Tone.ink)
        for path in black {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            Pen.stroke(line, 1.5, Tone.paper)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    var titles: [Int64: String] = [:]
    private func title(_ item: Int64) -> String { titles[item] ?? "" }
    private static let name: DateFormatter = { let name = DateFormatter(); name.locale = Locale(identifier: "en_GB"); name.dateFormat = "EEE d"; return name }()

    // MARK: Pointer

    /// The entry under the pointer, whose ends can be pulled.
    private var pointed: NSRect? { didSet { if pointed != oldValue { needsDisplay = true } } }
    private func hit(_ point: NSPoint) -> (Spot, NSRect, Pull.Part)? {
        guard point.y > 76, gate.contains(point.x) else { return nil }
        let lanes = lanes().filter { $0.event?.free != false }
        guard let lane = lanes.last(where: { $0.box.contains(point) }) ?? lanes.last(where: { $0.box.insetBy(dx: 0, dy: -9).contains(point) }) else { return nil }
        let reach = min(7, lane.box.height / 4)
        return (Self.spot(lane), lane.box, point.y < lane.box.minY + reach ? .start : point.y > lane.box.maxY - reach ? .stop : .whole)
    }
    /// Whether a point is on the name of a day.
    private func dated(_ point: NSPoint) -> Bool {
        guard (36...68).contains(point.y), point.x >= gate.lowerBound, point.x < bounds.width - 64 else { return false }
        return (0..<seen).contains { (x($0) - 8...x($0) + Pen.text(Self.name.string(from: When.date(midnight($0)))).width(0) + 8).contains(point.x) }
    }
    private static func spot(_ lane: Lane) -> Spot { lane.mine.map(Spot.block) ?? .event(lane.event!) }
    private func lane(_ point: NSPoint) -> Lane? { point.y > 76 && gate.contains(point.x) ? lanes().last { $0.box.contains(point) } : nil }

    let card = CardView()
    private var aimed: CardView.Content?, waiting: DispatchWorkItem?
    /// The first card waits until the pointer rests. From one entry to the next it follows at once.
    private func aim(_ lane: Lane?) {
        let new = lane.flatMap { lane in
            (lane.mine ?? lane.event.map { Block(id: 0, item: 0, start: $0.start, stop: $0.stop) }).map { CardView.Content(title: lane.title, time: When.text($0, now: content.now), box: lane.box) }
        }
        if new == aimed { return }
        guard let new else { return leave() }
        aimed = new
        waiting?.cancel()
        let page = NSRect(x: 8, y: 76, width: bounds.width - 42, height: bounds.height - 84)
        let work = DispatchWorkItem { [weak self] in if let self { card.show(new, in: page, of: self) } }
        waiting = work
        if card.isHidden { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work) } else { work.perform() }
    }
    func leave() { waiting?.cancel(); aimed = nil; card.hide() }
    override func viewDidHide() { super.viewDidHide(); leave(); rest() }
    private func spot(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }
    private var taken: Pull?, pulled = false, from = NSPoint.zero
    /// Free time where a press began. A drag from there makes a new entry.
    private var bare: Int64?
    override func mouseDown(with event: NSEvent) {
        let point = spot(event)
        pulled = false
        taken = nil
        bare = nil
        from = event.locationInWindow
        leave()
        if dated(point) { return goToday() }
        if event.clickCount == 2, let lane = lane(point) { app?.open(lane.event, lane.mine); return }
        guard let time = time(NSPoint(x: point.x, y: max(61, point.y))) else { app?.click(nil, box: false, twice: false); return }
        if let (spot, _, part) = hit(point) { taken = Pull(item: spot.block?.item ?? 0, block: spot.block, event: spot.event, part: part, grip: time - spot.time.lowerBound, time: spot.time) }
        else if let event = lane(point)?.event { taken = Pull(event: event, part: .whole, grip: time - event.start) }
        else if event.clickCount == 2 { let start = time / When.quarter * When.quarter; app?.sow(start..<start + When.hour) }
        else { bare = time; app?.click(nil, box: false, twice: false) }
    }
    override func mouseDragged(with event: NSEvent) {
        if !pulled {
            guard taken != nil || bare != nil, hypot(event.locationInWindow.x - from.x, event.locationInWindow.y - from.y) > 4 else { return }
            pulled = true
            pointed = nil
            if let taken { app?.pull(taken) }
        }
        if taken != nil { return app?.pull(to: event.locationInWindow) ?? () }
        // The entry stays on the day where it began.
        guard let bare, let end = time(NSPoint(x: convert(from, from: nil).x, y: max(61, spot(event).y))) else { return }
        let start = When.snap(min(bare, end))
        app?.sowing = start..<max(When.snap(max(bare, end)), start + When.quarter)
    }
    override func mouseUp(with event: NSEvent) {
        if let taken { if pulled { app?.letGo() } else { app?.pick(taken.block.map(Spot.block) ?? .event(taken.event!)) } }
        else if pulled { app?.sow() }
        taken = nil
        bare = nil
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        let found = hit(spot(event))
        // The page of all keys can lie above the days.
        aim(window?.contentView?.hitTest(event.locationInWindow) === self ? lane(spot(event)) : nil)
        pointed = found?.1
        (found == nil ? dated(spot(event)) ? .pointingHand : lane(spot(event)) != nil ? .openHand : NSCursor.arrow : found!.2 == .whole ? .openHand : .resizeUpDown).set()
    }
    override func mouseExited(with event: NSEvent) { pointed = nil; leave(); NSCursor.arrow.set() }
    /// The place under the pointer decides what the menu is about.
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = spot(event)
        leave()
        if let lane = lane(point) { app?.pick(Self.spot(lane)); return app?.spotMenu() }
        return app?.daysMenu(at: point.y > 76 && gate.contains(point.x) ? time(point).map { $0 / When.quarter * When.quarter } : nil)
    }

    // MARK: Turning the days

    /// The way that is left to the day where a swipe comes to rest, and how fast it goes, in days.
    private var ahead = 0.0, speed = 0.0, beat = 0.0, glide: Timer?
    private var sideways: Bool?, heard = 0.0
    /// Moves the days by a part of a day.
    private func slip(_ way: Double) {
        let place = Double(shift) + way, whole = floor(place)
        shift = CGFloat(place - whole)
        if whole != 0 { first = When.midnight(first, plus: Int(whole)) }
        leave()
        app?.turned()
    }
    /// Stops at the nearest day.
    private func rest() {
        glide?.invalidate()
        glide = nil
        ahead = 0
        speed = 0
        if shift > 0.5 { first = When.midnight(first, plus: 1) }
        shift = 0
    }
    /// A spring without a swing. It takes over the speed of the fingers, so letting go is not felt.
    private func snap(to way: Double) {
        ahead = way
        guard let window, Motion.isOn(window) else { slip(way); rest(); app?.turned(); return }
        glide?.invalidate()
        beat = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.turn() }
        glide = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    /// Glides back to today. From far away only the last week is seen.
    func goToday() {
        let today = When.midnight(app?.core.store.now ?? content.now), way = When.calendar.dateComponents([.day], from: When.date(first), to: When.date(today)).day ?? 0
        if abs(way) > 7 { rest(); first = When.midnight(today, plus: way > 0 ? -7 : 7) }
        speed = 0
        snap(to: Double(max(-7, min(7, way))) - Double(shift))
    }
    private func turn() {
        let now = CACurrentMediaTime(), time = min(0.05, now - beat), stiff = 14.0
        beat = now
        let pace = speed - stiff * ahead, fade = exp(-stiff * time), left = (ahead - pace * time) * fade
        speed = (speed - stiff * pace * time) * fade
        slip(ahead - left)
        ahead = left
        if abs(ahead) * Double(column) < 0.3 && abs(speed) * Double(column) < 8 { slip(ahead); rest(); app?.turned() }
    }
    private func letGo() {
        // A flick goes on for as long as its speed carries it.
        let place = Double(shift)
        snap(to: (place + max(-7, min(7, speed * 0.2))).rounded() - place)
    }
    override func scrollWheel(with event: NSEvent) {
        let x = Double(event.scrollingDeltaX), y = Double(event.scrollingDeltaY)
        if event.phase.isEmpty && event.momentumPhase.isEmpty && abs(x) > abs(y) {
            // A wheel has no fingers that let go. Each notch is a day.
            if abs(ahead) < 0.5 { snap(to: ahead + (x < 0 ? 1 : -1)) }
            return
        }
        if !event.phase.isDisjoint(with: [.mayBegin, .began]) {
            // Fingers on the days hold them.
            glide?.invalidate()
            glide = nil
            ahead = 0
            speed = 0
            sideways = nil
            heard = event.timestamp
        }
        if event.momentumPhase.isEmpty && sideways == nil && (x != 0 || y != 0) { sideways = abs(x) > abs(y) }
        if sideways == true {
            if event.momentumPhase.isEmpty && x != 0 {
                let way = -x / Double(column), time = event.timestamp - heard
                if time > 0 { speed = time > 0.1 ? 0 : speed * 0.4 + way / time * 0.6 }
                heard = event.timestamp
                slip(way)
            }
        } else if y != 0 {
            top = min(max(0, 24.5 - Double((bounds.height - Self.high) / Self.hour)), max(0, top - y / Double(Self.hour)))
            app?.turned()
        }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
            if event.timestamp - heard > 0.1 || sideways != true { speed = 0 }
            if sideways == true || shift != 0 { letGo() }
        }
    }
}
