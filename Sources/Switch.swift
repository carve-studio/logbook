import Foundation

struct Row: Equatable {
    /// `title` heads the page, `crumb` leads back from an open task, `project` is a line in All, `target` a place to move to.
    enum Kind: Equatable { case title, crumb, project, task, log, day, target, detail }
    /// What is inside a task.
    enum Detail: Equatable {
        case note(String)
        case file(Attachment, last: Bool)
        case step(Report, Agent?, last: Bool)
        case question(Report, Agent)
        case result(Report, Agent)
    }
    /// Whether a double click opens it as a sheet.
    var opens: Bool { kind == .task && !large }
    /// The inbox and the archive are lines without an entry of their own.
    static let inbox: Int64 = 0, log: Int64 = -1
    var kind: Kind
    var item: Item?
    var title: String
    /// The digit that selects this line, or moves a task here.
    var number: Int?
    /// Whether the tasks of a project are only points. Nil for a row that cannot fold.
    var folded: Bool?
    /// The open tasks of a folded project, true for one that has a time.
    var points: [Bool] = []
    /// The task that a detail belongs to.
    var owner: Int64?
    var detail: Detail?
    /// Whether the task has something inside, and whether it has a time.
    var full = false, timed = false, agent: Agent?
    /// A subtask that waits for the ones before it.
    var later = false
    /// The open task as the heading of its page, and a task in a list of several projects.
    var large = false, tight = false
    /// A subtask on the sheet of its task.
    var inner = false
    /// Whether its text is being written right now.
    var written = false
    /// What the agent says, below the task.
    var hint = ""
    /// Whether it stands on the sheet of the open task.
    var isOnSheet: Bool { large || inner || kind == .detail }
    var file: Attachment? { if case .file(let file, _) = detail { return file } else { return nil } }
    var id: Int64? { item?.id ?? (kind == .project ? Self.inbox : kind == .log ? Self.log : nil) }
    /// Whether the keys can stop here.
    var selectable: Bool { kind == .task || kind == .project || kind == .log || kind == .title && item != nil }
    /// Tells rows apart from one state of the list to the next.
    var name: String {
        switch detail {
        case .note: return "note \(owner ?? 0)"
        case .file(let file, _): return "file \(file.id)"
        case .step(let report, _, _), .question(let report, _), .result(let report, _): return "report \(report.id)"
        case nil: return kind == .task ? "\(item?.id ?? 0)" : kind == .title || kind == .crumb ? "head" : "\(kind) \(kind == .day ? title : "\(item?.id ?? 0)")"
        }
    }
}

/// The keyboard: one bar that either writes tasks or acts on the selected line.
final class Switch {
    enum Mode: Equatable { case writing, acting, focusing, choosing, editing(Int64), moving(Int64), describing(Int64), answering(Int64), timing(Int64)
        /// Writes what should change in a result.
        case returning(Int64)
        /// The keys act on the calendar, name an entry of it, or write its time.
        case visiting, titling, retiming
    }
    enum Key: Equatable { case enter, tab, backtab, escape, up, down, optionUp, optionDown, shiftUp, shiftDown, left, right, optionLeft, optionRight, delete, letter(Character) }
    /// A text of the user that is written where it stands.
    enum Field: Equatable { case name(Int64), note(Int64) }
    /// Where you are. A group is a project, or the inbox without one.
    enum Page: Equatable { case all, group(Int64?), archive }

    let store: Store
    private(set) var mode = Mode.writing
    private(set) var rows: [Row] = []
    private(set) var selected: Int64? { didSet { file = nil } }
    /// The selected file inside the open task.
    private(set) var file: Int64?
    private(set) var page = Page.all
    /// The task whose inside fills the page.
    private(set) var inside: Int64?
    var error: String?
    /// What the last key did, for actions that the list alone does not show.
    enum News: Equatable { case said(String, undo: Bool), copied, moved(String), ticked, nudged }
    private(set) var news: News?
    private(set) var helping = false
    private var notes: [Int64: String] = [:], files: [Int64: [Attachment]] = [:], agents: [Int64: Agent] = [:], later: [Int64: String] = [:], reported: [Int64: Report] = [:]
    /// The subtasks of each task, and those that wait for the ones before.
    private var steps: [Int64: [Item]] = [:], waits: Set<Int64> = []
    private var draft = "", edit = ""
    /// What was open before the description was written. Esc goes back there.
    private var origin: Int64?
    private var items: [Item] = [], folded: Set<Int64> = []
    private(set) var icons: [Int64: String] = [:]

    // Time.
    /// Whether the calendar is open next to the list.
    private(set) var planning = false
    private(set) var blocks: [Int64: [Block]] = [:]
    /// What is selected in the calendar, and the time where the keys stand.
    private(set) var spot: Spot?, moment: Int64 = 0
    /// Free time that waits for a name.
    private(set) var slot: Range<Int64>?
    /// An appointment with others. Only a second key deletes it.
    private(set) var asked: Event?
    /// The appointments of the Mac.
    var diary: Diary?
    /// Time that has just become free. It stays outlined until the next key.
    private(set) var freed: [Range<Int64>] = []
    private(set) var focus: Focus?
    var lengths = Focus.Lengths()
    /// The calendars to choose from, while it is still open where blocks are saved.
    var offers: () -> [String]? = { nil }
    var chose: (Int) -> Void = { _ in }
    private(set) var choices: [String] = [], choice = 0
    /// Who can get a task, and who got the last one.
    static let givers = ["claude", "codex", Agent.me]
    var giver = "claude"
    /// The task that waits for a choice of who gets it. Without one the choice is a calendar.
    private(set) var handing: Int64?
    /// Text for the clipboard. The app takes it from here.
    var passed: String?

    init(_ store: Store) { self.store = store; reload() }

    /// What an action can change, to tell afterwards what it did.
    struct State: Equatable {
        var items: [Item], archived: Int, folded: Set<Int64>, mode: Mode, selected: Int64?, page: Page, inside: Int64?, error: String?
        var notes: [Int64: String], files: Int, file: Int64?, helping: Bool, planning: Bool, blocks: [Int64: [Block]], focus: Int64?, choice: Int, spot: Spot?
    }
    var state: State {
        State(items: items, archived: (try? store.archivedCount()) ?? 0, folded: folded, mode: mode, selected: selected, page: page, inside: inside, error: error,
              notes: notes, files: files.values.reduce(0) { $0 + $1.count }, file: file, helping: helping, planning: planning, blocks: blocks, focus: focus?.item, choice: choice, spot: spot)
    }

