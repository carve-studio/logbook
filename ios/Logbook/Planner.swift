import Foundation
import Observation

/// The calendar and the focus of the iPhone. Blocks reach the calendar app through the Mac, which writes them there,
/// so only appointments are changed from here.
@Observable final class Planner {
    /// How the days and the tasks share the page. The seam between them is pulled from one to the next.
    enum Page: String { case list, split, days, focus }
    enum Mode: Equatable {
        case looking, picked(Spot)
        /// The bar asks for a name, or for a time.
        case new(Range<Int64>), naming(Spot), timing(Spot), placing(Int64)
    }
    /// An appointment or a block with its title.
    struct Slip: Equatable, Identifiable {
        let spot: Spot, title: String
        var time: Range<Int64> { spot.time }
        var id: String { spot.block.map { "block \($0.id)" } ?? "event \(spot.event!.id) \(time.lowerBound)" }
    }
    /// What a finger holds. Without a slip it marks time for a new entry.
    struct Hold: Equatable {
        enum Part { case whole, start, stop }
        let slip: Slip?, part: Part, from: Int64
        var time: Range<Int64>
    }

    private(set) var page = Page.list { didSet { if page != oldValue, page != .focus { defaults.set(page.rawValue, forKey: "page") } } }
    /// The task that a finger carries over the days.
    private(set) var carried: Int64?
    /// The finger has reached the days with it, so they make room.
    private(set) var reached = false
    /// Where the seam was before the focus.
    @ObservationIgnored private var before = Page.list
    private(set) var mode = Mode.looking
    private(set) var hold: Hold?
    private(set) var slips: [Slip] = []
    private(set) var allowed: Bool?
    /// What just happened, where the list does not show it.
    private(set) var said: String?
    /// The text in the bar of the calendar.
    var text = ""
    /// The first day in sight, counted from the day the calendar was opened on.
    var day: Int? = 0 { didSet { if day != oldValue { turned() } } }
    private(set) var origin: Int64 = 0
    private(set) var count: Int
    private(set) var focus: Focus? { didSet { if focus != oldValue { keepFocus() } } }
    private(set) var lengths: Focus.Lengths

    @ObservationIgnored private unowned let journal: Journal
    @ObservationIgnored private let diary: Diary
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var filled: Range<Int64> = 0..<0
    /// Announces the end of a round while the app is closed. An empty list takes everything back.
    @ObservationIgnored var remind: ([Focus.Alarm]) -> Void = { _ in }
    /// Shows the time that is left on the lock screen. Nil takes it away.
    @ObservationIgnored var display: (Countdown?) -> Void = { _ in }
    private var store: Store { journal.store }
    static let reach = 366

    init(_ journal: Journal, _ outside: Outside, _ defaults: UserDefaults) {
        self.journal = journal
        self.defaults = defaults
        diary = Diary(journal.store, outside, defaults)
        origin = When.midnight(journal.store.now)
        page = defaults.string(forKey: "page").flatMap(Page.init) ?? .list
        count = min(3, max(1, defaults.integer(forKey: "days")))
        lengths = .read(defaults)
        // iOS ends apps in the background, and a round goes on without them.
        focus = defaults.data(forKey: "running").flatMap { try? JSONDecoder().decode(Focus.self, from: $0) }
        diary.changed = { [weak self] in self?.fill(); self?.check() }
    }

    // MARK: Days

    func midnight(_ day: Int) -> Int64 { When.midnight(origin, plus: day) }
    private func index(_ time: Int64) -> Int { When.calendar.dateComponents([.day], from: When.date(origin), to: When.date(When.midnight(time))).day ?? 0 }
    var today: Int { index(store.now) }
    /// The first day of the week in sight.
    var week: Int {
        let day = day ?? 0, at = When.calendar.component(.weekday, from: When.date(midnight(day)))
        return day - (at - When.calendar.firstWeekday + 7) % 7
    }
    var picked: Spot? { switch mode { case .picked(let spot), .naming(let spot), .timing(let spot): spot; default: nil } }
    var now: Int64 { store.now }
    var clock: Date { store.clock() }
    var writes: Bool { switch mode { case .new, .naming, .timing: true; default: false } }
    /// The time that is about to be taken.
    var proposal: Range<Int64>? {
        if let hold { return hold.slip == nil ? hold.time : nil }
        switch mode {
        case .new(let time): return time
        case .timing, .placing: return written.map { $0.start..<$0.stop }
        default: return nil
        }
    }
    private var written: (start: Int64, stop: Int64)? { When.parse(text, now: store.now, old: picked.map { Block(id: 0, item: 0, start: $0.time.lowerBound, stop: $0.time.upperBound) }) }
    func label(_ time: Range<Int64>) -> String { When.text(Block(id: 0, item: 0, start: time.lowerBound, stop: time.upperBound), now: store.now) }

