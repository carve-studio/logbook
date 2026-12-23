import Foundation
import SQLite3

/// One row as poco knows it. `parent` is the record ID of the project.
struct Line {
    let id: Int64, remote: String?, heading: Bool, text: String, parent: String?, pos: Int64?, created: Int64, done: Int64?, archived: Int64?

    var table: String { heading ? Self.projects : Self.tasks }
    static let projects = "logbook_projekte", tasks = "logbook_aufgaben"

    var values: [String: AnyHashable] {
        func value(_ value: (any Hashable)?) -> AnyHashable { value.map { AnyHashable($0) } ?? AnyHashable(NSNull()) }
        func time(_ seconds: Int64?) -> AnyHashable { value(seconds.map { Date(timeIntervalSince1970: Double($0)).ISO8601Format() }) }
        var values: [String: AnyHashable] = [heading ? "name" : "aufgabe": value(text), "position": value(pos), "erstellt": time(created), "archiviert": time(archived)]
        if !heading { values["projekt"] = value(parent); values["erledigt"] = time(done) }
        return values
    }
}

/// `synced` holds every row as poco last confirmed it. What differs from it still has to be sent,
/// so a change made offline, by the command line or by undo needs no queue of its own.
extension Store {
    static let syncSchema = """
        CREATE TABLE IF NOT EXISTS synced(
            id INTEGER PRIMARY KEY, remote TEXT NOT NULL UNIQUE, heading INTEGER NOT NULL, text TEXT NOT NULL,
            parent TEXT, pos INTEGER, created INTEGER NOT NULL, done INTEGER, archived INTEGER);
        CREATE TABLE IF NOT EXISTS poco(space TEXT NOT NULL, device TEXT NOT NULL, seen TEXT);
        -- The same for everything that belongs to a task or project.
        CREATE TABLE IF NOT EXISTS mirror(
            kind TEXT NOT NULL, id INTEGER NOT NULL, remote TEXT NOT NULL UNIQUE, owner TEXT NOT NULL, text TEXT NOT NULL, data TEXT NOT NULL, ref TEXT NOT NULL, PRIMARY KEY(kind, id));
        -- Where poco keeps the content of a file. Empty if poco does not take it.
        CREATE TABLE IF NOT EXISTS upload(id INTEGER PRIMARY KEY, ref TEXT NOT NULL);
        -- Pieces of a large file that are in poco while the rest is on its way.
        CREATE TABLE IF NOT EXISTS piece(file INTEGER NOT NULL, at INTEGER NOT NULL, ref TEXT NOT NULL, PRIMARY KEY(file, at));
        CREATE TEMP TABLE incoming(
            remote TEXT PRIMARY KEY, heading INTEGER, text TEXT, parent TEXT, pos INTEGER, created INTEGER, done INTEGER, archived INTEGER);
        """
    private static let current = "SELECT i.id, s.remote, i.heading, i.text, p.remote, i.pos, i.created, i.done, i.archived FROM item i LEFT JOIN synced s ON s.id = i.id LEFT JOIN synced p ON p.id = i.parent LEFT JOIN item o ON o.id = i.parent"
    /// Subtasks are details of their task.
    private static let shared = "(o.id IS NULL OR o.heading)"
    private static let differs = "i.text IS NOT s.text OR p.remote IS NOT s.parent OR i.pos IS NOT s.pos OR i.created IS NOT s.created OR i.done IS NOT s.done OR i.archived IS NOT s.archived"

