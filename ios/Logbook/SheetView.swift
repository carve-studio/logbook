import PhotosUI
import QuickLook
import SwiftUI

/// An open task as a sheet of paper: what the user wants, and below it what the agent writes back. Its bar has one main action.
struct SheetView: View {
    let id: Int64
    let page: Page
    private enum Field: Hashable { case title, note, step, answer, edit(Int64) }
    @Environment(Journal.self) private var journal
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var field: Field?
    @ScaledMetric(relativeTo: .body) private var pitch: CGFloat = 32
    @State private var title = ""
    @State private var note = ""
    @State private var step = ""
    @State private var answer = ""
    /// The subtask whose text is being changed.
    @State private var editing: Int64?
    @State private var draft = ""
    /// A result goes back with what should change.
    @State private var returning = false
    /// The subtask that a finger moves, and how far.
    @State private var held: (id: Int64, way: CGFloat, order: [Int64])?
    @State private var said: String?
    @State private var older = false
    @State private var choosing = false
    @State private var picking = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var pastes = UIPasteboard.general.hasImages
    @State private var shown: URL?

    private var item: Item? { journal.item(id) }
    private var agent: Agent? { journal.agents[id] }
    private var isStep: Bool { item.map(journal.isStep) ?? false }
    private var isOpen: Bool { item.map { $0.done == nil && $0.archived == nil } ?? false }
    private var turn: Turn { agent?.turn ?? .open }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { page in ScrollView {
                VStack(spacing: 0) {
                    sheet
                    if isOpen, turn == .open { chooser }
                    Color.clear.frame(height: 60)
                }
                .padding(.top, 22)
                .frame(maxWidth: .infinity)
                // A touch beside the paper closes it.
                .background { Color.clear.contentShape(.rect).onTapGesture { close() } }
            }
            // What the agent wants to know comes first, however long the task is.
            .onAppear { if turn == .yours { page.scrollTo("end", anchor: .bottom) } }
            .onChange(of: returning) { if returning { withAnimation(still ? nil : .smooth) { page.scrollTo("end", anchor: .bottom) } } }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background { Color.clear.contentShape(.rect).onTapGesture { close() } }
            .opacity(still || page.laid.contains(id) ? 1 : 0)
            bar
        }
        .onAppear {
            title = item?.text ?? ""
            note = journal.notes[id] ?? ""
        }
        // A text from another device must not disturb the one that is being written.
        .onChange(of: journal.notes[id]) { if field != .note { note = journal.notes[id] ?? "" } }
        .onChange(of: item?.text) { if field != .title { title = item?.text ?? "" } }
        .onChange(of: agent?.state) { journal.look(id); returning = false }
        .onChange(of: field) { old, _ in
            if old == .note { journal.describe(id, note) }
            if old == .title { rename() }
            if let editing, old == .edit(editing) { save() }
        }
        .onDisappear { keep() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.data], allowsMultipleSelection: true) { if case .success(let urls) = $0 { journal.attach(urls, to: id) } }
        .photosPicker(isPresented: $picking, selection: $photos, matching: .images)
        .quickLookPreview($shown)
        .onChange(of: photos) {
            let new = photos
            if new.isEmpty { return }
            photos = []
            Task { for photo in new { await add(photo) } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in pastes = UIPasteboard.general.hasImages }
        .sensoryFeedback(.success, trigger: said) { $1 != nil }
        .accessibilityAction(.escape) { close() }
    }
    private func keep() { journal.describe(id, note); rename(); save() }
    private func close() { if field != nil { field = nil } else { keep(); journal.fold() } }
    private func rename() { journal.rename(id, title); title = item?.text ?? "" }

    // MARK: The paper

    private static let margin: CGFloat = 52
    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            VStack(alignment: .leading, spacing: 0) {
                words("Description", $note, .note)
                if !isStep { steps }
                times
                blank
                files(result: false)
                adder
                thread
                blank
                blank.id("end")
            }
            .background { rules }
        }
        .padding(.bottom, 14)
        .buttonStyle(.plain)
        .background { paper }
        .background { Underlay(page: page) }
        .padding(.horizontal, 10)
    }
    private var paper: some View {
        ZStack {
            Torn().fill(Tone.under).rotationEffect(.degrees(-1.1)).padding(.horizontal, 3).offset(y: 4).shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
            Torn().fill(Tone.sheet).rotationEffect(.degrees(0.35)).shadow(color: .black.opacity(0.13), radius: 1, y: 1).shadow(color: .black.opacity(0.11), radius: 11, y: 10)
            Canvas { context, size in
                let w = Self.margin - 10
                var line = Path()
                line.move(to: CGPoint(x: w, y: 8))
                line.addCurve(to: CGPoint(x: w, y: size.height - 12), control1: CGPoint(x: w - 0.6, y: size.height * 0.3), control2: CGPoint(x: w + 0.6, y: size.height * 0.6))
                context.stroke(line, with: .color(Tone.claude.opacity(0.45)), lineWidth: 1)
            }
        }
        .contentShape(.rect)
        // The paper itself takes the touch, so it does not close.
        .onTapGesture { field = nil }
        .accessibilityHidden(true)
    }
    private var rules: some View {
        Canvas { context, size in
            for y in stride(from: pitch * 0.82, to: size.height, by: pitch) {
                context.stroke(PenStroke().path(in: CGRect(x: 10, y: y, width: size.width - 20, height: 1)), with: .color(Tone.rule), lineWidth: 1)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private var blank: some View { Color.clear.frame(height: pitch).allowsHitTesting(false) }
    /// One line of the sheet, with something in its margin.
    private func row(_ margin: some View, _ content: some View) -> some View {
        HStack(alignment: .top, spacing: 0) {
            // Without something in it the margin still takes its place.
            ZStack { Color.clear; margin }.frame(width: Self.margin - 10, height: pitch)
            content.padding(.leading, 11).padding(.trailing, 14).frame(maxWidth: .infinity, minHeight: pitch, alignment: .leading)
        }
    }
    /// Text whose lines stand on the rules.
    private func ruled(_ text: some View, _ size: CGFloat = 17) -> some View {
        let gap = max(0, pitch - Pen.font(size, bold: false, type).lineHeight)
        return text.lineSpacing(gap).padding(.vertical, gap / 2)
    }
    @Environment(\.dynamicTypeSize) private var type

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isStep, let task = item?.parent.flatMap(journal.item) {
                Button { close() } label: { Text(task.text).hand(14).foregroundStyle(Tone.soft).lineLimit(1).padding(.leading, Self.margin + 1).padding(.top, 12).contentShape(.rect) }.accessibilityHint("Goes back to the task")
            }
            HStack(alignment: .top, spacing: 0) {
                Button { keep(); journal.toggle(id) } label: { Group { if let item { Point(item: item).scaleEffect(1.2) } }.frame(width: Self.margin - 10, height: 50).contentShape(.rect) }.accessibilityLabel(isOpen ? "Done" : "Reopen")
                TextField("Task", text: breaks($title) { rename() }, axis: .vertical).hand(22, bold: true).focused($field, equals: .title).submitLabel(.done).padding(.leading, 11).padding(.vertical, 11).disabled(!isOpen)
                Button { field = nil; keep(); journal.fold() } label: { Mark(.close, 18, 1.6).foregroundStyle(Tone.soft).frame(width: 48, height: 50).contentShape(.rect) }.accessibilityLabel("Close")
            }
        }
    }
    /// Return ends the edit, a pasted line break becomes a space.
    private func breaks(_ text: Binding<String>, _ done: @escaping () -> Void) -> Binding<String> {
        Binding { text.wrappedValue } set: { new in
            guard new.contains(where: \.isNewline) else { return text.wrappedValue = new }
            let typed = new.filter { !$0.isNewline } == text.wrappedValue
            if !typed { return text.wrappedValue = new.split(whereSeparator: \.isNewline).joined(separator: " ") }
            DispatchQueue.main.async { field = nil; done() }
        }
    }
    private func words(_ prompt: String, _ text: Binding<String>, _ name: Field) -> some View {
        row(Color.clear, ruled(TextField(prompt, text: text, prompt: Text(prompt).foregroundStyle(Tone.soft), axis: .vertical).hand().focused($field, equals: name)))
    }

    // MARK: Subtasks

    @ViewBuilder private var steps: some View {
        let all = journal.steps(id), order = held?.order ?? all.map(\.id), list = order.compactMap { id in all.first { $0.id == id } }
        ForEach(list) { step in
            Group { if editing == step.id { editor(step) } else { line(step) } }
                .offset(y: held?.id == step.id ? held!.way : 0).zIndex(held?.id == step.id ? 1 : 0)
        }
        if isOpen {
            row(Color.clear, HStack(spacing: 0) {
                Mark(.new, 17, 1.6).foregroundStyle(Tone.soft).frame(width: 22, alignment: .leading)
                TextField("New subtask", text: $step, prompt: Text("New subtask").foregroundStyle(Tone.soft)).hand().focused($field, equals: .step).submitLabel(.done).onSubmit { if journal.add(step, under: id) { step = ""; field = .step } }
            })
        }
    }
    private func line(_ step: Item) -> some View {
        row(Group { if let agent = journal.agents[step.id], agent.turn != .open, step.done == nil { Sign(agent: agent, size: 22) } }, HStack(alignment: .top, spacing: 0) {
            Button { journal.toggle(step.id) } label: { Point(item: step).foregroundStyle(step.done == nil ? Tone.ink : Tone.soft).frame(width: 34, height: pitch, alignment: .leading).contentShape(.rect) }
                .padding(.trailing, -12).zIndex(1).accessibilityLabel(step.done == nil ? "Done" : "Reopen").accessibilityValue(step.text)
            ruled(Struck(item: step, faint: journal.isIdle(step)).hand()).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                .onTapGesture { if isOpen { save(); draft = step.text; editing = step.id } else { journal.lay(step.id) } }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Open") { journal.lay(step.id) }
                .accessibilityAction(named: "Delete") { drop(step.id) }
            if isOpen { Mark(.grip, 20, 1.5).foregroundStyle(Tone.pebble).frame(width: 40, height: pitch).contentShape(.rect).gesture(moving(step.id)).padding(.trailing, -8) }
        })
    }
    /// Every line of the sheet is a multiple of one pitch, so the way of the finger tells the place.
    private func moving(_ step: Int64) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { now in
            let all = journal.steps(id).map(\.id)
            guard let at = all.firstIndex(of: step) else { return }
            let to = min(all.count - 1, max(0, at + Int((now.translation.height / pitch).rounded())))
            var order = all
            order.remove(at: at); order.insert(step, at: to)
            withAnimation(still || held?.order == order || held == nil ? nil : .snappy(duration: 0.2)) { held = (step, now.translation.height - CGFloat(to - at) * pitch, order) }
        }.onEnded { _ in
            let all = journal.steps(id)
            if let order = held?.order, let from = all.firstIndex(where: { $0.id == step }), let to = order.firstIndex(of: step), from != to { journal.arrange(all, from: [from], to: to > from ? to + 1 : to) }
            withAnimation(still ? nil : .snappy(duration: 0.2)) { held = nil }
        }
    }
    private func editor(_ step: Item) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            row(Color.clear, HStack(alignment: .top, spacing: 0) {
                Button { save(); journal.toggle(step.id) } label: { Point(item: step).frame(width: 22, height: pitch, alignment: .leading).contentShape(.rect) }.accessibilityLabel(step.done == nil ? "Done" : "Reopen")
                ruled(TextField("Subtask", text: breaks($draft) { save() }, axis: .vertical).hand(bold: true).focused($field, equals: .edit(step.id)).submitLabel(.done).onAppear { field = .edit(step.id) })
            })
            row(Color.clear, HStack(spacing: 0) {
                small(.note, "Open") { save(); journal.lay(step.id) }
                if step.done == nil {
                    small(.focus, "Focus") { save(); journal.planner.begin(step.id) }
                    small(.time, journal.waits.contains(step.id) ? "Start at once" : "Wait for the ones before", bold: journal.waits.contains(step.id)) { journal.wait(step.id, !journal.waits.contains(step.id)) }
                }
                // A subtask that moves becomes a task of its own.
                Menu { places(step.id) } label: { Mark(.move, 20, 1.6).foregroundStyle(Tone.soft).frame(width: 46, height: pitch).contentShape(.rect) }.accessibilityLabel("Make it a task")
                small(.delete, "Delete") { drop(step.id) }
            }.padding(.leading, 8))
        }
    }
    private func small(_ icon: Pen.Icon, _ name: String, bold: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Mark(icon, 20, bold ? 2.2 : 1.6).foregroundStyle(bold ? Tone.ink : Tone.soft).frame(width: 46, height: pitch).contentShape(.rect) }.accessibilityLabel(name)
    }
    @ViewBuilder private func places(_ item: Int64) -> some View {
        let here = journal.item(item)?.parent
        ForEach([nil] + journal.projects.map { Optional($0.id) }, id: \.self) { group in Button(journal.name(of: group)) { keep(); journal.move(item, to: group) }.disabled(group == here) }
    }
    /// Keeps the text of the subtask that is being changed, and ends that.
    private func save() { if let now = editing { editing = nil; journal.rename(now, draft) } }
    private func drop(_ step: Int64) { if editing == step { editing = nil }; journal.delete(step) }

    // MARK: Time and files

    @ViewBuilder private var times: some View {
        ForEach(journal.blocks[id] ?? [], id: \.id) { block in
            row(Color.clear, HStack(spacing: 0) {
                Button { journal.planner.show(block) } label: {
                    HStack(spacing: 8) { Mark(.time, 18, 1.5); Text(When.text(block, now: journal.store.now)).hand().lineLimit(1) }.frame(maxWidth: .infinity, minHeight: pitch, alignment: .leading).contentShape(.rect)
                }
                .accessibilityHint("Shows it in the calendar")
                remove("Remove the time") { journal.unbook(block.id) }
            })
        }
    }
    private func remove(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Mark(.close, 14, 1.5).foregroundStyle(Tone.pebble).frame(width: 40, height: pitch).contentShape(.rect) }.accessibilityLabel(name).padding(.trailing, -8)
    }
    private func files(result: Bool) -> some View {
        let color = result ? Tone.agent(agent?.who) : Tone.ink
        return ForEach((journal.files[id] ?? []).filter { $0.result == result }, id: \.id) { file in
            let here = FileManager.default.fileExists(atPath: file.path), size = file.size.formatted(.byteCount(style: .file)), part = journal.arriving[file.id]
            row(Color.clear, HStack(spacing: 0) {
                Button { if here { shown = file.url } else { Task { if await journal.load(file) { shown = file.url } } } } label: {
                    HStack(spacing: 8) {
                        Mark(.file, 18, 1.5)
                        Text(file.name).hand().lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(here ? size : part.map { "\(Int($0 * 100)) %" } ?? (journal.loadable.contains(file.id) ? "load \(size)" : file.size > Poco.largest || item?.archived != nil ? "not on this iPhone" : "still on the other device")).hand(13).foregroundStyle(Tone.soft).lineLimit(1)
                    }
                    .foregroundStyle(here ? color : Tone.soft).frame(minHeight: pitch).contentShape(.rect)
                }
                .disabled(!here && (part != nil || !journal.loadable.contains(file.id)))
                remove("Remove \(file.name)") { journal.detach(file.id) }
            })
        }
    }
    private var adder: some View {
        row(Color.clear, Menu {
            Choice("File", .file) { choosing = true }
            Choice("Photo", .today) { picking = true }
            if pastes { Choice("Paste a picture", .new) { if let data = UIPasteboard.general.image?.pngData() { add(data, "Pasted image.png") } } }
        } label: { HStack(spacing: 8) { Mark(.file, 18, 1.5); Text("Add a file").hand() }.foregroundStyle(Tone.soft).frame(maxWidth: .infinity, minHeight: pitch, alignment: .leading).contentShape(.rect) })
    }
    private func add(_ photo: PhotosPickerItem) async {
        do {
            guard let data = try await photo.loadTransferable(type: Data.self) else { throw Failure("The photo could not be read.") }
            add(data, "Photo.\(photo.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg")")
        } catch { journal.error = error.localizedDescription }
    }
    /// A picture has no file yet, so it gets one to copy from.
    private func add(_ picture: Data, _ name: String) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), file = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            try picture.write(to: file)
            journal.attach([file], to: id)
        } catch { journal.error = error.localizedDescription }
    }

    // MARK: What the agent writes

    @ViewBuilder private var thread: some View {
        let all = journal.reports(id), last = all.last { $0.kind == .status }
        // Steps on the way are short news. Only the newest stays unless the older ones are asked for.
        let shown = older ? all : all.filter { $0.kind != .status || $0 == last && $0 == all.last }, hidden = all.count - shown.count
        if !all.isEmpty { blank }
        if hidden > 0 { row(Color.clear, Button { withAnimation(still ? nil : .smooth) { older = true } } label: { Text(hidden == 1 ? "1 step before" : "\(hidden) steps before").hand(14).foregroundStyle(Tone.soft).frame(minHeight: pitch).contentShape(.rect) }) }
        ForEach(shown, id: \.id) { report in entry(report); if report != shown.last { blank } }
        if !all.isEmpty, all.last?.kind == .result { files(result: true) }
        if isOpen, agent?.state == .question || returning {
            blank
            row(Mark(.rename, 22, 1.7), ruled(TextField("Answer", text: $answer, prompt: Text(returning ? "What should change?" : "Your answer").foregroundStyle(Tone.soft), axis: .vertical).hand().focused($field, equals: .answer)))
        }
    }
    @ViewBuilder private func entry(_ report: Report) -> some View {
        let color = Tone.agent(agent?.who), name = agent?.name.capitalizedFirst ?? "", time = When.full(report.created)
        switch report.kind {
        case .answer: row(Mark(.rename, 22, 1.7), ruled(Text(report.text).hand().textSelection(.enabled)))
        case .status:
            row(Group { if report.id == journal.reports(id).last?.id, let agent { Sign(agent: agent, size: 22) } }, ruled(Text("\(time)  \(report.text)").hand().foregroundStyle(Tone.soft)))
        case .question, .result:
            let asks = report.kind == .question
            row(Mark(asks ? .ask : .done, 24, 2.2).foregroundStyle(color), Text("\(name) \(asks ? "asks" : "is done"), \(time)").hand(14).foregroundStyle(color))
            row(Color.clear, ruled(Text(report.text).hand().foregroundStyle(color).textSelection(.enabled)))
        }
    }

    // MARK: Handing over

    private var chooser: some View {
        HStack(spacing: 4) {
            Text("Give it to").hand().foregroundStyle(Tone.soft).padding(.trailing, 6)
            ForEach(["claude", "codex", Agent.me], id: \.self) { who in
                let on = journal.giver == who
                Button { journal.giver = who } label: {
                    Text(who.capitalizedFirst).hand(bold: on).foregroundStyle(Tone.agent(who)).padding(.horizontal, 14).frame(minHeight: 44)
                        .background { if on { PenBox().stroke(Tone.ink, lineWidth: 1.8).padding(.vertical, 2) } }.contentShape(.rect)
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.7).padding(.leading, 26).padding(.trailing, 12).padding(.top, 18)
        .sensoryFeedback(.selection, trigger: journal.giver)
    }
    private func copy(_ text: String?, _ news: String) { if let text { UIPasteboard.general.string = text; said = news } }
    private var giver: String { journal.giver.capitalizedFirst }
    private func reply() {
        if answer.allSatisfy(\.isWhitespace) { return field = .answer }
        if returning { copy(journal.sendBack(id, answer), "Copied with your wishes. Paste it to \(agent?.name ?? "the agent").") } else { _ = journal.answer(id, answer) }
        if journal.error == nil { answer = ""; returning = false; field = nil }
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Trouble()
            if let said { Text(said).hand(14).foregroundStyle(Tone.soft).padding(.horizontal, 26).padding(.vertical, 8).transition(.opacity) }
            HStack(spacing: 6) {
                if item?.archived != nil { main(.undo, "Restore") { journal.toggle(id); journal.lay(nil) } }
                else if !isOpen { main(.undo, "Reopen") { journal.toggle(id) } }
                else {
                    switch turn {
                    case .yours where returning: main(.send, "Send back") { reply() }
                    case .yours where agent?.state == .question: main(.send, "Answer") { reply() }
                    case .yours:
                        main(.done, "Accept") { keep(); journal.accept(id) }
                        side(.undo, "Send back") { returning = true; DispatchQueue.main.async { field = .answer } }
                    case .agents:
                        main(.hand, "Copy again") { copy(journal.brief(id), "Copied. Paste it to \(agent?.name ?? "the agent").") }
                        side(.undo, "Take back") { let old = journal.giver; journal.giver = Agent.me; _ = journal.hand(id); journal.giver = old; said = nil }
                    case .open where journal.giver == Agent.me:
                        main(.focus, "Focus") { keep(); journal.planner.begin(id) }
                        side(.plan, "Plan") { keep(); journal.planner.plan(id) }
                    case .open: main(.hand, "Hand over") { field = nil; keep(); copy(journal.hand(id), "Copied for \(giver). Paste it there, the answers come back here.") }
                    }
                }
                more
            }
            .buttonStyle(.plain).padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 12)
            .background { Ink().fill(Tone.ink).ignoresSafeArea(edges: .bottom) }
        }
        .animation(still ? nil : .smooth(duration: 0.25), value: said)
        .animation(still ? nil : .smooth(duration: 0.25), value: turn)
    }
    private func main(_ icon: Pen.Icon, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) { Mark(icon, 24, 2.1); Text(name).hand(bold: true).lineLimit(1) }.foregroundStyle(Tone.ink)
                .frame(maxWidth: .infinity, minHeight: 50).background { PenBox().fill(Tone.paper) }.contentShape(.rect)
        }
    }
    private func side(_ icon: Pen.Icon, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 8) { Mark(icon, 24, 1.8); Text(name).hand().lineLimit(1) }.foregroundStyle(Tone.paper).padding(.horizontal, 12).frame(minHeight: 50).contentShape(.rect) }.fixedSize()
    }
    private var more: some View {
        Menu {
            if isOpen {
                Choice("Done", .done) { keep(); journal.toggle(id); if !isStep { journal.lay(nil) } }
                Choice("Focus", .focus) { keep(); journal.planner.begin(id) }
                Choice("Plan a time", .plan) { keep(); journal.planner.plan(id) }
                Menu { places(id) } label: { Label { Text(isStep ? "Make it a task" : "Move") } icon: { Pen.Icon.move.image() } }
                if isStep { Choice(journal.waits.contains(id) ? "Start at once" : "Wait for the ones before", .time) { journal.wait(id, !journal.waits.contains(id)) } }
                Choice("Copy for an agent", .agent) { keep(); copy(journal.brief(id), "Copied. Paste it to any agent, the answers come back here.") }
            }
            Choice("Delete", .delete, role: .destructive) { journal.delete(id) }
        } label: { Mark(.more, 26).foregroundStyle(Tone.paper).frame(width: 52, height: 50).contentShape(.rect) }
        .accessibilityLabel("More")
    }
}

private extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

/// What the open sheet shares with the stage that crumples it.
@Observable final class Page {
    /// The tasks whose sheets lie there. Until then only the picture of one is seen.
    var laid: Set<Int64> = []
    /// A view as large as the paper.
    @ObservationIgnored weak var corner: UIView?
}
private struct Underlay: UIViewRepresentable {
    let page: Page
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; page.corner = view; return view }
    func updateUIView(_ view: UIView, context: Context) {}
}
/// Lies over the tasks. The sheet uncrumples here out of the line that was touched, and crumples back into it.
struct Stage: UIViewRepresentable {
    let detail: Int64?
    /// Whether it is the sheet of a subtask, which lies on the one of its task.
    let deeper: Bool
    /// The height of the line on the screen, or 0 if none was touched.
    let from: CGFloat
    let page: Page
    let still: Bool

    final class Table: UIView {
        var detail: Int64?, paper: Crumple?
        /// The part of the sheet that is in sight, with its place in this view.
        func picture(_ page: Page) -> (image: CGImage, place: CGRect)? {
            var parent = page.corner?.superview
            while parent != nil, !(parent is UIScrollView) { parent = parent?.superview }
            guard let corner = page.corner, let scroll = parent as? UIScrollView, window != nil else { return nil }
            let sheet = corner.convert(corner.bounds, to: scroll).insetBy(dx: -8, dy: -8).intersection(scroll.bounds)
            guard sheet.width > 1, sheet.height > 1 else { return nil }
            let format = UIGraphicsImageRendererFormat.preferred()
            format.opaque = false
            let image = UIGraphicsImageRenderer(bounds: sheet, format: format).image { _ in scroll.drawHierarchy(in: scroll.bounds, afterScreenUpdates: false) }
            return image.cgImage.map { ($0, scroll.convert(sheet, to: self)) }
        }
        func play(_ picture: (image: CGImage, place: CGRect)?, from height: CGFloat?, opens: Bool, done: @escaping () -> Void) {
            guard let picture else { return done() }
            let line = height.map { CGPoint(x: 110, y: min(max(convert(CGPoint(x: 0, y: $0), from: nil).y, 20), bounds.height - 20)) } ?? CGPoint(x: picture.place.midX, y: picture.place.midY)
            guard let paper = Crumple(picture.image, sheet: picture.place, ball: line, size: bounds.size, scale: traitCollection.displayScale) else { return done() }
            self.paper = paper
            layer.addSublayer(paper)
            paper.play(opens: opens) { [weak self, weak paper] in
                paper?.removeFromSuperlayer()
                if self?.paper === paper { self?.paper = nil }
                done()
            }
        }
    }
    func makeUIView(context: Context) -> Table { let view = Table(); view.isUserInteractionEnabled = false; view.clipsToBounds = true; Crumple.prepare(); return view }
    func updateUIView(_ view: Table, context: Context) {
        let old = view.detail
        guard old != detail else { return }
        view.detail = detail
        view.paper?.end()
        let page = page, detail = detail, from = from > 0 ? from : nil
        // Only a sheet on another one has no line in the list.
        if let old, detail == nil || !deeper {
            // The old sheet is still there in this moment.
            if !still { view.play(view.picture(page), from: detail == nil ? from : nil, opens: false) {} }
            return DispatchQueue.main.async { page.laid = detail.map { [$0] } ?? page.laid.subtracting([old]) }
        }
        guard let detail else { return }
        if still { return DispatchQueue.main.async { page.laid.insert(detail) } }
        let height = deeper ? nil : from
        // The new sheet is laid out first.
        func open(_ tries: Int) {
            guard view.detail == detail else { return }
            let picture = view.picture(page)
            if picture == nil, tries > 0 { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { open(tries - 1) } }
            view.play(picture, from: height, opens: true) { page.laid.insert(detail) }
        }
        DispatchQueue.main.async { open(12) }
    }
}
