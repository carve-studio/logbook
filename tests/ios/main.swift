import Foundation

// The model of the iPhone app against a temporary database. It needs no simulator.
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }
let home = NSTemporaryDirectory() + "logbook-ios-\(getpid())"
let outside = Calendars(), settings = UserDefaults(suiteName: "logbook-ios-tests")!
settings.removePersistentDomain(forName: "logbook-ios-tests")
let journal = Journal(try Store(home + "/one.sqlite3"), Vault(load: { nil }, save: { _ in }), outside, settings)
func type(_ text: String) { journal.type(text); journal.type(text + "\n") }
func list(_ group: Int64? = nil) -> String { journal.tasks(in: group).map { $0.text + ($0.done == nil ? "" : " x") }.joined(separator: ", ") }
func id(_ text: String) -> Int64 { (journal.items + journal.log).first { $0.text == text }!.id }

type("Water plants"); type("Book dentist")
check(list() == "Water plants, Book dentist" && journal.text.isEmpty, "return adds to the inbox")
type("# Website")
let web = id("Website")
check(journal.page == .group(web), "# makes a project and opens it")
type("Fix header"); type("Write imprint"); type("Deploy")
check(list(web) == "Fix header, Write imprint, Deploy", "a new task goes to the open project")
journal.type("One\nTwo\n")
check(journal.text == "One Two" && list(web) == "Fix header, Write imprint, Deploy", "pasted lines become one and wait")
journal.text = "#"; journal.submit()
check(journal.projects.count == 1, "a project needs a name")

journal.text = "Draft"
journal.select(id("Fix header")); journal.edit(id("Fix header"))
check(journal.text == "Fix header", "edit puts the text into the bar")
type("Fix header again")
check(list(web) == "Fix header again, Write imprint, Deploy" && journal.text == "Draft" && journal.mode == .writing, "return saves it and brings the draft back")
journal.edit(id("Deploy")); journal.text = "Nothing"; journal.leave()
check(list(web).hasSuffix("Deploy") && journal.text == "Draft", "cancel keeps the task and the draft")
journal.edit(id("Deploy")); type(" ")
check(journal.error != nil && journal.editing && list(web).hasSuffix("Deploy"), "an empty text is refused")
journal.leave(); journal.text = ""

journal.arrange(journal.tasks(in: web), from: [2], to: 0)
check(list(web) == "Deploy, Fix header again, Write imprint", "a drag up")
journal.arrange(journal.tasks(in: web), from: [0], to: 3)
check(list(web) == "Fix header again, Write imprint, Deploy" && list() == "Water plants, Book dentist", "a drag down leaves other groups alone")
journal.undo()
check(list(web) == "Deploy, Fix header again, Write imprint", "undo takes a drag back")
try journal.store.exec("UPDATE item SET pos = 7 WHERE parent = \(web)"); journal.reload()
let same = journal.tasks(in: web).map(\.text)
journal.arrange(journal.tasks(in: web), from: [2], to: 0)
check(journal.tasks(in: web).map(\.text) == [same[2], same[0], same[1]], "a drag works when places are equal")

journal.move(id("Deploy"), to: nil)
check(list() == "Water plants, Book dentist, Deploy" && journal.mode == .writing, "move to the inbox")
journal.toggle(id("Deploy")); journal.toggle(id("Fix header again"))
check(journal.ticked == 2, "ticks are counted over all projects")
journal.archive(); journal.open(.archive)
check(journal.days.count == 1 && journal.days[0].items.count == 2 && journal.ticked == 0, "the archive groups by day")
journal.toggle(id("Deploy"))
check(list() == "Water plants, Book dentist, Deploy" && journal.log.count == 1, "a touch restores from the archive")
type("Late")
check(journal.page == .group(nil) && list().hasSuffix("Late"), "a task written in the archive goes to the inbox and shows it")

journal.text = "/header fix"
check(journal.searching && journal.found.isEmpty && journal.log.map(\.text) == ["Fix header again"], "search finds the archive")
journal.text = "/IMPR"
check(journal.found.map(\.text) == ["Write imprint"], "search ignores case")
journal.select(id("Write imprint")); check(journal.searching, "the results stay while one is selected")
journal.edit(id("Write imprint")); check(journal.searching && journal.found.count == 1, "and while it is edited")
type("Write imprint now"); check(journal.text == "/IMPR" && journal.found.map(\.text) == ["Write imprint now"], "and after")
journal.open(.group(web)); check(journal.text.isEmpty && !journal.searching, "another page ends the search")

