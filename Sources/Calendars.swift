import EventKit
#if os(macOS)
import Cocoa
#else
import UIKit
#endif

/// An appointment in one of the user's calendars. Those of one series share an ID and differ in their start.
struct Event: Equatable {
    var id: String, tag: String?, title: String, start: Int64, stop: Int64, allDay = false, calendar = ""
    /// The calendar takes no changes.
    var fixed = false
    /// Others are invited, and would hear of a change.
    var guests = false
    var free: Bool { !fixed && !guests }
}

/// What is selected in the calendar.
enum Spot: Equatable {
    case block(Block), event(Event)
    var time: Range<Int64> { switch self { case .block(let block): block.start..<block.stop; case .event(let event): event.start..<event.stop } }
    var block: Block? { if case .block(let block) = self { return block } else { return nil } }
    var event: Event? { if case .event(let event) = self { return event } else { return nil } }
}

/// The calendars outside of Logbook. The apps use those of the system, the tests a list in memory.
protocol Outside: AnyObject {
    /// Nil as long as the user was not asked.
    var allowed: Bool? { get }
    /// Calendars that take new events.
    var places: [(id: String, name: String)] { get }
    /// Every calendar whose appointments can be shown, read-only ones too.
    var calendars: [(id: String, name: String, account: String)] { get }
    var changed: () -> Void { get set }
    func ask(_ done: @escaping () -> Void)
    func events(_ from: Int64, _ to: Int64) -> [Event]
    func event(_ id: String) -> Event?
    /// Makes a calendar for Logbook and returns its ID.
    func found() throws -> String
    /// Writes an event and returns its ID. With an ID the event changes, otherwise it is new.
    func write(_ event: Event, in place: String) throws -> String
    func remove(_ id: String) throws
    /// Changes title and time of one appointment, never of its series. Returns it as it stands then.
    func change(_ event: Event, to new: Event) throws -> Event
    func copy(_ event: Event, to start: Int64) throws -> Event
    /// Deletes one appointment and returns what puts it back.
    func take(_ event: Event) throws -> () throws -> Event
    /// Shows the event in the calendar app. False if it is gone.
    func open(_ id: String, at start: Int64) -> Bool
}

/// Keeps the blocks of Logbook and the user's calendar the same. Appointments only change when the user changes them.
final class Diary {
    private let store: Store, outside: Outside, defaults: UserDefaults
    /// The calendar for blocks. Nil until the user chose, empty for none.
    private(set) var place: String? { get { defaults.string(forKey: "blocksIn") } set { defaults.set(newValue, forKey: "blocksIn") } }
    var changed: () -> Void { get { outside.changed } set { outside.changed = newValue } }
    init(_ store: Store, _ outside: Outside, _ defaults: UserDefaults) { self.store = store; self.outside = outside; self.defaults = defaults }

    var allowed: Bool? { outside.allowed }
    func ask(_ done: @escaping () -> Void) { outside.ask(done) }
    /// What the first block asks for. Nil once there is an answer.
    var offers: [String]? { place == nil && outside.allowed == true ? ["a new calendar"] + outside.places.map(\.name) + ["nowhere"] : nil }
    var places: [(id: String, name: String)] { outside.allowed == true ? outside.places : [] }
    func choose(_ at: Int) throws {
        let places = outside.places
        place = at == 0 ? try outside.found() : at <= places.count ? places[at - 1].id : ""
    }
    /// The calendars that the user turned off. A new calendar shows until then.
    private var hidden: [String] { get { defaults.stringArray(forKey: "hiddenCalendars") ?? [] } set { defaults.set(newValue, forKey: "hiddenCalendars") } }
    var calendars: [(id: String, name: String, account: String)] { outside.allowed == true ? outside.calendars : [] }
    func shows(_ calendar: String) -> Bool { !hidden.contains(calendar) }
    func show(_ calendar: String, _ on: Bool) { hidden = hidden.filter { $0 != calendar } + (on ? [] : [calendar]) }
    /// Everything that the shown calendars hold, without the blocks of Logbook.
    func events(_ from: Int64, _ to: Int64) -> [Event] {
        guard outside.allowed == true else { return [] }
        let mine = Set(((try? store.entries()) ?? []).map(\.remote)), hidden = Set(hidden)
        return outside.events(from, to).filter { !$0.allDay && !mine.contains($0.id) && $0.tag == nil && !hidden.contains($0.calendar) }
    }

