import Foundation
import SQLite3

extension OpaquePointer {
    func number(_ column: Int32) -> Int64 { sqlite3_column_int64(self, column) }
    func text(_ column: Int32) -> String? { sqlite3_column_text(self, column).map { String(cString: $0) } }
}

/// One line of the list: a task, or a heading (project) that other tasks point to.
struct Item: Codable, Equatable, Identifiable {
    let id: Int64
    var text: String
    var heading: Bool
    var parent: Int64?
    var pos: Int64
    var created: Int64
    var done: Int64?
    var archived: Int64?
}

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// The SQLite file. The app and the command line open it side by side.
/// poco holds the tasks, this is the copy that works at once and offline (Sync.swift).
final class Store {
    static let changed = Notification.Name("com.logbook.changed")
    static var path: String {
        ProcessInfo.processInfo.environment["LOGBOOK_DB"]
            ?? NSString(string: "~/Library/Application Support/Logbook/logbook.sqlite3").expandingTildeInPath
    }

    private var db: OpaquePointer?
    /// The copies of attached files, next to the database.
    let folder: URL
    /// The way back from a change: statements for this file, or work on a calendar outside. The work returns the way back from itself.
    enum Step { case sql([String]), act(() throws -> Step) }
    private var undos: [Step] = [], redos: [Step] = []
    /// The time. Tests set their own.
    var clock: () -> Date = { Date() }
    var now: Int64 { Int64(clock().timeIntervalSince1970) }
    /// Called after every change made here, not after a sync.
    var wrote: () -> Void = {}