    /// The entries of a day and how they share its width.
    func slips(on day: Int64) -> [(slip: Slip, lane: Int, of: Int)] {
        let next = When.midnight(day, plus: 1)
        let here = slips.filter { $0.time.overlaps(day..<next) && $0 != hold?.slip }.sorted { ($0.time.lowerBound, $1.time.upperBound) < ($1.time.lowerBound, $0.time.upperBound) }
        return zip(here, share(here.map(\.time))).map { ($0, $1.lane, $1.of) }
    }
    /// The entry at a time, and at a part of the width of the day. A short one is easier to hit than it looks.
    func slip(at time: Int64, _ part: Double) -> Slip? {
        let here = slips(on: When.midnight(time)).filter { $0.lane == min($0.of - 1, max(0, Int(part * Double($0.of)))) }
        return (here.first { $0.slip.time.contains(time) } ?? here.first { $0.slip.time.lowerBound - 600 <= time && time < $0.slip.time.upperBound + 600 })?.slip
    }

    /// A week on both sides is at hand, so a swipe does not wait for the calendar.
    private func fill() {
        guard isOpen else { return }
        let from = midnight((day ?? 0) - 7), to = midnight((day ?? 0) + count + 8)
        filled = from..<to
        allowed = diary.allowed
        let mine = journal.blocks.values.joined().filter { $0.start < to && $0.stop > from }.map { Slip(spot: .block($0), title: (try? store.item($0.item).text) ?? "") }
        // Some accounts drop the tag of what the Mac wrote. The block already stands for it.
        let theirs = diary.events(from, to).filter { event in event.stop > event.start && !mine.contains { $0.title == event.title && $0.time == event.start..<event.stop } }
        slips = mine + theirs.map { Slip(spot: .event($0), title: $0.title) }
    }
    private func turned() {
        let first = day ?? 0
        if midnight(first - 1) < filled.lowerBound || midnight(first + count + 1) > filled.upperBound { fill() }
        // What is out of sight is not picked any more.
        if case .picked(let spot) = mode, !spot.time.overlaps(midnight(first)..<midnight(first + count)) { leave() }
    }
    /// Undo, the calendar app or another device can have taken away what is selected.
    private func check() {
        guard let old = picked else {
            if case .placing(let id) = mode, !journal.isOpen(id) { mode = .looking }
            return
        }
        let new: Spot? = switch old {
        case .block(let block): journal.blocks[block.item]?.first { $0.id == block.id }.map(Spot.block)
        case .event(let event): slips.first { $0.spot.event?.id == event.id && $0.time.lowerBound == event.start }?.spot
        }
        guard let new else { return mode = .looking }
        switch mode {
        case .picked: mode = .picked(new)
        case .naming: mode = .naming(new)
        case .timing: mode = .timing(new)
        default: break
        }
    }
    /// Follows every change of the list.
    func follow() {
        if let item = focus?.item, !journal.items.contains(where: { $0.id == item && $0.done == nil }) { focus = nil }
        pulse()
        if focus == nil, page == .focus { page = before }
        if let carried, !journal.isOpen(carried) { drop(false) }
        fill()
        check()
    }