    // MARK: Appointments

    /// An appointment that undo put back has a new ID. Older steps still know the one before.
    private var heirs: [String: String] = [:]
    private func name(_ event: Event) -> String { "\(event.id) \(event.start)" }
    private func current(_ event: Event) -> Event {
        var event = event
        while let id = heirs[name(event)] { event.id = id }
        return event
    }
    func change(_ event: Event, to new: Event) throws -> Event {
        try require(event)
        let (done, back) = try swap(event, new)
        store.record(back)
        return done
    }
    func copy(_ event: Event, to start: Int64) throws -> Event {
        if event.fixed { throw Failure("This calendar takes no changes.") }
        let new = try outside.copy(current(event), to: start)
        store.record(.act { [self] in try take(new) })
        return new
    }
    /// Whether undo can bring it back. A meeting with others would come back without them.
    func delete(_ event: Event) throws -> Bool {
        if event.fixed { throw Failure("This calendar takes no changes.") }
        let back = try take(event)
        if !event.guests { store.record(back) }
        return !event.guests
    }
    private func require(_ event: Event) throws {
        if event.fixed { throw Failure("This calendar takes no changes.") }
        if event.guests { throw Failure("Others are invited. O opens it in the calendar app.") }
    }
    private func swap(_ event: Event, _ new: Event) throws -> (Event, Store.Step) {
        let done = try outside.change(current(event), to: new)
        return (done, .act { [self] in try swap(done, event).1 })
    }
    private func take(_ event: Event) throws -> Store.Step {
        let old = current(event), back = try outside.take(old)
        return .act { [self] in
            let new = try back()
            if new.id != old.id { heirs[name(old)] = new.id }
            return .act { [self] in try take(new) }
        }
    }

    /// Shows an appointment, or the event of a block, in the calendar app. False if there is none.
    func open(_ event: Event?, _ block: Block?) -> Bool {
        if let event { return outside.open(event.id, at: event.start) }
        guard let entry = try? store.entries().first(where: { $0.block == block?.id }) else { return false }
        return outside.open(entry.remote, at: entry.start)
    }

    /// Brings both sides together. Returns the blocks that the calendar moved, or took away.
    func sync() throws -> [(old: Block, new: Block?)] {
        guard outside.allowed == true else { return [] }
        let now = store.now, blocks = Dictionary(uniqueKeysWithValues: try store.blocks().values.joined().map { ($0.id, $0) })
        let known = try store.entries(), here = outside.places.contains { $0.id == place }
        var moved: [(old: Block, new: Block?)] = []
        for entry in known {
            guard let block = blocks[entry.block] else {
                if outside.event(entry.remote) != nil { try outside.remove(entry.remote) }
                try store.forget(entry: entry.block)
                continue
            }
            let text = try store.item(block.item).text, same = block.start == entry.start && block.stop == entry.stop
            // ponytail: what ended a week ago is history and is not looked up again.
            if same && text == entry.text && entry.stop < now - 7 * 86400 { continue }
            // A calendar can give an event a new ID, the tag stays.
            let day: Int64 = 86400, event = outside.event(entry.remote) ?? outside.events(entry.start - 60 * day, entry.stop + 60 * day).first { $0.tag == entry.tag }
            guard let event else {
                // Without its calendar an event is out of reach, not deleted.
                if here { try store.forget(entry: entry.block); try store.unbook(block.id, quiet: true); moved.append((block, nil)) }
                continue
            }
            var new = block
            if same && (event.start != entry.start || event.stop != entry.stop), event.stop > event.start {
                new.start = event.start
                new.stop = event.stop
                try store.book(block.item, new.start, new.stop, block: block.id, quiet: true)
                moved.append((block, new))
            }
            var remote = event.id
            if !same || text != entry.text { remote = try outside.write(Event(id: event.id, tag: entry.tag, title: text, start: new.start, stop: new.stop), in: place ?? "") }
            let now = Entry(block: block.id, remote: remote, tag: entry.tag, text: text, start: new.start, stop: new.stop)
            if now != entry { try store.remember(now) }
        }
        guard here, let place else { return moved }
        let have = Set(known.map(\.block))
        for block in blocks.values where !have.contains(block.id) && block.stop > now - 86400 {
            let text = try store.item(block.item).text, tag = "logbook:\(UUID().uuidString)"
            let remote = try outside.write(Event(id: "", tag: tag, title: text, start: block.start, stop: block.stop), in: place)
            try store.remember(Entry(block: block.id, remote: remote, tag: tag, text: text, start: block.start, stop: block.stop))
        }
        return moved
    }
}