    init(_ path: String = Store.path) throws {
        folder = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("Files")
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw Failure("Cannot open \(path): \(message)") }
        sqlite3_busy_timeout(db, 2000)
        try exec("""
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA foreign_keys = ON;
            CREATE TABLE IF NOT EXISTS item(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                text TEXT NOT NULL CHECK(trim(text) <> ''),
                heading INTEGER NOT NULL DEFAULT 0,
                parent INTEGER REFERENCES item(id) ON DELETE SET NULL,
                pos INTEGER NOT NULL,
                created INTEGER NOT NULL DEFAULT (unixepoch()),
                done INTEGER,
                archived INTEGER,
                CHECK(NOT heading OR parent IS NULL));
            CREATE INDEX IF NOT EXISTS item_open ON item(pos) WHERE archived IS NULL;
            CREATE INDEX IF NOT EXISTS item_log ON item(done) WHERE archived IS NOT NULL;
            CREATE INDEX IF NOT EXISTS item_parent ON item(parent);
            -- Folded projects. A separate table, so folding is no step in undo.
            CREATE TABLE IF NOT EXISTS folded(id INTEGER PRIMARY KEY);
            -- The drawn icon of a project in the margin. Without one it shows its first letter.
            CREATE TABLE IF NOT EXISTS icon(id INTEGER PRIMARY KEY, name TEXT NOT NULL);
            \(Self.syncSchema)
            \(Self.detailSchema)
            \(Self.blockSchema)
            -- Every write records the statement that reverses it.
            CREATE TEMP TABLE inverse(sql TEXT);
            CREATE TEMP TRIGGER inverse_insert AFTER INSERT ON main.item BEGIN
                INSERT INTO inverse VALUES('DELETE FROM item WHERE id=' || new.id); END;
            -- Only the fields that changed, so undo keeps what a sync has changed in the others since.
            CREATE TEMP TRIGGER inverse_update AFTER UPDATE ON main.item BEGIN
                INSERT INTO inverse VALUES('UPDATE item SET id=id' || \(["text", "heading", "parent", "pos", "done", "archived"].map { "iif(old.\($0) IS new.\($0), '', ',\($0)=' || quote(old.\($0)))" }.joined(separator: " || ")) || ' WHERE id=' || old.id); END;
            CREATE TEMP TRIGGER inverse_delete AFTER DELETE ON main.item BEGIN
                INSERT INTO inverse VALUES('INSERT INTO item(id,text,heading,parent,pos,created,done,archived) VALUES(' || old.id || ',' || quote(old.text) || ','
                    || old.heading || ',' || quote(old.parent) || ',' || old.pos || ',' || old.created || ',' || quote(old.done) || ',' || quote(old.archived) || ')'); END;
            \(Self.detailTriggers)
            \(Self.blockTriggers)
            """)
        // The list of all projects starts with every one of them folded. 0 is the inbox.
        if try numbers("PRAGMA user_version")[0] < 1 { try exec("INSERT OR IGNORE INTO folded SELECT id FROM item WHERE heading; INSERT OR IGNORE INTO folded VALUES(0); PRAGMA user_version = 1") }
        // The first sync with details has to fetch everything once.
        if try numbers("PRAGMA user_version")[0] < 2 { try exec("UPDATE poco SET seen = NULL; PRAGMA user_version = 2") }
    }
    deinit { sqlite3_close(db) }

    // MARK: Reading

    func open() throws -> [Item] { try items("archived IS NULL ORDER BY pos, id") }

    /// Archived tasks, newest first. Every word must occur in the text.
    func log(words: [String] = [], from: Int64 = 0, to: Int64 = .max, limit: Int = 500) throws -> [Item] {
        let match = words.map { _ in " AND text LIKE ? ESCAPE '\\'" }.joined()
        return try items("archived IS NOT NULL AND NOT heading AND \(Self.topLevel) AND coalesce(done, archived) >= ? AND coalesce(done, archived) < ?\(match) ORDER BY coalesce(done, archived) DESC, id DESC LIMIT ?",
                         [from, to] + words.map(Self.pattern) + [limit])
    }
    func archivedCount() throws -> Int { Int(try numbers("SELECT count(*) FROM item WHERE archived IS NOT NULL AND NOT heading AND \(Self.topLevel)")[0]) }
    /// A task or a project, not a subtask.
    static let topLevel = "(parent IS NULL OR parent IN (SELECT id FROM item WHERE heading))"
    func headings() throws -> [Item] { try items("heading ORDER BY archived IS NOT NULL, pos, id") }
    func folded() throws -> Set<Int64> { Set(try numbers("SELECT id FROM folded")) }
    func item(_ id: Int64) throws -> Item {
        guard let found = try items("id = ?", [id]).first else { throw Failure("No entry \(id).") }
        return found
    }

    // MARK: Writing

    @discardableResult
    func add(_ text: String, heading: Bool = false, to parent: Int64? = nil, at time: Range<Int64>? = nil) throws -> Int64 {
        let text = try clean(text)
        if let parent { try requireOpenHeading(parent) }
        return try change {
            try exec("INSERT INTO item(text, heading, parent, pos) VALUES(?, ?, ?, (SELECT coalesce(max(pos), 0) + 1 FROM item))", [text, heading ? 1 : 0, parent])
            let id = sqlite3_last_insert_rowid(db)
            if heading { try exec("INSERT OR IGNORE INTO folded VALUES(?)", [id]) }
            if let time { try exec("INSERT INTO block(item, start, stop) VALUES(?, ?, ?)", [id, time.lowerBound, time.upperBound]) }
            return id
        }
    }
    func edit(_ id: Int64, _ text: String) throws {
        let text = try clean(text), old = try item(id)
        if old.text != text { try change { try exec("UPDATE item SET text = ? WHERE id = ?", [text, id]) } }
    }
    func move(_ id: Int64, to parent: Int64?) throws {
        let item = try item(id)
        guard !item.heading, item.archived == nil else { throw Failure("Only open tasks can move to a project.") }
        if let parent { try requireOpenHeading(parent) }
        try change { try place(id, parent, last: true) }
    }
    /// One step up or down. At the edge of a project a task crosses into the next one.
    func nudge(_ id: Int64, by step: Int) throws {
        let me = try item(id), all = try open()
        guard me.archived == nil else { return }
        let group = all.filter { $0.heading == me.heading && $0.parent == me.parent }
        guard let at = group.firstIndex(where: { $0.id == id }) else { return }
        if group.indices.contains(at + step) {
            let other = group[at + step]
            try change {
                try exec("UPDATE item SET pos = ? WHERE id = ?", [other.pos, id])
                try exec("UPDATE item SET pos = ? WHERE id = ?", [me.pos, other.id])
            }
        } else if !me.heading {
            let parents = [nil] + all.filter(\.heading).map { Optional($0.id) }
            guard let here = parents.firstIndex(of: me.parent), parents.indices.contains(here + step) else { return }
            try change { try place(id, parents[here + step], last: step < 0) }
        }
    }
    /// Puts the entries of one group in this order. They share the places they had, so other groups stay where they are.
    func arrange(_ ids: [Int64]) throws {
        let places = try ids.map { try item($0).pos }
        var last = Int64.min
        try change {
            for (id, (old, place)) in zip(ids, zip(places, places.sorted())) {
                // Rows from two devices can have the same place.
                last = max(place, last == .min ? place : last + 1)
                if last != old { try exec("UPDATE item SET pos = ? WHERE id = ?", [last, id]) }
            }
        }
    }
    /// Ticks or unticks. A heading ticks all its tasks. An archived task returns to the list.
    func toggle(_ id: Int64) throws {
        let item = try item(id)
        try change {
            if item.archived != nil {
                try exec("UPDATE item SET archived = NULL WHERE id = ? OR id = ?", [id, item.parent])
                if !item.heading { try exec("UPDATE item SET archived = NULL WHERE parent = ?", [id]) }
                try exec("UPDATE item SET done = NULL WHERE id = ?", [id])
            } else if item.heading {
                let open = try numbers("SELECT count(*) FROM item WHERE parent = ? AND archived IS NULL AND done IS NULL", [id])[0] > 0
                try exec("UPDATE item SET done = \(open ? "coalesce(done, \(now))" : "NULL") WHERE parent = ? AND archived IS NULL", [id])
            } else {
                try exec("UPDATE item SET done = \(item.done == nil ? "\(now)" : "NULL") WHERE id = ?", [id])
            }
            try settle()
        }
    }
    /// Subtasks go with their task, never on their own.
    @discardableResult
    func archive() throws -> Int {
        let ticked = "done IS NOT NULL AND archived IS NULL AND NOT heading AND \(Self.topLevel)"
        return try change {
            try exec("UPDATE item SET archived = unixepoch() WHERE parent IN (SELECT id FROM item WHERE \(ticked))")
            try exec("UPDATE item SET archived = unixepoch() WHERE \(ticked)")
            return Int(sqlite3_changes(db))
        }
    }
    /// Deleting a heading keeps its open tasks in the inbox. Archived tasks still need its name, so it is only hidden then.
    func delete(_ id: Int64) throws {
        let item = try item(id)
        try change {
            if item.heading {
                try exec("UPDATE item SET parent = NULL WHERE parent = ? AND archived IS NULL", [id])
                if try numbers("SELECT count(*) FROM item WHERE parent = ?", [id])[0] > 0 {
                    return try exec("UPDATE item SET archived = unixepoch() WHERE id = ?", [id])
                }
            } else { try exec("DELETE FROM item WHERE parent = ?", [id]) }
            try exec("DELETE FROM item WHERE id = ?", [id])
            try settle()
        }
    }

    func fold(_ id: Int64, _ on: Bool) throws {
        try exec(on ? "INSERT OR IGNORE INTO folded VALUES(?)" : "DELETE FROM folded WHERE id = ?", [id])
    }

    func icons() throws -> [Int64: String] {
        var found: [Int64: String] = [:]
        try query("SELECT id, name FROM icon") { found[$0.number(0)] = $0.text(1) }
        return found
    }
    func draw(_ id: Int64, _ name: String?) throws {
        if let name { try exec("INSERT OR REPLACE INTO icon VALUES(?, ?)", [id, name]) } else { try exec("DELETE FROM icon WHERE id = ?", [id]) }
    }

    var canUndo: Bool { !undos.isEmpty }
    var canRedo: Bool { !redos.isEmpty }
    func undo() throws { try replay(&undos, &redos) }
    func redo() throws { try replay(&redos, &undos) }

    // MARK: SQLite

    private func replay(_ from: inout [Step], _ to: inout [Step]) throws {
        switch from.last {
        case nil: return
        case .sql(let statements):
            let inverse = try transaction { for sql in statements.reversed() { try exec(sql) } }.inverse
            from.removeLast()
            to.append(.sql(inverse))
        case .act(let work):
            // What fails outside would fail again, so it does not block the steps before it.
            from.removeLast()
            to.append(try work())
        }
        wrote()
    }
    /// A change outside of this file that undo can take back.
    func record(_ step: Step) { undos.append(step); redos = [] }
    func change<T>(_ body: () throws -> T) throws -> T {
        let (value, inverse) = try transaction(body)
        if !inverse.isEmpty { undos.append(.sql(inverse)); redos = []; wrote() }
        return value
    }
    /// A change that undo passes over.
    @discardableResult
    func quietly<T>(_ body: () throws -> T) throws -> T { let value = try transaction(body).value; wrote(); return value }
    func transaction<T>(_ body: () throws -> T) throws -> (value: T, inverse: [String]) {
        try exec("BEGIN IMMEDIATE")
        do {
            let value = try body()
            var inverse: [String] = []
            try query("SELECT sql FROM inverse ORDER BY rowid") { inverse.append(String(cString: sqlite3_column_text($0, 0))) }
            try exec("DELETE FROM inverse")
            try exec("COMMIT")
            return (value, inverse)
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
    private func place(_ id: Int64, _ parent: Int64?, last: Bool) throws {
        try exec("UPDATE item SET parent = ?, pos = (SELECT \(last ? "max(pos) + 1" : "min(pos) - 1") FROM item) WHERE id = ?", [parent, id])
    }
    private func requireOpenHeading(_ id: Int64) throws {
        let parent = try item(id)
        guard parent.heading, parent.archived == nil else { throw Failure("Entry \(id) is not an open project.") }
    }
    func clean(_ text: String) throws -> String {
        let text = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { throw Failure("The text is empty.") }
        return text
    }
    private static func pattern(_ word: String) -> String {
        "%" + word.map { "\\%_".contains($0) ? "\\\($0)" : String($0) }.joined() + "%"
    }
    private var message: String { String(cString: sqlite3_errmsg(db)) }

    func items(_ condition: String, _ values: [Any?] = []) throws -> [Item] {
        var found: [Item] = []
        try query("SELECT id, text, heading, parent, pos, created, done, archived FROM item WHERE \(condition)", values) { row in
            func number(_ column: Int32) -> Int64? { sqlite3_column_type(row, column) == SQLITE_NULL ? nil : sqlite3_column_int64(row, column) }
            found.append(Item(id: number(0)!, text: String(cString: sqlite3_column_text(row, 1)), heading: number(2) == 1, parent: number(3),
                              pos: number(4)!, created: number(5)!, done: number(6), archived: number(7)))
        }
        return found
    }
    func numbers(_ sql: String, _ values: [Any?] = []) throws -> [Int64] {
        var found: [Int64] = []
        try query(sql, values) { found.append(sqlite3_column_int64($0, 0)) }
        return found
    }
    func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure(message) }
    }
    func exec(_ sql: String, _ values: [Any?]) throws { try query(sql, values) { _ in } }
    func query(_ sql: String, _ values: [Any?] = [], row: (OpaquePointer) -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw Failure(message) }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let at = Int32(index + 1)
            switch value {
            case let text as String: sqlite3_bind_text(statement, at, text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case let number as Int64: sqlite3_bind_int64(statement, at, number)
            case let number as Int: sqlite3_bind_int64(statement, at, Int64(number))
            default: sqlite3_bind_null(statement, at)
            }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: row(statement)
            case SQLITE_DONE: return
            default: throw Failure(message)
            }
        }
    }
}
