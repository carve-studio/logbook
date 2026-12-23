import SwiftUI
import UIKit

/// Where things stand: the margin, the title, the text after a point, and the heights of the seam and of the bar.
private enum Place { static let margin: CGFloat = 56, title: CGFloat = 82, row: CGFloat = 44, seam: CGFloat = 28, bar: CGFloat = 64 }

/// The days above, the tasks below, and between them a seam that a finger can pull.
struct JournalView: View {
    @Environment(Journal.self) private var journal
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    /// The heights the pen runs between.
    @State private var icons: [Journal.Page: CGFloat] = [:]
    /// Cells of a list only agree with the rest of the page about the global space.
    @State private var top: CGFloat = 0
    @State private var title: CGFloat = 0
    @State private var bar: CGFloat = 0
    /// How far a finger has pulled the page, and the side the next one comes from.
    @State private var pull: CGFloat = 0
    @State private var side: Edge?
    /// How far a finger has pulled the seam.
    @State private var seam: CGFloat?
    /// The height of the line that was touched last. Its sheet uncrumples from there.
    @State private var touched: CGFloat = 0
    @State private var page = Page()
    private var planner: Planner { journal.planner }
    private var calm: Animation? { still ? nil : .smooth(duration: 0.3) }

    var body: some View {
        Group { if planner.page == .focus { FocusView() } else { home } }
            .modifier(Rounds())
            .background(Tone.paper.ignoresSafeArea())
            .foregroundStyle(Tone.ink)
            .tint(Tone.ink)
            .animation(calm, value: planner.page)
            .animation(calm, value: planner.reached)
            .animation(calm, value: planner.mode == .looking)
            .animation(calm, value: journal.typing)
            .animation(calm, value: journal.mode)
            .animation(calm, value: journal.page)
            .animation(calm, value: journal.detail)
            .animation(calm, value: journal.items.map(\.id))
            .sensoryFeedback(.success, trigger: journal.ticked) { $1 > $0 }
            .sensoryFeedback(.selection, trigger: journal.mode)
            .sensoryFeedback(.selection, trigger: journal.page)
            .sensoryFeedback(.selection, trigger: planner.page)
            .sensoryFeedback(.impact(weight: .light), trigger: journal.detail) { $1 != nil }
            .sensoryFeedback(.error, trigger: journal.error) { $1 != nil }
            .onChange(of: phase) { if phase == .active { planner.wake() } }
    }

    // MARK: The seam

