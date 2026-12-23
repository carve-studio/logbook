import Foundation

/// A piece of time in the calendar that belongs to a task.
struct Block: Equatable {
    var id: Int64, item: Int64, start: Int64, stop: Int64
    var length: Int64 { stop - start }
}
/// How a block stands in the user's calendar, as last confirmed there.
struct Entry: Equatable { let block: Int64, remote: String, tag: String, text: String, start: Int64, stop: Int64 }

/// `entry` remembers what the calendar knows, so undo and the command line need no queue of their own.
extension Store {
    static let blockSchema = """
        CREATE TABLE IF NOT EXISTS block(
            id INTEGER PRIMARY KEY AUTOINCREMENT, item INTEGER NOT NULL, start INTEGER NOT NULL, stop INTEGER NOT NULL, CHECK(stop > start));
        CREATE INDEX IF NOT EXISTS block_item ON block(item);
        CREATE TABLE IF NOT EXISTS entry(
            block INTEGER PRIMARY KEY, remote TEXT NOT NULL, tag TEXT NOT NULL, text TEXT NOT NULL, start INTEGER NOT NULL, stop INTEGER NOT NULL);
        """
    static let blockTriggers = """
        CREATE TEMP TRIGGER block_insert AFTER INSERT ON main.block BEGIN INSERT INTO inverse VALUES('DELETE FROM block WHERE id=' || new.id); END;
        CREATE TEMP TRIGGER block_update AFTER UPDATE ON main.block BEGIN
            INSERT INTO inverse VALUES('UPDATE block SET start=' || old.start || ',stop=' || old.stop || ' WHERE id=' || old.id); END;
        CREATE TEMP TRIGGER block_delete AFTER DELETE ON main.block BEGIN
            INSERT INTO inverse VALUES('INSERT INTO block VALUES(' || old.id || ',' || old.item || ',' || old.start || ',' || old.stop || ')'); END;
        """

    func blocks() throws -> [Int64: [Block]] {
        var found: [Block] = []
        try query("SELECT id, item, start, stop FROM block ORDER BY start, id") { found.append(Block(id: $0.number(0), item: $0.number(1), start: $0.number(2), stop: $0.number(3))) }
        return Dictionary(grouping: found, by: \.item)
    }
    /// Moves a block, or adds one for the task. Quiet changes are no step in undo.
    @discardableResult
    func book(_ item: Int64, _ start: Int64, _ stop: Int64, block: Int64? = nil, quiet: Bool = false) throws -> Int64 {
        guard try !self.item(item).heading else { throw Failure("Only tasks can have a time.") }
        guard stop > start else { throw Failure("A time has to end after it starts.") }
        func write() throws -> Int64 {
            if let block { try exec("UPDATE block SET start = ?, stop = ? WHERE id = ?", [start, stop, block]); return block }
            try exec("INSERT INTO block(item, start, stop) VALUES(?, ?, ?)", [item, start, stop])
            return try numbers("SELECT last_insert_rowid()")[0]
        }
        return quiet ? try quietly(write) : try change(write)
    }
    func unbook(_ block: Int64, quiet: Bool = false) throws {
        func write() throws { try exec("DELETE FROM block WHERE id = ?", [block]) }
        if quiet { try quietly(write) } else { try change(write) }
    }
    /// The time of a finished task ends when it was finished. What lies after that is free again.
    func settle() throws {
        try exec("DELETE FROM block WHERE item NOT IN (SELECT id FROM item) OR start >= (SELECT done FROM item WHERE id = block.item)")
        try exec("UPDATE block SET stop = (SELECT done FROM item WHERE id = block.item) WHERE stop > (SELECT done FROM item WHERE id = block.item)")
    }

    func entries() throws -> [Entry] {
        var found: [Entry] = []
        try query("SELECT block, remote, tag, text, start, stop FROM entry ORDER BY block") {
            found.append(Entry(block: $0.number(0), remote: $0.text(1) ?? "", tag: $0.text(2) ?? "", text: $0.text(3) ?? "", start: $0.number(4), stop: $0.number(5)))
        }
        return found
    }
    func remember(_ entry: Entry) throws {
        try exec("INSERT OR REPLACE INTO entry VALUES(?, ?, ?, ?, ?, ?)", [entry.block, entry.remote, entry.tag, entry.text, entry.start, entry.stop])
    }
    func forget(entry block: Int64) throws { try exec("DELETE FROM entry WHERE block = ?", [block]) }
}

