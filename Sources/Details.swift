import Foundation

/// A file that belongs to a task. Logbook keeps its own copy, so it still opens after the original is moved.
struct Attachment: Equatable {
    let id: Int64, item: Int64
    var name: String, path: String, size: Int64
    /// Handed in by an agent, not added by the user.
    var result: Bool
    var url: URL { URL(fileURLWithPath: path) }
}

/// The agent that got a copy of the task, and what it said last.
struct Agent: Equatable {
    enum State: String { case waiting, working, question, result }
    let item: Int64
    var code: String, who: String?, state: State, reported: Int64?, looked: Bool
    /// How long an agent may be silent before its task counts as waiting again.
    static let patience: Int64 = 30 * 60

    var name: String { who.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "the agent" }
    func shown(at now: Int64 = Int64(Date().timeIntervalSince1970)) -> State {
        state == .working && now - (reported ?? 0) > Self.patience ? .waiting : state
    }
    /// Stands in place of an agent when the user keeps the task.
    static let me = "me"
    /// Who has to act next.
    var turn: Turn { state == .question || state == .result ? .yours : who == Self.me ? .open : .agents }
    /// What it says in one line, under its task.
    func line(_ said: Report?, at now: Int64) -> String {
        let text = said.map { $0.text.split(whereSeparator: \.isNewline).joined(separator: " ") }
        switch shown(at: now) {
        case .question, .result: return text ?? ""
        case .working: return said?.kind == .answer ? "Has your answer" : text ?? "Works on it"
        case .waiting where state == .working && reported != nil: return "Silent since \(When.full(reported!))"
        case .waiting: return "Waits for \(name)"
        }
    }
}

/// Whose turn it is with a task. The first page is sorted by it.
enum Turn: CaseIterable {
    case yours, agents, open
    var name: String { switch self { case .yours: "Your turn"; case .agents: "With agents"; case .open: "Not handed over" } }
}

/// A stretch in which an agent worked, and how it ended.
struct Work: Equatable { let item: Int64, who: String?, start: Int64, stop: Int64, end: Report.Kind }

struct Report: Equatable {
    enum Kind: String { case status, question, answer, result }
    let id: Int64, kind: Kind, text: String, created: Int64
}

/// Descriptions, files and agents live in their own tables. poco holds them all in one (Sync.swift).
/// ponytail: rows of deleted tasks stay, because undo brings the task back. Their files stay until the next start (`sweep`).
extension Store {
    static let detailSchema = """
        CREATE TABLE IF NOT EXISTS note(id INTEGER PRIMARY KEY, text TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS file(
            id INTEGER PRIMARY KEY AUTOINCREMENT, item INTEGER NOT NULL, name TEXT NOT NULL, path TEXT NOT NULL, size INTEGER NOT NULL, result INTEGER NOT NULL DEFAULT 0);
        CREATE INDEX IF NOT EXISTS file_item ON file(item);
        CREATE TABLE IF NOT EXISTS agent(
            item INTEGER PRIMARY KEY, code TEXT NOT NULL UNIQUE, who TEXT, state TEXT NOT NULL, reported INTEGER, looked INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS report(
            id INTEGER PRIMARY KEY AUTOINCREMENT, item INTEGER NOT NULL, kind TEXT NOT NULL, text TEXT NOT NULL, created INTEGER NOT NULL DEFAULT (unixepoch()));
        CREATE INDEX IF NOT EXISTS report_item ON report(item);
        -- Subtasks that start only once every subtask before them is done.
        CREATE TABLE IF NOT EXISTS waits(id INTEGER PRIMARY KEY);
        """
    /// Undo covers what the user writes, not what an agent reports.
    static let detailTriggers = """
        CREATE TEMP TRIGGER note_insert AFTER INSERT ON main.note BEGIN INSERT INTO inverse VALUES('DELETE FROM note WHERE id=' || new.id); END;
        CREATE TEMP TRIGGER note_update AFTER UPDATE ON main.note BEGIN INSERT INTO inverse VALUES('UPDATE note SET text=' || quote(old.text) || ' WHERE id=' || old.id); END;
        CREATE TEMP TRIGGER note_delete AFTER DELETE ON main.note BEGIN INSERT INTO inverse VALUES('INSERT INTO note VALUES(' || old.id || ',' || quote(old.text) || ')'); END;
        CREATE TEMP TRIGGER file_insert AFTER INSERT ON main.file WHEN NOT new.result BEGIN INSERT INTO inverse VALUES('DELETE FROM file WHERE id=' || new.id); END;
        CREATE TEMP TRIGGER file_delete AFTER DELETE ON main.file BEGIN
            INSERT INTO inverse VALUES('INSERT INTO file VALUES(' || old.id || ',' || old.item || ',' || quote(old.name) || ',' || quote(old.path) || ',' || old.size || ',' || old.result || ')'); END;
        CREATE TEMP TRIGGER waits_insert AFTER INSERT ON main.waits BEGIN INSERT INTO inverse VALUES('DELETE FROM waits WHERE id=' || new.id); END;
        CREATE TEMP TRIGGER waits_delete AFTER DELETE ON main.waits BEGIN INSERT INTO inverse VALUES('INSERT INTO waits VALUES(' || old.id || ')'); END;
        """