    /// Another space knows none of these rows, so everything is sent again there.
    func join(_ space: String) throws {
        if try texts("SELECT space FROM poco") == [space] { return }
        _ = try transaction {
            try exec("DELETE FROM synced; DELETE FROM mirror; DELETE FROM upload; DELETE FROM piece")
            try exec("DELETE FROM poco")
            try exec("INSERT INTO poco(space, device) VALUES(?, ?)", [space, UUID().uuidString])
        }
    }
    var seen: String? {
        get { try? texts("SELECT seen FROM poco WHERE seen IS NOT NULL").first }
        set { try? exec("UPDATE poco SET seen = ?", [newValue]) }
    }
    /// Stable across retries. The creation time keeps it unique when an older database file is restored and IDs repeat.
    func external(_ line: Line) throws -> String { "\(try texts("SELECT device FROM poco")[0])-\(line.id)-\(line.created)" }

    func unsent(headings: Bool) throws -> [Line] { try lines("\(Self.current) WHERE s.id IS NULL AND \(Self.shared) AND i.heading = \(headings ? 1 : 0) ORDER BY i.pos, i.id") }
    func edited() throws -> [(now: Line, before: Line)] {
        let now = try lines("\(Self.current) WHERE s.id IS NOT NULL AND \(Self.shared) AND (\(Self.differs)) ORDER BY i.id")
        return try now.map { ($0, try lines("SELECT * FROM synced WHERE id = ?", [$0.id])[0]) }
    }
    /// Tasks before projects.
    func removed() throws -> [Line] { try lines("SELECT * FROM synced WHERE id NOT IN (SELECT id FROM item) ORDER BY heading, id") }
    func waiting() throws -> Int { try unsent(headings: true).count + unsent(headings: false).count + edited().count + removed().count + pending().count }

    func confirm(_ line: Line, as remote: String) throws {
        try exec("INSERT OR REPLACE INTO synced VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)",
                 [line.id, remote, line.heading ? 1 : 0, line.text, line.parent, line.pos, line.created, line.done, line.archived])
    }
    func forget(_ line: Line) throws { try exec("DELETE FROM synced WHERE id = ?", [line.id]) }

    /// Takes over the state of poco. `pages` are JSON arrays of [remote, heading, text, parent, pos, created, done, archived].
    /// `details` are JSON arrays of [remote, kind, owner, text, data, ref]. Without them the details stay as they are.
    /// A field changed here since the last confirmation keeps its value and is sent next. True if the list changed.
    func merge(_ pages: [String], details: [String]? = nil) throws -> Bool {
        var news = false
        let inverse = try transaction {
            try exec("DELETE FROM incoming")
            for page in pages {
                try exec("""
                    INSERT INTO incoming SELECT value->>0, value->>1,
                        coalesce(nullif(trim(replace(replace(value->>2, char(13), ' '), char(10), ' ')), ''), '…'),
                        value->>3, value->>4, coalesce(value->>5, unixepoch()), value->>6, value->>7 FROM json_each(?)
                    """, [page])
            }
            // An empty answer for a full list is far more likely a fault than a wish.
            if try numbers("SELECT count(*) FROM incoming")[0] == 0, try numbers("SELECT count(*) FROM synced")[0] > 1 {
                throw Failure("poco returned an empty list. Nothing was deleted here.")
            }
            try exec("""
                UPDATE incoming SET parent = NULL WHERE parent NOT IN (SELECT remote FROM incoming WHERE heading);
                DELETE FROM item WHERE parent IN (SELECT s.id FROM synced s JOIN item t ON t.id = s.id WHERE NOT t.heading AND s.remote NOT IN (SELECT remote FROM incoming));
                DELETE FROM item WHERE id IN (SELECT id FROM synced WHERE remote NOT IN (SELECT remote FROM incoming));
                DELETE FROM synced WHERE remote NOT IN (SELECT remote FROM incoming);
                """)
            for remote in try texts("SELECT remote FROM incoming WHERE remote NOT IN (SELECT remote FROM synced) ORDER BY heading DESC, pos IS NULL, pos, created") {
                try exec("""
                    INSERT INTO item(text, heading, parent, pos, created, done, archived)
                    SELECT text, heading, (SELECT id FROM synced WHERE remote = n.parent), coalesce(pos, (SELECT coalesce(max(pos), 0) + 1 FROM item)), created, done, archived
                    FROM incoming n WHERE remote = ?
                    """, [remote])
                try exec("INSERT INTO synced SELECT last_insert_rowid(), * FROM incoming WHERE remote = ?", [remote])
            }
            func take(_ column: String) -> String { "\(column) = CASE WHEN item.\(column) IS s.\(column) THEN n.\(column) ELSE item.\(column) END" }
            try exec("""
                UPDATE item SET \(["text", "created", "done", "archived"].map(take).joined(separator: ", ")),
                    pos = CASE WHEN item.pos IS s.pos THEN coalesce(n.pos, item.pos) ELSE item.pos END,
                    parent = CASE WHEN (SELECT remote FROM synced WHERE id = item.parent) IS s.parent THEN (SELECT id FROM synced WHERE remote = n.parent) ELSE item.parent END
                FROM synced s JOIN incoming n USING(remote)
                WHERE s.id = item.id AND (n.text IS NOT s.text OR n.parent IS NOT s.parent OR n.pos IS NOT s.pos OR n.created IS NOT s.created OR n.done IS NOT s.done OR n.archived IS NOT s.archived);
                UPDATE synced SET text = n.text, parent = n.parent, pos = n.pos, created = n.created, done = n.done, archived = n.archived
                FROM incoming n WHERE n.remote = synced.remote;
                """)
            if let details { news = try takeDetails(details) }
            // A task that was finished elsewhere ends its time here.
            try settle()
        }.inverse
        return news || !inverse.isEmpty
    }