/// The calendars of macOS and iOS, with every account that is set up there.
final class SystemCalendars: Outside {
    private let store = EKEventStore()
    var changed: () -> Void = {}
    init() { NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [unowned self] _ in changed() } }

    var allowed: Bool? {
        let status = EKEventStore.authorizationStatus(for: .event)
        // 3 is full access, which was called "authorized" before macOS 14.
        return status == .notDetermined ? nil : status.rawValue == 3
    }
    func ask(_ done: @escaping () -> Void) {
        let answer: (Bool, Error?) -> Void = { _, _ in DispatchQueue.main.async { self.store.reset(); done() } }
        #if os(macOS)
        if #available(macOS 14, *) { store.requestFullAccessToEvents(completion: answer) } else { store.requestAccess(to: .event, completion: answer) }
        #else
        store.requestFullAccessToEvents(completion: answer)
        #endif
    }
    var places: [(id: String, name: String)] { store.calendars(for: .event).filter { $0.allowsContentModifications && $0.type != .birthday }.map { ($0.calendarIdentifier, $0.title) } }
    var calendars: [(id: String, name: String, account: String)] {
        // Birthdays last all day, so they never show.
        store.calendars(for: .event).filter { $0.type != .birthday }.map { ($0.calendarIdentifier, $0.title, $0.source?.title ?? "") }
            .sorted { ($0.2.lowercased(), $0.1.lowercased()) < ($1.2.lowercased(), $1.1.lowercased()) }
    }
    private func event(_ event: EKEvent) -> Event {
        let tag = event.url?.absoluteString
        return Event(id: event.eventIdentifier ?? "", tag: tag?.hasPrefix("logbook:") == true ? tag : nil, title: event.title ?? "",
                     start: Int64(event.startDate.timeIntervalSince1970), stop: Int64(event.endDate.timeIntervalSince1970), allDay: event.isAllDay, calendar: event.calendar?.calendarIdentifier ?? "",
                     fixed: event.calendar?.allowsContentModifications != true, guests: event.hasAttendees)
    }
    func events(_ from: Int64, _ to: Int64) -> [Event] {
        store.events(matching: store.predicateForEvents(withStart: When.date(from), end: When.date(to), calendars: nil)).filter { $0.status != .canceled }.map(event)
    }
    func event(_ id: String) -> Event? { store.event(withIdentifier: id).map(event) }
    func found() throws -> String {
        // Not every account lets an app add a calendar, so the next one is tried.
        let sources = [store.defaultCalendarForNewEvents?.source].compactMap { $0 } + store.sources.filter { $0.sourceType == .calDAV || $0.sourceType == .local }
        for source in sources {
            let calendar = EKCalendar(for: .event, eventStore: store)
            calendar.title = "Logbook"
            calendar.source = source
            calendar.cgColor = CGColor(srgbRed: 0.42, green: 0.4, blue: 0.35, alpha: 1)
            if (try? store.saveCalendar(calendar, commit: true)) != nil { return calendar.calendarIdentifier }
        }
        throw Failure("No account takes a new calendar. Choose another one.")
    }
    func write(_ event: Event, in place: String) throws -> String {
        let target: EKEvent
        if let old = store.event(withIdentifier: event.id) { target = old } else {
            guard let calendar = store.calendar(withIdentifier: place) else { throw Failure("The calendar for blocks is gone.") }
            target = EKEvent(eventStore: store)
            target.calendar = calendar
            target.url = event.tag.flatMap(URL.init(string:))
        }
        target.title = event.title
        target.startDate = When.date(event.start)
        target.endDate = When.date(event.stop)
        try store.save(target, span: .thisEvent, commit: true)
        return target.eventIdentifier
    }
    func remove(_ id: String) throws { if let event = store.event(withIdentifier: id) { try store.remove(event, span: .thisEvent, commit: true) } }
    /// The one of its series that starts then. An ID alone finds the first of them.
    private func find(_ event: Event) throws -> EKEvent {
        let day = store.predicateForEvents(withStart: When.date(event.start - 60), end: When.date(max(event.stop, event.start + 60)), calendars: nil)
        guard let found = store.events(matching: day).first(where: { $0.eventIdentifier == event.id && Int64($0.startDate.timeIntervalSince1970) == event.start }) else { throw Failure("The appointment has changed in the calendar.") }
        return found
    }
    /// A new event with everything that an event without its series can keep.
    private func twin(_ old: EKEvent) -> EKEvent {
        let new = EKEvent(eventStore: store)
        new.calendar = old.calendar
        new.title = old.title
        new.isAllDay = old.isAllDay
        new.startDate = old.startDate
        new.endDate = old.endDate
        new.timeZone = old.timeZone
        new.location = old.location
        if let place = old.structuredLocation?.copy() as? EKStructuredLocation { new.structuredLocation = place }
        new.notes = old.notes
        new.url = old.url
        new.availability = old.availability
        new.alarms = old.alarms?.compactMap { $0.copy() as? EKAlarm }
        return new
    }
    func change(_ event: Event, to new: Event) throws -> Event {
        let target = try find(event)
        target.title = new.title
        target.startDate = When.date(new.start)
        target.endDate = When.date(new.stop)
        do { try store.save(target, span: .thisEvent, commit: true) } catch { target.reset(); throw error }
        return self.event(target)
    }
    func copy(_ event: Event, to start: Int64) throws -> Event {
        let new = twin(try find(event))
        new.startDate = When.date(start)
        new.endDate = When.date(start + event.stop - event.start)
        try store.save(new, span: .thisEvent, commit: true)
        return self.event(new)
    }
    func take(_ event: Event) throws -> () throws -> Event {
        let old = try find(event), spare = twin(old)
        try store.remove(old, span: .thisEvent, commit: true)
        return { [self] in try store.save(spare, span: .thisEvent, commit: true); return self.event(spare) }
    }
    func open(_ id: String, at start: Int64) -> Bool {
        guard let event = store.event(withIdentifier: id) else { return false }
        #if os(macOS)
        return Self.link(event.calendarItemIdentifier, at: event.hasRecurrenceRules ? start : nil).map(NSWorkspace.shared.open) ?? false
        #else
        // iOS only has a link to a time, not to an event.
        guard event.startDate != nil, let url = URL(string: "calshow:\(Int(When.date(start).timeIntervalSinceReferenceDate))") else { return false }
        UIApplication.shared.open(url)
        return true
        #endif
    }
    /// Apple does not document this link. A repeating event needs the start of the one that is meant, in UTC.
    static func link(_ item: String, at start: Int64?) -> URL? {
        let day = start.map { When.date($0).ISO8601Format(.init(dateSeparator: .omitted, timeSeparator: .omitted)) + "/" } ?? ""
        return item.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-"))).flatMap { URL(string: "ical://ekevent/\(day)\($0)?method=show&options=more") }
    }
}

/// Overlapping times share the width of their day. For each time its place from the left, and among how many.
/// The times are in order of their start.
func share(_ times: [Range<Int64>]) -> [(lane: Int, of: Int)] {
    var found = times.map { _ in (lane: 0, of: 1) }, group: [Int] = [], ends: [Int64] = []
    func close() { for at in group { found[at].of = ends.count }; group = []; ends = [] }
    for (at, time) in times.enumerated() {
        if let last = ends.max(), time.lowerBound >= last { close() }
        let lane = ends.firstIndex { $0 <= time.lowerBound } ?? ends.count
        if lane == ends.count { ends.append(0) }
        ends[lane] = time.upperBound
        found[at].lane = lane
        group.append(at)
    }
    close()
    return found
}
