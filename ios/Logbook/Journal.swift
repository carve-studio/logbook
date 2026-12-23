import Foundation
import Observation

/// What the page shows and what a touch does. The list itself is in the store, which the Mac app shares.
@Observable final class Journal {
    /// A group is a project, or the inbox without one.
    enum Page: Hashable { case all, group(Int64?), archive }
    /// The bar writes, or acts on one entry.
    enum Mode: Equatable { case writing, acting(Int64), editing(Int64) }
    struct Day: Equatable { let name: String, items: [Item] }

    private(set) var items: [Item] = []
    private(set) var log: [Item] = []
    private(set) var ticked = 0
    /// Changes that poco does not have yet.
    private(set) var waiting = 0
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var sync = Poco.State.off
    private(set) var mode = Mode.writing
    private(set) var page = Page.all
    var error: String?
    /// The task that lies open as a sheet.
    private(set) var detail: Int64?
    /// Who gets the next task.
    var giver: String { didSet { defaults.set(giver, forKey: "giver") } }
    /// The field in the bar has the keyboard, so the days make room.
    var typing = false
    /// What a new task gets along with its text.
    var draft = Draft()
    struct Draft: Equatable { var group: Int64?, time = "", note = "", files: [URL] = [] }
    private(set) var notes: [Int64: String] = [:]
    private(set) var icons: [Int64: String] = [:]
    private(set) var blocks: [Int64: [Block]] = [:]
    private(set) var files: [Int64: [Attachment]] = [:]
    private(set) var agents: [Int64: Agent] = [:]
    /// The newest report of every task.
    private var said: [Int64: Report] = [:]
    /// Just ticked on the first page, where it goes away a moment later.
    private var leaving: Set<Int64> = []
    /// How far the files are that are being loaded.
    private(set) var arriving: [Int64: Double] = [:]
    /// Files that a touch can load from poco.
    private(set) var loadable: Set<Int64> = []
    /// Subtasks that wait for the ones before them.
    private(set) var waits: Set<Int64> = []
    /// The text in the bar. "# " names a new project, "/" searches.
    var text = "" { didSet { if text != oldValue, searching || oldValue.hasPrefix("/") { reload() } } }
    /// What was in the bar before an edit.
    private var kept = ""

    @ObservationIgnored let store: Store
    @ObservationIgnored let poco: Poco
    @ObservationIgnored private(set) var planner: Planner!
    @ObservationIgnored private let defaults: UserDefaults

    init(_ store: Store, _ vault: Vault = .keychain, _ outside: Outside = SystemCalendars(), _ defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        giver = defaults.string(forKey: "giver") ?? "claude"
        poco = Poco(store, vault)
        planner = Planner(self, outside, defaults)
        store.wrote = { [weak self] in self?.poco.syncSoon() }
        poco.changed = { [weak self] in self?.reload() }
        poco.failed = { [weak self] in self?.error = $0 }
        poco.turned = { [weak self] in self?.note() }
        try? store.sweep { try FileManager.default.removeItem(at: $0) }
        reload()
    }

    // MARK: Reading

    var projects: [Item] { items.filter(\.heading) }
    func tasks(in group: Int64?) -> [Item] { items.filter { !$0.heading && $0.parent == group } }
    func item(_ id: Int64) -> Item? { items.first { $0.id == id } ?? log.first { $0.id == id } }
    func name(of group: Int64?) -> String { group.flatMap(item)?.text ?? "Inbox" }

    /// The tasks of the first page: open ones, by who has to act next. A subtask that calls stands there too.
    func tasks(_ turn: Turn) -> [Item] {
        items.filter { item in
            guard !item.heading, item.done == nil || leaving.contains(item.id) else { return false }
            let now = agents[item.id]?.turn ?? .open
            return now == turn && (!isStep(item) || turn == .yours && agents[item.id]?.state == .question)
        }
    }