journal.select(web); journal.delete(web)
check(journal.page == .all && list().contains("Write imprint now"), "a deleted project leaves its tasks in the inbox")
journal.undo(); check(journal.projects.map(\.id) == [web], "undo brings it back")
journal.redo(); check(journal.projects.isEmpty && journal.canUndo && !journal.canRedo, "redo")

// What another device changed stays when a drag is taken back.
journal.open(.group(nil))
journal.arrange(journal.tasks(in: nil), from: [1], to: 0)
let first = journal.tasks(in: nil)[0].id
_ = try journal.store.transaction { try journal.store.exec("UPDATE item SET done = 5, text = 'From the Mac' WHERE id = \(first)") }
journal.undo()
check(journal.item(first)?.text == "From the Mac" && journal.item(first)?.done == 5 && journal.tasks(in: nil)[1].id == first, "undo of a drag keeps a tick and a name from the Mac")
let pair = journal.tasks(in: nil).map(\.id)
journal.shift(journal.item(pair[0])!, by: 1); check(Array(journal.tasks(in: nil).map(\.id).prefix(2)) == [pair[1], pair[0]], "one place down without a drag")
journal.shift(journal.item(pair[1])!, by: -1); check(journal.tasks(in: nil)[0].id == pair[1], "the first cannot go higher")

journal.edit(pair[0]); journal.text = "Half written"
journal.delete(pair[1]); check(journal.editing && journal.text == "Half written", "deleting another task keeps the edit")
journal.select(pair[2]); check(journal.item(pair[0])?.text == "Half written", "going on to another task saves the edit")
journal.leave(); journal.text = "/half"; journal.type("/half\n"); journal.type("/half\nw")
check(journal.text == "/halfw", "return does not split a search")
journal.text = ""

// Swipes turn the pages in the order of the margin.
type("# Alpha"); let alpha = id("Alpha")
type("# Beta"); let beta = id("Beta")
check(journal.beside(moved: 150, speed: 0) == .group(alpha) && journal.beside(moved: -150, speed: 0) == nil, "the last page only has one before it")
journal.open(.group(nil))
check(journal.beside(moved: -150, speed: 0) == .group(alpha) && journal.beside(moved: 150, speed: 0) == .all, "a swipe goes to the page beside")
check(journal.beside(moved: -30, speed: -900) == .group(alpha) && journal.beside(moved: -60, speed: 0) == nil, "a flick is enough, a short pull is not")
check(journal.beside(moved: -150, speed: 900) == nil && journal.beside(moved: -20, speed: 900) == nil, "a finger that turns round stays")
journal.open(.group(beta))
check(journal.beside(moved: 150, speed: 0, margin: true) == .all && journal.beside(moved: 150, speed: 0) == .group(alpha), "from the margin it goes back to All")
journal.open(.all); check(journal.beside(moved: 150, speed: 0, margin: true) == nil && journal.beside(moved: -150, speed: 0, margin: true) == .group(nil), "All is the first page")
journal.open(.archive); check(journal.beside(moved: 150, speed: 0) == .all && journal.beside(moved: -150, speed: 0) == nil, "the archive goes back to All")
journal.open(.group(alpha)); journal.text = "/a"
check(journal.beside(moved: 150, speed: 0) == .group(alpha), "a swipe back ends a search"); journal.open(.group(alpha))
check(journal.text.isEmpty, "and the page from before is there")

// An iPhone keeps the keychain when the app is deleted.
let grant = Grant(client: "c", access: "a", refresh: "r", expires: .distantFuture, space: "s")
let fresh = try Store(home + "/two.sqlite3"), poco = Poco(fresh, Vault(load: { grant }, save: { _ in }))
poco.start()
let end = Date(timeIntervalSinceNow: 5)
while !poco.connected && Date() < end { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }
let made = try fresh.add("First")
check(poco.connected && (try! fresh.external(fresh.unsent(headings: false)[0])).contains("-\(made)-"), "a grant without its file can still send")