    /// The text in the bar. A draft that starts with "/" filters the list.
    var text: String {
        get { mode == .writing || !takesText ? draft : edit }
        set {
            if mode != .writing && takesText {
                edit = newValue
                if let written { write(into: &rows[written]) }
                return
            }
            let filtered = draft.hasPrefix("/") || newValue.hasPrefix("/")
            draft = newValue
            if filtered { if newValue.hasPrefix("/") { inside = nil }; reload() }
        }
    }
    var takesText: Bool { switch mode { case .writing, .editing, .describing, .answering, .returning, .timing, .titling, .retiming: true; default: false } }
    /// Text with line breaks, in its own editor.
    var takesLines: Bool { switch mode { case .answering, .returning: true; default: false } }
    /// The text that is written in the list instead of the bar.
    var field: Field? { switch mode { case .editing(let id): .name(id); case .describing(let id): .note(id); default: nil } }
    var written: Int? { field.flatMap { field in rows.firstIndex { Self.field($0) == field } } }
    /// The text of a row that the user can change. Nil for what others wrote.
    static func field(_ row: Row) -> Field? {
        if case .note = row.detail { return row.owner.map(Field.note) }
        return row.selectable ? row.item.map { .name($0.id) } : nil
    }
    /// All texts of the page from top to bottom. A sheet always has a place for a description.
    private var fields: [Field] {
        var all = rows.compactMap(Self.field)
        if let inside, !all.contains(.note(inside)), let at = all.firstIndex(of: .name(inside)) { all.insert(.note(inside), at: at + 1) }
        return all
    }
    var searching: Bool { draft.hasPrefix("/") }
    /// The project that the bar is about to make, empty while it has no name yet.
    var naming: String? { mode == .writing && (draft == "#" || draft.hasPrefix("# ")) ? afterSign : nil }
    /// What follows the # or the / in the bar.
    var afterSign: String { draft.dropFirst().trimmingCharacters(in: .whitespaces) }
    var selectedItem: Item? { rows.first { $0.item != nil && $0.item?.id == selected && $0.kind != .target }?.item }
    var selectedFile: Attachment? { file.flatMap { id in rows.lazy.compactMap(\.file).first { $0.id == id } } }
    var selectedRow: Row? { selectedIndex.map { rows[$0] } }
    var selectedIndex: Int? { rows.firstIndex { file == nil ? $0.selectable && $0.id == selected : $0.file?.id == file } }
    var selectedAgent: Agent? { selected.flatMap { agents[$0] } }
    var selectedFiles: [Attachment] { selected.flatMap { files[$0] } ?? [] }
    /// Whether the selected task is open. Nil if no task is selected.
    var isOpen: Bool? { selectedItem.flatMap { $0.heading ? nil : inside == $0.id } }
    var working: Bool { agents.values.contains { $0.state == .working } }
    /// The project of the page. New tasks go there.
    var destination: Int64? { if case .group(let id) = page { return id } else { return nil } }
    var destinationName: String { items.first { $0.id == destination }?.text ?? "Inbox" }
    var ticked: Int { items.filter { $0.done != nil && isTopLevel($0) }.count }
    var projects: [Item] { items.filter(\.heading) }
    private var now: Int64 { store.now }
    /// The time of a task that is still to come or running.
    func block(_ item: Int64) -> Block? { blocks[item]?.first { $0.stop > now } }
    /// The time that the bar describes right now.
    var proposal: (start: Int64, stop: Int64)? {
        switch mode {
        case .timing(let id): When.parse(edit, now: now, old: block(id))
        case .titling: slot.map { ($0.lowerBound, $0.upperBound) }
        case .retiming: spot.flatMap { When.parse(edit, now: now, old: Self.block($0)) }
        default: nil
        }
    }
    /// Whether the list shows what the keys act on.
    var listed: Bool { switch mode { case .writing: false; case .visiting, .titling, .retiming: spot?.block != nil; default: true } }

    // MARK: Keys

    func key(_ key: Key) {
        news = nil
        freed = []
        if key != .delete { asked = nil }
        if helping { helping = false; return refresh() }
        attempt {
            switch mode {
            case .writing: try write(key)
            case .acting: try act(key)
            case .focusing: try focus(key)
            case .choosing: try choose(key)
            case .editing(let id): try edit(key, id)
            case .moving(let id): try move(key, id)
            case .describing(let id): try describe(key, id)
            case .answering(let id): try answer(key, id)
            case .returning(let id): try sendBack(key, id)
            case .timing(let id): try time(key, id)
            case .visiting: try visit(key)
            case .titling: try title(key)
            case .retiming: try retime(key)
            }
            if let inside { try store.look(inside) }
        }
    }

    private func write(_ key: Key) throws {
        switch key {
        case .enter:
            let text = draft.trimmingCharacters(in: .whitespaces)
            if searching { mode = .acting; selected = tasks.first?.id; return leaveIfEmpty() }
            if text.isEmpty || naming == "" { return }
            if text.hasPrefix("# ") {
                page = .group(try store.add(String(text.dropFirst(2)), heading: true))
            } else if let task = inside.flatMap(parentOfSteps) {
                selected = try store.add(text, under: task)
                inside = task
                draft = ""
                return
            } else {
                if page == .archive { page = .all }
                selected = try store.add(text, to: destination)
            }
            inside = nil
            draft = ""
        case .tab: if inside != nil { try begin(fields.first) } else { turn(1) }
        case .backtab: if inside != nil { try begin(fields.last) } else { turn(-1) }
        case .up: start(at: selectable.last)
        case .escape: start(at: selectable.contains(selected ?? -9) ? selected : tasks.first?.id ?? selectable.first)
        default: break
        }
    }