    // MARK: Reading

    func notes() throws -> [Int64: String] {
        var found: [Int64: String] = [:]
        try query("SELECT id, text FROM note") { found[$0.number(0)] = $0.text(1) }
        return found
    }
    func files() throws -> [Int64: [Attachment]] {
        var found: [Attachment] = []
        try query("SELECT id, item, name, path, size, result FROM file ORDER BY id") {
            let item = $0.number(1)
            var path = $0.text(3) ?? ""
            // An iPhone gives the app another folder with every update.
            if !path.hasPrefix(folder.path) { path = folder.appendingPathComponent("\(item)/\((path as NSString).lastPathComponent)").path }
            found.append(Attachment(id: $0.number(0), item: item, name: $0.text(2) ?? "", path: path, size: $0.number(4), result: $0.number(5) == 1))
        }
        return Dictionary(grouping: found, by: \.item)
    }
    func agents() throws -> [Int64: Agent] {
        Dictionary(uniqueKeysWithValues: try agents("1").map { ($0.item, $0) })
    }
    private func agents(_ condition: String, _ values: [Any?] = []) throws -> [Agent] {
        var found: [Agent] = []
        try query("SELECT item, code, who, state, reported, looked FROM agent WHERE \(condition)", values) {
            let reported = $0.number(4)
            found.append(Agent(item: $0.number(0), code: $0.text(1) ?? "", who: $0.text(2), state: $0.text(3).flatMap(Agent.State.init) ?? .waiting,
                               reported: reported == 0 ? nil : reported, looked: $0.number(5) == 1))
        }
        return found
    }
    func reports(_ item: Int64) throws -> [Report] {
        var found: [Report] = []
        try query("SELECT id, kind, text, created FROM report WHERE item = ? ORDER BY created, id", [item]) {
            found.append(Report(id: $0.number(0), kind: $0.text(1).flatMap(Report.Kind.init) ?? .status, text: $0.text(2) ?? "", created: $0.number(3)))
        }
        return found
    }