journal.open(.all); journal.text = ""
type("Pack"); let pack = id("Pack")
check(journal.add("Socks", under: pack) && journal.steps(pack).map(\.text) == ["Socks"] && !list().contains("Socks"), "a subtask shows in its task, not in the list")
_ = journal.add("Shirts", under: pack); _ = journal.add("Close the bag", under: pack)
let bag = journal.steps(pack)[2].id
journal.wait(bag, true); check(journal.isIdle(journal.item(bag)!) && journal.hint(journal.item(bag)!) == "waits", "a subtask waits for the ones before it")
journal.arrange(journal.steps(pack), from: [2], to: 0); check(journal.steps(pack).map(\.text) == ["Close the bag", "Socks", "Shirts"] && !journal.isIdle(journal.item(bag)!), "a drag reorders subtasks, the first has nothing to wait for")
journal.rename(bag, "Lock the bag"); journal.rename(bag, " "); check(journal.steps(pack)[0].text == "Lock the bag" && journal.isStep(journal.steps(pack)[0]), "a subtask gets another text, an empty one is ignored")
journal.undo(); check(journal.item(bag)?.text == "Close the bag", "undo brings the text back")
journal.wait(bag, false); journal.delete(bag); journal.delete(journal.steps(pack)[1].id)
journal.toggle(journal.steps(pack)[0].id)
check(journal.ticked == 0 && journal.hint(journal.item(pack)!) == "1 of 1", "a ticked subtask is counted at its task")
journal.text = "/socks"; check(journal.found.isEmpty, "search shows tasks"); journal.text = ""
check(!journal.book(pack, "sometime") && journal.error != nil && journal.book(pack, "tomorrow 9 to 10") && journal.blocks[pack]?.count == 1, "a time is read from words")
journal.describe(pack, "Not too much")
check(journal.notes[pack] == "Not too much" && journal.hint(journal.item(pack)!).hasSuffix("9 to 10, 1 of 1, note"), "the line under a task: \(journal.hint(journal.item(pack)!))")
let code = try journal.store.listen(pack); try journal.store.report(code, .question, "How many?", as: "claude"); journal.reload()
check(journal.hint(journal.item(pack)!).hasPrefix("How many?") && journal.answer(pack, "Three") && journal.agents[pack]?.state == .working, "a question is answered")
let plain = journal.brief(pack)!
check(plain.contains(code) && plain.contains("Not too much") && !plain.contains("iPhone"), "a task is copied for an agent")
let paper = URL(fileURLWithPath: home + "/list.txt"); try "socks".write(to: paper, atomically: true, encoding: .utf8); journal.attach([paper], to: pack)
check(journal.brief(pack)!.hasSuffix("Run `logbook brief \(code)` for the paths on this Mac."), "with files it says where their paths are")
let sock = journal.steps(pack)[0].id
journal.move(sock, to: nil); check(journal.steps(pack).isEmpty && list().hasSuffix("Socks x"), "a subtask can become a task"); journal.undo()
// Who has to act next.
journal.open(.all); type("Compare hosts"); type("Deploy it")
let hosts = id("Compare hosts"), deploy = id("Deploy it")
func turn(_ turn: Turn) -> [String] { journal.tasks(turn).map(\.text) }
check(turn(.open).contains("Compare hosts") && !turn(.agents).contains("Compare hosts"), "nobody has a new task yet")
journal.giver = "codex"; let handed = journal.hand(hosts)!, listener = journal.agents[hosts]!.code
check(turn(.agents).last == "Compare hosts" && handed.contains(listener) && journal.hint(journal.item(hosts)!) == "Waits for Codex", "handing over notes who gets it and gives the text to paste")
try journal.store.report(listener, .status, "Reads the third offer"); journal.reload()
check(turn(.agents).last == "Compare hosts" && journal.hint(journal.item(hosts)!) == "Reads the third offer", "the line shows what the agent does")
try journal.store.report(listener, .result, "The second one.\nIt is cheaper."); journal.reload()
check(turn(.yours) == ["Compare hosts"] && journal.hint(journal.item(hosts)!) == "The second one. It is cheaper.", "a result is the user's turn")
journal.lay(hosts); check(journal.detail == hosts && journal.agents[hosts]?.looked == true && turn(.yours) == ["Compare hosts"], "it stays there after a look")
let second = journal.sendBack(hosts, "Only hosts in Europe")!
check(second.contains("What to change:\nOnly hosts in Europe") && second.contains("It is cheaper.") && turn(.agents).last == "Compare hosts", "it goes back with a wish for the next round")
check(journal.sendBack(hosts, "Again") == nil && journal.error != nil, "without a result nothing goes back")
try journal.store.report(listener, .question, "Is Norway Europe?"); journal.reload()
check(turn(.yours) == ["Compare hosts"] && journal.agents[hosts]?.who == "codex", "a question is the user's turn"); _ = journal.answer(hosts, "Yes")
journal.giver = Agent.me; check(journal.hand(hosts) == nil && turn(.open).contains("Compare hosts") && journal.hint(journal.item(hosts)!).isEmpty, "a task can be taken back")
try journal.store.report(listener, .result, "Oslo"); journal.reload()
check(turn(.yours) == ["Compare hosts"] && journal.agents[hosts]?.name != "Me", "what an agent still sends is not signed by the user")
journal.lay(hosts); journal.accept(hosts); check(journal.item(hosts)?.done != nil && journal.detail == nil && turn(.yours) == ["Compare hosts"], "accept ticks it, and it stays for a moment")
RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.4)); check(turn(.yours).isEmpty, "then it goes")
journal.lay(pack); journal.lay(sock); journal.fold(); check(journal.detail == pack, "a subtask closes to its task"); journal.fold(); check(journal.detail == nil, "and that to the list")
journal.draft = Journal.Draft(group: nil, time: "someday", note: "By phone", files: [paper]); type("Call Jana")
check(journal.error != nil && journal.text == "Call Jana" && !journal.items.contains { $0.text == "Call Jana" }, "a new task with a time that cannot be read waits")
journal.draft.time = "tomorrow 9 to 10"; journal.submit(); let jana = id("Call Jana")
check(journal.blocks[jana]?.count == 1 && journal.notes[jana] == "By phone" && journal.files[jana]?.count == 1 && journal.draft == Journal.Draft(), "a new task takes its time, description and files along")
journal.delete(jana); journal.delete(hosts); journal.delete(deploy)
type("# Trip"); check(journal.draft.group == id("Trip"), "new tasks go to the open project"); type("Tickets"); type("Hotel"); let trip = id("Trip")
journal.toggle(trip); check(list(trip) == "Tickets x, Hotel x", "a project ticks all its tasks"); journal.toggle(trip); check(list(trip) == "Tickets, Hotel", "and opens them again"); journal.open(.all)
journal.lay(pack); journal.delete(pack)
check(journal.detail == nil, "the details close with their task")