    private func act(_ key: Key) throws {
        switch key {
        case .escape, .letter("i"): write()
        case .up: step(-1)
        case .down: if selectedIndex == rows.lastIndex(where: { $0.selectable || $0.file != nil }) { write() } else { step(1) }
        case .letter("?"): helping = true
        case .tab: if inside != nil { try begin(selected.map(Field.name)) } else { turn(1) }
        case .backtab: if inside != nil { try begin(fields.last) } else { turn(-1) }
        case .letter("/"): draft = "/"; inside = nil; mode = .writing
        case .letter("k"): planning.toggle()
        case .letter("t"): enter()
        case .letter("l"): if page == .archive { leaveArchive() } else if try store.archivedCount() > 0 { openArchive() }
        case .letter("z"): try store.undo()
        case .letter("Z"): try store.redo()
        case .optionLeft, .optionRight:
            let group = items.first { $0.id == selected }.flatMap { $0.heading ? $0.id : $0.parent } ?? destination ?? Row.inbox
            for id in [Row.inbox] + projects.map(\.id) { try store.fold(id, key == .optionLeft) }
            page = .all
            inside = nil
            if key == .optionLeft { selected = group }
        case .letter("a"): try leaving { try self.store.archive() }
        case .letter(let digit) where digit.isASCII && digit.isNumber:
            if let row = rows.first(where: { $0.number == digit.wholeNumberValue }) { selected = row.id }
        case .right, .enter:
            guard let row = selectedRow else { return }
            switch row.kind {
            case .project: page = .group(row.item?.id); inside = nil; start(at: nil)
            case .log: openArchive()
            case .task where key == .right: if isOpen == false { inside = row.id }
            default: if key == .enter, let item = row.item { try begin(.name(item.id)) }
            }
        case .left: try back()
        default:
            guard let item = selectedItem else { return }
            let open = !item.heading && item.done == nil && item.archived == nil
            switch key {
            case .letter(" ") where focus?.item == item.id: try pause()
            case .letter("x"), .letter(" "): try finish(item)
            case .letter("e"): try begin(.name(item.id))
            case .letter("m"): if item.archived == nil && !item.heading { mode = .moving(item.id) }
            case .letter("p"): if open { try begin(item.id) }
            case .letter("b"):
                if open {
                    planning = true
                    edit = block(item.id).map { When.text($0, now: now).lowercased() } ?? ""
                    mode = .timing(item.id)
                }
            case .shiftUp, .shiftDown:
                guard open, let block = block(item.id) else { return }
                let stop = block.stop + (key == .shiftUp ? -When.quarter : When.quarter)
                if stop > block.start && stop > now { try plan(item.id, block.start, stop, block) }
            case .optionUp, .optionDown: try nudge(item.id, key == .optionUp ? -1 : 1)
            case .letter("d"): if !item.heading { try begin(.note(item.id)) }
            case .letter("r"): ask(item.id)
            case .letter("h"):
                if open {
                    handing = item.id
                    choices = Self.givers.map { $0.prefix(1).uppercased() + $0.dropFirst() }
                    choice = Self.givers.firstIndex(of: giver) ?? 0
                    mode = .choosing
                }
            case .letter("s"): if open, isTopLevel(item) { inside = item.id; mode = .writing; draft = "" }
            case .letter("w"): if !item.heading, !isTopLevel(item) { try store.wait(item.id, !waits.contains(item.id)) }
            case .delete where file != nil: try remove()
            case .delete:
                let place = item.heading && page == .group(item.id)
                if inside == item.id { inside = nil; refresh() }
                try leaving { try self.store.delete(item.id) }
                news = .said("Deleted", undo: true)
                if place { page = .all; refresh(); start(at: nil) }
            default: break
            }
        }
    }
    /// One step out: from a file to its task, to the project, to all projects. There it folds.
    private func back() throws {
        if file != nil { file = nil; return }
        if let id = inside { up(from: id); return }
        if searching { return }
        switch page {
        case .archive: leaveArchive()
        case .group(let id): page = .all; selected = id ?? Row.inbox
        case .all:
            guard let row = selectedRow, row.kind == .project || row.kind == .task else { return }
            // A task that stands above the projects has nothing to fold.
            if let item = row.item, row.kind == .task, let agent = row.agent, turns(agent.turn).contains(item) {
                selected = (isTopLevel(item) ? item.parent : items.first { $0.id == item.parent }?.parent) ?? Row.inbox
                return
            }
            let group = row.kind == .project ? row.id! : row.item?.parent ?? Row.inbox
            try store.fold(group, true)
            selected = group
        }
    }
    private func openArchive() { page = .archive; inside = nil; refresh(); start(at: nil) }
    private func leaveArchive() { page = .all; selected = Row.log }

    // MARK: Writing in place

    /// A click into a text. What was being written before is kept.
    func write(_ field: Field) {
        news = nil
        freed = []
        helping = false
        attempt {
            try save()
            try begin(field)
            if let inside { try store.look(inside) }
        }
    }
    private func begin(_ field: Field?) throws {
        switch field {
        case .name(let id):
            edit = try store.item(id).text
            selected = id
            mode = .editing(id)
        case .note(let id):
            edit = notes[id] ?? ""
            origin = inside
            inside = id
            selected = id
            mode = .describing(id)
        case nil: break
        }
    }
    /// Keeps the text and goes to the next one, after the last to the bar.
    private func pass(_ by: Int) throws {
        guard let field, let at = fields.firstIndex(of: field) else { return }
        let all = fields
        try save()
        if all.indices.contains(at + by) { try begin(all[at + by]) } else { mode = .writing }
    }
    private func write(into row: inout Row) {
        row.written = true
        // A last empty line needs its height.
        if row.detail != nil { row.detail = .note(edit.hasSuffix("\n") ? edit + " " : edit) } else { row.title = edit }
    }

    private func edit(_ key: Key, _ id: Int64) throws {
        switch key {
        case .tab: try pass(1)
        case .backtab: try pass(-1)
        case .enter: try store.edit(id, edit); mode = .acting
        case .escape: mode = .acting
        default: break
        }
    }

    private func describe(_ key: Key, _ id: Int64) throws {
        switch key {
        case .tab: try pass(1)
        case .backtab: try pass(-1)
        case .enter:
            try store.describe(id, edit)
            mode = .acting
            if edit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { inside = origin }
        case .escape: mode = .acting; inside = origin
        default: break
        }
    }
    private func answer(_ key: Key, _ id: Int64) throws {
        switch key {
        case .enter:
            try store.answer(id, edit)
            later[id] = nil
            mode = .acting
        // The draft waits for the next R.
        case .escape: later[id] = edit; mode = .acting
        default: break
        }
    }
    private func ask(_ id: Int64) {
        guard let state = agents[id]?.state, state == .question || state == .result else { return }
        inside = id
        edit = later[id] ?? ""
        mode = state == .question ? .answering(id) : .returning(id)
    }
    /// A result goes back with what should change, and the text for the next round goes to the clipboard.
    private func sendBack(_ key: Key, _ id: Int64) throws {
        switch key {
        case .enter:
            try store.sendBack(id, edit)
            later[id] = nil
            mode = .acting
            passed = try store.brief(id)
            news = .said("Copied with your wishes. Paste it to \(agents[id]?.name ?? "the agent")", undo: false)
        case .escape: later[id] = edit; mode = .acting
        default: break
        }
    }
    /// Nothing starts by itself yet, so the bar says where the text has to go.
    private func hand(_ id: Int64, to who: String) throws {
        try store.hand(id, to: who)
        giver = who
        if who == Agent.me { return news = .said("It stays with you", undo: false) }
        passed = try store.brief(id)
        news = .said("Copied for \(who.prefix(1).uppercased() + who.dropFirst()). Paste it there", undo: false)
    }