    /// Whether the hours are in sight.
    var isOpen: Bool { page == .split || page == .days || reached }
    /// Pulls the seam to one of its places.
    func open(_ new: Page) {
        page = new
        if !isOpen { return leave() }
        if diary.allowed == nil { diary.ask { [weak self] in self?.fill() } }
        fill()
    }
    func showDays() { journal.lay(nil); leave(); if !isOpen { open(.split) } }
    func showList() { open(page == .focus ? before : .list) }
    /// The next morning begins on its own day.
    func wake() {
        let now = When.midnight(store.now)
        if origin != now { origin = now; day = 0; filled = 0..<0 }
        fill()
    }
    func showFocus() { if focus != nil, page != .focus { journal.lay(nil); before = page; page = .focus } }
    func goToday() { day = today }
    func show(days new: Int) { count = new; defaults.set(new, forKey: "days"); fill() }
    var calendars: [(id: String, name: String, account: String)] { diary.calendars }
    func shows(_ calendar: String) -> Bool { diary.shows(calendar) }
    func show(_ calendar: String, _ on: Bool) { diary.show(calendar, on); fill(); check() }
    private func reveal(_ time: Int64) { let at = index(time); if !((day ?? 0)..<(day ?? 0) + count).contains(at) { day = at } }

    /// Back to looking. What was written is dropped.
    func leave() { mode = .looking; text = ""; hold = nil; said = nil }
    /// One step back: from writing to the entry, from the entry to nothing.
    func back() { if writes, let picked { text = ""; mode = .picked(picked) } else { leave() } }
    func pick(_ spot: Spot) { text = ""; said = nil; mode = .picked(spot); reveal(spot.time.lowerBound) }
    /// A touch on the days.
    func touch(_ time: Int64, _ part: Double) {
        if case .placing(let id) = mode { let start = time / When.quarter * When.quarter; return book(id, start..<start + When.hour) }
        if let slip = slip(at: time, part), slip.spot != picked { pick(slip.spot) } else { leave() }
    }

    // MARK: Changing

