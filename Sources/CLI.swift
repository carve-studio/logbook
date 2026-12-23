import Foundation

private let usage = """
    usage: logbook [command]
      list [--json]                    open tasks by project (default)
      log [--from DATE] [--to DATE] [--json]
                                       archived tasks by day, newest first
      search WORDS... [--json]         open and archived tasks, every word must match
      add TEXT [--to PROJECT]          add a task, to the inbox by default
      project NAME                     add a project
      edit ID TEXT                     replace the text
      move ID PROJECT|inbox            move a task
      done ID...                       tick tasks
      reopen ID...                     untick, or take back from the archive
      archive                          archive all ticked tasks
      rm ID...                         delete; tasks of a deleted project go to the inbox
      sub TASK [--wait] TEXT           add a subtask; --wait starts it once the ones before are done
      steps TASK                       subtasks, which can start now, and their listener IDs
      brief TASK                       the whole task as text for an agent, with its listener ID
    For agents that got a copied task, with its listener ID:
      status LB-ID [--as NAME] TEXT    report what you are doing
      ask LB-ID [--as NAME] TEXT       ask the user, wait, print the answer
      answer LB-ID                     go on waiting for the answer
      result LB-ID [--as NAME] TEXT [--file PATH]...
                                       hand in the result
    PROJECT is a name or an ID. TASK is an ID or a listener ID. DATE is YYYY-MM-DD.
    """

func cli(_ arguments: [String]) -> Int32 {
    do {
        try run(arguments)
        return 0
    } catch {
        FileHandle.standardError.write(Data("logbook: \(error.localizedDescription)\n".utf8))
        return 1
    }
}