    private func move(_ key: Key, _ id: Int64) throws {
        switch key {
        case .enter, .escape, .letter("m"): mode = .acting
        case .letter(let digit):
            guard let row = rows.first(where: { $0.kind == .target && $0.number == digit.wholeNumberValue }) else { return }
            mode = .acting
            inside = nil
            refresh()
            try leaving { try self.store.move(id, to: row.item?.id) }
        default: break
        }
    }
    /// Ticks or unticks, and says what that did to the time of the task.
    private func finish(_ item: Item) throws {
        let old = blocks[item.id] ?? [], ends = item.done == nil && item.archived == nil
        if inside == item.id { inside = nil; refresh() }
        try leaving { try self.store.toggle(item.id) }
        guard ends else { return }
        news = .ticked
        if focus?.item == item.id { focus = nil; news = .said("Done at \(When.clock(now))", undo: true) }
        let new = try store.blocks()[item.id] ?? []
        for block in old {
            let left = new.first { $0.id == block.id }
            if left == block { continue }
            freed.append((left?.stop ?? block.start)..<block.stop)
            news = .said(left == nil ? "\(When.text(block, now: now)) is free" : "Done at \(When.clock(now))", undo: true)
        }
    }

    func help() { helping.toggle(); refresh() }

    // MARK: Time

    private func time(_ key: Key, _ id: Int64) throws {
        switch key {
        case .enter:
            if edit.trimmingCharacters(in: .whitespaces).isEmpty {
                mode = .acting
                return try free(block(id))
            }
            guard let time = proposal else { throw Failure("Write a time such as fri 13 to 15.") }
            mode = .acting
            try plan(id, time.start, time.stop, block(id))
        case .escape: mode = .acting
        default: break
        }
    }
    /// Moves this block, or makes the first one. Which block it is has to be said: a task can have several, and some are over.
    private func plan(_ id: Int64, _ start: Int64, _ stop: Int64, _ old: Block?) throws {
        if let old, old.start == start, old.stop == stop { return }
        let made = Block(id: try store.book(id, start, stop, block: old?.id), item: id, start: start, stop: stop)
        if mode == .visiting { land(on: .block(made)) }
        news = .said(When.text(made, now: now), undo: true)
        offer()
    }
    /// The first block asks where blocks are saved.
    private func offer() { if let names = offers() { handing = nil; choices = names; choice = 0; mode = .choosing } }
    private func free(_ old: Block?) throws {
        guard let old else { return }
        try store.unbook(old.id)
        freed = [old.start..<old.stop]
        news = .said("\(When.text(old, now: now)) is free", undo: true)
    }
    /// A drag in the calendar gives a task or an appointment its time, or takes it away.
    func drop(_ pull: Pull) {
        news = nil
        freed = []
        attempt {
            mode = pull.listed || pull.time == nil ? .acting : .visiting
            if let event = pull.event { if let time = pull.time { try place(.event(event), time) }; return }
            selected = pull.item
            if let time = pull.time { try plan(pull.item, time.lowerBound, time.upperBound, pull.block) } else { try free(pull.block) }
        }
    }
    /// The bar acts, so it can say where a drag would land.
    func act() { news = nil; freed = []; mode = .acting; refresh() }
    /// Makes a task from an appointment. The appointment stays as it is.
    func adopt(_ text: String, to group: Int64?, named name: String) {
        attempt {
            let made = try store.add(text, to: group)
            if page == .all { selected = group ?? Row.inbox } else if case .group(group) = page { selected = made; inside = nil }
            news = .said("Added to \(name)", undo: true)
        }
    }
    private func choose(_ key: Key) throws {
        defer { if mode == .acting && spot != nil { mode = .visiting } }
        switch key {
        case .left, .backtab: choice = max(0, choice - 1)
        case .right, .tab: choice = min(choices.count - 1, choice + 1)
        case .enter:
            mode = .acting
            guard let id = handing else { return chose(choice) }
            handing = nil
            try hand(id, to: Self.givers[choice])
        case .escape: mode = .acting; handing = nil
        default: break
        }
    }
    func pick(choice at: Int) { choice = at; key(.enter) }
    /// The calendar outside moved a block. The bar says so unless the user is writing.
    func followed(_ old: Block, _ new: Block?) {
        freed = [old.start..<old.stop]
        if mode == .acting {
            if items.contains(where: { $0.id == old.item }) { show(old.item) }
            news = new.map { .moved("Moved to \(When.text($0, now: now))") } ?? .moved("\(When.text(old, now: now)) is free")
        }
        refresh()
    }
    func openCalendar(_ on: Bool) { planning = on; if on && mode == .focusing { mode = .acting }; refresh() }
    /// Selects a task wherever it is.
    func show(_ id: Int64) {
        attempt {
            if field != nil { try save() }
            let item = try store.item(id)
            mode = .acting
            if inside != id { inside = nil }
            refresh()
            if !selectable.contains(id) {
                if let task = items.first(where: { $0.id == item.parent && !$0.heading }) { page = .group(task.parent); inside = task.id }
                else { page = item.archived == nil ? .group(item.parent) : .archive }
                if searching { draft = "" }
            }
            refresh()
            selected = id
        }
    }

    // MARK: Calendar