/// Times as the user writes them: "fri 13 to 15", "tomorrow 9:30", "10 for 45m".
enum When {
    static let hour: Int64 = 3600, quarter: Int64 = 900
    static var calendar = Calendar.current
    private static func format(_ pattern: String) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_GB")
        format.dateFormat = pattern
        return format
    }
    private static let day = format("EEE"), hours = format("H:mm"), date = format("EEE d MMM")
    static func full(_ time: Int64) -> String { hours.string(from: date(time)) }
    static func date(_ time: Int64) -> Date { Date(timeIntervalSince1970: Double(time)) }
    static func midnight(_ time: Int64, plus days: Int = 0) -> Int64 {
        Int64(calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date(time)))!.timeIntervalSince1970)
    }
    /// The hour alone if it is a full one.
    static func clock(_ time: Int64) -> String {
        let text = full(time)
        return text.hasSuffix(":00") ? String(text.dropLast(3)) : text
    }
    static func text(_ block: Block, now: Int64) -> String {
        let days = calendar.dateComponents([.day], from: date(midnight(now)), to: date(midnight(block.start))).day ?? 0
        return "\((0..<7).contains(days) ? day.string(from: date(block.start)) : date.string(from: date(block.start))) \(clock(block.start)) to \(clock(block.stop))"
    }
    /// The same time of day on another day.
    static func shift(_ time: Int64, days: Int) -> Int64 { Int64(calendar.date(byAdding: .day, value: days, to: date(time))!.timeIntervalSince1970) }
    static func snap(_ time: Int64) -> Int64 { Int64((Double(time) / Double(quarter)).rounded()) * quarter }

    private static let names = [["sun", "sunday", "so", "sonntag"], ["mon", "monday", "mo", "montag"], ["tue", "tuesday", "di", "dienstag"], ["wed", "wednesday", "mi", "mittwoch"],
                                ["thu", "thursday", "do", "donnerstag"], ["fri", "friday", "fr", "freitag"], ["sat", "saturday", "sa", "samstag"]]
    private static let months = [["jan"], ["feb"], ["mar", "mär"], ["apr"], ["may", "mai"], ["jun"], ["jul"], ["aug"], ["sep"], ["oct", "okt"], ["nov"], ["dec", "dez"]]

    /// Nil as long as the text names no time. `old` gives the day and the length that the text leaves out.
    static func parse(_ text: String, now: Int64, old: Block? = nil) -> (start: Int64, stop: Int64)? {
        let words = text.lowercased().replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "-", with: " to ")
            .split { $0 == " " || $0 == "," }.map(String.init)
        var day: Int64?, times: [Int64] = [], length: Int64?, number: Int?
        for (at, word) in words.enumerated() {
            if ["to", "bis", "until", "for", "at", "um", "uhr", "h", "min", "m"].contains(word) {
                if word == "h" || word == "min" || word == "m", let last = times.popLast() { length = last / hour * (word == "h" ? hour : 60) }
                continue
            }
            if word == "today" || word == "heute" { day = midnight(now); continue }
            if word == "tomorrow" || word == "morgen" { day = midnight(now, plus: 1); continue }
            if let weekday = names.firstIndex(where: { $0.contains(word) }) {
                let today = calendar.component(.weekday, from: date(now)) - 1
                day = midnight(now, plus: (weekday - today + 7) % 7); continue
            }
            if let month = months.firstIndex(where: { names in names.contains { word.hasPrefix($0) } }), let value = number {
                day = find(value, month + 1, now); number = nil; continue
            }
            // "18 dec": the number belongs to the month that follows.
            if let value = Int(word.trimmingCharacters(in: .punctuationCharacters)), words.indices.contains(at + 1), months.contains(where: { names in names.contains { words[at + 1].hasPrefix($0) } }) { number = value; continue }
            let dots = word.split(separator: ".").compactMap { Int($0) }
            if word.contains("."), dots.count == 2, let found = find(dots[0], dots[1], now) { day = found; continue }
            if let amount = word.last == "h" ? Double(word.dropLast()) : nil { length = Int64(amount * 3600); continue }
            if let amount = word.hasSuffix("min") ? Int64(word.dropLast(3)) : word.last == "m" && !word.hasSuffix("am") && !word.hasSuffix("pm") ? Int64(word.dropLast()) : nil { length = amount * 60; continue }
            guard let time = clock(word) else { return nil }
            times.append(time)
        }
        if times.isEmpty {
            guard let old, day != nil || length != nil else { return nil }
            let start = (day ?? midnight(old.start)) + old.start - midnight(old.start)
            return (start, start + (length ?? old.length))
        }
        guard times.count <= 2, length ?? 1 > 0 else { return nil }
        func at(_ day: Int64, _ time: Int64) -> Int64 {
            Int64(calendar.date(bySettingHour: Int(time / hour) % 24, minute: Int(time % hour) / 60, second: 0, of: date(day))!.timeIntervalSince1970) + (time == 24 * hour ? 24 * hour : 0)
        }
        // A time that has passed today means tomorrow.
        let here = day ?? old.map { midnight($0.start) } ?? (at(midnight(now), times[0]) <= now - quarter ? midnight(now, plus: 1) : midnight(now))
        let start = at(here, times[0]), stop = times.count == 2 ? at(here, times[1]) : start + (length ?? old?.length ?? hour)
        return stop > start ? (start, stop) : nil
    }
    private static func clock(_ word: String) -> Int64? {
        var word = word, shift: Int64 = 0
        for (end, hours) in [("am", Int64(0)), ("pm", 12)] where word.hasSuffix(end) { word = String(word.dropLast(2)); shift = hours }
        let parts = word.split(separator: ":", omittingEmptySubsequences: false).map { Int64($0) }
        guard (1...2).contains(parts.count), let hours = parts[0], let minutes = parts.count == 2 ? parts[1] : 0, (0...24).contains(hours), (0..<60).contains(minutes) else { return nil }
        let time = (hours % 12 == 0 && shift > 0 ? 12 : hours + shift) * hour + minutes * 60
        return time <= 24 * hour ? time : nil
    }
    /// The next such date.
    private static func find(_ day: Int, _ month: Int, _ now: Int64) -> Int64? {
        let year = calendar.component(.year, from: date(now))
        return [year, year + 1].lazy.compactMap { year -> Int64? in
            let parts = DateComponents(year: year, month: month, day: day)
            guard parts.isValidDate(in: calendar), let found = calendar.date(from: parts) else { return nil }
            return Int64(found.timeIntervalSince1970)
        }.first { $0 >= midnight(now) }
    }
}