private func run(_ arguments: [String]) throws {
    var words = arguments
    let command = words.isEmpty ? "list" : words.removeFirst()
    if ["help", "--help", "-h"].contains(command) { return print(usage) }

    func option(_ name: String) throws -> String? {
        guard let at = words.firstIndex(of: name) else { return nil }
        guard words.indices.contains(at + 1) else { throw Failure("\(name) needs a value.") }
        defer { words.removeSubrange(at...at + 1) }
        return words[at + 1]
    }
    func flag(_ name: String) -> Bool {
        guard let at = words.firstIndex(of: name) else { return false }
        words.remove(at: at)
        return true
    }
    func text() throws -> String {
        let text = words.joined(separator: " ")
        guard !text.isEmpty else { throw Failure("\(command) needs a text.") }
        return text
    }
    func id(_ word: String) throws -> Int64 {
        guard let id = Int64(word) else { throw Failure("\(word) is not an entry ID.") }
        return id
    }
    func ids() throws -> [Int64] {
        guard !words.isEmpty else { throw Failure("\(command) needs an entry ID.") }
        return try words.map(id)
    }

    let store = try Store()
    func project(_ name: String) throws -> Int64? {
        if name.lowercased() == "inbox" { return nil }
        let open = try store.headings().filter { $0.archived == nil }
        let found = open.filter { $0.text.compare(name, options: .caseInsensitive) == .orderedSame }
        if found.count == 1 { return found[0].id }
        if let match = open.first(where: { String($0.id) == name }) { return match.id }
        throw Failure(found.isEmpty ? "No project \"\(name)\". Projects: \(open.map(\.text).joined(separator: ", "))"
                                    : "Several projects are named \"\(name)\". Use the ID: \(found.map { String($0.id) }.joined(separator: ", "))")
    }
    func wrote(_ ids: [Int64]) throws {
        for id in ids { show(try store.item(id)) }
        DistributedNotificationCenter.default().postNotificationName(Store.changed, object: nil, userInfo: nil, deliverImmediately: true)
    }

    switch command {
    case "list":
        let json = flag("--json"), items = try store.open()
        if json { return try dump(items) }
        for project in [nil] + items.filter(\.heading).map(Optional.some) {
            let tasks = items.filter { !$0.heading && $0.parent == project?.id }
            if project == nil && tasks.isEmpty { continue }
            print(project.map { "# \($0.text) (\($0.id))" } ?? "# Inbox")
            for task in tasks {
                show(task)
                for step in items.filter({ $0.parent == task.id }) { print("  ", terminator: ""); show(step) }
            }
        }
    case "log":
        let json = flag("--json")
        let from = try option("--from").map { try day($0) } ?? 0, to = try option("--to").map { try day($0, after: 1) } ?? .max
        let items = try store.log(from: from, to: to, limit: -1)
        if json { return try dump(items) }
        let names = Dictionary(uniqueKeysWithValues: try store.headings().map { ($0.id, $0.text) })
        var current = ""
        for item in items {
            let date = days.string(from: Date(timeIntervalSince1970: Double(item.done ?? item.archived!)))
            if date != current { current = date; print("# \(date)") }
            show(item, item.parent.flatMap { names[$0] })
        }
    case "search":
        let json = flag("--json"), terms = try text().split(separator: " ").map(String.init)
        let open = try store.open().filter { item in terms.allSatisfy { item.text.localizedCaseInsensitiveContains($0) } }
        let items = open + (try store.log(words: terms, limit: -1))
        if json { try dump(items) } else { items.forEach { show($0) } }
    case "add":
        let parent = try option("--to").flatMap { try project($0) }
        try wrote([try store.add(try text(), to: parent)])
    case "project": try wrote([try store.add(try text(), heading: true)])
    case "edit":
        guard words.count > 1 else { throw Failure("edit needs an entry ID and a text.") }
        let target = try id(words.removeFirst())
        try store.edit(target, try text())
        try wrote([target])
    case "move":
        guard words.count > 1 else { throw Failure("move needs an entry ID and a project.") }
        let target = try id(words.removeFirst())
        try store.move(target, to: try project(try text()))
        try wrote([target])
    case "done", "reopen":
        let targets = try ids()
        for target in targets {
            let item = try store.item(target)
            if item.heading { throw Failure("Entry \(target) is a project.") }
            if (item.done == nil) == (command == "done") { try store.toggle(target) }
        }
        try wrote(targets)
    case "archive":
        print("archived \(try store.archive())")
        try wrote([])
    case "rm":
        for target in try ids() { try store.delete(target); print("deleted \(target)") }
        try wrote([])
    case "sub", "steps", "brief":
        guard !words.isEmpty else { throw Failure("\(command) needs a task.") }
        let word = words.removeFirst(), listener = word.uppercased().hasPrefix("LB-")
        let task = try listener ? store.agent(word).item : id(word)
        switch command {
        case "sub":
            let waits = flag("--wait"), made = try store.add(try text(), under: task, waits: waits)
            // An agent that splits its work gets only the listener ID, to hand the part on.
            if listener { print(try store.listen(made)); try wrote([]) } else { try wrote([made]) }
        case "steps":
            let steps = try store.steps(task), waits = try store.waits(), ready = Store.ready(steps, waits), agents = try store.agents()
            if steps.isEmpty { return print("no subtasks") }
            for step in steps {
                let code = try step.done == nil && listener ? store.listen(step.id) : agents[step.id]?.code
                let state = step.done != nil ? "done" : agents[step.id].map { $0.shown() == .question ? "asks" : $0.shown() == .working ? "working" : nil } ?? nil
                print("- [\(step.done == nil ? " " : "x")] \(step.text) (\(step.id))" + (code.map { " \($0)" } ?? "") + " " + (state ?? (ready.contains(step.id) ? "ready" : "waits")))
            }
        default: print(try store.brief(task))
        }
        // Listener IDs are made on first use, the app shows them.
        if command != "sub" { try wrote([]) }
    case "status", "ask", "result", "answer":
        guard !words.isEmpty else { throw Failure("\(command) needs a listener ID.") }
        let code = words.removeFirst(), who = try option("--as")
        var files: [URL] = []
        while command == "result", let path = try option("--file") { files.append(URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)) }
        if command != "answer" {
            try store.report(code, command == "ask" ? .question : command == "result" ? .result : .status, try text(), as: who, files: files)
            try wrote([])
        }
        if command == "status" || command == "result" { return print("reported") }
        // The app writes the answer into the same file.
        while true {
            if let answer = try store.answer(for: code) { return print(answer) }
            Thread.sleep(forTimeInterval: 0.5)
        }
    default: throw Failure("unknown command \"\(command)\"\n\(usage)")
    }
}

private let days: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.isLenient = false
    return formatter
}()
private func day(_ text: String, after: Int = 0) throws -> Int64 {
    guard let date = days.date(from: text), let end = Calendar.current.date(byAdding: .day, value: after, to: date) else {
        throw Failure("\(text) is not a date like 2026-12-31.")
    }
    return Int64(end.timeIntervalSince1970)
}
private func show(_ item: Item) { show(item, nil) }
private func show(_ item: Item, _ project: String?) {
    print(item.heading ? "# \(item.text) (\(item.id))" : "- [\(item.done == nil ? " " : "x")] \(item.text) (\(item.id))" + (project.map { " in \($0)" } ?? ""))
}
private func dump(_ items: [Item]) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(items), as: UTF8.self))
}