    private static func block(_ spot: Spot) -> Block { spot.block ?? Block(id: 0, item: 0, start: spot.time.lowerBound, stop: spot.time.upperBound) }
    private func title(of spot: Spot) -> String { spot.event?.title ?? (try? store.item(spot.block!.item).text) ?? "" }
    var selectedTitle: String { spot.map(title) ?? "" }
    /// Blocks and appointments that touch a stretch of time, in their order.
    private func spots(_ from: Int64, _ to: Int64) -> [Spot] {
        let mine = blocks.values.joined().filter { $0.start < to && $0.stop > from }.map(Spot.block), theirs = (diary?.events(from, to) ?? []).filter { $0.stop > $0.start }.map(Spot.event)
        return (mine + theirs).sorted { ($0.time.lowerBound, $0.time.upperBound) < ($1.time.lowerBound, $1.time.upperBound) }
    }
    private func land(on new: Spot?) {
        spot = new
        if let new { moment = new.time.lowerBound; if let block = new.block { selected = block.item } }
    }
    /// From the list into the calendar: to the time of the selected task, or to what is on now or next.
    private func enter() {
        planning = true
        mode = .visiting
        moment = now
        land(on: selected.flatMap(block).map(Spot.block) ?? spots(now, When.midnight(now, plus: 1)).first)
    }
    /// The pointer selects an entry. A block also shows its task.
    func pick(_ new: Spot) {
        attempt { try save() }
        if error != nil { return }
        if let block = new.block { show(block.item) }
        news = nil
        freed = []
        helping = false
        asked = nil
        attempt { mode = .visiting; land(on: new) }
    }
    /// The days were turned by hand. What is out of sight is not selected any more.
    func look(_ seen: Range<Int64>) {
        guard mode == .visiting, !seen.contains(moment) else { return }
        spot = nil
        moment = seen.lowerBound + 9 * When.hour
    }
    /// Asks for the name of a new entry.
    func new(_ time: Range<Int64>) {
        news = nil
        freed = []
        attempt {
            try save()
            planning = true
            spot = nil
            moment = time.lowerBound
            slot = time
            edit = ""
            mode = .titling
        }
    }

    private func visit(_ key: Key) throws {
        switch key {
        case .escape: mode = .acting; spot = nil
        case .letter("k"): planning = false; mode = .acting; spot = nil
        case .letter("?"): helping = true
        case .letter("z"): try store.undo()
        case .letter("Z"): try store.redo()
        case .letter("t"): moment = now; land(on: spots(now, When.midnight(now, plus: 1)).first)
        case .up, .down:
            // ponytail: a month to either side, a longer gap is crossed by day.
            let all = spots(When.shift(moment, days: -31), When.shift(moment, days: 31)), at = spot.flatMap(all.firstIndex)
            if key == .down { land(on: at.map { all.dropFirst($0 + 1).first } ?? all.first { $0.time.upperBound > moment } ?? spot) }
            else { land(on: at.map { all.prefix($0).last } ?? all.last { $0.time.lowerBound < moment } ?? spot) }
        case .left, .right:
            let day = When.midnight(moment, plus: key == .left ? -1 : 1)
            moment = day + 9 * When.hour
            land(on: spots(day, When.midnight(day, plus: 1)).first { $0.time.lowerBound >= day })
        case .letter("n"):
            let next = When.midnight(moment) == When.midnight(now) ? (now + When.quarter - 1) / When.quarter * When.quarter : moment, start = spot?.time.upperBound ?? next
            slot = start..<start + When.hour
            spot = nil
            edit = ""
            mode = .titling
        default:
            guard let spot else { return }
            let time = spot.time
            func move(_ from: Int64, _ to: Int64) throws { if time.lowerBound + from < time.upperBound + to { try place(spot, time.lowerBound + from..<time.upperBound + to) } }
            switch key {
            case .shiftUp: try move(0, -When.quarter)
            case .shiftDown: try move(0, When.quarter)
            case .optionUp: try move(-When.quarter, -When.quarter)
            case .optionDown: try move(When.quarter, When.quarter)
            case .optionLeft, .optionRight:
                let start = When.shift(time.lowerBound, days: key == .optionLeft ? -1 : 1)
                try place(spot, start..<start + time.upperBound - time.lowerBound)
            case .enter, .letter("e"): edit = title(of: spot); slot = nil; mode = .titling
            case .letter("b"): edit = When.text(Self.block(spot), now: now).lowercased(); mode = .retiming
            case .letter("d"):
                let start = time.upperBound, stop = start + time.upperBound - time.lowerBound
                switch spot {
                case .block(let block): land(on: .block(Block(id: try store.book(block.item, start, stop), item: block.item, start: start, stop: stop)))
                case .event(let event): if let diary { land(on: .event(try diary.copy(event, to: start))) }
                }
                news = .said("Copied to \(When.text(Self.block(self.spot ?? spot), now: now))", undo: true)
            case .letter("m"): if let event = spot.event { adopt(event.title.isEmpty ? "No title" : event.title, to: destination, named: destinationName) }
            case .delete: try clear(spot)
            case .letter("x"), .letter(" "), .letter("p"):
                guard let id = spot.block?.item, let item = items.first(where: { $0.id == id }) else { return }
                if key == .letter("p") { if item.done == nil { try begin(id) } }
                else if key == .letter(" "), focus?.item == id { try pause() }
                else { try finish(item) }
            default: break
            }
        }
    }
    private func clear(_ spot: Spot) throws {
        if let event = spot.event, event.guests, !event.fixed, asked != event {
            asked = event
            news = .said("Others are invited. Delete again to remove it", undo: false)
            return
        }
        asked = nil
        switch spot {
        case .block(let block): try free(block)
        case .event(let event):
            guard let diary else { return }
            news = .said("Deleted", undo: try diary.delete(event))
            freed = [spot.time]
        }
        self.spot = nil
    }
    private func place(_ spot: Spot, _ time: Range<Int64>) throws {
        guard time != spot.time else { return land(on: spot) }
        switch spot {
        case .block(let block): try plan(block.item, time.lowerBound, time.upperBound, block)
        case .event(var event):
            guard let diary else { return }
            let old = event
            (event.start, event.stop) = (time.lowerBound, time.upperBound)
            land(on: .event(try diary.change(old, to: event)))
            news = .said(When.text(Self.block(.event(event)), now: now), undo: true)
        }
    }
    private func title(_ key: Key) throws {
        switch key {
        case .enter: try name()
        case .escape: mode = .visiting; slot = nil
        default: break
        }
    }
    /// Gives an entry its name. A new one is a task with a time, on the open page.
    private func name() throws {
        let text = edit.trimmingCharacters(in: .whitespaces)
        if let slot {
            self.slot = nil
            mode = .visiting
            if text.isEmpty { return }
            let id = try store.add(text, to: destination, at: slot)
            blocks = try store.blocks()
            land(on: blocks[id]?.first.map(Spot.block))
            news = .said(When.text(Block(id: 0, item: id, start: slot.lowerBound, stop: slot.upperBound), now: now), undo: true)
            return offer()
        }
        switch spot {
        case .block(let block): try store.edit(block.item, edit)
        case .event(var event):
            if text.isEmpty { throw Failure("The text is empty.") }
            let old = event
            event.title = text
            if event != old, let diary { land(on: .event(try diary.change(old, to: event))) }
        case nil: break
        }
        mode = .visiting
    }
    private func retime(_ key: Key) throws {
        switch key {
        case .enter:
            guard let spot else { return mode = .visiting }
            if edit.trimmingCharacters(in: .whitespaces).isEmpty, spot.block != nil { mode = .visiting; return try clear(spot) }
            guard let time = proposal else { throw Failure("Write a time such as fri 13 to 15.") }
            mode = .visiting
            try place(spot, time.start..<time.stop)
        case .escape: mode = .visiting
        default: break
        }
    }