    /// The newest report of every task.
    func said() throws -> [Int64: Report] {
        var found: [Int64: Report] = [:]
        try query("SELECT id, kind, text, created, item FROM report ORDER BY created, id") {
            found[$0.number(4)] = Report(id: $0.number(0), kind: $0.text(1).flatMap(Report.Kind.init) ?? .status, text: $0.text(2) ?? "", created: $0.number(3))
        }
        return found
    }
    /// What agents did between two times. A stretch ends with a question or a result, or after a long silence.
    func work(_ from: Int64, _ to: Int64) throws -> [Work] {
        let agents = try agents()
        var found: [Work] = [], open: [Int64: Work] = [:]
        try query("SELECT item, kind, created FROM report WHERE created >= ? AND created < ? ORDER BY created, id", [from, to]) {
            let item = $0.number(0), kind = $0.text(1).flatMap(Report.Kind.init) ?? .status, time = $0.number(2)
            if let old = open[item], time - old.stop > Agent.patience { found.append(old); open[item] = nil }
            let start = open[item]?.start ?? time, now = Work(item: item, who: agents[item]?.who, start: start, stop: time, end: kind)
            if kind == .question || kind == .result { found.append(now); open[item] = nil } else { open[item] = now }
        }
        return (found + open.values).sorted { ($0.start, $0.item) < ($1.start, $1.item) }
    }

    // MARK: Writing