    private func act(_ body: () throws -> Void) { said = nil; journal.act(body) }
    /// Gives a task its time. One that has a time shows it instead.
    func plan(_ id: Int64) {
        if let block = journal.blocks[id]?.first(where: { $0.stop > store.now }) { show(block) } else { showDays(); mode = .placing(id) }
    }
    func show(_ block: Block) { showDays(); pick(.block(block)) }
    private func book(_ id: Int64, _ time: Range<Int64>) {
        act { land(.block(Block(id: try store.book(id, time.lowerBound, time.upperBound), item: id, start: time.lowerBound, stop: time.upperBound))) }
    }
    private func land(_ spot: Spot) { text = ""; mode = .picked(spot); reveal(spot.time.lowerBound) }
    func place(_ spot: Spot, _ time: Range<Int64>) { act { try move(spot, time) } }
    private func move(_ spot: Spot, _ time: Range<Int64>) throws {
        guard time != spot.time else { return land(spot) }
        switch spot {
        case .block(let block): land(.block(Block(id: try store.book(block.item, time.lowerBound, time.upperBound, block: block.id), item: block.item, start: time.lowerBound, stop: time.upperBound)))
        case .event(let old):
            var event = old
            (event.start, event.stop) = (time.lowerBound, time.upperBound)
            land(.event(try diary.change(old, to: event)))
        }
    }
    /// Moves both ends of what is picked by some seconds.
    func nudge(_ from: Int64, _ to: Int64) {
        guard let spot = picked, spot.time.lowerBound + from < spot.time.upperBound + to else { return }
        place(spot, spot.time.lowerBound + from..<spot.time.upperBound + to)
    }
    func nudge(days: Int) {
        guard let spot = picked else { return }
        let start = When.shift(spot.time.lowerBound, days: days)
        place(spot, start..<start + spot.time.upperBound - spot.time.lowerBound)
    }
    /// A new entry after what is picked, at the next quarter of an hour, or in the morning of another day.
    func new() {
        let now = store.now, here = midnight(day ?? 0)
        let start = picked?.time.upperBound ?? ((day ?? 0)..<(day ?? 0) + count ~= today ? (now + When.quarter - 1) / When.quarter * When.quarter : here + 9 * When.hour)
        leave()
        mode = .new(start..<start + When.hour)
        reveal(start)
    }
    func rename() { if let spot = picked { said = nil; text = slips.first { $0.spot == spot }?.title ?? ""; mode = .naming(spot) } }
    func retime() { if let spot = picked { said = nil; text = label(spot.time).lowercased(); mode = .timing(spot) } }
    /// Return in the bar.
    func submit() {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .new(let time):
            if line.isEmpty { return leave() }
            act {
                let id = try store.add(line, to: group, at: time)
                if let block = try store.blocks()[id]?.first { land(.block(block)) }
            }
        case .naming(let spot):
            act {
                switch spot {
                case .block(let block): try store.edit(block.item, line); land(spot)
                case .event(let old):
                    if line.isEmpty { throw Failure("The text is empty.") }
                    var event = old
                    event.title = line
                    land(event == old ? spot : .event(try diary.change(old, to: event)))
                }
            }
        case .timing(let spot):
            if line.isEmpty, spot.block != nil { return remove(spot) }
            act { try move(spot, time()) }
        case .placing(let id):
            if line.isEmpty { return }
            do { book(id, try time()) } catch { journal.error = error.localizedDescription }
        case .looking, .picked: break
        }
    }
    private func time() throws -> Range<Int64> {
        guard let time = written else { throw Failure(Journal.timeHelp) }
        return time.start..<time.stop
    }
    /// New tasks go to the open project.
    private var group: Int64? { if case .group(let id) = journal.page { id } else { nil } }
    /// Deletes an appointment, or takes the time of a task away. The task stays.
    func remove(_ spot: Spot) {
        act {
            switch spot {
            case .block(let block): try store.unbook(block.id)
            case .event(let event): _ = try diary.delete(event)
            }
            leave()
        }
    }
    func duplicate(_ spot: Spot) {
        act {
            let start = spot.time.upperBound, stop = start + start - spot.time.lowerBound
            switch spot {
            case .block(let block): land(.block(Block(id: try store.book(block.item, start, stop), item: block.item, start: start, stop: stop)))
            case .event(let event): land(.event(try diary.copy(event, to: start)))
            }
        }
    }
    /// Makes a task of an appointment, which stays in the calendar.
    func adopt(_ event: Event) {
        let group = group
        act { try store.add(event.title.isEmpty ? "No title" : event.title, to: group); leave(); said = "Added to \(journal.name(of: group))" }
    }
    func open(_ spot: Spot) { if !diary.open(spot.event, spot.block) { journal.error = "This is not in the calendar app" } }

    // MARK: Holding

    /// A finger rests on an entry to move it, on an end of the picked one to change its length, or on free time to mark it.
    func press(_ time: Int64, _ part: Double) {
        if writes { return }
        guard let slip = slip(at: time, part) else {
            if case .placing = mode { return }
            leave()
            let start = time / When.quarter * When.quarter
            return hold = Hold(slip: nil, part: .whole, from: time, time: start..<start + When.hour)
        }
        if let event = slip.spot.event, !event.free { pick(slip.spot); return said = event.fixed ? "This calendar takes no changes" : "Others are invited, so it cannot be moved here" }
        let end = min(900, (slip.time.upperBound - slip.time.lowerBound) / 4)
        let edge: Hold.Part = picked != slip.spot ? .whole : time < slip.time.lowerBound + end ? .start : time >= slip.time.upperBound - end ? .stop : .whole
        pick(slip.spot)
        hold = Hold(slip: slip, part: edge, from: time, time: slip.time)
    }
    func pull(to time: Int64) {
        guard var now = hold else { return }
        if let old = now.slip?.time {
            // An end follows the way of the finger, which need not have begun exactly on it.
            let way = time - now.from
            switch now.part {
            case .whole: let start = When.snap(old.lowerBound + way); now.time = start..<start + old.upperBound - old.lowerBound
            case .start: now.time = min(When.snap(old.lowerBound + way), old.upperBound - When.quarter)..<old.upperBound
            case .stop: now.time = old.lowerBound..<max(When.snap(old.upperBound + way), old.lowerBound + When.quarter)
            }
            // A finger that hardly moves leaves a time off the quarter alone.
            if abs(way) < When.quarter / 2 { now.time = old }
        } else if abs(time - now.from) >= When.quarter / 2 {
            let start = When.snap(min(now.from, time))
            now.time = start..<max(When.snap(max(now.from, time)), start + When.quarter)
        }
        if now != hold { hold = now }
    }
    func letGo(_ keep: Bool = true) {
        guard let now = hold else { return }
        hold = nil
        guard keep else { return }
        if let slip = now.slip { place(slip.spot, now.time) } else { mode = .new(now.time) }
    }

    // MARK: Carrying a task onto the days

    func carry(_ id: Int64) { if journal.isOpen(id), journal.item(id)?.done == nil { leave(); carried = id } }
    /// Over a time it takes an hour from the next quarter on, or as long as it already has.
    func carry(over time: Int64) {
        guard let id = carried, let item = journal.item(id) else { return }
        let old = journal.blocks[id]?.first { $0.stop > store.now }, start = When.snap(time)
        let spot = Spot.block(old ?? Block(id: 0, item: id, start: start, stop: start + When.hour))
        reach()
        let new = Hold(slip: Slip(spot: spot, title: item.text), part: .whole, from: time, time: start..<start + (old?.length ?? When.hour))
        if new.time != hold?.time { hold = new }
    }
    func reach() { if carried != nil, !reached { reached = true; fill() } }
    /// Away from the days the task is still in the hand.
    func carryAway() { if carried != nil { hold = nil } }
    func drop(_ keep: Bool = true) {
        guard let id = carried else { return }
        let old = hold
        (carried, hold, reached) = (nil, nil, false)
        guard keep, let old, let spot = old.slip?.spot else { return }
        if page == .list { open(.split) }
        if spot.block?.id == 0 { book(id, old.time) } else { place(spot, old.time) }
    }
    /// What agents did on a day.
    func work(on day: Int64) -> [Work] { (try? store.work(day, When.midnight(day, plus: 1))) ?? [] }

    // MARK: Focus

    /// Starts a round, or shows the one that runs.
    func begin(_ id: Int64) {
        if focus?.item != id {
            act {
                if let focus { try store.halt(focus); self.focus = nil }
                var new = Focus(id, lengths, at: store.clock())
                try store.hold(&new)
                focus = new
            }
        }
        journal.lay(nil)
        showFocus()
    }
    func pause() {
        guard var now = focus else { return }
        act { now.pause(lengths, at: store.clock()); try store.hold(&now); focus = now }
    }
    /// Ends the focus and leaves the task open.
    func halt() { if let old = focus { act { focus = nil; try store.halt(old) } } }
    /// Ends the task, the round and the block.
    func finish() { if let id = focus?.item { journal.toggle(id) } }
    /// Whether a task has a time that is not over.
    func isTimed(_ item: Item) -> Bool { journal.blocks[item.id]?.contains { item.done != nil || $0.stop > store.now } ?? false }
    func pulse() {
        guard var now = focus else { return }
        if now.pulse(lengths, at: store.clock()) != nil { focus = now }
    }
    func set(_ key: String, _ minutes: Int) { defaults.set(minutes, forKey: key); lengths = .read(defaults); announce() }
    private func keepFocus() {
        defaults.set(focus.flatMap { try? JSONEncoder().encode($0) }, forKey: "running")
        announce()
    }
    private func announce() { remind(focus?.alarms(lengths) ?? []); display(countdown) }
    var countdown: Countdown? {
        guard let focus else { return nil }
        var count = Countdown(title: (try? store.item(focus.item).text) ?? "")
        if focus.phase == .ready { return count }
        func rest(_ long: Bool, _ from: Date) -> Countdown.Stretch { .init(name: long ? "Long break" : "Break", from: from, to: from + (long ? lengths.long : lengths.rest)) }
        count.paused = focus.paused
        if focus.phase == .round {
            count.now = .init(name: "Round \(focus.done + 1) of \(Focus.rounds)", from: focus.ends - focus.length, to: focus.ends)
            count.next = rest(focus.done + 1 == Focus.rounds, focus.ends)
        } else { count.now = .init(name: focus.phase == .long ? "Long break" : "Break", from: focus.ends - focus.length, to: focus.ends) }
        return count
    }
}