// The calendar. Wednesday, 16 December 2026, 11:20.
var time = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 11, minute: 20))!
journal.store.clock = { time }
let planner = journal.planner!
planner.wake()
func at(_ day: Int, _ hour: Double) -> Int64 { When.midnight(journal.store.now, plus: day) + Int64(hour * 3600) }
func titles(_ day: Int) -> [String] { planner.slips(on: at(day, 0)).map(\.slip.title) }
func spot(_ title: String) -> Spot { planner.slips.first { $0.title == title }!.spot }
outside.all = [Event(id: "a", tag: nil, title: "Team call", start: at(0, 9), stop: at(0, 10), calendar: "work"), Event(id: "b", tag: nil, title: "Lunch", start: at(1, 12), stop: at(1, 13)),
               Event(id: "c", tag: nil, title: "Board", start: at(0, 14), stop: at(0, 15), guests: true), Event(id: "d", tag: "logbook:1", title: "From the Mac", start: at(0, 16), stop: at(0, 17)),
               Event(id: "e", tag: nil, title: "Holiday", start: at(0, 18), stop: at(0, 19), calendar: "holidays", fixed: true)]
journal.open(.group(nil)); type("Paint"); let paint = id("Paint"), before = outside.all.count
planner.plan(paint)
check(planner.page == .split && planner.mode == .placing(paint) && titles(0) == ["Team call", "Board", "Holiday"], "a task without a time waits for a touch on the days, blocks of the Mac are not shown twice")
planner.touch(at(0, 12.4), 0.5)
check(journal.blocks[paint]?.first.map { $0.start == at(0, 12.25) && $0.length == 3600 } == true && planner.picked?.block?.item == paint, "a touch gives it an hour from that quarter")
check(outside.all.count == before, "a block is not written to the calendar, the Mac does that")
planner.nudge(0, When.quarter); planner.nudge(days: 1)
check(journal.blocks[paint]?.first.map { $0.start == at(1, 12.25) && $0.length == 4500 } == true && planner.day == 1, "longer, and a day later, and the days follow")
check(planner.slips(on: at(1, 0)).map(\.of) == [2, 2] && planner.slip(at: at(1, 12.5), 0.2)?.title == "Lunch" && planner.slip(at: at(1, 12.5), 0.8)?.title == "Paint", "two at one time share the width")
planner.press(at(1, 12.5), 0.8); planner.pull(to: at(1, 15.5)); planner.letGo()
check(journal.blocks[paint]?.first.map { $0.start == at(1, 15.25) && $0.length == 4500 } == true, "a drag moves it by quarters")
planner.press(at(1, 16.45), 0.5); planner.pull(to: at(1, 17.45)); planner.letGo()
check(journal.blocks[paint]?.first.map { $0.start == at(1, 15.25) && $0.stop == at(1, 17.5) } == true, "a drag on the end of the picked one changes its length")
journal.undo(); check(journal.blocks[paint]?.first?.stop == at(1, 16.5) && planner.picked?.time.upperBound == at(1, 16.5), "undo takes it back and it stays picked")
planner.press(at(1, 16), 0.5); planner.pull(to: at(1, 20)); planner.letGo(false)
check(journal.blocks[paint]?.first?.start == at(1, 15.25) && planner.hold == nil, "a drag that is cut off changes nothing")
planner.retime(); planner.text = "nonsense"; planner.submit()
check(journal.error != nil && planner.writes, "a time that cannot be read is refused")
planner.text = "14 to 15"; check(planner.proposal == at(1, 14)..<at(1, 15), "a written time shows on its day"); planner.submit()
check(journal.blocks[paint]?.first?.start == at(1, 14), "and is taken")
outside.all.append(Event(id: "f", tag: nil, title: "Far", start: at(20, 9), stop: at(20, 10)))
planner.pick(.block(journal.blocks[paint]![0])); planner.day = 20
check(planner.mode == .looking && titles(20) == ["Far"], "turning away lets go of the entry and fetches the days there")
outside.all.removeLast()
planner.goToday(); planner.pick(spot("Lunch")); planner.nudge(When.hour, When.hour)
check(outside.event("b")?.start == at(1, 13) && planner.picked?.event?.start == at(1, 13), "an appointment moves in its calendar")
journal.undo(); check(outside.event("b")?.start == at(1, 12), "undo moves it back")
planner.pick(spot("Lunch")); planner.rename(); planner.text = "Lunch with Mara"; planner.submit()
check(outside.event("b")?.title == "Lunch with Mara" && planner.picked != nil, "and gets another name")
planner.duplicate(planner.picked!); check(outside.all.filter { $0.title == "Lunch with Mara" }.map(\.start) == [at(1, 12), at(1, 13)], "a copy follows it")
planner.remove(planner.picked!); check(outside.all.count == before && planner.mode == .looking, "delete takes the copy away")
journal.undo(); check(outside.all.count == before + 1, "undo brings it back"); journal.redo()
planner.press(at(0, 14.5), 0.5); check(planner.hold == nil && planner.said != nil && planner.picked?.event?.id == "c", "a meeting with others stays where it is")
planner.press(at(0, 18.5), 0.5); check(planner.hold == nil && planner.picked?.event?.id == "e", "and so does a calendar without write access")
planner.leave(); planner.press(at(0, 20), 0.5); planner.pull(to: at(0, 21.5)); planner.letGo()
check(planner.mode == .new(at(0, 20)..<at(0, 21.5)), "a drag over free time marks a new entry")
planner.text = "Read"; planner.submit()
check(journal.blocks[id("Read")]?.first?.stop == at(0, 21.5) && journal.item(id("Read"))?.parent == nil, "its name makes a task with that time")
planner.leave(); planner.new(); check(planner.mode == .new(at(0, 11.5)..<at(0, 12.5)) || planner.day != 0, "a new entry begins at the next quarter"); planner.submit(); check(planner.mode == .looking, "without a name there is none")
planner.adopt(spot("Lunch with Mara").event!); check(list().hasSuffix("Lunch with Mara") && outside.event("b") != nil && planner.said == "Added to Inbox", "an appointment becomes a task and stays")
planner.show("work", false); planner.goToday(); check(!titles(0).contains("Team call"), "a calendar can be hidden"); planner.show("work", true)
planner.pick(spot("Read")); journal.delete(id("Read")); check(planner.mode == .looking, "a deleted task lets go of its block")
planner.showList()