    private var home: some View {
        VStack(spacing: 0) {
            WeekView()
            GeometryReader { box in
                let room = box.size.height, days = days(room)
                VStack(spacing: 0) {
                    if days > 0 { DaysView().frame(height: days).clipped() }
                    handle(room)
                    lower.frame(maxHeight: .infinity).clipped()
                }
            }
        }
    }
    /// How high the days are at a place of the seam.
    private func high(_ page: Planner.Page, _ room: CGFloat) -> CGFloat {
        switch page { case .days: max(0, room - Place.seam - Place.bar); case .split: room * 0.46; default: 0 }
    }
    private func days(_ room: CGFloat) -> CGFloat {
        if journal.detail != nil || journal.typing { return 0 }
        let base = planner.reached && planner.page != .days ? room * 0.7 : high(planner.page, room)
        return min(max(0, base + (seam ?? 0)), high(.days, room))
    }
    private func handle(_ room: CGFloat) -> some View {
        Seam().fill(Tone.ink)
            .overlay { PenStroke().stroke(Tone.paper, style: StrokeStyle(lineWidth: 3, lineCap: .round)).frame(width: 50, height: 4) }
            .frame(height: Place.seam)
            // The ink is thinner than a finger.
            .contentShape(.rect.inset(by: -10))
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { now in
                if journal.detail != nil { journal.lay(nil) }
                seam = now.translation.height
            }.onEnded { now in
                let end = high(planner.page, room) + now.predictedEndTranslation.height
                let next = [Planner.Page.list, .split, .days].min { abs(high($0, room) - end) < abs(high($1, room) - end) }!
                withAnimation(still ? nil : .snappy) { seam = nil; planner.open(next) }
            })
            .onTapGesture {
                if journal.detail != nil { return journal.lay(nil) }
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                planner.open(planner.page == .list ? .split : .list)
            }
            .onDrop(of: [.text], delegate: Landing(planner: planner))
            .zIndex(1)
            .accessibilityElement()
            .accessibilityLabel("Calendar")
            .accessibilityValue(planner.page == .list ? "Closed" : planner.page == .split ? "Half open" : "Open")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { planner.open(planner.page == .list ? .split : .list) }
            .accessibilityAdjustableAction { way in planner.open(way == .increment ? (planner.page == .list ? .split : .days) : planner.page == .days ? .split : .list) }
    }
    private var lower: some View {
        ZStack {
            Group {
                if planner.page == .days, seam == nil, !journal.typing { foot } else { list }
            }
            .opacity(journal.detail == nil ? 1 : 0)
            .allowsHitTesting(journal.detail == nil)
            .accessibilityHidden(journal.detail != nil)
            if let id = journal.detail { SheetView(id: id, page: page).id(id).transition(still ? .opacity : .identity) }
            Stage(detail: journal.detail, deeper: journal.detail.flatMap(journal.item).map(journal.isStep) ?? false, from: touched, page: page, still: still).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    /// What is left of the tasks below a whole day.
    private var foot: some View {
        Group {
            if planner.mode != .looking || planner.said != nil || journal.error != nil { PlanBar() }
            else {
                HStack(spacing: 0) {
                    Button { planner.open(.split) } label: {
                        HStack(spacing: 0) {
                            pageMark(active, on: true).frame(width: Place.margin).padding(.trailing, Place.title - Place.margin)
                            Text(head).hand(24).lineLimit(1)
                            Text(open == 1 ? "1 task" : "\(open) tasks").hand(14).foregroundStyle(Tone.soft).padding(.leading, 14)
                            Spacer(minLength: 8)
                        }
                        .frame(maxHeight: .infinity).contentShape(.rect)
                    }
                    .accessibilityHint("Shows the tasks")
                    Button { planner.new() } label: { Mark(.new).foregroundStyle(Tone.soft).frame(width: 56, height: Place.bar).contentShape(.rect) }.accessibilityLabel("New entry")
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private var open: Int { if case .group(let id) = journal.page { journal.tasks(in: id).filter { $0.done == nil }.count } else { Turn.allCases.flatMap(journal.tasks).filter { $0.done == nil }.count } }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                margin
                VStack(alignment: .leading, spacing: 0) { header; content }.clipped()
            }
            .opacity(planner.hold?.slip != nil && planner.carried != nil ? 0.4 : 1)
            .gesture(turning())
            Group {
                if planner.mode != .looking || planner.said != nil { PlanBar() } else { BarView(turning: turning()) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY + 30 } action: { bar = $0 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top = $0 }
        .overlay(alignment: .topLeading) { pen }
    }

    // MARK: Turning pages

    private func turning() -> Sideways {
        Sideways(tasks: true) { moved, margin in
            side = moved < 0 ? .trailing : .leading
            // Without a page on that side it gives a little and holds.
            pull = journal.beside(moved: moved < 0 ? -200 : 200, speed: 0, margin: margin) == nil ? moved / 6 : moved
        } ended: { moved, speed, margin in
            let next = journal.beside(moved: moved, speed: speed, margin: margin)
            withAnimation(calm) {
                if let next { journal.open(next) }
                pull = 0
            } completion: { if pull == 0 { side = nil } }
        }
    }
    /// What belongs to one page and moves with it.
    private func leaf(_ content: some View) -> some View {
        content
            .id(journal.page)
            .transition(still ? .identity : side.map { .push(from: $0) } ?? .opacity)
            .offset(x: still ? 0 : pull)
    }

    // MARK: Margin

    private var active: Journal.Page { journal.searching || journal.page == .archive ? .all : journal.page }
    private var margin: some View {
        ScrollViewReader { margin in ScrollView {
            VStack(spacing: 6) {
                mark(.all, "Your turn")
                mark(.group(nil), "Inbox")
                ForEach(journal.projects) { project in mark(.group(project.id), project.text) }
                Button { journal.lay(nil); journal.text = "# "; journal.typing = true } label: { Mark(.new, 20, 1.5).foregroundStyle(Tone.pebble).frame(width: Place.margin, height: 48).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("New project")
            }
            .padding(.top, 10)
        }
        .scrollIndicators(.hidden)
        .onChange(of: journal.page) { withAnimation(calm) { margin.scrollTo(active) } }
        }
        .frame(width: Place.margin)
        .padding(.trailing, Place.title - Place.margin - 16)
    }
    @ViewBuilder private func pageMark(_ page: Journal.Page, on: Bool) -> some View {
        if case .group(let id) = page { GroupMark(group: id, width: on ? 2.4 : 1.5, bold: on) }
        else { Pen.path(Pen.all).stroke(style: StrokeStyle(lineWidth: on ? 2.4 : 1.5, lineCap: .round, lineJoin: .round)).frame(width: 28, height: 28) }
    }
    private func mark(_ page: Journal.Page, _ name: String) -> some View {
        let on = page == active
        return Button { journal.open(page) } label: {
            pageMark(page, on: on).foregroundStyle(on ? Tone.ink : Tone.soft).frame(width: Place.margin, height: 48).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(page)
        .onDrop(of: [.text], isTargeted: nil) { providers in
            guard case .group(let group) = page, let id = Carrier.id(providers) else { return false }
            planner.drop(false)
            journal.move(id, to: group)
            return true
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: { icons[page] = $0 }
    }

    /// The pen runs to the project that is open, or to the bar.
    @ViewBuilder private var pen: some View {
        let last = journal.projects.last.map { Journal.Page.group($0.id) } ?? .group(nil)
        let to: CGFloat? = journal.naming || journal.searching && journal.selected == nil ? bar : { if case .group = journal.page { title } else { nil } }()
        if let to, let from = icons[journal.naming ? last : active], from > top {
            PenLine(from: (journal.naming ? from + 30 : from) - top, to: to - top)
                .stroke(Tone.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .animation(still ? nil : .smooth(duration: 0.25), value: to)
        }
    }

    // MARK: Head

    private var head: String {
        if journal.searching { return "Search" }
        return switch journal.page { case .all: Turn.yours.name; case .archive: "Archive"; case .group(let id): journal.name(of: id) }
    }
    private var header: some View {
        leaf(Group {
            if case .group(let id?) = journal.page, !journal.searching {
                Button { journal.select(id) } label: { Text(head).hand(24, bold: journal.selected == id) }.buttonStyle(.plain).accessibilityHint("Rename or delete the project")
            } else { Text(head).hand(24) }
        }
        .lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader))
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.top, 10).padding(.leading, 16).padding(.trailing, 12)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY + 7 } action: { title = $0 }
    }

    // MARK: Lines

    private var content: some View {
        leaf(List {
            Group {
                if journal.searching { ForEach(journal.found) { line($0) }; ForEach(journal.log) { line($0) } }
                else {
                    switch journal.page {
                    case .all: turns
                    case .group(let id): tasks(id)
                    case .archive: archive
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await journal.refresh() }
        .gesture(Blank {
            journal.keep()
            planner.leave()
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }))
    }

    /// Who has to act next: first the user, then the agents, then what nobody has.
    @ViewBuilder private var turns: some View {
        let yours = journal.tasks(.yours)
        if yours.isEmpty { Text("Nothing waits for you").hand().foregroundStyle(Tone.soft).padding(.leading, 16).frame(minHeight: Place.row) }
        ForEach(yours) { line($0) }
        ForEach([Turn.agents, .open], id: \.self) { turn in
            let list = journal.tasks(turn)
            if !list.isEmpty {
                Text(turn.name).hand(19).foregroundStyle(Tone.soft).padding(.leading, 16).padding(.top, 18).frame(minHeight: 50, alignment: .bottomLeading).accessibilityAddTraits(.isHeader)
                ForEach(list) { line($0) }
            }
        }
        plain("Archive") { journal.open(.archive) }.padding(.top, 14)
        if journal.sync == .off { plain("Connect to poco") { journal.poco.connect() } }
        sweep
    }
    private func plain(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).hand().foregroundStyle(Tone.soft).padding(.leading, 16).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
    /// Takes everything that is ticked off the list, in all projects.
    @ViewBuilder private var sweep: some View { if journal.ticked > 0 { plain("Archive \(journal.ticked) done") { journal.archive() } } }

    @ViewBuilder private func tasks(_ group: Int64?) -> some View {
        let list = journal.tasks(in: group)
        ForEach(list) { line($0) }.onMove { journal.arrange(list, from: $0, to: $1) }
        sweep
    }
    @ViewBuilder private var archive: some View {
        if journal.days.isEmpty { Text("Nothing here yet").hand().foregroundStyle(Tone.soft).padding(.leading, 16).frame(minHeight: 56) }
        ForEach(journal.days, id: \.name) { day in
            Text(day.name).hand().foregroundStyle(Tone.soft).padding(.leading, 16).frame(minHeight: 52, alignment: .bottomLeading).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            ForEach(day.items) { line($0) }
        }
    }
    private func line(_ item: Item) -> some View {
        TaskLine(item: item) { touched = $0; journal.lay(item.id) }
            .modifier(Carried(item: item))
            .modifier(Swipes(item: item))
    }
}

/// A task can be held and pulled onto the days, onto a date or onto a project.
private struct Carried: ViewModifier {
    let item: Item
    @Environment(Journal.self) private var journal
    func body(content: Content) -> some View {
        if item.done == nil, item.archived == nil {
            content.onDrag {
                let planner = journal.planner!
                planner.carry(item.id)
                return Carrier(item) { if planner.carried == item.id { planner.drop(false) } }
            }
        } else { content }
    }
}
/// Right for done, left for a time and delete.
private struct Swipes: ViewModifier {
    let item: Item
    @Environment(Journal.self) private var journal
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { journal.delete(item.id) } label: { Label { Text("Delete") } icon: { Pen.Icon.delete.image(Tone.paper, .light) } }.tint(Tone.claude)
                if item.archived == nil, item.done == nil { Button { journal.planner.plan(item.id) } label: { Label { Text("Plan") } icon: { Pen.Icon.plan.image(Tone.ink, scheme) } }.tint(Tone.taken) }
            }
            .swipeActions(edge: .leading) {
                Button { journal.toggle(item.id) } label: { Label { Text(item.done == nil ? "Done" : "Reopen") } icon: { (item.done == nil ? Pen.Icon.done : .undo).image(Tone.paper, scheme) } }.tint(Tone.ink)
            }
    }
}

/// A text with the line that the pen draws through it.
struct Struck: View {
    let item: Item
    var faint = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let done = item.done != nil
        Text(item.text)
            .foregroundStyle(faint || done ? Tone.soft : Tone.ink)
            .overlayPreferenceValue(Text.LayoutKey.self) { texts in
                GeometryReader { box in
                    if let text = texts.first {
                        let origin = box[text.origin]
                        Strike(seed: item.id, lines: text.layout.map { $0.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y) })
                            .trim(to: done ? 1 : 0)
                            .stroke(Tone.soft, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    }
                }
                .allowsHitTesting(false)
            }
            .animation(still ? nil : .timingCurve(0.4, 0.1, 0.4, 1, duration: done ? 0.5 : 0.25), value: done)
    }
}

/// How it stands with the agent of a task.
struct Sign: View {
    let agent: Agent
    var size: CGFloat = 26
    @Environment(Journal.self) private var journal
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Group {
            switch agent.shown(at: journal.store.now) {
            case .question: Mark(.ask, size, 2.3)
            case .result: Mark(.done, size, 2.3)
            case .working:
                if still { Mark(.work, size, 2.2) } else { Mark(.work, size, 2.2).phaseAnimator([1, 0.35]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.9) } }
            case .waiting: Circle().stroke(lineWidth: 1.6).frame(width: 7.5, height: 7.5).frame(width: size, height: size)
            }
        }
        .foregroundStyle(Tone.agent(agent.who))
    }
}

/// A point to tick, a text to open, and what an agent says about it.
struct TaskLine: View {
    let item: Item
    /// Gets the height of the touch on the screen.
    let open: (CGFloat) -> Void
    @Environment(Journal.self) private var journal
    private var done: Bool { item.done != nil }
    private var agent: Agent? { done ? nil : journal.agents[item.id].flatMap { $0.turn == .open ? nil : $0 } }
    private var timed: Bool { agent == nil && journal.blocks[item.id]?.contains { $0.stop > journal.store.now } == true }

    var body: some View {
        let hint = journal.hint(item)
        HStack(alignment: .top, spacing: 0) {
            Button { journal.toggle(item.id) } label: {
                Point(item: item).foregroundStyle(done ? Tone.soft : Tone.ink).frame(width: 40, height: Place.row).contentShape(.rect)
            }
            .buttonStyle(.plain)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Struck(item: item, faint: journal.isIdle(item)).hand()
                    if !hint.isEmpty {
                        HStack(spacing: 5) {
                            if timed { Mark(.time, 15, 1.4) }
                            Text(hint).hand(14).lineLimit(agent?.turn == .yours ? 2 : 1)
                        }
                        .foregroundStyle(agent.map { Tone.agent($0.who) } ?? Tone.soft)
                    }
                }
                .padding(.vertical, 11)
                Spacer(minLength: 0)
                if let agent { Sign(agent: agent).padding(.top, 9) }
            }
            .contentShape(.rect)
            .onTapGesture(coordinateSpace: .global) { open($0.y) }
        }
        .padding(.trailing, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([item.text, agent?.name, hint].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: ", "))
        .accessibilityValue(done ? "Done" : "Open")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the task")
        .accessibilityAction { open(0) }
        .accessibilityAction(named: done ? "Reopen" : "Done") { journal.toggle(item.id) }
        .accessibilityActions {
            if item.archived == nil {
                Button("Plan a time") { journal.planner.plan(item.id) }
                Button("Move up") { journal.shift(item, by: -1) }
                Button("Move down") { journal.shift(item, by: 1) }
            }
        }
    }
}

/// How the list stands with poco: a ring without a connection, a point with one.
struct PocoMenu: View {
    @Environment(Journal.self) private var journal
    var body: some View {
        Menu {
            Section(journal.status) {
                if journal.poco.connected {
                    Button("Sync now") { journal.poco.sync() }
                    Button("Disconnect", role: .destructive) { journal.poco.disconnect() }
                } else { Button("Connect to poco…") { journal.poco.connect() }.disabled(journal.sync == .connecting) }
            }
        } label: {
            ZStack {
                Circle().stroke(Tone.soft, lineWidth: 1.6)
                switch journal.sync {
                case .synced where journal.waiting == 0: Circle().fill(Tone.soft)
                case .failed: Text("!").hand(13, bold: true).foregroundStyle(Tone.ink).dynamicTypeSize(.large)
                default: EmptyView()
                }
            }
            .frame(width: 15, height: 15)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("poco")
        .accessibilityValue(journal.status)
    }
}

/// Paper to write on, or ink with what the selected project can do.
struct BarView: View {
    let turning: Sideways
    @Environment(Journal.self) private var journal
    @FocusState private var focus: Field?
    private enum Field { case text, time, note }
    /// A return is on its way to the journal.
    @State private var handing = false
    /// What is written next to the text of the task.
    @State private var extra: Field?
    @State private var choosing = false

    /// The sheet of a new task, over the keyboard.
    private var writes: Bool { focus != nil && !journal.editing && !journal.searching && !journal.naming }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Trouble()
            ZStack(alignment: .leading) {
                if journal.acting { actions.transition(.move(edge: .bottom)) } else { field }
            }
        }
        .onChange(of: journal.editing) { focus = journal.editing ? .text : nil }
        .onChange(of: journal.acting) { if journal.acting { focus = nil } }
        .onChange(of: focus) { if !choosing { journal.typing = focus != nil } }
        // A touch elsewhere can ask for the keyboard.
        .onChange(of: journal.typing) { if journal.typing, focus == nil { focus = .text } }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.data], allowsMultipleSelection: true) {
            if case .success(let urls) = $0 { journal.draft.files += urls }
            focus = .text
        }
        .onDisappear { journal.typing = false }
    }

    /// On return the field writes its text a second time. What clears it has to come after that.
    private func type(_ new: String) {
        if handing { return }
        guard new.contains(where: \.isNewline) else { return journal.type(new) }
        if journal.searching, !journal.editing { focus = nil }
        let old = journal.text
        // The field only draws a change of what it holds itself, so the journal takes the return along for a moment.
        journal.text = new
        handing = true
        DispatchQueue.main.async {
            handing = false
            journal.text = old
            journal.type(new)
            if journal.text.isEmpty { extra = nil }
        }
    }
    private func add() { journal.submit(); if journal.error == nil { extra = nil; focus = .text } }

    private var field: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                Group {
                    if writes { Circle().stroke(Tone.ink, lineWidth: 1.8).frame(width: 9, height: 9) }
                    else { Mark(journal.searching ? .search : journal.editing ? .rename : .new, 24, 1.7).foregroundStyle(Tone.soft) }
                }
                .frame(width: 34, height: Place.bar).padding(.leading, writes ? 14 : Place.title - 9)
                .contentShape(.rect).onTapGesture { focus = .text }
                TextField("New task", text: Binding { journal.text } set: { type($0) }, prompt: Text(journal.searching ? "Search" : "New task").foregroundStyle(Tone.soft), axis: .vertical)
                    .hand()
                    .lineLimit(1...5)
                    .focused($focus, equals: .text)
                    .submitLabel(.done)
                    .padding(.vertical, 20).padding(.leading, 6)
                if journal.editing || !journal.text.isEmpty { key(.close, journal.editing ? "Cancel" : "Clear") { if journal.editing { journal.leave() } else { journal.text = "" } } }
                else if !writes {
                    key(.search, "Search") { journal.text = "/"; focus = .text }
                    if journal.canUndo || journal.canRedo {
                        Menu { Button("Redo") { journal.redo() }.disabled(!journal.canRedo) } label: { icon(.undo) } primaryAction: { journal.undo() }.accessibilityLabel("Undo")
                    }
                }
            }
            if writes { extras; tools }
        }
        .padding(.trailing, 10)
        .background { if writes { PenBox().fill(Tone.sheet).shadow(color: .black.opacity(0.12), radius: 9, y: -4).padding(.horizontal, -3).padding(.bottom, -3) } }
        .contentShape(.rect)
        // With the keyboard up, a sideways finger moves the cursor.
        .gesture(turning.when(focus == nil))
    }
    @ViewBuilder private var extras: some View {
        @Bindable var journal = journal
        if extra == .time || !journal.draft.time.isEmpty { more(.time, "A time like fri 13 to 15", $journal.draft.time, .time) }
        if extra == .note || !journal.draft.note.isEmpty { more(.note, "Description", $journal.draft.note, .note) }
        ForEach(journal.draft.files, id: \.self) { file in
            HStack(spacing: 8) {
                Mark(.file, 18, 1.5).frame(width: 34)
                Text(file.lastPathComponent).hand(15).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Button { journal.draft.files.removeAll { $0 == file } } label: { Mark(.close, 16, 1.6).foregroundStyle(Tone.soft).frame(width: 44, height: 36).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Remove \(file.lastPathComponent)")
            }
            .padding(.leading, 14)
        }
    }
    private func more(_ icon: Pen.Icon, _ prompt: String, _ text: Binding<String>, _ name: Field) -> some View {
        HStack(spacing: 6) {
            Mark(icon, 18, 1.5).foregroundStyle(Tone.soft).frame(width: 34)
            TextField(prompt, text: text, prompt: Text(prompt).foregroundStyle(Tone.soft)).hand(15).focused($focus, equals: name).submitLabel(.done).onSubmit(add).frame(minHeight: 36)
        }
        .padding(.leading, 14)
    }
    private var tools: some View {
        HStack(spacing: 0) {
            Menu {
                Picker("Project", selection: Binding { journal.draft.group } set: { journal.draft.group = $0 }) { ForEach([nil] + journal.projects.map { Optional($0.id) }, id: \.self) { Text(journal.name(of: $0)).tag($0) } }
            } label: {
                HStack(spacing: 8) { GroupMark(group: journal.draft.group, size: 24, width: 1.7); Text(journal.name(of: journal.draft.group)).hand(15).lineLimit(1) }.frame(minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel("Project").accessibilityValue(journal.name(of: journal.draft.group))
            .padding(.leading, 20).padding(.trailing, 10)
            tool(.plan, "Time", !journal.draft.time.isEmpty) { extra = .time; focus = .time }
            tool(.note, "Description", !journal.draft.note.isEmpty) { extra = .note; focus = .note }
            tool(.file, "File", !journal.draft.files.isEmpty) { choosing = true }
            Spacer(minLength: 0)
            Button(action: add) { Mark(.send, 24, 2.2).foregroundStyle(Tone.paper).frame(width: 44, height: 42).background { PenBox().fill(journal.text.isEmpty ? Tone.pebble : Tone.ink) }.contentShape(.rect) }
                .buttonStyle(.plain).disabled(journal.text.isEmpty).accessibilityLabel("Add")
        }
        .padding(.trailing, 6).padding(.bottom, 10)
    }
    private func tool(_ mark: Pen.Icon, _ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Mark(mark, 24, on ? 2.2 : 1.7).foregroundStyle(on ? Tone.ink : Tone.soft).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(name)
    }
    private func icon(_ mark: Pen.Icon) -> some View { Mark(mark, 24, 1.7).foregroundStyle(Tone.soft).frame(width: 48, height: Place.bar).contentShape(.rect) }
    private func key(_ mark: Pen.Icon, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { icon(mark) }.buttonStyle(.plain).accessibilityLabel(label)
    }

    /// What a project can do. Tasks have their own sheet.
    private var actions: some View {
        InkBar {
            if case .acting(let id) = journal.mode, let item = journal.item(id) {
                let tasks = journal.tasks(in: id), done = tasks.contains { $0.done == nil }
                Button { journal.edit(id) } label: { InkMark(.rename, "Rename") }
                Menu {
                    ForEach(Pen.icons, id: \.name) { icon in Button(icon.name) { journal.draw(id, icon.name) } }
                    Button("First letter") { journal.draw(id, nil) }
                } label: { InkMark(.today, "Icon") }
                if !tasks.isEmpty { Button { journal.toggle(id) } label: { InkMark(done ? .done : .undo, done ? "All done" : "Reopen all") } }
                Button { journal.delete(id) } label: { InkMark(.delete, "Delete") }
                Menu {
                    Button("Earlier in the margin") { journal.shift(item, by: -1) }
                    Button("Later in the margin") { journal.shift(item, by: 1) }
                } label: { InkMark(.more, "More") }
                Button { journal.leave() } label: { InkMark(.close, "Close") }
            }
        }
    }
}

private extension UIGestureRecognizer {
    /// Whether a line of a list is at this place of the window.
    func isOnLine(_ place: CGPoint) -> Bool {
        var view = (view as? UIWindow ?? view?.window)?.hitTest(place, with: nil)
        while let at = view, !(at is UICollectionViewCell) { view = at.superview }
        return view != nil
    }
}

/// A finger that goes sideways, anywhere but on a task. A task has its own swipes.
struct Sideways: UIGestureRecognizerRepresentable {
    /// Whether the lines are tasks. Projects have no swipes of their own.
    let tasks: Bool
    var on = true
    /// How far, how fast, and whether it began in the margin.
    let moved: (CGFloat, Bool) -> Void, ended: (CGFloat, CGFloat, Bool) -> Void

    final class Guide: NSObject, UIGestureRecognizerDelegate {
        var margin = false, tasks = false
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: nil), way = pan.translation(in: nil), now = pan.location(in: nil)
            let start = CGPoint(x: now.x - way.x, y: now.y - way.y)
            margin = start.x < Place.margin
            return abs(speed.x) > abs(speed.y) && !(tasks && pan.isOnLine(start))
        }
        /// The list only scrolls once this is not a swipe.
        func gestureRecognizer(_: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
    func makeCoordinator(converter _: CoordinateSpaceConverter) -> Guide { Guide() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { context.coordinator.tasks = tasks; pan.isEnabled = on }
    func when(_ on: Bool) -> Self { var new = self; new.on = on; return new }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let way = pan.translation(in: nil).x, margin = context.coordinator.margin
        switch pan.state {
        case .began, .changed: moved(way, margin)
        case .ended: ended(way, pan.velocity(in: nil).x, margin)
        case .cancelled, .failed: ended(0, 0, margin)
        default: break
        }
    }
}

/// A touch on the paper below the lines.
struct Blank: UIGestureRecognizerRepresentable {
    let touched: () -> Void

    final class Guide: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { !gesture.isOnLine(gesture.location(in: nil)) }
    }
    func makeCoordinator(converter _: CoordinateSpaceConverter) -> Guide { Guide() }
    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer()
        tap.delegate = context.coordinator
        return tap
    }
    func handleUIGestureRecognizerAction(_ tap: UITapGestureRecognizer, context _: Context) { if tap.state == .ended { touched() } }
}