    // MARK: Focus

    private func begin(_ id: Int64) throws {
        if focus?.item != id {
            try halt()
            var new = Focus(id, lengths, at: store.clock())
            try store.hold(&new)
            focus = new
        }
        if !planning { mode = .focusing }
    }
    private func focus(_ key: Key) throws {
        switch key {
        case .letter(" "), .enter: try pause()
        case .letter("p"): try halt(); mode = .acting
        case .letter("x"):
            mode = .acting
            guard let id = focus?.item, let item = items.first(where: { $0.id == id }) else { return }
            show(id)
            try finish(item)
        case .escape: mode = .acting
        case .letter("k"): planning = true; mode = .acting
        case .letter("z"): try store.undo()
        case .letter("?"): helping = true
        default: break
        }
    }
    private func pause() throws {
        guard var now = focus else { return }
        now.pause(lengths, at: store.clock())
        try store.hold(&now)
        focus = now
    }
    private func halt() throws {
        guard let old = focus else { return }
        focus = nil
        try store.halt(old)
    }
    /// Moves the focus on when a round or a break is over. Returns what ended last.
    func pulse() -> Focus.Phase? { focus?.pulse(lengths, at: store.clock()) }

    // MARK: Files and agents

    func attach(_ urls: [URL], to id: Int64) {
        news = nil
        attempt {
            if field != nil { try save() }
            try store.attach(urls, to: id)
            mode = .acting
            selected = id
            inside = id
            news = .said(urls.count == 1 ? "Added" : "Added \(urls.count) files", undo: true)
        }
    }
    private func remove() throws {
        guard let gone = selectedFile else { return }
        let all = rows.compactMap(\.file).filter { $0.item == gone.item }, at = all.firstIndex(of: gone)!
        try store.detach(gone.id)
        file = all.dropFirst(at + 1).first?.id ?? all.prefix(at).last?.id
        news = .said("Removed", undo: true)
    }
    /// To the next file of the list, for a preview that stays open.
    func walk(_ by: Int) {
        let files = rows.compactMap(\.file)
        guard let at = files.firstIndex(where: { $0.id == file }), files.indices.contains(at + by) else { return }
        pick(rows.first { $0.file == files[at + by] })
        refresh()
    }
    /// The selected task as text for an agent.
    func brief() -> String? {
        guard let item = selectedItem, !item.heading else { return nil }
        var text: String?
        attempt {
            text = try store.brief(item.id)
            news = .copied
        }
        return text
    }
    func copiedFiles(_ count: Int) { news = .said(count == 1 ? "Copied 1 file" : "Copied \(count) files", undo: false) }
    private func full(_ id: Int64) -> Bool { notes[id] != nil || files[id] != nil || agents[id]?.reported != nil || steps[id] != nil }
    private func isTopLevel(_ item: Item) -> Bool { item.parent.map { id in items.contains { $0.id == id && $0.heading } } ?? true }
    /// The task that new subtasks go to while its page or one of its subtasks is open.
    private func parentOfSteps(_ id: Int64) -> Int64? {
        guard let item = items.first(where: { $0.id == id }), !item.heading else { return nil }
        return isTopLevel(item) ? id : item.parent
    }
    /// Out of a subtask to its task, out of a task to its list.
    private func up(from id: Int64) {
        guard let item = items.first(where: { $0.id == id }), !isTopLevel(item) else { inside = nil; return }
        inside = item.parent
        selected = id
    }

    // MARK: Mouse

    func click(_ row: Row?, twice: Bool = false) {
        news = nil
        freed = []
        helping = false
        attempt {
            try save()
            switch row?.kind {
            case .log: openArchive()
            case .task: selected = row?.id; mode = .acting
            case .detail:
                guard let id = row?.owner else { break }
                selected = id
                file = row?.file?.id
                mode = .acting
                if case .question = row?.detail { ask(id) }
                if case .note = row?.detail, twice { try begin(.note(id)) }
            case .crumb: if let id = inside { up(from: id) }; mode = .acting
            case .project: page = .group(row?.item?.id); inside = nil; write()
            case .title where twice && row?.item != nil: selected = row?.id; mode = .acting
            case .target: if case .moving(let id) = mode, let digit = row?.number { try move(.letter(Character("\(digit)")), id) }
            case .title, .day, nil: if mode != .focusing { write() }
            }
        }
        guard twice, let row, row.item != nil, mode == .acting else { return }
        if row.opens { key(.right) } else if row.kind == .task || row.kind == .title { key(.letter("e")) }
    }
    /// A click on an icon in the margin. The mode stays.
    func open(_ page: Page) {
        news = nil
        freed = []
        helping = false
        attempt {
            try save()
            let acting = mode != .writing
            if searching { draft = "" }
            self.page = page
            inside = nil
            mode = .writing
            refresh()
            if acting { start(at: nil) }
        }
    }
    /// A click on blank space in the margin goes one step out: from a subtask to its task, to the list, to All. There it ends.
    func leave() {
        news = nil
        freed = []
        helping = false
        attempt {
            try save()
            let acting = mode != .writing
            if let id = inside {
                up(from: id)
                selected = id
                mode = .acting
                return
            }
            if searching { draft = "" }
            else if page == .archive { leaveArchive() }
            else if case .group(let id) = page { page = .all; selected = id ?? Row.inbox }
            else { return }
            mode = .writing
            if acting { start(at: selected) }
        }
    }
    func tick(_ row: Row) {
        news = nil
        freed = []
        attempt { if let item = row.item { if field != nil { try save(); mode = .acting }; let mine = selected; try finish(item); if mode == .writing { selected = mine } } }
    }
    func undo() { news = nil; freed = []; attempt { try store.undo() } }
    func redo() { news = nil; freed = []; attempt { try store.redo() } }
    /// A click elsewhere keeps what was being written.
    private func save() throws {
        switch mode {
        case .editing(let id): if !edit.trimmingCharacters(in: .whitespaces).isEmpty { try store.edit(id, edit) }
        case .describing(let id): try store.describe(id, edit)
        case .answering(let id), .returning(let id): later[id] = edit
        case .titling: if !edit.trimmingCharacters(in: .whitespaces).isEmpty { try name() } else { slot = nil }
        default: break
        }
    }