// Carrying a task onto the days.
journal.open(.group(nil)); type("Water the lawn"); let lawn = id("Water the lawn")
planner.carry(lawn); check(planner.page == .list && !planner.isOpen, "a task in the hand leaves the days closed")
planner.carry(over: at(0, 13.1)); check(planner.isOpen && planner.hold?.time == at(0, 13)..<at(0, 14) && planner.proposal == nil, "over the days it snaps to a quarter and they open")
planner.carryAway(); planner.drop(); check(journal.blocks[lawn] == nil && planner.carried == nil && !planner.isOpen, "let go elsewhere it has no time")
planner.carry(lawn); planner.carry(over: at(0, 13.3)); planner.drop()
check(journal.blocks[lawn]?.first.map { $0.start == at(0, 13.25) && $0.length == 3600 } == true && planner.page == .split && planner.picked?.block?.item == lawn, "let go over a time it has an hour there")
planner.carry(lawn); planner.carry(over: at(1, 9)); planner.drop(); check(journal.blocks[lawn]?.map(\.start) == [at(1, 9)], "a task with a time moves it"); journal.undo()
planner.carry(lawn); planner.carry(over: at(1, 9)); planner.drop(false); check(journal.blocks[lawn]?.map(\.start) == [at(0, 13.25)] && planner.hold == nil, "a carry that is cut off changes nothing")
planner.day = 0; check(planner.midnight(planner.week) == at(-2, 0) || When.calendar.firstWeekday != 2, "the week begins on its first day")
planner.open(.days); check(Journal(journal.store, Vault(load: { nil }, save: { _ in }), outside, settings).planner.page == .days, "the seam stays where it was left")
journal.delete(lawn); planner.showList()
let slow = try! journal.store.listen(paint)
for (minute, kind) in [(0, Report.Kind.status), (20, .question), (25, .answer), (30, .status), (120, .status)] { try journal.store.report(slow, kind, "x"); try journal.store.exec("UPDATE report SET created = \(at(3, 9) + Int64(minute) * 60) WHERE id = (SELECT max(id) FROM report)") }
check(planner.work(on: at(3, 0)).map { [$0.start - at(3, 9), $0.stop - at(3, 9)] } == [[0, 1200], [1500, 1800], [7200, 7200]] && planner.work(on: at(3, 0))[0].end == .question, "the work of an agent ends with a question or a long silence")
try journal.store.hand(paint, to: Agent.me); journal.reload()

