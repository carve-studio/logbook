import SwiftUI

// Draws the pages of the iPhone app at the size of an iPhone, as a Mac Catalyst program. It needs no simulator.
@main final class Pictures: UIResponder, UIApplicationDelegate {
    func application(_: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = Scene.self
        return configuration
    }
}
final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo _: UISceneSession, options _: UIScene.ConnectionOptions) {
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        self.window = window
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        Task { @MainActor in
            do { try await draw(window.rootViewController!) } catch { print(error) }
            exit(0)
        }
    }
    @MainActor func draw(_ parent: UIViewController) async throws {
        let folder = ProcessInfo.processInfo.environment["PICTURES"]!, file = NSTemporaryDirectory() + "pictures-\(getpid())/logbook.sqlite3"
        let outside = Calendars(), settings = UserDefaults(suiteName: "logbook-pictures")!
        settings.removePersistentDomain(forName: "logbook-pictures")
        let journal = Journal(try Store(file), Vault(load: { nil }, save: { _ in }), outside, settings), planner = journal.planner!
        let host = UIHostingController(rootView: JournalView().environment(journal))
        parent.addChild(host)
        host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 760)
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
        func picture(_ name: String) async throws {
            for (style, end) in [(UIUserInterfaceStyle.light, ""), (.dark, "-dark")] {
                host.overrideUserInterfaceStyle = style
                try await Task.sleep(for: .milliseconds(900))
                let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
                try image.pngData()!.write(to: URL(fileURLWithPath: "\(folder)/\(name)\(end).png"))
            }
        }
        func add(_ text: String) { journal.text = text; journal.submit() }
        func id(_ text: String) -> Int64 { journal.items.first { $0.text.hasPrefix(text) }!.id }
        try await picture("0-empty")
        // What stands in the field after a return, not only in the model.
        func fields(_ view: UIView) -> [UITextView] { (view as? UITextView).map { [$0] } ?? view.subviews.flatMap(fields) }
        for words in ["Milk", "Bread and butter"] {
            guard let field = fields(host.view).first else { print("FAIL  no field to type in"); break }
            field.becomeFirstResponder()
            for letter in words + "\n" { field.insertText(String(letter)); try await Task.sleep(for: .milliseconds(15)) }
            try await Task.sleep(for: .milliseconds(400))
            let left = fields(host.view).first?.text ?? "", added = journal.items.filter { $0.text == words }.count
            print(left.isEmpty && journal.text.isEmpty && added == 1 ? "ok    return adds the task and clears the field" : "FAIL  after a return the field holds \(left.debugDescription), the model \(journal.text.debugDescription), added \(added)")
        }
        fields(host.view).first?.resignFirstResponder()
        for item in journal.items { journal.delete(item.id) }
        for text in ["Water plants", "Book dentist", "# Website", "Fix header", "Write the imprint and ask the lawyer whether the old one can stay as it is", "Deploy", "# Garden"] { add(text) }
        for number in 1...9 { add("Order seeds \(number)") }
        journal.open(.all); try await picture("1-all")
        journal.open(.group(id("Website"))); try await picture("2-project")
                let task = id("Fix header"), store = journal.store
        for text in ["Measure the logo", "Ask Jana for the font"] { try store.add(text, under: task) }
        try store.add("Put it online", under: task, waits: true); try store.toggle(store.steps(task)[0].id); try store.describe(task, "The old one is too high on small screens.\nKeep the blue."); try store.draw(id("Garden"), "Plant")
        let start = When.midnight(store.now, plus: 1) + 13 * When.hour
        try store.book(task, start, start + 2 * When.hour)
        let plan = URL(fileURLWithPath: file + ".txt"); try "plan".write(to: plan, atomically: true, encoding: .utf8); try store.attach([plan], to: task)
        try store.report(store.listen(task), .question, "Should the menu stay open on the start page?", as: "claude")
        journal.reload(); try await picture("11-hints")
        // What the list gives away when a finger holds a line.
        func rows(_ view: UIView) -> UICollectionView? { view as? UICollectionView ?? view.subviews.lazy.compactMap(rows).first }
        if let list = rows(host.view), let drag = list.dragDelegate {
            var items = drag.collectionView(list, itemsForBeginning: Lift(), at: IndexPath(item: 0, section: 0)), given = Carrier.id(items.map(\.itemProvider))
            print(given == journal.tasks(in: id("Website"))[0].id && planner.carried == given ? "ok    a held line gives its task to the drag" : "FAIL  a held line gives \(items.count) items, task \(given ?? -1), carried \(planner.carried ?? -1)")
            items = []
            try await Task.sleep(for: .milliseconds(300))
            print(planner.carried == nil ? "ok    the carrying ends with the drag" : "?     the carried task is still held")
            planner.drop(false)
        } else { print("FAIL  the list cannot be dragged from") }
        // The first page, by who has to act.
        let seeds = (1...4).map { id("Order seeds \($0)") }
        for (seed, who) in zip(seeds, ["claude", "codex", "claude", "claude"]) { try store.hand(seed, to: who) }
        try store.report(store.listen(seeds[0]), .status, "Reads the third offer"); try store.report(store.listen(seeds[1]), .status, "Cuts the pauses")
        try store.report(store.listen(seeds[2]), .status, "Opens the shop"); try store.report(store.listen(seeds[2]), .status, "Compares the prices")
        let after = URL(fileURLWithPath: file + "-after.txt"); try "after".write(to: after, atomically: true, encoding: .utf8)
        try store.report(store.listen(seeds[2]), .result, "The header is 64 high now and shrinks when you scroll. The blue is the same.", files: [after])
        journal.open(.all); try await picture("1-your-turn")
        journal.lay(id("Write")); try await picture("30-hand-over"); journal.giver = Agent.me; try await picture("31-me"); journal.giver = "claude"
        journal.lay(task); try await picture("32-answer"); journal.lay(seeds[2]); try await picture("33-accept"); journal.lay(seeds[0]); try await picture("34-with-agent")
        journal.lay(journal.steps(task)[1].id); try await picture("35-subtask"); journal.lay(nil)
        if let field = fields(host.view).first {
            field.becomeFirstResponder(); journal.text = "Call the plumber"; journal.draft.time = "fri 13 to 15"
            try await picture("36-write"); journal.text = ""; journal.draft = Journal.Draft(); field.resignFirstResponder()
        }
        journal.toggle(id("Write")); journal.toggle(id("Deploy")); try await picture("6-ticked"); 
        journal.text = "/water"; try await picture("7-search"); journal.text = "# Hou"; try await picture("8-naming"); journal.text = ""
        journal.select(id("Website")); try await picture("9-title"); journal.archive(); journal.open(.archive); try await picture("10-archive")
        // Wednesday, 16 December 2026, 11:20.
        let time = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 11, minute: 20))!
        journal.store.clock = { time }; planner.wake()
        func at(_ day: Int, _ hour: Double) -> Int64 { When.midnight(journal.store.now, plus: day) + Int64(hour * 3600) }
        outside.all = [Event(id: "a", tag: nil, title: "Team call", start: at(0, 9), stop: at(0, 10)), Event(id: "b", tag: nil, title: "Lunch with Mara", start: at(0, 12), stop: at(0, 13)), Event(id: "c", tag: nil, title: "Dentist", start: at(1, 9), stop: at(1, 10.5)), Event(id: "d", tag: nil, title: "Standup", start: at(2, 10), stop: at(2, 10.25))]
        journal.open(.group(nil)); add("Paint the fence"); add("Call the bank")
        let paint = id("Paint"), bank = id("Call the bank")
        try store.book(paint, at(0, 10.5), at(0, 12.5)); try store.book(bank, at(1, 14), at(1, 15)); journal.reload()
        let busy = try store.listen(bank)
        for (hour, kind) in [(9.1, Report.Kind.status), (9.6, .question), (10.4, .answer), (10.9, .result)] { try store.report(busy, kind, "x", as: "claude"); try store.exec("UPDATE report SET created = \(at(0, hour)) WHERE id = (SELECT max(id) FROM report)") }
        try store.hand(bank, to: Agent.me); journal.reload()
        planner.showDays(); try await picture("13-split"); planner.open(.days); try await picture("13-whole-day")
        planner.carry(bank); planner.carry(over: at(0, 14.1)); try await picture("13-whole-carried"); planner.drop(false); planner.open(.split)
        planner.carry(bank); planner.carry(over: at(0, 14.1)); try await picture("24-carried"); planner.drop(false)
        planner.show(days: 3); try await picture("14-three-days")
        planner.show(days: 1); planner.pick(.block(journal.blocks[paint]![0])); try await picture("15-picked")
        planner.press(at(0, 11), 0.2); planner.pull(to: at(0, 14)); try await picture("16-held"); planner.letGo(false)
        planner.new(); try await picture("17-new"); planner.leave()
        planner.plan(bank); try await picture("20-next-day")
        // A swipe, as the scroll view reports it.
        func find(_ view: UIView) -> UIScrollView? { (view as? UIScrollView).flatMap { $0.contentSize.width > 10_000 ? $0 : nil } ?? view.subviews.lazy.compactMap(find).first }
        if let days = find(host.view) {
            print("before the swipe: model \(planner.day ?? -1), page \(days.contentOffset.x / days.bounds.width - Double(Planner.reach))")
            days.delegate?.scrollViewWillBeginDragging?(days)
            days.setContentOffset(CGPoint(x: days.contentOffset.x + 10 * days.bounds.width, y: 0), animated: false)
            days.delegate?.scrollViewDidEndDragging?(days, willDecelerate: false)
            try await Task.sleep(for: .milliseconds(500)); print(planner.day == 11 ? "ok    a swipe turns the days" : "FAIL  a swipe over ten days ends at \(planner.day ?? -1)")
            try await picture("21-swiped")
        } else { print("no scroll view of days") }
        planner.showList(); planner.begin(paint)
        journal.store.clock = { time + 600 }; try await picture("18-focus")
        planner.showList(); try await picture("19-list-in-focus")
        let begun = Date(timeIntervalSinceNow: -600), round = Countdown.Stretch(name: "Round 2 of 4", from: begun, to: begun + 1500), rest = Countdown.Stretch(name: "Break", from: Date(timeIntervalSinceNow: -60), to: Date(timeIntervalSinceNow: 240))
        let cards = UIHostingController(rootView: VStack(spacing: 12) {
            ForEach([Countdown(title: "Paint the fence", now: round, next: rest), Countdown(title: "Write the imprint and ask the lawyer whether it can stay", now: round, next: rest, paused: 754), Countdown(title: "Paint the fence")], id: \.self) { FocusCard(count: $0, over: false).background(Tone.paper, in: .rect(cornerRadius: 24)) }
            FocusCard(count: Countdown(title: "Paint the fence", now: round, next: rest), over: true).background(Tone.paper, in: .rect(cornerRadius: 24))
        }.padding(12).background(.gray))
        cards.view.frame = CGRect(x: 0, y: 0, width: 393, height: 460); parent.addChild(cards); parent.view.addSubview(cards.view)
        try await Task.sleep(for: .milliseconds(900))
        try UIGraphicsImageRenderer(bounds: cards.view.bounds).image { _ in cards.view.drawHierarchy(in: cards.view.bounds, afterScreenUpdates: true) }.pngData()!.write(to: URL(fileURLWithPath: "\(folder)/23-lock-screen.png"))
        try? FileManager.default.removeItem(atPath: (file as NSString).deletingLastPathComponent)
    }
}

/// A drag that has just begun.
final class Lift: NSObject, UIDragSession {
    var localContext: Any?, items: [UIDragItem] = []
    func location(in _: UIView) -> CGPoint { CGPoint(x: 150, y: 20) }
    var allowsMoveOperation: Bool { true }
    var isRestrictedToDraggingApplication: Bool { false }
    func hasItemsConforming(toTypeIdentifiers _: [String]) -> Bool { true }
    func canLoadObjects(ofClass _: NSItemProviderReading.Type) -> Bool { true }
}