    // MARK: Moving around

    private var tasks: [Row] { rows.filter { $0.kind == .task } }
    /// Where digits stop and where the selection goes when its line leaves: tasks, and folded projects in place of theirs.
    private func stops(_ row: Row) -> Bool { row.kind == .task || row.kind == .project && row.folded == true }
    /// A task that crosses into another project takes the page along.
    private func nudge(_ id: Int64, _ by: Int) throws {
        try store.nudge(id, by: by)
        let item = try store.item(id)
        news = .nudged
        if item.heading || item.archived != nil || !isTopLevel(item) { return }
        if case .group(let here) = page, here != item.parent { page = .group(item.parent) }
        if page == .all { try store.fold(item.parent ?? Row.inbox, false) }
    }
    private var selectable: [Int64] { rows.filter(\.selectable).compactMap(\.id) }

    /// Back to the bar. A search ends here.
    private func write() { mode = .writing; if searching { draft = ""; inside = nil } }
    /// Without an ID at the first task of the page.
    private func start(at id: Int64?) {
        refresh()
        selected = id ?? tasks.first?.id ?? selectable.first
        mode = .acting
        leaveIfEmpty()
    }
    private func leaveIfEmpty() { if selectable.isEmpty { mode = .writing } }
    private func step(_ by: Int) {
        let lines = rows.indices.filter { rows[$0].selectable || rows[$0].file != nil }
        let at = lines.firstIndex { $0 == selectedIndex } ?? (by > 0 ? -1 : lines.count)
        if lines.indices.contains(at + by) { pick(rows[lines[at + by]]) }
    }
    private func pick(_ row: Row?) { selected = row?.owner ?? row?.id; file = row?.file?.id }
    /// To the next page: all, the inbox, each project.
    private func turn(_ by: Int) {
        let pages = [Page.all, .group(nil)] + projects.map { .group($0.id) }, at = pages.firstIndex(of: page) ?? 0
        page = pages[(at + by + pages.count) % pages.count]
        inside = nil
        if searching { draft = "" }
        if mode == .acting { start(at: nil) }
    }
    /// Runs an action that finishes with the selected line, then selects the next task that is still there.
    private func leaving(_ action: () throws -> Any) throws {
        let ids = selectable, stopIDs = Set(rows.filter(stops).compactMap(\.id))
        let at = ids.firstIndex { $0 == selected } ?? 0
        let after = ids.dropFirst(at + 1).filter(stopIDs.contains), before = ids.prefix(at).filter(stopIDs.contains).reversed()
        let wasArchiving = ids.indices.contains(at) ? ids[at] : nil
        _ = try action()
        refresh()
        let left = Set(selectable)
        selected = (after + before).first(where: left.contains) ?? wasArchiving.flatMap { left.contains($0) ? $0 : nil } ?? selectable.first
    }

    // MARK: Rows

    func reload() { attempt {} }
    private func attempt(_ body: () throws -> Void) {
        error = nil
        do { try body() } catch { self.error = error.localizedDescription }
        refresh()
    }

    private func refresh() {
        do {
            items = try store.open()
            folded = try store.folded()
            notes = try store.notes()
            files = try store.files()
            agents = try store.agents()
            reported = agents.isEmpty ? [:] : try store.said()
            blocks = try store.blocks()
            icons = try store.icons()
            let tasks = Set(items.filter { !$0.heading }.map(\.id))
            steps = Dictionary(grouping: items.filter { $0.parent.map(tasks.contains) ?? false }, by: { $0.parent! })
            waits = try store.waits()
            if case .group(let id?) = page, !projects.contains(where: { $0.id == id }) { page = .all }
            if page == .archive, try store.archivedCount() == 0 { page = .all }
            if let id = inside, (try? store.item(id)) == nil { inside = nil }
            rows = try build()
            if let written { write(into: &rows[written]) }
        } catch { self.error = error.localizedDescription }
        if let item = focus?.item, !items.contains(where: { $0.id == item && $0.done == nil }) { focus = nil }
        // A line hidden by a fold hands the selection to its project.
        if let item = items.first(where: { $0.id == selected }), !selectable.contains(item.id), selectable.contains(item.parent ?? Row.inbox), !item.heading { selected = item.parent ?? Row.inbox }
        if file != nil && selectedFile == nil { file = nil }
        switch mode {
        case .acting, .choosing: if !selectable.contains(selected ?? -9) { selected = tasks.first?.id ?? selectable.first }
        case .answering(let id) where agents[id]?.state != .question: mode = .acting; return refresh()
        case .returning(let id) where agents[id]?.state != .result: mode = .acting; return refresh()
        case .editing(let id), .moving(let id), .describing(let id), .answering(let id), .returning(let id), .timing(let id): if !selectable.contains(id) { mode = .acting; return refresh() }
        case .focusing: if focus == nil { mode = .acting; return refresh() }
        case .visiting, .titling, .retiming:
            if !planning { mode = .acting; spot = nil; slot = nil; return refresh() }
            // Undo, the calendar app or another device may have taken it away.
            switch spot {
            case .block(let old): spot = blocks[old.item]?.first { $0.id == old.id }.map(Spot.block)
            case .event(let old): spot = diary?.events(old.start, old.stop).first { $0.id == old.id && $0.start == old.start }.map(Spot.event)
            case nil: break
            }
            if spot == nil && slot == nil && mode != .visiting { mode = .visiting }
        case .writing: break
        }
        if mode == .writing || mode == .acting { spot = nil }
        number()
    }
    /// Digits cover nine lines at a time, the nine around the selection.
    private func number() {
        guard mode == .acting, inside == nil else { return }
        let lines = rows.indices.filter { stops(rows[$0]) }, at = lines.firstIndex { rows[$0].id == selected } ?? 0
        for (digit, index) in lines.dropFirst(at / 9 * 9).prefix(9).enumerated() { rows[index].number = digit + 1 }
    }