    var searching: Bool { mode != .writing && kept.hasPrefix("/") || text.hasPrefix("/") && !editing }
    var naming: Bool { mode == .writing && (text == "#" || text.hasPrefix("# ")) }
    var editing: Bool { if case .editing = mode { true } else { false } }
    var acting: Bool { switch mode { case .acting: true; default: false } }
    var selected: Int64? { switch mode { case .writing: nil; case .acting(let id), .editing(let id): id } }
    private var words: [String] { (editing ? kept : text).dropFirst().split(separator: " ").map(String.init) }
    /// Open tasks with every word of the search.
    var found: [Item] {
        let words = words
        return items.filter { item in !item.heading && !isStep(item) && words.allSatisfy { item.text.localizedCaseInsensitiveContains($0) } }
    }
    /// The archive by day, newest first.
    var days: [Day] {
        var days: [Day] = []
        for item in log {
            let name = Date(timeIntervalSince1970: Double(item.done ?? item.archived ?? 0)).formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Self.english))
            if days.last?.name == name { days[days.count - 1] = Day(name: name, items: days[days.count - 1].items + [item]) } else { days.append(Day(name: name, items: [item])) }
        }
        return days
    }
    static let english = Locale(identifier: "en_GB")

    func reload() {
        do {
            items = try store.open()
            ticked = items.filter { !$0.heading && $0.done != nil && !isStep($0) }.count
            (notes, icons, blocks, files, agents) = (try store.notes(), try store.icons(), try store.blocks(), try store.files(), try store.agents())
            waits = try store.waits()
            said = try store.said()
            log = searching ? (words.isEmpty ? [] : try store.log(words: words)) : page == .archive ? try store.log() : []
        } catch { self.error = error.localizedDescription }
        // An entry can be gone after a sync or an undo.
        if let selected, item(selected) == nil { leave() }
        if let detail, item(detail) == nil { self.detail = nil }
        if case .group(let id?) = page, item(id) == nil { page = .all }
        if let group = draft.group, item(group) == nil { draft.group = nil }
        planner.follow()
        note()
    }
    private func note() {
        sync = poco.state
        arriving = poco.arriving
        loadable = Set(((try? store.missing()) ?? []).map(\.file.id))
        waiting = (try? store.waiting()) ?? 0
        canUndo = store.canUndo
        canRedo = store.canRedo
    }
    func act(_ body: () throws -> Void) {
        error = nil
        do { try body() } catch { self.error = error.localizedDescription }
        reload()
    }

    // MARK: Details

    /// A subtask belongs to a task, not to a project.
    func isStep(_ item: Item) -> Bool { item.parent.map { parent in items.contains { $0.id == parent && !$0.heading } } ?? false }
    func isOpen(_ id: Int64) -> Bool { items.contains { $0.id == id } }
    func steps(_ id: Int64) -> [Item] { (try? store.steps(id)) ?? [] }
    /// A subtask that cannot start yet.
    func isIdle(_ item: Item) -> Bool {
        guard waits.contains(item.id), item.done == nil, let task = item.parent else { return false }
        return !Store.ready(steps(task), waits).contains(item.id)
    }
    func wait(_ id: Int64, _ on: Bool) { act { try store.wait(id, on) } }
    /// Gives a subtask another text. An empty one keeps the old.
    func rename(_ id: Int64, _ text: String) {
        guard let old = try? store.item(id), !text.allSatisfy(\.isWhitespace), text != old.text else { return }
        act { try store.edit(id, text) }
    }
    /// The whole task as one text for an agent. The files lie elsewhere on the Mac, where the agent works.
    func brief(_ id: Int64) -> String? {
        var text: String?
        act {
            var brief = try store.brief(id)
            if brief.contains(store.folder.path) { brief += "\n\nThe paths of the files above are those of the iPhone. Run `logbook brief \(try store.listen(id))` for the paths on this Mac." }
            text = brief
        }
        return text
    }
    func reports(_ id: Int64) -> [Report] { (try? store.reports(id)) ?? [] }
    /// What a task holds, in one short line. What an agent said comes before that.
    func hint(_ item: Item) -> String {
        if item.done == nil, let agent = agents[item.id], agent.who != Agent.me { return agent.line(said[item.id], at: store.now) }
        let steps = items.filter { $0.parent == item.id }, files = files[item.id]?.count ?? 0
        var parts: [String] = []
        if isIdle(item) { parts.append("waits") }
        if let block = blocks[item.id]?.first(where: { $0.stop > store.now }) { parts.append(When.text(block, now: store.now)) }
        if !steps.isEmpty { parts.append("\(steps.filter { $0.done != nil }.count) of \(steps.count)") }
        if notes[item.id] != nil { parts.append("note") }
        if files > 0 { parts.append(files == 1 ? "1 file" : "\(files) files") }
        return parts.joined(separator: ", ")
    }
    func describe(_ id: Int64, _ text: String) { if item(id) != nil, text.trimmingCharacters(in: .whitespacesAndNewlines) != notes[id] ?? "" { act { try store.describe(id, text) } } }
    func add(_ text: String, under id: Int64) -> Bool { done { try store.add(text, under: id) } }
    func book(_ id: Int64, _ text: String) -> Bool {
        done {
            guard let time = When.parse(text, now: store.now) else { throw Failure(Self.timeHelp) }
            try store.book(id, time.start, time.stop)
        }
    }
    static let timeHelp = "Write a time like fri 13 to 15 or tomorrow 9:30."
    func unbook(_ block: Int64) { act { try store.unbook(block) } }
    func attach(_ urls: [URL], to id: Int64) { act { try take(urls, to: id) } }
    private func take(_ urls: [URL], to id: Int64) throws {
        // Files from other apps can only be read while this is asked for.
        let opened = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { for url in opened { url.stopAccessingSecurityScopedResource() } }
        try store.attach(urls, to: id)
    }
    /// True once the file is here.
    func load(_ file: Attachment) async -> Bool {
        error = nil
        do { try await poco.fetch(file) } catch { self.error = error is URLError ? "The connection broke. Touch the file again to go on." : error.localizedDescription }
        return FileManager.default.fileExists(atPath: file.path)
    }
    func detach(_ file: Int64) { act { try store.detach(file) } }
    func answer(_ id: Int64, _ text: String) -> Bool { done { try store.answer(id, text) } }
    /// A result that was seen no longer calls for attention, on any device.
    func look(_ id: Int64) { if agents[id]?.state == .result, agents[id]?.looked == false { act { try store.quietly { try store.look(id) } } } }
    func draw(_ id: Int64, _ icon: String?) { act { try store.quietly { try store.draw(id, icon) }; leave() } }
    private func done(_ body: () throws -> Void) -> Bool { act(body); return error == nil }

    // MARK: The sheet

    /// Lays a task open. Without one the sheet goes away, and from a subtask it goes back to its task.
    func lay(_ id: Int64?) {
        keep()
        planner.leave()
        error = nil
        guard let id, let item = item(id), !item.heading else { return detail = nil }
        detail = id
        look(id)
    }
    func fold() { lay(detail.flatMap(item).flatMap { isStep($0) ? $0.parent : nil }) }
    /// Gives a task to an agent, or keeps it. An agent gets the brief, which has to be pasted there: nothing starts by itself yet.
    func hand(_ id: Int64) -> String? {
        let who = giver
        guard done({ try store.hand(id, to: who) }), who != Agent.me else { return nil }
        return brief(id)
    }
    func sendBack(_ id: Int64, _ text: String) -> String? { done { try store.sendBack(id, text) } ? brief(id) : nil }
    /// A result that is good enough ticks its task.
    func accept(_ id: Int64) { toggle(id); lay(nil) }

    // MARK: Moving around

    func open(_ new: Page) {
        lay(nil)
        if text.hasPrefix("/") { text = "" }
        page = new
        draft.group = if case .group(let id) = new { id } else { nil }
        reload()
    }
    /// The page a sideways swipe leads to. A quick flick counts as much as a long way.
    /// From the margin it goes straight to All, as a swipe from the edge goes back in other apps.
    func beside(moved: Double, speed: Double, margin: Bool = false) -> Page? {
        let reach = moved + speed * 0.2
        guard abs(reach) > 100, moved * reach > 0 else { return nil }
        let back = moved > 0
        // Search and the archive have no neighbours, only a way back.
        if searching { return back ? page : nil }
        if page == .archive || margin && back { return back && page != .all ? .all : nil }
        let pages = [.all, .group(nil)] + projects.map { Page.group($0.id) }
        guard let at = pages.firstIndex(of: page) else { return nil }
        return pages.indices.contains(at + (back ? -1 : 1)) ? pages[at + (back ? -1 : 1)] : nil
    }
    /// Syncs, and returns when it is over.
    @MainActor func refresh() async {
        poco.sync()
        while poco.state == .syncing, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    }
    /// A touch on a selected entry lets go of it.
    func select(_ id: Int64) {
        let same = mode == .acting(id)
        keep()
        if !same { mode = .acting(id) }
    }
    func edit(_ id: Int64) {
        keep()
        guard let item = item(id) else { return }
        kept = text
        mode = .editing(id)
        text = item.text
    }
    /// Who goes on to something else keeps the edit. Only cancel drops it.
    func keep() {
        if case .editing(let id) = mode, !text.allSatisfy(\.isWhitespace) { let new = text; act { try store.edit(id, new) } }
        leave()
    }
    /// Back to writing, with the text from before.
    func leave() {
        let edited = editing
        mode = .writing
        if edited { text = kept; kept = "" }
    }

    // MARK: Writing

    /// What the keyboard writes. Return hands it over, pasted lines become one.
    func type(_ new: String) {
        guard new.contains(where: \.isNewline) else { text = new; return }
        // The field can hold on to a return that the search has no use for.
        if searching, !editing { text = new.filter { !$0.isNewline }; return }
        if new.filter({ !$0.isNewline }) == text { submit() } else { text = new.split(whereSeparator: \.isNewline).joined(separator: " ") }
    }
    func submit() {
        if case .editing(let id) = mode {
            let new = text
            act { try store.edit(id, new); leave() }
            return
        }
        let line = text.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, line != "#", !searching else { return }
        act {
            if naming {
                let made = try store.add(String(line.dropFirst()), heading: true)
                page = .group(made)
                draft.group = made
            } else {
                let words = draft.time.trimmingCharacters(in: .whitespaces), time = When.parse(words, now: store.now)
                if !words.isEmpty, time == nil { throw Failure(Self.timeHelp) }
                let made = try time.map { try store.add(line, to: draft.group, at: $0.start..<$0.stop) } ?? store.add(line, to: draft.group)
                if !draft.note.isEmpty { try store.describe(made, draft.note) }
                if !draft.files.isEmpty { try take(draft.files, to: made) }
                // A new task would not be seen in the archive.
                if page == .archive { page = .group(nil) }
                draft = Draft(group: draft.group)
            }
            text = ""
        }
    }
    func toggle(_ id: Int64) {
        if page == .all, item(id)?.done == nil {
            leaving.insert(id)
            // The pen needs a moment to go through the text.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.leaving.remove(id) }
        }
        act { try store.toggle(id); if mode == .acting(id) { leave() } }
    }
    func move(_ id: Int64, to group: Int64?) { act { try store.move(id, to: group); leave() } }
    func delete(_ id: Int64) { act { try store.delete(id) } }
    func archive() { act { try store.archive() } }
    func arrange(_ list: [Item], from: IndexSet, to: Int) {
        let moved = from.map { list[$0].id }
        var ids = list.map(\.id)
        let at = to - from.filter { $0 < to }.count
        ids.removeAll(where: moved.contains)
        ids.insert(contentsOf: moved, at: at)
        act { try store.arrange(ids) }
    }
    /// One place up or down in its group, for those who cannot drag.
    func shift(_ item: Item, by step: Int) {
        let list = item.heading ? projects : tasks(in: item.parent)
        guard let at = list.firstIndex(where: { $0.id == item.id }), list.indices.contains(at + step) else { return }
        arrange(list, from: [at], to: step < 0 ? at - 1 : at + 2)
    }
    func undo() { act { try store.undo() } }
    func redo() { act { try store.redo() } }

    /// The state of poco in words.
    var status: String {
        let left = waiting == 0 ? "" : ", \(waiting) waiting"
        return switch sync {
        case .off: "Not connected to poco"
        case .connecting: "Connecting to poco…"
        case .syncing: "Saving in poco…"
        case .synced(let date): "Saved in poco at \(date.formatted(.dateTime.hour().minute().locale(Self.english)))\(left)"
        case .offline: "Offline\(left)"
        case .failed(let text): text
        }
    }
}