    fileprivate func texts(_ sql: String, _ values: [Any?] = []) throws -> [String] {
        var found: [String] = []
        try query(sql, values) { found.append(String(cString: sqlite3_column_text($0, 0))) }
        return found
    }
    private func lines(_ sql: String, _ values: [Any?] = []) throws -> [Line] {
        var found: [Line] = []
        try query(sql, values) { row in
            func number(_ column: Int32) -> Int64? { sqlite3_column_type(row, column) == SQLITE_NULL ? nil : sqlite3_column_int64(row, column) }
            func text(_ column: Int32) -> String? { sqlite3_column_text(row, column).map { String(cString: $0) } }
            found.append(Line(id: number(0)!, remote: text(1), heading: number(2) == 1, text: text(3)!, parent: text(4), pos: number(5), created: number(6)!, done: number(7), archived: number(8)))
        }
        return found
    }
}

/// One row of `logbook_details`: something that belongs to a task, a subtask or a project. `owner` is the record ID of that entry.
struct Detail {
    enum Kind: String, CaseIterable {
        case step, note, icon, agent, block, file, report
        /// An entry has at most one of these, and its ID is the ID of the entry.
        var single: Bool { [.note, .icon, .agent].contains(self) }
    }
    static let table = "logbook_details"
    let kind: Kind, id: Int64
    /// `ref` has one reference to the content for each line. A large file has several.
    var remote: String?, owner: String?, text: String, data: [String: NSObject], ref: String