    private func build() throws -> [Row] {
        if case .moving(let id) = mode, let item = items.first(where: { $0.id == id }) {
            // ponytail: nine projects by digit.
            let places = [nil] + projects.map(Optional.some)
            return [Row(kind: .title, item: item, title: item.text)] + places.enumerated().map { at, project in
                Row(kind: .target, item: project, title: project?.text ?? "Inbox", number: at < 10 ? at : nil, timed: project?.id == item.parent)
            }
        }
        if let inside {
            let item = try store.item(inside), name = try item.parent.map { try store.item($0).text } ?? "Inbox"
            var task = line(item)
            task.large = true
            let ready = Store.ready(steps[inside] ?? [], waits)
            return [Row(kind: .crumb, title: item.archived == nil ? name : "Archive"), task] + (try details(inside))
                + (steps[inside] ?? []).map { step in var row = line(step); row.inner = true; row.later = step.done == nil && !ready.contains(step.id); return row }
        }
        if searching { return try found() }
        switch page {
        case .all:
            let yours = turns(.yours), busy = turns(.agents), above = Set((yours + busy).map(\.id))
            var rows = [Row(kind: .title, title: yours.isEmpty ? Self.today.string(from: store.clock()) : Turn.yours.name)], old = try store.archivedCount() > 0
            if items.isEmpty && !old { return rows }
            rows += yours.map { line($0, tight: true) }
            if !busy.isEmpty { rows.append(Row(kind: .day, title: Turn.agents.name)); rows += busy.map { line($0, tight: true) } }
            for project in [nil] + projects.map(Optional.some) {
                let tasks = items.filter { !$0.heading && $0.parent == project?.id && !above.contains($0.id) }, fold = folded.contains(project?.id ?? Row.inbox)
                rows.append(Row(kind: .project, item: project, title: project?.text ?? "Inbox", folded: fold,
                                points: fold ? tasks.filter { $0.done == nil }.map { block($0.id) != nil } : []))
                if !fold { rows += tasks.map { line($0, tight: true) } }
            }
            if old { rows.append(Row(kind: .log, title: "Archive")) }
            return rows
        case .group(let id):
            let project = projects.first { $0.id == id }
            return [Row(kind: .title, item: project, title: project?.text ?? "Inbox")] + items.filter { !$0.heading && $0.parent == id }.map { line($0) }
        case .archive:
            return [Row(kind: .title, title: "Archive")] + (try archived([]))
        }
    }
    private func found() throws -> [Row] {
        let words = draft.dropFirst().split(separator: " ").map(String.init)
        func matches(_ item: Item) -> Bool { words.allSatisfy { item.text.localizedCaseInsensitiveContains($0) } }
        var rows = [Row(kind: .title, title: "")]
        for project in [nil] + projects.map(Optional.some) {
            let tasks = items.filter { !$0.heading && $0.parent == project?.id && matches($0) }
            if tasks.isEmpty && !(project.map(matches) ?? false) { continue }
            rows.append(Row(kind: .project, item: project, title: project?.text ?? "Inbox", folded: false))
            rows += tasks.map { line($0, tight: true) }
        }
        let old = words.isEmpty ? [] : try store.log(words: words)
        if !old.isEmpty { rows.append(Row(kind: .day, title: "Archive")); rows += old.map { line($0, tight: true) } }
        return rows
    }
    /// ponytail: newest 500 only, older entries through search or the command line.
    private func archived(_ words: [String]) throws -> [Row] {
        var rows: [Row] = [], day = ""
        for item in try store.log(words: words) {
            let date = Self.day.string(from: Date(timeIntervalSince1970: Double(item.done ?? item.archived!)))
            if date != day { day = date; rows.append(Row(kind: .day, title: date)) }
            rows.append(line(item, tight: true))
        }
        return rows
    }
    /// The open tasks that wait for the user, or that an agent has. A subtask with a question calls for itself.
    private func turns(_ turn: Turn) -> [Item] {
        items.filter { item in
            guard !item.heading, item.done == nil, let agent = agents[item.id], agent.turn == turn else { return false }
            return isTopLevel(item) || agent.state == .question
        }
    }
    private func line(_ item: Item, tight: Bool = false) -> Row {
        let timed = item.done == nil ? block(item.id) != nil : blocks[item.id] != nil, parts = steps[item.id] ?? []
        // ponytail: progress as text after the title, a drawn mark when the count reads poorly.
        let title = parts.isEmpty ? item.text : "\(item.text)  \(parts.filter { $0.done != nil }.count)/\(parts.count)"
        let agent = item.done == nil ? agents[item.id].flatMap { $0.turn == .open ? nil : $0 } : nil
        return Row(kind: .task, item: item, title: title, full: full(item.id), timed: timed, agent: agent, tight: tight, hint: agent?.line(reported[item.id], at: now) ?? "")
    }
    /// What is inside a task: first the user's part, then the agent's.
    private func details(_ id: Int64) throws -> [Row] {
        var details: [Row.Detail] = []
        let all = files[id] ?? [], agent = agents[id], mine = all.filter { !$0.result }, theirs = all.filter(\.result)
        let reports = agent == nil ? [] : try store.reports(id)
        let end = reports.lastIndex { $0.kind == .result }, result = end == reports.count - 1 ? reports.last : nil
        // A new round starts after the last result.
        let round = result == nil ? Array(reports[(end.map { $0 + 1 } ?? 0)...]) : []
        if let text = notes[id] ?? (mode == .describing(id) ? "" : nil) { details.append(.note(text)) }
        details += mine.map { .file($0, last: $0 == mine.last) }
        if let result, let agent {
            details.append(.result(result, agent))
            details += theirs.map { .file($0, last: $0 == theirs.last) }
        }
        let asked = agent?.state == .question ? round.last { $0.kind == .question } : nil
        // ponytail: the last eight reports, the command line keeps no reader for older ones.
        let steps = round.filter { $0 != asked }.suffix(8)
        details += steps.map { .step($0, $0 == steps.last && asked == nil ? agent : nil, last: $0 == steps.last) }
        if let asked, let agent { details.append(.question(asked, agent)) }
        return details.map { Row(kind: .detail, title: "", owner: id, detail: $0) }
    }
    private static func format(_ pattern: String) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_GB")
        format.dateFormat = pattern
        return format
    }
    private static let today = format("EEEE"), day = format("EEEE d MMMM yyyy")
}