// The focus.
var alarms: [Focus.Alarm] = []
planner.remind = { alarms = $0 }
var count: Countdown?
planner.display = { count = $0 }
planner.begin(paint)
check(planner.page == .focus && journal.blocks[paint]!.contains { $0.start == journal.store.now && $0.length == 1500 }, "a focus takes 25 minutes from now")
check(alarms.map { $0.at.timeIntervalSince(time) } == [1500, 1800], "the end of the round and of the break are announced")
check(count?.now.map { $0.name == "Round 1 of 4" && $0.from == time && $0.to == time + 1500 } == true && count?.running(true).map { $0.name == "Break" && $0.to == time + 1800 } == true, "the lock screen knows the round and the break after it")
time += 600; planner.pause(); check(count?.paused == 900, "and the pause")
 check(alarms.isEmpty && planner.focus?.minutes(time) == "15 minutes", "a pause takes the announcements back")
time += 300; planner.pause(); check(alarms.first?.at == time + 900 && journal.blocks[paint]!.contains { $0.length == 1800 }, "going on makes the block longer")
let again = Journal(journal.store, Vault(load: { nil }, save: { _ in }), outside, settings)
check(again.planner.focus == planner.focus, "a focus outlives the app")
time += 1000; planner.pulse(); check(planner.focus?.phase == .rest && planner.focus?.done == 1, "a break follows the round")
time += 9000; journal.reload(); check(planner.focus?.phase == .ready, "a round that ended in the background waits for the next one")
check(count != nil && count?.running(false) == nil, "nothing is counted while it waits")
planner.pause(); check(planner.focus?.phase == .round, "the next round starts")
time += 120; planner.finish()
check(planner.focus == nil && planner.page == .list && alarms.isEmpty && count == nil && journal.item(paint)?.done != nil && settings.data(forKey: "running") == nil, "done ends the focus and the task")
journal.toggle(paint); planner.begin(paint); time += 30; planner.halt()
check(planner.focus == nil && journal.item(paint)?.done == nil && !journal.blocks[paint, default: []].contains { $0.stop > at(0, 11) && $0.start >= Int64(time.timeIntervalSince1970) - 30 && $0.start < at(1, 0) }, "a focus of a few seconds leaves no block")
settings.removePersistentDomain(forName: "logbook-ios-tests")

try? FileManager.default.removeItem(atPath: home)
print(failures == 0 ? "all passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