    /// Fields that a newer Logbook wrote are not known here and are no difference.
    func same(as other: Detail) -> Bool {
        owner == other.owner && text == other.text && ref == other.ref && data.allSatisfy { other.data[$0.key] ?? NSNull() == $0.value }
    }
    var values: [String: Any] {
        // ponytail: poco sees only the first piece as a file. If poco ever deletes uploads without a field, the pieces need rows of their own.
        let parts = ref.split(separator: "\n").map(String.init), data = parts.count > 1 ? data.merging(["parts": parts as NSArray]) { $1 } : data
        return ["art": kind.rawValue, "gehoert_zu": owner ?? "", "text": text, "daten": Self.json(data), "datei": parts.first ?? NSNull()]
    }
    static func json(_ data: [String: NSObject]) -> String {
        (try? JSONSerialization.data(withJSONObject: data, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
    static func data(_ json: String?) -> [String: NSObject] { (json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: NSObject]) ?? [:] }
}

extension Store {
    /// What waits to be sent: rows that poco does not have, that changed, or that are gone here.
    struct Pending {
        var new: [Detail] = [], edited: [(now: Detail, before: Detail)] = [], removed: [Detail] = [], held = 0
        var count: Int { new.count + edited.count + removed.count + held }
    }

    private func details() throws -> [Detail] {
        try details("""
            WITH known AS (SELECT id, remote FROM synced UNION ALL SELECT id, remote FROM mirror WHERE kind = 'step')
            SELECT d.kind, d.id, m.remote, k.remote, d.text, d.data, coalesce(u.ref, '') FROM (
                SELECT 'step' AS kind, i.id, i.parent AS owner, i.text, json_object('pos', i.pos, 'created', i.created, 'done', i.done, 'archived', i.archived, 'waits', i.id IN (SELECT id FROM waits)) AS data
                    FROM item i JOIN item o ON o.id = i.parent WHERE NOT o.heading
                UNION ALL SELECT 'note', id, id, text, '{}' FROM note
                UNION ALL SELECT 'icon', id, id, name, '{}' FROM icon
                UNION ALL SELECT 'agent', item, item, code, json_object('who', who, 'state', state, 'reported', reported, 'looked', looked) FROM agent
                UNION ALL SELECT 'block', id, item, '', json_object('start', start, 'stop', stop) FROM block
                UNION ALL SELECT 'file', id, item, name, json_object('size', size, 'result', result) FROM file
                UNION ALL SELECT 'report', id, item, text, json_object('kind', kind, 'created', created) FROM report
            ) d JOIN item i ON i.id = d.owner LEFT JOIN known k ON k.id = d.owner
            LEFT JOIN mirror m ON m.kind = d.kind AND m.id = d.id LEFT JOIN upload u ON d.kind = 'file' AND u.id = d.id
            ORDER BY d.kind <> 'step', d.id
            """)
    }
    private func mirrored() throws -> [Detail] { try details("SELECT kind, id, remote, owner, text, data, ref FROM mirror ORDER BY kind = 'step', id") }
    private func details(_ sql: String) throws -> [Detail] {
        var found: [Detail] = []
        try query(sql) {
            guard let kind = $0.text(0).flatMap(Detail.Kind.init) else { return }
            found.append(Detail(kind: kind, id: $0.number(1), remote: $0.text(2), owner: $0.text(3), text: $0.text(4) ?? "", data: Detail.data($0.text(5)), ref: $0.text(6) ?? ""))
        }
        return found
    }
    func pending() throws -> Pending {
        var pending = Pending()
        var before = Dictionary(uniqueKeysWithValues: try mirrored().map { ($0.remote!, $0) })
        for now in try details() {
            let old = now.remote.flatMap { before.removeValue(forKey: $0) }
            // The entry it belongs to has to arrive first.
            if now.owner == nil { pending.held += 1 } else if let old { if !now.same(as: old) { pending.edited.append((now, old)) } } else { pending.new.append(now) }
        }
        pending.removed = Array(before.values)
        return pending
    }
    /// Stable across retries. Two devices that describe the same task offline end up with one row.
    func external(_ detail: Detail) throws -> String {
        let name = "\(detail.kind.rawValue)-\(detail.owner ?? "")"
        return detail.kind.single ? name : "\(name)-\(try texts("SELECT device FROM poco")[0])-\(detail.id)"
    }
    func confirm(_ detail: Detail, as remote: String) throws {
        try exec("INSERT OR REPLACE INTO mirror VALUES(?, ?, ?, ?, ?, ?, ?)", [detail.kind.rawValue, detail.id, remote, detail.owner, detail.text, Detail.json(detail.data), detail.ref])
    }
    func forget(_ detail: Detail) throws { try exec("DELETE FROM mirror WHERE remote = ?", [detail.remote]) }

    /// Runs inside of `merge`. True if something changed here.
    private func takeDetails(_ pages: [String]) throws -> Bool {
        var changed = false, incoming: [Detail] = []
        for page in pages {
            for row in (try JSONSerialization.jsonObject(with: Data(page.utf8)) as? [[Any]]) ?? [] {
                // Kinds of a newer Logbook are left alone.
                guard row.count == 6, let remote = row[0] as? String, let kind = (row[1] as? String).flatMap(Detail.Kind.init) else { continue }
                var data = Detail.data(row[4] as? String)
                let parts = data.removeValue(forKey: "parts") as? [String]
                incoming.append(Detail(kind: kind, id: 0, remote: remote, owner: row[2] as? String, text: row[3] as? String ?? "", data: data, ref: parts?.joined(separator: "\n") ?? row[5] as? String ?? ""))
            }
        }
        var before = Dictionary(uniqueKeysWithValues: try mirrored().map { ($0.remote!, $0) })
        let here = Dictionary(uniqueKeysWithValues: try details().map { ("\($0.kind.rawValue) \($0.id)", $0) })
        let there = Set(incoming.map(\.remote))
        for old in before.values where !there.contains(old.remote) {
            if here["\(old.kind.rawValue) \(old.id)"] != nil { try drop(old); changed = true }
            try forget(old)
            before[old.remote!] = nil
        }
        // Subtasks first, they own details themselves. Reports in the order they were written.
        func created(_ detail: Detail) -> Int64 { (detail.data["created"] as? NSNumber)?.int64Value ?? 0 }
        for new in incoming.sorted(by: { ($0.kind == .step ? 0 : 1, created($0), $0.remote!) < ($1.kind == .step ? 0 : 1, created($1), $1.remote!) }) {
            guard let owner = try new.owner.flatMap(entry) else { continue }
            var old = before[new.remote!]
            if let moved = old, moved.kind != new.kind || moved.owner != new.owner {
                try drop(moved)
                try forget(moved)
                old = nil
            }
            if let old {
                try confirm(Detail(kind: old.kind, id: old.id, remote: nil, owner: new.owner, text: new.text, data: new.data, ref: new.ref), as: new.remote!)
                // Without a row here it was deleted here, and that is sent next.
                guard let mine = here["\(old.kind.rawValue) \(old.id)"] else { continue }
                var result = mine
                if mine.text == old.text { result.text = new.text }
                if mine.ref == old.ref { result.ref = new.ref }
                for (key, value) in mine.data where value == old.data[key] ?? NSNull() { result.data[key] = new.data[key] ?? value }
                if !result.same(as: mine) { _ = try put(result, owner, id: old.id); changed = true }
            } else {
                var result = new
                if new.kind == .note, let mine = here["note \(owner)"], mine.remote == nil, mine.text != new.text { result.text = "\(new.text)\n\n\(mine.text)" }
                guard let id = try put(result, owner, id: new.kind.single ? owner : nil) else { continue }
                try confirm(Detail(kind: new.kind, id: id, remote: nil, owner: new.owner, text: new.text, data: new.data, ref: new.ref), as: new.remote!)
                changed = true
            }
        }
        return changed
    }
    /// The entry behind a record ID, if it is still here.
    private func entry(_ remote: String) throws -> Int64? {
        try numbers("SELECT id FROM item WHERE id IN (SELECT id FROM synced WHERE remote = ? UNION ALL SELECT id FROM mirror WHERE kind = 'step' AND remote = ?)", [remote, remote]).first
    }
    /// Writes a row as it came. Nil if its fields make no sense, which another program in poco can cause.
    private func put(_ detail: Detail, _ owner: Int64, id: Int64?) throws -> Int64? {
        func number(_ key: String) -> Int64? { (detail.data[key] as? NSNumber)?.int64Value }
        func word(_ key: String) -> String? { detail.data[key] as? String }
        let text = detail.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch detail.kind {
        case .step:
            guard let text = try? clean(text), try numbers("SELECT id FROM item WHERE id = ? AND NOT heading AND \(Self.topLevel)", [owner]).first != nil else { return nil }
            try exec("""
                INSERT INTO item(id, text, parent, pos, created, done, archived) VALUES(?, ?, ?, coalesce(?, (SELECT coalesce(max(pos), 0) + 1 FROM item)), coalesce(?, unixepoch()), ?, ?)
                ON CONFLICT(id) DO UPDATE SET text = excluded.text, pos = excluded.pos, created = excluded.created, done = excluded.done, archived = excluded.archived
                """, [id, text, owner, number("pos"), number("created"), number("done"), number("archived")])
            let made = try id ?? numbers("SELECT last_insert_rowid()")[0]
            try exec(number("waits") == 1 ? "INSERT OR IGNORE INTO waits VALUES(?)" : "DELETE FROM waits WHERE id = ?", [made])
            return made
        case .note, .icon:
            guard !text.isEmpty else { return nil }
            try exec("INSERT OR REPLACE INTO \(detail.kind.rawValue) VALUES(?, ?)", [owner, text])
        case .agent:
            guard !text.isEmpty, let state = word("state").flatMap(Agent.State.init) else { return nil }
            try exec("INSERT OR REPLACE INTO agent(item, code, who, state, reported, looked) VALUES(?, ?, ?, ?, ?, ?)", [owner, text, word("who"), state.rawValue, number("reported"), number("looked") ?? 0])
        case .block:
            guard let start = number("start"), let stop = number("stop"), stop > start else { return nil }
            try exec("INSERT INTO block(id, item, start, stop) VALUES(?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET start = excluded.start, stop = excluded.stop", [id, owner, start, stop])
        case .report:
            guard !text.isEmpty, let kind = word("kind").flatMap(Report.Kind.init) else { return nil }
            try exec("INSERT INTO report(id, item, kind, text, created) VALUES(?, ?, ?, ?, coalesce(?, unixepoch())) ON CONFLICT(id) DO UPDATE SET text = excluded.text", [id, owner, kind.rawValue, text, number("created")])
        case .file:
            // The name comes from outside and must not lead out of the folder.
            let name = (text as NSString).lastPathComponent
            guard !name.isEmpty, ![".", "..", "/"].contains(name) else { return nil }
            try exec("INSERT INTO file(id, item, name, path, size, result) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET name = excluded.name, size = excluded.size, result = excluded.result",
                     [id, owner, name, try free(name, owner).path, number("size") ?? 0, number("result") ?? 0])
            let made = try id ?? numbers("SELECT last_insert_rowid()")[0]
            // An empty reference must not hide that this device still has to send the content.
            if detail.ref.isEmpty, id != nil { try exec("UPDATE upload SET ref = '' WHERE id = ?", [made]) }
            else { try exec("INSERT OR REPLACE INTO upload VALUES(?, ?)", [made, detail.ref]) }
            return made
        }
        return try id ?? numbers("SELECT last_insert_rowid()")[0]
    }
    private func drop(_ detail: Detail) throws {
        let table = detail.kind == .step ? "item" : detail.kind.rawValue
        if detail.kind == .step { try exec("DELETE FROM waits WHERE id = ?", [detail.id]) }
        try exec("DELETE FROM \(table) WHERE \(detail.kind == .agent ? "item" : "id") = ?", [detail.id])
    }

    // MARK: Contents of files

    func uploaded(_ file: Int64, as ref: String) throws {
        try exec("INSERT OR REPLACE INTO upload VALUES(?, ?)", [file, ref])
        try exec("DELETE FROM piece WHERE file = ?", [file])
    }
    func uploaded(_ file: Int64, piece: Int, as ref: String) throws { try exec("INSERT OR REPLACE INTO piece VALUES(?, ?, ?)", [file, piece, ref]) }
    func pieces(_ file: Int64) throws -> [Int: String] {
        var found: [Int: String] = [:]
        try query("SELECT at, ref FROM piece WHERE file = ?", [file]) { found[Int($0.number(0))] = $0.text(1) }
        return found
    }
    /// Files that are too large for one upload and wait to go in pieces, newest first.
    func large(over size: Int, upTo most: Int) throws -> [Attachment] {
        let waiting = Set(try numbers("SELECT id FROM upload WHERE ref = ''")).subtracting(try shelved())
        return try files().values.flatMap { $0 }.filter { waiting.contains($0.id) && $0.size > size && $0.size <= most && FileManager.default.fileExists(atPath: $0.path) }.sorted { $0.id > $1.id }
    }
    /// Files of tasks that were archived before `time`. A subtask goes with its task.
    private func shelved(before time: Int64 = .max) throws -> Set<Int64> {
        Set(try numbers("SELECT f.id FROM file f JOIN item i ON i.id = f.item LEFT JOIN item t ON t.id = i.parent AND NOT t.heading WHERE coalesce(t.archived, i.archived) < ?", [time]))
    }
    /// poco lets go of the files of archived tasks once this device has them whole. The day in between spares an undo the upload.
    /// A file that is let go looks like one that was never sent, so it goes there again when its task comes back.
    func release() throws {
        let old = try shelved(before: now - 86_400)
        if old.isEmpty { return }
        for file in try files().values.joined() where old.contains(file.id) {
            guard let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64, size == file.size else { continue }
            try exec("DELETE FROM upload WHERE id = ? AND ref <> ''", [file.id])
            try exec("DELETE FROM piece WHERE file = ?", [file.id])
        }
    }
    /// Hands over what lies in the folder and belongs to no task, and large files that were loaded over 30 days ago and that poco still has.
    /// Only for the start of the app, when there is nothing to undo.
    func sweep(_ discard: (URL) throws -> Void) throws {
        let refs = Set(try numbers("SELECT id FROM upload WHERE ref <> ''")), keys: Set<URLResourceKey> = [.attributeModificationDateKey, .isExcludedFromBackupKey]
        let known = Dictionary(try files().values.joined().map { ("\($0.item)/\($0.url.lastPathComponent)", $0.id) }) { $1 }
        for place in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where Int64(place.lastPathComponent) != nil {
            for url in (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: Array(keys))) ?? [] {
                guard let values = try? url.resourceValues(forKeys: keys), let changed = values.attributeModificationDate else { continue }
                let age = clock().timeIntervalSince(changed), name = url.lastPathComponent
                let id = known["\(place.lastPathComponent)/\(name)"] ?? known["\(place.lastPathComponent)/\(name.hasSuffix(".part") ? String(name.dropLast(5)) : name)"]
                // The command line may be adding a file right now.
                if id == nil ? age > 86_400 : values.isExcludedFromBackup == true && refs.contains(id!) && age > 30 * 86_400 { try? discard(url) }
            }
        }
    }
    /// Files whose content poco does not have yet.
    func unuploaded() throws -> [Attachment] {
        let known = Set(try numbers("SELECT id FROM upload")).union(try shelved())
        return try files().values.flatMap { $0 }.filter { !known.contains($0.id) }
    }
    /// Files whose content is in poco but not here.
    func missing() throws -> [(file: Attachment, ref: String)] {
        var refs: [Int64: String] = [:]
        try query("SELECT id, ref FROM upload WHERE ref <> ''") { refs[$0.number(0)] = $0.text(1) }
        return try files().values.flatMap { $0 }.compactMap { file in refs[file.id].flatMap { FileManager.default.fileExists(atPath: file.path) ? nil : (file, $0) } }
    }
}