    /// An empty text removes the description.
    func describe(_ id: Int64, _ text: String) throws {
        _ = try item(id)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), old = try notes()[id] ?? ""
        if text == old { return }
        try change {
            if text.isEmpty { try exec("DELETE FROM note WHERE id = ?", [id]) }
            else if old.isEmpty { try exec("INSERT INTO note VALUES(?, ?)", [id, text]) }
            else { try exec("UPDATE note SET text = ? WHERE id = ?", [text, id]) }
        }
    }
    @discardableResult
    func attach(_ urls: [URL], to id: Int64, result: Bool = false) throws -> [Int64] {
        guard try !item(id).heading else { throw Failure("Only tasks can hold files.") }
        let copies = try urls.map { try copy($0, id) }
        return try change {
            try copies.map { copy in
                let size = (try? copy.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                try exec("INSERT INTO file(item, name, path, size, result) VALUES(?, ?, ?, ?, ?)", [id, copy.lastPathComponent, copy.path, size, result ? 1 : 0])
                return try numbers("SELECT last_insert_rowid()")[0]
            }
        }
    }
    /// The copy stays on disk, so undo can bring the file back.
    func detach(_ file: Int64) throws { try change { try exec("DELETE FROM file WHERE id = ?", [file]) } }

    private func copy(_ source: URL, _ id: Int64) throws -> URL {
        guard let kind = try? source.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { throw Failure("No file \(source.path).") }
        if kind.isDirectory == true && kind.isPackage != true { throw Failure("\(source.lastPathComponent) is a folder. Add its files instead.") }
        let target = try free(source.lastPathComponent, id)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }
    /// A place in the folder of the entry that no file has, not even one that is still on its way.
    func free(_ file: String, _ id: Int64) throws -> URL {
        let folder = folder.appendingPathComponent("\(id)"), name = (file as NSString).deletingPathExtension, end = (file as NSString).pathExtension
        let taken = Set(try files()[id]?.map(\.path) ?? [])
        var target = folder.appendingPathComponent(file), number = 2
        while taken.contains(target.path) || FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name) \(number)" + (end.isEmpty ? "" : ".\(end)"))
            number += 1
        }
        return target
    }

    // MARK: Agents

    /// The whole task as one text for an agent, with the listener ID it reports to. Copying again keeps the ID.
    func brief(_ id: Int64) throws -> String {
        let item = try item(id), files = try files()[id] ?? [], last = try reports(id).last { $0.kind == .result }
        let task = try item.parent.map { try self.item($0) }.flatMap { $0.heading ? nil : $0 }, steps = try task == nil ? steps(id) : []
        let project = try (task ?? item).parent.map { try self.item($0).text } ?? "Inbox"
        var parts = ["# \(item.text)\n" + (task.map { "Subtask of: \($0.text)\n" } ?? "") + "Project: \(project)"]
        if let task, let note = try notes()[task.id] { parts.append("About the whole task:\n\(note)") }
        if let note = try notes()[id] { parts.append(note) }
        func list(_ files: [Attachment]) -> String { files.map { "\n- \($0.path)" }.joined() }
        let mine = files.filter { !$0.result }, results = files.filter(\.result)
        if !mine.isEmpty { parts.append("Files:" + list(mine)) }
        if let last { parts.append("Result of the last round:\n\(last.text)" + list(results)) }
        // What was written after a result asks for changes.
        let wishes = try last.map { last in try reports(id).drop { $0 != last }.filter { $0.kind == .answer }.map(\.text) } ?? []
        if !wishes.isEmpty { parts.append("What to change:\n" + wishes.joined(separator: "\n")) }
        if !steps.isEmpty {
            let codes = try agents(), waits = try waits()
            parts.append("Subtasks:" + steps.map { "\n- [\($0.done == nil ? " " : "x")] \($0.text)" + (waits.contains($0.id) ? ", waits for the ones before" : "") + (codes[$0.id].map { " (\($0.code))" } ?? "") }.joined())
        }
        if let agent = try agents("item = ? AND state = 'result'", [id]).first { try quietly { try exec("UPDATE agent SET state = 'waiting' WHERE item = ?", [agent.item]) } }
        let code = try listen(id)
        parts.append("""
            Logbook listener: \(code)
            Say who you are, report each step, ask if something is unclear, and hand in the result:
            logbook status \(code) --as <claude|codex> "what you are doing"
            logbook ask \(code) "your question"
            logbook result \(code) "short summary" --file <path>
            `ask` waits for the answer and prints it. If it is cut off, `logbook answer \(code)` goes on waiting.
            If the command is not found, use ~/.local/bin/logbook.
            """)
        if task == nil {
            parts.append("""
                If the work has parts, split it into subtasks. Each gets its own listener ID, so other agents can take them one after another or side by side:
                logbook sub \(code) "part" [--wait]   --wait: starts once every subtask before it is done
                logbook steps \(code)                 the subtasks, which can start now, and their listener IDs
                logbook brief <listener ID>          one subtask as text for another agent
                A result on a subtask ticks it. The task itself stays for the user.
                """)
        }
        return parts.joined(separator: "\n\n")
    }
    /// The listener ID of a task, made on first use.
    func listen(_ id: Int64) throws -> String {
        if let agent = try agents("item = ?", [id]).first { return agent.code }
        let letters = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
        var code: String
        repeat { code = "LB-" + String((0..<4).map { _ in letters.randomElement()! }) } while try !agents("code = ?", [code]).isEmpty
        try quietly { try exec("INSERT INTO agent(item, code, state) VALUES(?, ?, 'waiting')", [id, code]) }
        return code
    }
    /// Notes who gets the task. Nothing starts by itself yet: the agent takes it with the brief.
    func hand(_ id: Int64, to who: String) throws {
        let code = try listen(id)
        try quietly { try exec("UPDATE agent SET who = ?, state = 'waiting', reported = CASE WHEN ? = '\(Agent.me)' THEN NULL ELSE reported END WHERE code = ?", [who, who, code]) }
    }
    /// Asks for another round after a result.
    func sendBack(_ id: Int64, _ text: String) throws {
        guard let agent = try agents("item = ?", [id]).first, agent.state == .result else { throw Failure("There is no result to send back.") }
        try report(agent.code, .answer, text)
        try quietly { try exec("UPDATE agent SET state = 'waiting' WHERE item = ?", [id]) }
    }
    /// The code opens this one task and nothing else.
    func agent(_ code: String) throws -> Agent {
        guard let agent = try agents("code = ?", [code.uppercased()]).first, try !numbers("SELECT id FROM item WHERE id = ?", [agent.item]).isEmpty else {
            throw Failure("No task listens to \(code).")
        }
        return agent
    }
    @discardableResult
    func report(_ code: String, _ kind: Report.Kind, _ text: String, as who: String? = nil, files: [URL] = []) throws -> Int64 {
        let agent = try agent(code), text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure("The text is empty.") }
        try attach(files, to: agent.item, result: true)
        return try quietly {
            try exec("INSERT INTO report(item, kind, text) VALUES(?, ?, ?)", [agent.item, kind.rawValue, text])
            let id = try numbers("SELECT last_insert_rowid()")[0]
            let state: Agent.State = kind == .question ? .question : kind == .result ? .result : .working
            try exec("UPDATE agent SET state = ?, who = coalesce(?, nullif(who, '\(Agent.me)')), reported = unixepoch(), looked = 0 WHERE item = ?", [state.rawValue, who?.lowercased(), agent.item])
            if kind == .result { try exec("UPDATE item SET done = coalesce(done, \(now)) WHERE id = ? AND NOT \(Self.topLevel)", [agent.item]); try settle() }
            return id
        }
    }
    /// The user's answer to the open question. The waiting command picks it up.
    func answer(_ id: Int64, _ text: String) throws {
        guard let agent = try agents("item = ?", [id]).first, agent.state == .question else { throw Failure("There is no open question.") }
        try report(agent.code, .answer, text)
    }
    /// The answer to the last question, once there is one.
    func answer(for code: String) throws -> String? {
        let reports = try reports(try agent(code).item)
        guard let asked = reports.lastIndex(where: { $0.kind == .question }) else { throw Failure("\(code) has asked nothing.") }
        return reports[asked...].first { $0.kind == .answer }?.text
    }
    func look(_ id: Int64) throws { try exec("UPDATE agent SET looked = 1 WHERE item = ? AND state = 'result' AND NOT looked", [id]) }
    /// Whether an open task has a question or a result that was not looked at.
    func calls() throws -> Bool {
        try numbers("SELECT count(*) FROM agent a JOIN item i ON i.id = a.item WHERE i.done IS NULL AND i.archived IS NULL AND (a.state = 'question' OR a.state = 'result' AND NOT a.looked)")[0] > 0
    }

    // MARK: Subtasks

    /// A subtask is an entry whose parent is a task. One level deep.
    @discardableResult
    func add(_ text: String, under id: Int64, waits: Bool = false) throws -> Int64 {
        let text = try clean(text), task = try item(id)
        guard !task.heading, task.archived == nil else { throw Failure("Entry \(id) is not an open task.") }
        guard try task.parent.map({ try item($0).heading }) ?? true else { throw Failure("A subtask has no subtasks of its own.") }
        return try change {
            try exec("INSERT INTO item(text, parent, pos) VALUES(?, ?, (SELECT coalesce(max(pos), 0) + 1 FROM item))", [text, id])
            let made = try numbers("SELECT last_insert_rowid()")[0]
            if waits { try exec("INSERT INTO waits VALUES(?)", [made]) }
            return made
        }
    }
    func steps(_ id: Int64) throws -> [Item] { try item(id).heading ? [] : items("parent = ? ORDER BY pos, id", [id]) }
    func waits() throws -> Set<Int64> { Set(try numbers("SELECT id FROM waits")) }
    /// Whether a subtask waits for the ones before it, or starts at once.
    func wait(_ id: Int64, _ on: Bool) throws {
        guard try !numbers("SELECT id FROM item WHERE id = ? AND NOT \(Self.topLevel)", [id]).isEmpty else { throw Failure("Only subtasks wait.") }
        try change { try exec(on ? "INSERT OR IGNORE INTO waits VALUES(?)" : "DELETE FROM waits WHERE id = ?", [id]) }
    }
    /// The open subtasks that can start now: all but those that wait while one before them is still open.
    static func ready(_ steps: [Item], _ waits: Set<Int64>) -> Set<Int64> {
        var ready: Set<Int64> = [], before = false
        for step in steps where step.done == nil {
            if !before || !waits.contains(step.id) { ready.insert(step.id) }
            before = true
        }
        return ready
    }
}
