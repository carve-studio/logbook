import Foundation

/// The user's calendars, in memory.
final class Calendars: Outside {
    var allowed: Bool? = true, all: [Event] = [], places = [(id: "work", name: "Work"), (id: "private", name: "Private")], changed: () -> Void = {}, next = 0
    var calendars: [(id: String, name: String, account: String)] = [("holidays", "Holidays", "Google"), ("private", "Private", "iCloud"), ("work", "Work", "iCloud")]
    func ask(_ done: @escaping () -> Void) { done() }
    func events(_ from: Int64, _ to: Int64) -> [Event] { all.filter { $0.start < to && $0.stop > from } }
    func event(_ id: String) -> Event? { all.first { $0.id == id } }
    func found() throws -> String { places.append(("logbook", "Logbook")); return "logbook" }
    func write(_ event: Event, in place: String) throws -> String {
        if let at = all.firstIndex(where: { $0.id == event.id }) { all[at] = event; return event.id }
        next += 1
        var event = event
        event.id = "new\(next)"
        all.append(event)
        return event.id
    }
    func remove(_ id: String) throws { all.removeAll { $0.id == id } }
    private func find(_ event: Event) throws -> Int { if let at = all.firstIndex(where: { $0.id == event.id && $0.start == event.start }) { return at } else { throw Failure("The appointment has changed in the calendar.") } }
    func change(_ event: Event, to new: Event) throws -> Event {
        let at = try find(event)
        (all[at].title, all[at].start, all[at].stop) = (new.title, new.start, new.stop)
        return all[at]
    }
    private func put(_ event: Event) -> Event { next += 1; var event = event; event.id = "new\(next)"; all.append(event); return event }
    func copy(_ event: Event, to start: Int64) throws -> Event { var new = all[try find(event)]; (new.start, new.stop) = (start, start + event.stop - event.start); return put(new) }
    func take(_ event: Event) throws -> () throws -> Event { let old = all.remove(at: try find(event)); return { [self] in put(old) } }
    var opened: [String] = []
    func open(_ id: String, at start: Int64) -> Bool { guard event(id) != nil else { return false }; opened.append(id); return true }
}
