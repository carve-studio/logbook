import AVFoundation
import Cocoa
import Metal

// Sends real key events through the real window, backed by a temporary database.
setvbuf(stdout, nil, _IOLBF, 0)
func visible() -> String { core.rows.filter { $0.kind == .task }.map(\.title).joined(separator: ", ") }
keys("esc")
check(core.mode == .writing, "an empty list keeps the bar writing")
// The table makes its first views in the next turn of the run loop.
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
check(find(app.window.contentView!, RowView.self)?.row.title == "Wednesday", "the first page shows the day")
picture("0-first-day")
for text in ["Water plants", "Book dentist"] { type(text); keys("enter") }
check(core.page == .all && core.rows.first?.title == "Wednesday" && core.rows[1].points == [false, false], "All shows the day and a point for each task")
for text in ["# Website", "Fix header", "Write imprint", "# Garden", "Order seeds"] { type(text); keys("enter") }
check(list() == "Inbox: Water plants, Book dentist | Website: Fix header, Write imprint | Garden: Order seeds", "enter adds, # opens a project: \(list())")
check(core.destinationName == "Garden" && visible() == "Order seeds", "one project fills the page")

type("Call bank")
keys("tab")
check(core.page == .all, "tab goes round to all projects")
keys("tab tab")
check(core.destinationName == "Website", "tab picks a project")
picture("1-add")
keys("enter")
type("Draft"); keys("backtab")
check(core.text == "Draft" && core.page == .group(nil), "shift-tab goes back and keeps the draft")
keys("esc")
check(core.mode == .acting, "esc acts on lines")
keys("esc")
check(core.mode == .writing && core.text == "Draft", "the draft survives acting")
for _ in 0..<5 { send("\u{7F}", 51) }
check(core.text.isEmpty, "backspace edits the draft")

keys("tab esc 1")
check(core.selectedItem?.text == "Fix header", "a digit reaches its line")
check(core.rows.compactMap(\.number) == [1, 2, 3], "the lines show their digits")
picture("2-act")
keys("e"); type(" again"); picture("3-edit"); keys("enter")
check(list().contains("Fix header again"), "e edits, enter saves")
keys("e"); type(" nope"); keys("esc")
check(list().contains("Fix header again,") && core.mode == .acting, "esc discards an edit")

keys("m"); picture("4-move"); keys("2")
check(list() == "Inbox: Water plants, Book dentist | Website: Write imprint, Call bank | Garden: Order seeds, Fix header again", "m 2 moves to the second project: \(list())")
check(core.selectedItem?.text == "Write imprint", "the selection goes to the next line")
keys("alt-up")
check(list().hasPrefix("Inbox: Water plants, Book dentist, Write imprint | Website: Call bank") && core.page == .group(nil), "option-up crosses into the project above and the page follows")
keys("alt-down")
check(list().contains("Website: Write imprint, Call bank"), "option-down goes back")
keys("z z z")
check(list().contains("Website: Fix header again, Write imprint"), "z undoes three moves")
keys("Z Z Z")
check(list().contains("Garden: Order seeds, Fix header again"), "Z redoes them")

keys("backtab 1 x x")
check(list().hasPrefix("Inbox: [x] Water plants, [x] Book dentist"), "x ticks and steps on")
picture("5-ticked")
keys("a")
check(list().hasPrefix("Inbox:  | Website") && (try! store.log()).count == 2, "a archives everything ticked")
check(core.mode == .acting && core.selected == nil, "an emptied page still takes Z")
keys("backtab l")
check(core.page == .archive && core.selectedItem?.archived != nil, "l opens the archive")
picture("6-archive")
keys("x l")
check((try! store.log()).count == 1 && core.page == .all && core.selected == Row.log, "x on an archived task restores it, l closes the archive")
picture("7-all")

keys("tab 1 delete z")
let before = list()
keys("1 delete")
check(list() != before, "delete removes the line")
keys("z")
check(list() == before, "z brings it back")

// What the bar says about a # and a /.
let icons = every(app.window.contentView!, MarginView.self)[0], kept = list()
if core.mode == .acting { keys("esc") }
check(hint() == "All keys", "without a sign the bar only offers the keys: \(hint())")
type("#"); check(hint() == "new project" && icons.next == "", "# says what it does: \(hint())"); picture("8-sign")
keys("enter"); check(list() == kept && core.text == "#", "# without a name makes nothing")
type(" Office"); check(hint() == "new project, key enter" && icons.next == "Office", "with a name enter makes it: \(hint())"); picture("8-sign-name")
type(" renovation with a very long name"); picture("8-sign-long")
func caretSeen() -> Bool {
    guard let editor = app.window.firstResponder as? NSTextView, let layout = editor.layoutManager, let box = editor.textContainer else { return false }
    let x = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs), in: box).maxX, seen = editor.visibleRect
    return x >= seen.minX && x <= seen.maxX + 2
}
check(caretSeen(), "the end of a long name stays in sight")
for _ in 0..<41 { send("\u{7F}", 51) }
check(core.text.isEmpty && hint() == "All keys" && icons.next == nil, "without the sign the hint is gone: \(core.text)")
type("#1 in the list"); check(hint() == "All keys", "a # inside a word is no sign"); for _ in 0..<14 { send("\u{7F}", 51) }
type("/"); check(hint() == "search everything", "/ says what it does: \(hint())"); picture("8-slash")
type("qqq"); check(hint() == "nothing found", "a search says that nothing is there"); for _ in 0..<4 { send("\u{7F}", 51) }
type("/seeds"); check(hint() == "select, key enter", "enter goes to what was found")
check(visible() == "Order seeds", "/ filters while typing: \(visible())")
for _ in 0..<5 { send("\u{7F}", 51) }
type("e"); picture("8-search")
keys("enter esc")
check(core.mode == .writing && core.text.isEmpty, "leaving a search clears it")

let garden = core.projects.first { $0.text == "Garden" }!
core.open(.group(garden.id)); app.reload()
_ = try other.add("From the agent", to: garden.id)
DistributedNotificationCenter.default().postNotificationName(Store.changed, object: nil, userInfo: nil, deliverImmediately: true)
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
check(core.rows.contains { $0.title == "From the agent" }, "an announced write appears without a reload")
try store.delete(garden.id); app.reload()
check(core.page == .all && list().hasPrefix("Inbox: ") && list().contains("From the agent") && !list().contains("Garden"), "deleting a project keeps its tasks")
try store.undo(); app.reload()
check(list().contains("Garden: Order seeds, Fix header again, From the agent"), "undo restores the project with its tasks")

// All projects, as points and unfolded.
let tasks = list()
select("Order seeds")
keys("left")
check(core.page == .all && core.selectedItem?.text == "Garden" && core.rows[row("Garden")!].points.count == 3, "left on a task goes to all projects")
picture("9-all-project")
keys("right")
check(core.page == .group(garden.id) && core.selectedItem?.text == "Order seeds", "right opens a project")
keys("up")
check(core.selectedItem?.text == "Garden", "up reaches the name of the project")
picture("10-project-name")
keys("e"); type(" bed"); keys("enter")
check(list().contains("Garden bed:"), "e renames it")
keys("z alt-right")
check(core.page == .all && visible().contains("Order seeds") && visible().contains("Call bank"), "option-right unfolds all projects")
picture("11-unfolded")
select("Order seeds"); core.open(.all); app.reload(); keys("alt-right")
for _ in 0..<20 where core.selectedItem?.text != "Order seeds" { keys("down") }
keys("left")
check(core.selectedItem?.text == "Garden" && !visible().contains("Order seeds") && visible().contains("Call bank"), "left folds one project")
check(try! Store(file).folded().contains(garden.id) && list() == tasks, "a fold is stored and changes no task")
keys("alt-left")
check(visible().isEmpty, "option-left folds all")
app.click(row("Garden"), box: false, twice: false)
check(core.destinationName == "Garden" && core.mode == .writing, "a click on a project opens it and writes")
app.click(row("Order seeds"), box: true, twice: false)
check(list().contains("[x] Order seeds") && core.mode == .writing, "a click on the point ticks")
app.click(row("Order seeds"), box: true, twice: false)
app.click(row("Order seeds"), box: false, twice: false)
check(core.mode == .acting && core.selectedItem?.text == "Order seeds", "a click selects")
app.click(nil, box: false, twice: false)
check(core.mode == .writing, "a click on blank space writes")
for number in 1...12 { try store.add("Line \(number)") }
core.open(.group(nil)); app.reload(); select("Line 12")
keys("1"); check(core.selectedItem?.text != "Line 12" && visible().components(separatedBy: ", ").firstIndex(of: core.selectedItem!.text) == 9, "digits follow the selection past nine lines")
check(core.rows.filter { $0.kind == .task }.prefix(9).allSatisfy { $0.number == nil } && core.rows.first { $0.number == 1 }?.id == core.selected, "the digits on the lines follow too")
picture("12-long")
type("It's"); keys("esc"); type("It's \"quoted\" ü 100% \\"); keys("enter"); select("It's \"quoted\" ü 100% \\"); keys("delete z")
check(list().contains("It's \"quoted\" ü 100% \\"), "undo keeps quotes and umlauts")
do { try store.add("  "); check(false, "empty text is refused") } catch { check(true, "empty text is refused") }

// The clips are not in the repository, so a fresh clone has none.
let clips = (try? FileManager.default.contentsOfDirectory(atPath: "assets/sounds")) ?? []
for sound in Sound.allCases where !clips.isEmpty {
    let takes = clips.filter { $0.hasPrefix(sound.rawValue + "-") }
    check(!takes.isEmpty && takes.allSatisfy { (try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: "assets/sounds/" + $0))) != nil }, "\(sound) has clips that play")
}
func sounds(_ action: () -> Void) -> String { heard = []; action(); return heard.map(\.rawValue).joined(separator: " ") }
core.open(.group(nil)); app.reload(); app.click(nil, box: false, twice: false)
check(sounds { type("Knock"); keys("enter enter") } == "add", "adding knocks once, letters and an empty enter are silent")
app.click(row("Knock"), box: false, twice: false)
check(sounds { keys("x z m esc e esc") } == "tick untick step step step step", "a tick, its undo and the modes have their sounds: \(heard)")
app.click(row("Knock"), box: false, twice: false)
check(sounds { keys("left right") } == "step step", "going through the pages steps: \(heard)")
app.click(row("Knock"), box: false, twice: false)
check(sounds { keys("m 0 z") } == "step move move", "a move and its undo: \(heard)")
app.click(row("Knock"), box: false, twice: false)
check(sounds { keys("delete z") } == "delete add", "a deletion and its undo: \(heard)")
app.click(row("Knock"), box: false, twice: false)
check(sounds { keys("x a z z") } == "tick archive add untick", "archiving and its undo: \(heard)")
check(sounds { _ = try! store.add("From elsewhere"); app.reload() } == "", "a change from outside is silent")
keys("z")
app.click(row("Knock"), box: false, twice: false); keys("e")
check(sounds { app.window.firstResponder?.tryToPerform(#selector(NSText.selectAll(_:)), with: nil); type(" "); keys("enter") } == "refuse", "a refused edit has its own sound: \(heard)")
keys("esc")

// Details, files and agents.
app.pasteboard = NSPasteboard(name: .init("logbook-test-\(getpid())"))
func details() -> String {
    core.rows.compactMap {
        switch $0.detail {
        case .note(let text): "note \(text.replacingOccurrences(of: "\n", with: "/"))"
        case .file(let file, _): (file.result ? "their " : "my ") + file.name
        case .step(let report, _, _): "\(report.kind) \(report.text)"
        case .question(let report, _): "question \(report.text)"
        case .result(let report, _): "result \(report.text)"
        case nil: nil
        }
    }.joined(separator: ", ")
}
let sources = home + "/sources"
try FileManager.default.createDirectory(atPath: sources, withIntermediateDirectories: true)
func source(_ name: String, _ size: Int = 2000) -> URL { let url = URL(fileURLWithPath: sources + "/" + name); try! Data(count: size).write(to: url); return url }
core.open(.group(garden.id)); app.reload(); app.click(nil, box: false, twice: false)
type("Write the pricing page"); keys("enter")
let pricing = core.selected!
app.click(row("Write the pricing page"), box: false, twice: false)
keys("right")
check(core.inside == pricing && core.isOpen == true && core.mode == .acting && core.rows.map(\.kind) == [.crumb, .task], "right opens a task without details"); picture("10-empty")
keys("left"); check(core.inside == nil && core.selected == pricing && hint().contains("open, key →"), "left closes it, and the bar offers to open it: \(hint())")
keys("d"); type("Three plans: Solo, Team and Studio."); keys("newline"); type("Yearly price first, monthly as a switch. Keep the tone of the home page.")
picture("11-describe"); keys("enter")
check(details().hasPrefix("note Three plans: Solo, Team and Studio./Yearly"), "d describes, shift-enter keeps a line break: \(details())")
keys("d"); type(" nope"); keys("esc")
check(!details().contains("nope"), "esc discards a description")
check(sounds { app.attach([source("sketch.png", 240_000), source("prices.csv", 12_000)], to: pricing) } == "add", "adding files has a sound: \(heard)")
check(details().hasSuffix("my sketch.png, my prices.csv") && said == "Added 2 files", "files show below the description: \(details())")
picture("12-files")
keys("z"); check(!details().contains("sketch"), "z takes added files away")
keys("Z"); check(details().contains("sketch"), "Z brings them back")
app.attach([source("prices.csv", 5)], to: pricing)
check(details().hasSuffix("my prices 2.csv") && Set(core.selectedFiles.map(\.path)).count == 3 && core.selectedFiles.allSatisfy { FileManager.default.contents(atPath: $0.path)?.count == Int($0.size) }, "a second file of the same name does not replace the first")
keys("down down down")
check(core.selectedFile?.name == "prices 2.csv" && core.selected == pricing, "arrows walk into the files")
keys("delete")
check(core.selectedFile?.name == "prices.csv" && said == "Removed", "delete removes a file, not the task")
keys("up"); picture("13-file")
keys("left"); check(core.file == nil && core.isOpen == true, "left goes back to the task")
keys("left"); check(details() == "" && core.isOpen == false, "left closes the details before the project")
picture("14-closed")
app.attach([URL(fileURLWithPath: sources)], to: pricing)
check(core.error != nil && core.selectedFiles.count == 2, "a folder is refused")
try store.describe(pricing, ""); app.reload(); check(try! store.notes()[pricing] == nil, "an emptied description disappears")
try store.undo(); app.reload()

keys("c")
let brief = app.pasteboard.string(forType: .string) ?? "", code = try store.agents()[pricing]?.code ?? ""
check(brief.hasPrefix("# Write the pricing page\nProject: Garden\n\nThree plans") && brief.contains("- \(store.folder.path)/\(pricing)/sketch.png") && brief.contains("logbook ask \(code) "), "c copies the whole task: \(brief)")
check(core.news == .copied, "the bar says so"); picture("15-copied")
keys("right C"); check(app.pasteboard.readObjects(forClasses: [NSURL.self])?.count == 2, "shift-c copies the files")
keys("c"); check(try! store.agents()[pricing]?.code == code, "copying again keeps the ID")
try other.report(code.lowercased(), .status, "Read the description and 2 files", as: "Claude")
try other.report(code, .status, "Writing the Team plan"); app.reload()
check(details().hasPrefix("note ") && details().hasSuffix("my prices.csv, status Read the description and 2 files, status Writing the Team plan") && (try! !store.calls()), "reports follow the description and the files: \(details())"); picture("16-working")
check(Agent(item: 1, code: "", who: nil, state: .working, reported: 0, looked: false).shown(at: 31 * 60) == .waiting, "a silent agent counts as waiting")
do { try other.answer(pricing, "early"); check(false, "no answer without a question") } catch { check(true, "no answer without a question") }
try other.report(code, .question, "Should the yearly plan show the price per month or for the full year?"); app.reload()
check(try! store.calls() && other.answer(for: code) == nil, "a question marks the menu bar")
picture("17-question"); keys("r"); type("Per month, full year"); keys("esc r"); type(" in small text")
try store.add("Meanwhile"); app.reload()
check(core.text == "Per month, full year in small text" && core.takesLines, "an answer survives esc and a change from outside")
picture("18-answer"); keys("enter")
check(try! other.answer(for: code) == "Per month, full year in small text" && core.mode == .acting && store.agents()[pricing]?.state == .working, "enter sends the answer to the agent")
try other.report(code, .result, "The page is written with all three plans.", files: [source("pricing.html", 18_000), source("preview.png")]); app.reload()
check(try! store.calls() && store.item(pricing).done == nil, "a result marks the menu bar and ticks nothing")
check(details().hasSuffix("my prices.csv, result The page is written with all three plans., their pricing.html, their preview.png") && details().hasPrefix("note "), "the description comes first, then the result: \(details())")
picture("19-result"); keys("down down down"); check(try! core.selectedFile?.name == "pricing.html" && !store.calls(), "a result that was looked at is quiet"); picture("20-result-file")
keys("left c"); check(app.pasteboard.string(forType: .string)?.contains("Result of the last round:\nThe page is written") == true, "the next round gets the last result")
try other.delete(pricing)
do { _ = try other.agent(code); check(false, "a deleted task takes no reports") } catch { check(true, "a deleted task takes no reports") }
app.reload(); check(core.inside == nil, "a page of a deleted task closes"); try other.undo(); app.reload(); select("Write the pricing page")
keys("?"); picture("21-keys"); check(core.helping, "? shows all keys"); keys("x"); check(try! !core.helping && store.item(pricing).done == nil, "the next key only closes them")
app.pasteboard.releaseGlobally()
keys("esc"); core.open(.group(garden.id)); app.reload(); picture("22-signs")

func shown(_ title: String) -> Row? { core.rows.first { $0.item?.text == title } }
// Handing over, by who has to act next.
app.pasteboard = NSPasteboard(name: .init("logbook-test-\(getpid())"))
func lines() -> [String] { core.rows.filter { [.title, .day, .task].contains($0.kind) }.map(\.title) }
type("Compare hosts"); keys("enter"); let hosts = core.selected!; keys("esc h")
check(core.mode == .choosing && core.choices == ["Claude", "Codex", "Me"] && core.handing == hosts, "h asks who gets the task"); picture("40-give")
keys("esc"); check(core.mode == .acting && core.handing == nil && (try! store.agents()[hosts]) == nil, "esc gives it to nobody")
keys("h right enter")
let hostCode = try store.agents()[hosts]!.code
check(try! store.agents()[hosts]?.who == "codex" && app.pasteboard.string(forType: .string)?.contains(hostCode) == true && said == "Copied for Codex. Paste it there", "enter hands it over and copies the text: \(said)"); picture("41-handed")
check(core.giver == "codex" && UserDefaults.standard.string(forKey: "giver") == "codex", "the choice stays for the next task")
check(shown("Compare hosts")?.hint == "Waits for Codex", "the line says who has it")
core.open(.all); app.reload()
check(lines().firstIndex(of: "With agents").map { lines().dropFirst($0 + 1).contains("Compare hosts") } == true && core.rows.filter { $0.item?.id == hosts }.count == 1, "what agents have stands above the projects, once: \(lines())")
try other.report(hostCode, .result, "The second one.\nIt is cheaper."); app.reload()
check(lines()[0] == "Your turn" && lines().dropFirst().prefix(while: { $0 != "With agents" }).contains("Compare hosts") && shown("Compare hosts")?.hint == "The second one. It is cheaper.", "a result is your turn: \(lines())"); picture("42-your-turn")
select("Compare hosts"); keys("right"); check(core.inside == hosts && hint().hasPrefix("accept, key X | send back, key R"), "a result can be accepted or go back: \(hint())"); picture("43-result")
keys("r"); check(core.mode == .returning(hosts) && core.takesLines, "r asks what should change"); type("Only in Europe"); picture("44-wishes"); keys("enter")
check(try! store.agents()[hosts]?.turn == .agents && app.pasteboard.string(forType: .string)?.contains("What to change:\nOnly in Europe") == true && core.mode == .acting, "it goes back with the wish")
try other.report(hostCode, .result, "Oslo"); app.reload(); keys("left")
check(core.selected == hosts && core.page == .all, "left closes the sheet"); keys("left"); check(core.page == .all && core.selectedRow?.kind == .project, "left again goes to its project")
select("Compare hosts"); keys("h right enter"); check(try! store.agents()[hosts]?.turn == .open && shown("Compare hosts")?.agent == nil && said == "It stays with you", "me takes it back")
try other.report(hostCode, .result, "Bergen"); app.reload(); select("Compare hosts"); keys("x")
check(try! store.item(hosts).done != nil && !lines().prefix(while: { $0 != "With agents" }).contains("Compare hosts"), "accepting ticks it and it leaves your turn")
try store.delete(hosts); app.pasteboard.releaseGlobally(); core.open(.group(garden.id)); app.reload(); app.click(nil, box: false, twice: false)

// Subtasks.
type("Launch the shop"); keys("enter")
let shop = core.selected!
keys("esc s")
check(core.inside == shop && core.mode == .writing, "s opens an empty task to write its subtasks")
type("Write the copy"); keys("enter"); type("Take photos"); keys("enter"); type("Go live"); keys("enter")
check(visible() == "Launch the shop  0/3, Write the copy, Take photos, Go live" && core.inside == shop, "enter adds subtasks under the task: \(visible())")
keys("esc w"); check(shown("Go live")?.later == true, "w makes a subtask wait for the ones before it"); picture("23-subtasks")
let steps = try store.steps(shop), stepIDs = Set(steps.map(\.id))
check(Store.ready(steps, try store.waits()) == [steps[0].id, steps[1].id], "the others can start side by side")
core.open(.group(garden.id)); app.reload()
check(visible().contains("Launch the shop  0/3") && !visible().contains("Write the copy"), "a project lists the task with its progress, not its subtasks")
check(try store.unsent(headings: false).contains { $0.id == shop } && !store.unsent(headings: false).contains { stepIDs.contains($0.id) }, "subtasks stay on this Mac")
let shopBrief = try store.brief(shop)
check(shopBrief.contains("Subtasks:\n- [ ] Write the copy\n- [ ] Take photos\n- [ ] Go live, waits for the ones before") && shopBrief.contains("logbook sub LB-"), "the brief lists the subtasks and how to split: \(shopBrief)")
let copyCode = try other.listen(steps[0].id), photoCode = try other.listen(steps[1].id), liveBrief = try other.brief(steps[2].id)
check(liveBrief.hasPrefix("# Go live\nSubtask of: Launch the shop\nProject: Garden") && !liveBrief.contains("logbook sub"), "a subtask brief names its task: \(liveBrief)")
try other.report(copyCode, .result, "Copy is in the folder", as: "claude")
try other.report(photoCode, .question, "Which products first?", as: "codex")
select("Write the copy")
check(core.inside == shop && shown("Launch the shop")?.title == "Launch the shop  1/3" && shown("Write the copy")?.item?.done != nil, "a result ticks the subtask and moves the count")
check(shown("Take photos")?.agent?.state == .question && shown("Go live")?.later == true && (try! store.calls()), "a question in a subtask shows and marks the menu bar")
try other.report(photoCode, .result, "Photos taken"); app.reload()
check(shown("Go live")?.later == false && shown("Launch the shop")?.item?.done == nil, "the waiting subtask can start, the task stays for the user")
select("Take photos"); keys("right")
check(core.inside == steps[1].id, "right opens a subtask with reports")
keys("left"); check(core.inside == shop && core.selected == steps[1].id, "left goes back to its task")
keys("alt-up"); check(visible() == "Launch the shop  2/3, Take photos, Write the copy, Go live" && core.inside == shop, "option-up reorders subtasks in place: \(visible())")
select("Launch the shop"); keys("left delete")
check(try store.open().allSatisfy { !stepIDs.contains($0.id) && $0.id != shop }, "deleting a task deletes its subtasks")
keys("z"); check(try store.steps(shop).count == 3 && store.waits().contains(steps[2].id), "undo brings them back")
try store.delete(shop); app.reload()

// Writing in place.
func writeInPlace() throws {
    let table = find(app.window.contentView!, NSTableView.self)!
    var pencil: NSTextView? { app.window.firstResponder as? Area }
    /// A point in the text of a row, from the left end of its first line.
    func spot(_ index: Int, _ x: CGFloat, down: CGFloat = 0) -> NSPoint {
        let row = core.rows[index], place = table.rect(ofRow: index)
        return NSPoint(x: RowView.style(row, table.bounds.width)!.x + x, y: place.minY + RowView.middle(row) + down)
    }
    func press(_ index: Int, _ x: CGFloat, down: CGFloat = 0) { app.click(index, box: false, twice: false, at: spot(index, x, down: down)) }
    /// How many points of the text of a row look different from before.
    func ink(_ index: Int) -> [UInt8] {
        let view = app.window.contentView!, place = table.convert(table.rect(ofRow: index), to: view), image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        // The table makes its views in the next turn of the run loop.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSColor.white.setFill(); view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: image)
        let scale = CGFloat(image.pixelsWide) / view.bounds.width, left = Int(RowView.style(core.rows[index], table.bounds.width)!.x * scale)
        return (Int(place.minY * scale)..<Int(place.maxY * scale)).flatMap { y in (left..<Int(400 * scale)).map { x in UInt8(max(0, min(255, (image.colorAt(x: x, y: y)?.brightnessComponent ?? 0) * 255))) } }
    }
    func differs(_ one: [UInt8], _ two: [UInt8]) -> Int { one.count == two.count ? zip(one, two).filter { abs(Int($0) - Int($1)) > 60 }.count : .max }

    core.open(.group(garden.id)); app.reload(); app.click(nil, box: false, twice: false)
    type("Paint the long wooden fence behind the old greenhouse"); keys("enter"); type("Sow peas"); keys("enter")
    let fence = try store.open().first { $0.text.hasPrefix("Paint the") }!.id, peas = try store.open().first { $0.text == "Sow peas" }!.id
    app.window.appearance = NSAppearance(named: .aqua); app.window.contentView!.appearance = NSAppearance(named: .aqua)
    var at = row("Sow peas")!, still = ink(at)
    check(differs(still, still.map { _ in 255 }) > 200, "the pictures to compare show the text")
    press(at, 28)
    check(core.mode == .editing(peas) && pencil?.string == "Sow peas" && pencil!.selectedRange().location == 4 - 1, "a click writes in the text at the letter: \(pencil?.selectedRange().location ?? -1)")
    check(differs(still, ink(at)) == 0, "the text does not move when the editor takes its place: \(differs(still, ink(at)))")
    let inText = table.convert(spot(at, 28), to: nil), beside = table.convert(NSPoint(x: 112, y: table.rect(ofRow: row("Order seeds")!).midY), to: nil)
    check(app.window.contentView!.hitTest(inText) === pencil && !app.grabs(inText), "the pointer reaches the editor, and a drag there selects letters")
    check(app.window.contentView!.hitTest(beside) === table, "the other lines keep the pointer")
    func hit(_ point: NSPoint, _ clicks: Int) {
        // The view under the pointer takes each click, so the second one goes to the editor that the first one opened.
        let view = app.window.contentView!.hitTest(point)!
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] where view === table || kind == .leftMouseDown {
            let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
            if kind == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
        }
    }
    keys("esc"); hit(inText, 1); check(core.mode == .editing(peas) && core.inside == nil, "the first click still writes")
    hit(inText, 2); check(core.inside == peas && core.mode == .acting && (try! store.item(peas).text) == "Sow peas", "a double click on the text opens the task")
    app.click(0, box: false, twice: false); check(core.inside == nil && core.selected == peas, "a click on the line above the sheet leads back")
    let empty = NSPoint(x: table.bounds.maxX - 24, y: inText.y)
    hit(empty, 1); check(core.mode == .acting && core.inside == nil, "a click beside the text selects")
    hit(empty, 2); check(core.inside == peas, "a double click beside the text opens the task"); keys("left")
    let rim = every(app.window.contentView!, MarginView.self)[0]
    /// A click on the blank strip right of the icons.
    func blank() { hit(rim.convert(NSPoint(x: 78, y: rim.bounds.height - 6), to: nil), 1) }
    let twig = try store.add("Soak them", under: peas); app.reload(); core.show(twig); app.reload(); keys("right")
    check(core.inside == twig, "a subtask is open")
    blank(); check(core.inside == peas && core.selected == twig, "a click on the blank margin leaves the subtask")
    keys("e"); type(" well"); blank(); check(core.inside == nil && core.page == .group(garden.id) && core.selected == peas && (try! store.item(twig).text) == "Soak them well", "then the task, and keeps what was being written")
    blank(); check(core.page == .all && core.selected == garden.id && core.mode == .acting, "then the project")
    let kept = try store.folded(); blank(); check(core.page == .all && (try! store.folded()) == kept, "on All it ends and folds nothing")
    core.open(.group(garden.id)); app.reload(); app.click(nil, box: false, twice: false); blank(); check(core.page == .all && core.mode == .writing, "the bar keeps the keyboard")
    core.open(.group(garden.id)); app.reload(); core.show(peas); app.reload(); keys("right")
    hit(table.convert(NSPoint(x: 92, y: table.rect(ofRow: 1).midY), to: nil), 1); check(core.inside == nil && core.selected == peas, "a click just left of the sheet closes it")
    try store.delete(twig); app.reload(); core.show(peas); app.reload(); check(core.rows[at].id == peas, "the list is as before")
    keys("e")
    let again = [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { NSEvent.mouseEvent(with: $0, location: inText, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)! }
    // The editor waits for the button to come up.
    NSApp.postEvent(again[1], atStart: true); pencil!.mouseDown(with: again[0])
    check(core.inside == nil && core.mode == .editing(peas), "a double click in a text that is being written stays there")
    keys("esc"); let down = NSEvent.mouseEvent(with: .leftMouseDown, location: inText, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    table.mouseDown(with: down); check(core.mode == .editing(peas), "a press of the button on a selected line writes too")
    pencil!.setSelectedRange(NSRange(location: 3, length: 0)); type(" green"); picture("50-in-line")
    check(core.rows[at].title == "Sow green peas" && (try! store.item(peas).text) == "Sow peas", "the line follows the letters")
    at = row("Paint the long wooden fence behind the old greenhouse")!; still = ink(at)
    press(at, 10, down: 24)
    check(try! store.item(peas).text == "Sow green peas" && core.mode == .editing(fence) && pencil!.selectedRange().location > 20, "a click on another text keeps the first and goes there")
    check(differs(still, ink(at)) == 0, "a text of two lines does not move either: \(differs(still, ink(at)))")
    let tall = table.rect(ofRow: at).height
    pencil!.setSelectedRange(NSRange(location: 53, length: 0)); type(" and the shed beside it"); check(table.rect(ofRow: at).height > tall, "the line grows with its text"); picture("51-grows")
    keys("esc"); check(try! store.item(fence).text.hasSuffix("greenhouse") && table.rect(ofRow: at).height == tall && core.mode == .acting && app.window.firstResponder === table, "esc brings the old text back")
    keys("right tab")
    check(core.inside == fence && core.mode == .editing(fence), "tab writes in the title of an open task"); picture("52-title")
    keys("tab"); check(core.mode == .describing(fence) && pencil?.string == "", "tab goes on to the description, also without one"); picture("53-empty-note")
    type("Two coats."); keys("newline"); type("Green or white?"); picture("54-note"); keys("tab")
    check(try! store.notes()[fence] == "Two coats.\nGreen or white?" && core.mode == .writing && core.inside == fence, "tab keeps it and ends in the bar for a new subtask")
    type("Buy paint"); keys("enter"); type("Sand it"); keys("enter backtab")
    check(pencil?.string == "Sand it", "shift-tab goes from the bar to the last text"); type(" down"); keys("backtab backtab")
    check(core.mode == .describing(fence) && (try! store.steps(fence).map(\.text)) == ["Buy paint", "Sand it down"], "and up through the subtasks")
    at = core.written!; keys("esc esc"); still = ink(at); press(at, 30, down: 24)
    check(core.mode == .describing(fence) && pencil!.selectedRange().location > 11 && differs(still, ink(at)) == 0, "a click writes in the description: \(pencil!.selectedRange().location), \(differs(still, ink(at)))"); picture("55-sheet")
    app.pasteboard.clearContents(); keys("backtab"); type("\nin May"); check(core.text.hasSuffix(" in May") || core.text.hasSuffix("in May") && !core.text.contains("\n"), "a name takes no line break: \(core.text)")
    keys("esc left"); app.click(row("Sow green peas"), box: false, twice: false); keys("right"); at = 1
    app.click(1, box: false, twice: false, at: NSPoint(x: 200, y: table.rect(ofRow: 1).maxY - 20))
    check(core.mode == .describing(peas), "a click on the empty lines of a sheet describes the task")
    type("Early"); app.click(row("Garden"), box: false, twice: false)
    check(try! store.notes()[peas] == "Early" && core.inside == nil, "a click elsewhere keeps the text")
    press(0, 5); check(core.mode == .editing(garden.id), "the name of a project is written in place"); type("X"); keys("esc")
    app.click(row("Sow green peas"), box: false, twice: false); keys("e")
    let start = CACurrentMediaTime(); for _ in 0..<100 { type("a") }
    let letter = (CACurrentMediaTime() - start) * 10
    keys("esc"); let begin = CACurrentMediaTime(); for _ in 0..<20 { keys("e esc") }
    let turn = (CACurrentMediaTime() - begin) * 25
    check(letter < 16 && turn < 50, String(format: "writing is quick: %.1f ms a letter, %.1f ms to start or end", letter, turn))
    try store.delete(fence); try store.delete(peas); core.open(.group(garden.id)); app.reload(); app.click(nil, box: false, twice: false)
}
try writeInPlace()

let split = try Store(home + "/split.sqlite3")
try split.join("space")
let errand = try split.add("Errand"), part = try split.add("Part", under: errand)
do { _ = try split.add("Deeper", under: part); check(false, "subtasks go one level deep") } catch { check(true, "subtasks go one level deep") }
try split.toggle(errand)
check(try split.archive() == 1 && split.open().isEmpty && split.log().map(\.text) == ["Errand"], "a subtask is archived with its task, the archive lists the task")
try split.toggle(errand)
check(try split.open().map(\.text) == ["Errand", "Part"], "restoring the task brings its subtasks")
for line in try split.unsent(headings: false) { try split.confirm(line, as: "r\(line.id)") }
_ = try split.merge(["[[\"elsewhere\",0,\"Other\",null,1,1,null,null]]"])
check(try split.open().map(\.text) == ["Other"], "a task deleted in poco takes its subtasks along")

// The calendar.
check(When.parse("fri 13 to 15", now: store.now)! == (at(2, 13), at(2, 15)), "a weekday and two times")
check(When.parse("tomorrow 9:30", now: store.now)! == (at(1, 9.5), at(1, 10.5)), "a time alone lasts an hour")
check(When.parse("10-11:45", now: store.now)! == (at(1, 10), at(1, 11.75)), "a time that has passed is tomorrow")
check(When.parse("mi 14 bis 15", now: store.now)! == (at(0, 14), at(0, 15)) && When.parse("18.12. 8", now: store.now)! == (at(2, 8), at(2, 9)), "German days and dates")
check(When.parse("2pm for 45m", now: store.now)! == (at(0, 14), at(0, 14.75)) && When.parse("18 dec 10", now: store.now)! == (at(2, 10), at(2, 11)), "pm, a length and a month")
check(When.parse("soon", now: store.now) == nil && When.parse("15 to 13", now: store.now) == nil && When.parse("fri 13 to 15 to 17", now: store.now) == nil, "nonsense is no time")
check(When.parse("fri", now: store.now, old: Block(id: 1, item: 1, start: at(1, 10), stop: at(1, 12)))! == (at(2, 10), at(2, 12)), "a day alone keeps the time")

core.open(.group(garden.id)); app.reload(); select("Fix header again")
let fix = core.selected!
keys("b")
check(app.days.days == 1 && app.window.frame.width == 740, "one day is the default: \(app.window.frame.width)"); picture("29-one-day")
app.show(days: 3)
check(core.planning && app.window.frame.width == 940, "b opens the calendar: \(app.window.frame.width)")
type("thu 10 to 11"); picture("30-type-a-time")
check(core.proposal! == (at(1, 10), at(1, 11)), "the time shows while typing")
keys("enter")
check(core.mode == .choosing && core.choices == ["a new calendar", "Work", "Private", "nowhere"], "the first block asks for a calendar: \(core.choices)")
picture("31-first-block")
keys("right left enter"); app.compare()
check(calendars.all.last?.title == "Fix header again" && calendars.all.last?.start == at(1, 10) && calendars.places.count == 3, "the block is in the new calendar")
check(core.rows.first { $0.item?.id == fix }?.timed == true, "a task with a time is filled")
keys("b"); check(core.text == "thu 10 to 11", "b shows the time"); type(" soon"); keys("enter")
check(core.error != nil && core.mode == .timing(fix), "nonsense is refused and stays"); picture("32-refused"); keys("esc")
keys("shift-down shift-down"); app.compare()
check(core.block(fix)?.stop == at(1, 11.5) && calendars.all.last?.stop == at(1, 11.5) && said == "Thu 10 to 11:30", "shift-down makes it longer: \(said)")
check(core.mode == .acting, "the question comes once")
keys("shift-up z z"); app.compare()
check(core.block(fix)?.stop == at(1, 11.25) && calendars.all.last?.stop == at(1, 11.25), "undo reaches the calendar")

// Drawing with the pointer.
let seeds = try store.open().first { $0.text == "Order seeds" }!.id
app.pull(row: row("Order seeds")!); app.pull(to: window(0, 14.05)); picture("33-drag"); app.letGo(); app.compare()
check(core.block(seeds).map { [$0.start, $0.stop] } == [at(0, 14), at(0, 15)], "a task drawn to a time lasts an hour from there")
app.pull(Pull(item: seeds, block: core.block(seeds), part: .stop)); app.pull(to: window(0, 15.6)); picture("34-pull-end"); app.letGo()
check(core.block(seeds)?.stop == at(0, 15.5), "its end snaps to a quarter")
app.pull(Pull(item: seeds, block: core.block(seeds), part: .start)); app.pull(to: window(0, 13.3)); app.letGo()
check(core.block(seeds)?.start == at(0, 13.25) && core.block(seeds)?.stop == at(0, 15.5), "its start too")
app.pull(Pull(item: seeds, block: core.block(seeds), part: .whole, grip: 1800)); app.pull(to: window(2, 12)); keys("esc"); app.letGo()
check(core.block(seeds)?.start == at(0, 13.25), "esc puts it back")
app.pull(Pull(item: seeds, block: core.block(seeds), part: .whole, grip: 1800)); app.pull(to: window(2, 12)); app.letGo()
check(core.block(seeds)?.start == at(2, 11.5) && core.block(seeds)?.stop == at(2, 13.75), "a block moves with its length")
app.pull(Pull(item: seeds, block: core.block(seeds), part: .whole, grip: 1800)); app.pull(to: NSPoint(x: 200, y: 300)); app.letGo(); app.compare()
check(core.block(seeds) == nil && !calendars.all.contains { $0.title == "Order seeds" } && core.freed.count == 1, "a block drawn back to the list is gone")
drag(line("Order seeds"), window(0, 14.05)); app.compare()
check(core.block(seeds)?.start == at(0, 14) && calendars.all.last?.title == "Order seeds", "the pointer draws a task into the calendar")
drag(window(0, 14.5), NSPoint(x: 200, y: 300)); app.compare()
check(core.block(seeds) == nil && !calendars.all.contains { $0.title == "Order seeds" }, "and back out of it")

// An appointment becomes a task.
let events = calendars.all, rowsBefore = list()
drag(window(0, 9.5), NSPoint(x: 220, y: 260), drop: false); picture("34a-lift")
check(!app.days.card.isHidden && app.days.card.content?.title == "Team call", "the appointment hangs on the pointer")
keys("esc"); check(list() == rowsBefore && app.days.card.isHidden, "esc leaves it where it was")
drag(window(0, 9.5), NSPoint(x: 220, y: 260)); picture("34b-adopted")
check(list().contains("Garden: ") && core.selectedItem?.text == "Team call" && core.selectedItem?.parent == garden.id && said == "Added to Garden", "dropped on a project page it is a task there: \(said)")
check(calendars.all == events, "the appointment stays as it was")
keys("z"); check(list() == rowsBefore, "undo takes the task away")
drag(window(0, 9.5), window(2, 14)); check(list() == rowsBefore && calendars.all[0].start == at(2, 13.5), "dropped in the calendar it moves there"); keys("z"); check(calendars.all == events, "and back")
core.open(.all); app.reload(); drag(window(0, 9.5), line("Website"), drop: false); picture("34c-lift-all"); keys("esc")
drag(window(0, 9.5), line("Website")); check(said == "Added to Website" && core.page == .all, "dropped on a line of All it goes to that project: \(said)"); keys("z")
drag(window(0, 9.5), line("Inbox")); check(said == "Added to Inbox", "and to the inbox: \(said)"); keys("z")
check(list() == rowsBefore, "all of it can be undone")
core.open(.group(garden.id)); app.reload(); select("Order seeds")

// The calendar outside.
select("Fix header again")
let remote = calendars.all.firstIndex { $0.title == "Fix header again" }!
calendars.all[remote].start = at(1, 16); calendars.all[remote].stop = at(1, 17); app.compare()
check(core.block(fix)?.start == at(1, 16) && core.news == .moved("Moved to Thu 16 to 17") && core.freed == [at(1, 10)..<at(1, 11.25)], "a move in the calendar is followed"); picture("35-moved")
keys("e"); type("!"); keys("enter"); app.compare()
check(calendars.all[remote].title == "Fix header again!", "a new text reaches the calendar")
calendars.all[remote].id = "renamed"; calendars.all[remote].stop = at(1, 18); app.compare()
check(core.block(fix)?.stop == at(1, 18), "an event with a new ID is found by its tag")
let places = calendars.places, event = calendars.all.remove(at: remote)
calendars.places = []; app.compare(); check(core.block(fix) != nil, "without the calendar the block stays")
calendars.places = places; app.compare()
check(core.block(fix) == nil && (try! store.item(fix)).done == nil, "an event deleted there only takes the time")
check(try! store.entries().isEmpty && calendars.all.count == 3 && event.tag != nil, "appointments were never touched")

// A double click shows the event in the calendar app.
press(window(0, 9.5), 1); check(calendars.opened.isEmpty, "one click opens nothing")
press(window(0, 9.5), 2); check(calendars.opened == ["a"], "a double click opens an appointment: \(calendars.opened)")
let twice = try store.book(seeds, at(0, 13), at(0, 14)); app.reload()
press(window(0, 13.5), 2); check(calendars.opened == ["a"] && core.error != nil, "a block outside of the calendar says so"); core.error = nil
app.compare(); press(window(0, 13.5), 1); press(window(0, 13.5), 2)
check(calendars.opened.count == 2 && calendars.opened.last == calendars.all.last?.id && core.selected == seeds, "a double click opens the event of a block")
press(window(1, 9), 2); check(calendars.opened.count == 2, "a double click on free time opens nothing")
try store.unbook(twice); app.reload(); app.compare()

// The whole title next to the pointer.
func point(_ at: NSPoint, rest: Double = 0.6) {
    app.days.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: rest))
}
let card = app.days.card, short = calendars.all
calendars.all[0].title = "Quarterly planning with the design and sales teams"
calendars.all[2].title = "Dentist, bring the insurance card"
calendars.all.append(Event(id: "late", tag: nil, title: "Call Jonas about the contact form", start: at(1, 17), stop: at(1, 18)))
app.reload()
point(window(0, 9.5), rest: 0.1); check(card.isHidden, "passing over an entry shows nothing")
point(window(0, 9.6)); picture("35a-card")
check(!card.isHidden && card.content?.title == calendars.all[0].title && card.content?.time == "Wed 9 to 10", "resting shows the whole title: \(card.content?.time ?? "")")
check(card.frame.minY > app.days.convert(window(0, 10), from: nil).y, "the card hangs below")
point(window(2, 9.5), rest: 0); picture("35b-card-last-day")
check(card.content?.title == calendars.all[2].title && card.frame.maxX <= app.days.frame.maxX - 20, "the next card follows at once and stays inside")
point(window(1, 17.5), rest: 0); picture("35c-card-above")
check(card.content?.title == "Call Jonas about the contact form" && card.frame.maxY < app.days.convert(window(1, 17), from: nil).y, "near the bottom it stands above")
point(window(1, 9), rest: 0); check(card.isHidden, "free time hides it")
point(window(0, 9.5)); press(window(0, 9.5), 1); check(card.isHidden, "a click hides it")
select("Fix header again!")
point(window(0, 9.5)); keys("?"); check(card.isHidden, "a key hides it")
point(window(0, 9.4)); check(card.isHidden, "nothing shows above the page of keys"); keys("?")
calendars.all = short; app.reload()
check(SystemCalendars.link("AB-1:2", at: nil)?.absoluteString == "ical://ekevent/AB-1%3A2?method=show&options=more" && SystemCalendars.link("AB", at: 1_781_600_400)?.absoluteString == "ical://ekevent/20260616T090000Z/AB?method=show&options=more", "the link names the event, and the day of a repeating one")

// Done ends the block.
func book(_ item: Int64, _ start: Int64, _ stop: Int64) { try! store.book(item, start, stop); app.reload(); app.compare() }
select("Fix header again!"); book(fix, at(0, 10), at(0, 12)); picture("36-running")
keys("x"); app.compare()
check(try! store.blocks()[fix]?.first?.stop == store.now && said == "Done at 11:20" && core.freed == [store.now..<at(0, 12)], "done ends a running block: \(said)")
check(calendars.all.last?.stop == store.now, "in the calendar too"); picture("37-done")
keys("z"); app.compare()
check(core.block(fix)?.stop == at(0, 12) && calendars.all.last?.stop == at(0, 12) && core.freed.isEmpty, "undo gives the whole block back")
select("Order seeds"); book(seeds, at(1, 10), at(1, 11)); keys("x"); app.compare()
check(try! store.blocks()[seeds] == nil && said == "Thu 10 to 11 is free" && !calendars.all.contains { $0.title == "Order seeds" }, "done before it began removes it: \(said)"); picture("38-free")
keys("z"); app.compare(); check(core.block(seeds) != nil && calendars.all.contains { $0.title == "Order seeds" }, "undo plans it again")
select("Order seeds"); keys("b"); for _ in 0..<12 { send("\u{7F}", 51) }; keys("enter"); check(core.block(seeds) == nil, "an emptied time is free")
let past = try store.book(seeds, at(0, 8), at(0, 9)); app.reload(); keys("x")
check(try! store.blocks()[seeds]?.first?.stop == at(0, 9) && store.blocks()[seeds]?.first?.id == past && core.news == .ticked, "what is over stays")
keys("z"); try store.unbook(past); keys("k"); check(!core.planning && app.window.frame.width == 440, "k closes the calendar")

// Which calendars show.
keys("k")
keys("v"); check(app.days.days == 1 && app.window.frame.width == 740, "v turns from three days to one")
keys("v"); check(app.days.days == 2 && app.window.frame.width == 806 && UserDefaults.standard.integer(forKey: "days") == 2, "and to two, which is remembered"); picture("39a-two-days")
app.setDays(app.daysMenu().items[2]); check(app.days.days == 3 && app.daysMenu().items[2].state == .on && app.window.frame.width == 940, "the menu has the same choice")

// Swiping through the days.
var swiped: UInt64 = 1_000_000_000
func swipe(_ x: Double, _ phase: Int64, momentum: Int64 = 0, y: Double = 0, after: UInt64 = 8) {
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0)!
    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
    swiped += after * 1_000_000
    event.timestamp = swiped
    app.days.scrollWheel(with: NSEvent(cgEvent: event)!)
}
func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 1)) }
let today = app.days.first
swipe(0, 1); for _ in 0..<5 { swipe(-10, 2) }
check(app.days.first == today && abs(app.days.shift * app.days.column - 50) < 1, "the days follow the fingers: \(app.days.shift * app.days.column)"); picture("39b-swipe")
swipe(0, 4, after: 300); settle()
check(app.days.first == today && app.days.shift == 0, "less than half a day goes back")
swipe(0, 1); for _ in 0..<9 { swipe(-10, 2) }; swipe(0, 4, after: 300); settle()
check(app.days.first == at(1, 0) && app.days.shift == 0, "more than half goes on to the next")
swipe(0, 1); for _ in 0..<4 { swipe(12, 2) }; swipe(0, 4); swipe(40, 0, momentum: 2); settle()
check(app.days.first <= today && app.days.shift == 0, "a flick carries on by its speed: \((app.days.first - today) / 86400) days")
app.days.rewind(store.now)
swipe(0, 1); swipe(-3, 2, y: -20); swipe(-30, 2, y: -5); swipe(0, 4); settle()
check(app.days.first == today && app.days.shift == 0 && app.days.top > 8, "a swipe down stays on its day")
func heading(_ day: Int) -> NSPoint { app.days.convert(NSPoint(x: DaysView.left + CGFloat(day) * app.days.column + 20, y: 52), to: nil) }
app.days.first = at(3, 0); let mode = core.mode; press(heading(1), 1); settle()
check(app.days.first == today && app.days.shift == 0 && core.mode == mode, "a click on a date goes back to today")
app.days.first = at(-40, 0); press(heading(0), 1); settle(); check(app.days.first == today, "from far away too")
app.days.first = at(3, 0); press(NSPoint(x: heading(0).x + 85, y: heading(0).y), 1); settle(); check(app.days.first == at(3, 0), "beside a date nothing happens")
if core.mode == .writing { keys("esc") }; app.days.rewind(store.now); app.turned()
app.days.rewind(store.now); app.turned()
func appointments() -> [String] { app.days.content.events.map(\.title) }
func flip(_ name: String) { app.toggleCalendar(app.calendarMenu()!.items.first { $0.title == name }!) }
check(app.calendarMenu()!.items.map(\.title) == ["Google", "Holidays", "", "iCloud", "Private", "Work"] && app.calendarMenu()!.items.filter { $0.state == .on }.count == 3, "every calendar is offered and on")
check(appointments().contains("Team call"), "a calendar shows until it is turned off: \(appointments())")
flip("Work"); check(!appointments().contains("Team call") && appointments().contains("Dentist") && app.calendarMenu()!.items.last!.state == .off, "a calendar can be turned off: \(appointments())"); picture("39-calendars")
check(UserDefaults.standard.stringArray(forKey: "hiddenCalendars") == ["work"], "the choice is saved")
flip("Work"); check(appointments().contains("Team call"), "and on again")
calendars.allowed = false; check(app.calendarMenu() == nil, "without access there is nothing to choose"); calendars.allowed = true
keys("k")

// Focus.
func wait(_ minutes: Double) { time += minutes * 60; app.second() }
select("Order seeds"); picture("40-start"); keys("p")
check(core.mode == .focusing && core.block(seeds).map { [$0.start, $0.stop] } == [store.now, store.now + 1500], "p starts a round and books it")
let began = store.now
wait(7); check(core.focus!.minutes(time) == "18 minutes", "18 minutes are left"); picture("41-round")
keys("space"); wait(10); check(core.focus!.minutes(time) == "18 minutes", "a pause stops the clock"); picture("42-paused")
keys("space"); check(core.block(seeds)?.stop == store.now + 18 * 60, "going on makes the block longer")
keys("esc"); check(core.mode == .acting && core.rows.contains { $0.item?.id == seeds }, "esc goes to the list"); picture("43-list")
wait(18); check(core.focus?.phase == .rest && core.focus?.done == 1, "a round ends in a break"); keys("p"); wait(2); picture("44-break")
keys("space"); check(core.focus?.phase == .round && core.block(seeds)?.start == began && core.block(seeds)?.stop == store.now + 1500, "space skips the break, the same block grows")
wait(60); check(core.focus?.phase == .ready && core.focus?.done == 2, "after a break the next round waits"); picture("45-ready")
keys("space"); wait(25); keys("space"); wait(25); check(core.focus?.phase == .long && core.focus?.length == 15 * 60, "four rounds earn a long break"); picture("46-long-break")
keys("space"); check(core.focus?.done == 0, "then it starts over"); wait(5); keys("k"); picture("47-focus-calendar"); let end = store.now; keys("x")
check(core.focus == nil && (try! store.blocks()[seeds]?.first?.stop) == end && said.hasPrefix("Done at"), "done ends round and block: \(said)"); keys("z k")
time = When.date(at(0, 11) + 1200); for block in [seeds, fix].flatMap({ try! store.blocks()[$0] ?? [] }) { try store.unbook(block.id) }
book(fix, at(0, 11), at(0, 14)); select("Fix header again!")
let had = try store.blocks()[fix]!.count; keys("p"); wait(5); keys("p")
check(core.focus == nil && (try! store.blocks()[fix]!.count) == had && core.block(fix)?.stop == at(0, 14), "p uses the block that is there and leaves its end")
select("Order seeds"); keys("p p"); check(core.focus == nil && core.block(seeds) == nil, "a focus that just began leaves no block")
keys("p"); wait(3); try other.delete(seeds); app.reload(); check(core.focus == nil && core.mode != .focusing, "a deleted task ends its focus"); try other.undo(); app.reload()

let icon = NSMenuItem(title: "Plant", action: nil, keyEquivalent: ""); icon.tag = Int(garden.id); app.setIcon(icon)
check(core.icons[garden.id] == "Plant", "a project takes an icon"); core.open(.group(garden.id)); app.reload(); picture("48-icon")
check(app.statusMenu().items.contains { $0.title == "Save Blocks in" } && app.statusMenu().items.contains { $0.title == "Focus, 25 minutes" }, "the menu has the calendar and the lengths")

// Motion only runs in a visible window. A clear one is enough for that.
func rest(_ seconds: Double) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }
func every<T: NSView>(_ type: T.Type, in view: NSView) -> [T] { (view as? T).map { [$0] } ?? view.subviews.flatMap { every(type, in: $0) } }
app.window.alphaValue = 0
app.window.orderFrontRegardless()
app.reload()
let slides = every(Slides.self, in: app.window.contentView!)[0], table = every(NSTableView.self, in: app.window.contentView!)[0]
core.open(.all); app.reload(); keys("alt-right"); rest(0.4); for _ in 0..<40 where core.selectedItem?.text != "Order seeds" { keys("down") }
keys("left")
check(!Motion.isOn(app.window) || !slides.subviews.isEmpty, "a fold plays in a visible window")
for _ in 0..<6 { keys("alt-right alt-left"); rest(0.03) }
keys("right 1 x m 2 z z alt-left alt-right delete z")
rest(0.6)
check(slides.subviews.isEmpty, "rows that left are gone after interrupted motion")
let shown = table.rows(in: table.visibleRect)
check((shown.lowerBound..<shown.upperBound).allSatisfy {
    guard let layer = table.view(atColumn: 0, row: $0, makeIfNecessary: false)?.layer else { return false }
    return layer.mask == nil && layer.animationKeys()?.isEmpty != false && layer.opacity == 1
}, "every row is at rest and complete")

// The window slides when the calendar opens and closes.
let scroll = table.enclosingScrollView!
func slide(_ seconds: Double) -> [(window: CGFloat, list: CGFloat, days: CGFloat)] {
    let end = Date(timeIntervalSinceNow: seconds)
    var seen: [(CGFloat, CGFloat, CGFloat)] = []
    while Date() < end { rest(0.005); seen.append((app.window.frame.width, scroll.frame.width, app.days.frame.width)) }
    return seen
}
if Motion.isOn(app.window) {
    select("Order seeds"); let left = app.window.frame.minX
    keys("k"); let opening = slide(0.6)
    check(Set(opening.map(\.window)).count > 10 && zip(opening, opening.dropFirst()).allSatisfy { $0.window <= $1.window } && app.window.frame.width == 940, "the window slides open, \(Set(opening.map(\.window)).count) widths")
    keys("k"); let closing = slide(0.6)
    check(Set(closing.map(\.window)).count > 10 && zip(closing, closing.dropFirst()).allSatisfy { $0.window >= $1.window } && app.window.frame.width == 440 && app.days.isHidden, "and closed, \(Set(closing.map(\.window)).count) widths")
    check((opening + closing.dropLast(20)).allSatisfy { $0.list == 440 } && opening.allSatisfy { $0.days == 500 }, "list and days keep their width on the way")
    keys("k"); let half = slide(0.1).last!.window; keys("k"); let turned = slide(0.02).first!.window; _ = slide(0.6)
    check(half > 440 && half < 940 && abs(turned - half) < 120 && app.window.frame.width == 440, "a slide turns around where it is, \(half) to \(turned)")
    keys("k"); _ = slide(0.1); app.arrive(); check(app.window.frame.width == 940 && !app.days.isHidden, "a grip ends the slide"); keys("k"); _ = slide(0.6)
    check(app.window.frame.width == 440 && app.window.frame.minX == left, "the window is back in its place")
    keys("k"); _ = slide(0.6)
    func place() -> Double { Double(app.days.first - When.midnight(store.now)) / 86400 + Double(app.days.shift) }
    swipe(0, 1); for _ in 0..<6 { swipe(-12, 2) }; let released = place(); swipe(0, 4)
    var ways: [Double] = []; let until = Date(timeIntervalSinceNow: 1.2)
    while Date() < until { rest(0.004); ways.append(place()) }
    check(Set(ways).count > 20 && ways.first! - released < 0.4 && zip([released] + ways, ways).allSatisfy { $1 - $0 > -0.001 && $1 - $0 < 0.4 } && app.days.shift == 0, "a flick glides to rest without a jump: \(released) to \(ways.last!) in \(Set(ways).count) steps")
    swipe(0, 1); for _ in 0..<6 { swipe(-12, 2) }; swipe(0, 4); _ = slide(0.05); swipe(0, 1); let held = place(); _ = slide(0.1)
    check(place() == held && app.days.shift != 0, "fingers stop a glide"); swipe(0, 4, after: 300); _ = slide(1); check(app.days.shift == 0, "and letting go ends it on a day")
    let start = CACurrentMediaTime(); swipe(0, 1); for _ in 0..<200 { swipe(-12, 2); app.window.displayIfNeeded() }; let cost = (CACurrentMediaTime() - start) / 200 * 1000
    swipe(0, 4, after: 300); _ = slide(1); check(cost < 8, "a step of a swipe takes \(String(format: "%.1f", cost)) ms")
    app.days.first = at(3, 0); press(heading(0), 1); let back = (0..<30).map { _ in _ = slide(0.02); return place() }
    check(back.last == 0 && Set(back).count > 10 && zip(back, back.dropFirst()).allSatisfy { $0 >= $1 }, "a click on a date glides to today")
    app.days.rewind(store.now); app.turned()
    keys("v"); let fewer = slide(0.6); check(app.window.frame.width == 740 && Set(fewer.map(\.window)).count > 10 && fewer.allSatisfy { $0.list == 440 && $0.days == 300 }, "fewer days slide the window, the list stays")
    keys("v v"); _ = slide(0.6); check(app.window.frame.width == 940, "quick changes end at the right width"); keys("k"); _ = slide(0.6)
}
app.window.orderOut(nil)
app.toggle()
check(app.window.isVisible, "the shortcut shows a hidden window")
app.toggle()
check(!app.window.isVisible, "the shortcut hides a visible window")

// Every task is struck out by its own hand.
func strike(_ seed: UInt64, _ width: CGFloat = 300) -> [NSPoint] { Pen.strike(seed, 108, 22, width) }
check(Set((1...200).map { strike($0).map { "\($0)" }.joined() }).count == 200, "no two tasks are struck out alike")
check(strike(7) == strike(7) && Array(strike(7, 320).prefix(strike(7).count)) == strike(7), "a task keeps its line, a longer text only adds to it")
check((1...200 as ClosedRange<UInt64>).allSatisfy { let line = strike($0); return line.allSatisfy { abs($0.y - 22) < 2 } && zip(line, line.dropFirst()).allSatisfy { $0.x < $1.x } && line.last!.x > 400 }, "one line crosses the whole text without a loop")

// The menu bar icon pulls the window in.
let dock = NSPoint(x: 500, y: 900)
func beats(_ magnet: inout Magnet, _ far: CGFloat, _ count: Int = 120) -> CGFloat { (0..<count).reduce(0) { _, _ in 900 - magnet.drag(NSPoint(x: 500, y: 900 - far), dock: dock, time: 1 / 120).y } }
var magnet = Magnet(held: false)
check(beats(&magnet, 400) == 400 && magnet.bond == 0, "far from the icon the window follows the pointer")
check(abs(beats(&magnet, 150) - 125) < 1 && !magnet.held, "nearer it leans toward the icon")
let early = beats(&magnet, 105, 4), late = beats(&magnet, 105)
check(magnet.held && early > 60 && late < 10 && magnet.bond > 0.99, "then the icon reels it in while the pointer rests: \(Int(early)), \(Int(late))")
check(beats(&magnet, 165) < 12 && magnet.held, "it holds on past the place where it grabbed")
check(beats(&magnet, 175, 1) < 40 && abs(beats(&magnet, 250) - 250) < 0.5 && !magnet.held, "pulled harder the window comes off and catches up with the pointer")
_ = beats(&magnet, 80, 3)
var landed = NSPoint.zero, count = 0
while let point = magnet.settle(landed, dock: dock, time: 1 / 120) { landed = point; count += 1 }
check(hypot(landed.x - 500, landed.y - 900) < 0.5 && count < 72, "let go on the way it still arrives, in \(count) beats")

check(MTLCreateSystemDefaultDevice() == nil || Bridge() != nil, "the shader of the bridge compiles")

// Merging the state of poco, without a network.
let copy = NSTemporaryDirectory() + "logbook-merge-\(getpid()).sqlite3", local = try Store(copy)
try local.join("space")
let web = try local.add("Web", heading: true), draft = try local.add("Draft", to: web)
func confirmAll() { for headings in [true, false] { for line in try! local.unsent(headings: headings) { try! local.confirm(line, as: "r\(line.id)") } } }
func page(_ rows: String) -> String { "[\(rows)]" }
func merged(_ rows: String) -> String {
    do { _ = try local.merge([page(rows)]) } catch { return error.localizedDescription }
    let items = try! local.open()
    return items.map { item in (item.heading ? "# " : "") + item.text + (item.done == nil ? "" : " x") + (items.first { $0.id == item.parent }.map { "@\($0.text)" } ?? "") }.joined(separator: ", ")
}
confirmAll()
let stamp = try local.item(web).created, webRow = "[\"r\(web)\",1,\"Web\",null,1,\(stamp),null,null]"
func draftRow(_ text: String, _ done: String = "null") -> String { "[\"r\(draft)\",0,\"\(text)\",\"r\(web)\",2,\(stamp),\(done),null]" }
check(try local.waiting() == 0, "confirmed rows wait for nothing")
check(merged(webRow + "," + draftRow("Draft")) == "# Web, Draft@Web" && (try! local.waiting()) == 0, "the same state changes nothing")
try local.toggle(draft)
check(merged(webRow + "," + draftRow("Final")) == "# Web, Final x@Web", "both sides keep their change: text from poco, tick from here")
let edit = try local.edited()
check(edit.count == 1 && edit[0].now.values.filter { edit[0].before.values[$0.key] != $0.value }.keys.sorted() == ["erledigt"], "only the tick is sent")
check(merged(webRow + "," + draftRow("Final") + ",[\"new\",0,\"From\\npoco\",\"r\(web)\",null,\(stamp),null,null]") == "# Web, Final x@Web, From poco@Web", "a new row without a position goes last")
check(try local.waiting() == 2, "its position is sent back")
let offline = try local.add("Offline", to: web)
confirmAll()
check(merged("[\"r\(offline)\",0,\"Offline\",\"r\(web)\",9,\(stamp),null,null],[\"new\",0,\"From poco\",null,3,\(stamp),null,null]") == "From poco, Offline", "a project deleted in poco leaves its tasks in the inbox")
check(merged("") == "poco returned an empty list. Nothing was deleted here." && (try! local.open()).count == 2, "an empty answer deletes nothing")
try local.delete(offline)
check(try local.removed().map(\.remote) == ["r\(offline)"], "a deletion waits to be sent")
try local.join("other")
check(try local.unsent(headings: false).count == 1 && local.removed().isEmpty, "another space gets the whole list")

// Details of one device, merged into a second one.
func checkDetails() throws {
    let far = try Store(home + "/far/list.sqlite3"), near = try Store(home + "/near/list.sqlite3")
    for store in [far, near] { try store.join("space") }
    let trip = try far.add("Trip", heading: true), pack = try far.add("Pack", to: trip), socks = try far.add("Socks", under: pack, waits: true)
    try far.describe(pack, "Not too much"); try far.describe(socks, "The warm ones"); try far.draw(trip, "Bag"); try far.book(pack, 90_000, 93_600)
    let list = URL(fileURLWithPath: home + "/list.md")
    try "- socks".write(to: list, atomically: true, encoding: .utf8)
    let file = try far.attach([list], to: pack)[0], helper = try far.listen(pack)
    try far.report(helper, .question, "How many?", as: "claude")
    var rows: [String: Detail] = [:]
    /// Plays poco: takes what a store has to send, and hands everything to the other.
    func pass(_ from: Store, _ to: Store) throws -> Bool {
        for headings in [true, false] { for line in try from.unsent(headings: headings) { try from.confirm(line, as: "i\(line.id)") } }
        for file in try from.unuploaded() { try from.uploaded(file.id, as: "poco:file:\(UUID().uuidString)/\(file.name)") }
        for _ in 0..<2 { for detail in try from.pending().new { let remote = try from.external(detail); try from.confirm(detail, as: remote); rows[remote] = detail } }
        for (now, _) in try from.pending().edited { try from.confirm(now, as: now.remote!); rows[now.remote!] = now }
        for old in try from.pending().removed { try from.forget(old); rows[old.remote!] = nil }
        return try to.merge([page("[\"i\(trip)\",1,\"Trip\",null,1,1,null,null],[\"i\(pack)\",0,\"Pack\",\"i\(trip)\",2,1,null,null]")], details: [details()])
    }
    func details() -> String {
        let list = rows.map { [$0.key, $0.value.kind.rawValue, $0.value.owner!, $0.value.text, Detail.json($0.value.data), $0.value.ref] }
        return String(decoding: try! JSONSerialization.data(withJSONObject: list), as: UTF8.self)
    }
    let lost = far.folder.appendingPathComponent("\(pack)/lost.txt"), kept = try far.files()[pack]![0].url
    try "x".write(to: lost, atomically: true, encoding: .utf8)
    var swept: [String] = []
    try far.sweep { swept.append($0.lastPathComponent) }
    check(swept.isEmpty, "a file that just came is not swept")
    let today = far.clock
    far.clock = { Date(timeIntervalSinceNow: 40 * 86_400) }
    try far.sweep { swept.append($0.lastPathComponent) }
    far.clock = today
    check(swept == ["lost.txt"] && FileManager.default.fileExists(atPath: kept.path), "later only what belongs to no task is: \(swept)")
    check(try far.waiting() == 10, "details wait to be sent, also those of a subtask")
    check(try pass(far, near) && far.waiting() == 0 && near.waiting() == 0, "a second device takes them and has nothing to send back")
    let bag = try near.open().first { $0.text == "Pack" }!.id, warm = try near.steps(bag)[0]
    check(try warm.text == "Socks" && near.waits() == [warm.id] && near.notes() == [bag: "Not too much", warm.id: "The warm ones"], "subtasks and descriptions arrive")
    check(try near.icons().values.sorted() == ["Bag"] && near.blocks()[bag]?.map(\.start) == [90_000], "icons and times arrive")
    check(try near.files()[bag]?.map(\.name) == ["list.md"] && near.missing().count == 1 && near.agents()[bag]?.state == .question && near.reports(bag).map(\.text) == ["How many?"], "files and reports arrive")
    // The first answer brings the times of the entries.
    _ = try pass(near, far)
    check(try !pass(near, far) && !pass(far, near), "nothing new changes nothing")

    try near.toggle(warm.id); try near.answer(bag, "Three pairs"); try far.edit(socks, "Wool socks")
    _ = try pass(near, far)
    check(try far.item(socks).done != nil && far.item(socks).text == "Wool socks" && far.answer(for: helper) == "Three pairs", "a tick from there and a new text from here both stay, and the answer reaches the agent")
    _ = try pass(far, near)
    check(try near.steps(bag)[0].text == "Wool socks" && near.steps(bag)[0].done != nil && near.waiting() == 0 && far.waiting() == 0, "both devices agree")
    try far.detach(file); try far.describe(pack, ""); _ = try pass(far, near)
    check(try near.files().isEmpty && near.notes()[bag] == nil, "what is removed there goes here")
    try far.undo(); _ = try pass(far, near)
    check(try near.notes()[bag] == "Not too much", "undo of a sent deletion brings it back everywhere")
    try near.describe(bag, ""); _ = try pass(near, far); try far.describe(pack, "From far"); try near.describe(bag, "From near")
    for detail in try far.pending().new { rows[try far.external(detail)] = detail; try far.confirm(detail, as: far.external(detail)) }
    _ = try near.merge([page("[\"i\(trip)\",1,\"Trip\",null,1,1,null,null],[\"i\(pack)\",0,\"Pack\",\"i\(trip)\",2,1,null,null]")], details: [details()])
    check(try near.notes()[bag] == "From far\n\nFrom near", "two descriptions written at the same time are both kept")
    rows["evil"] = Detail(kind: .file, id: 0, remote: nil, owner: "i\(pack)", text: "../../../evil.txt", data: [:], ref: "")
    rows["odd"] = Detail(kind: .block, id: 0, remote: nil, owner: "i\(pack)", text: "", data: ["start": 5 as NSNumber, "stop": 1 as NSNumber], ref: "")
    _ = try pass(near, near)
    check(try near.files()[bag]?.allSatisfy { $0.url.deletingLastPathComponent().lastPathComponent == "\(bag)" } == true && near.blocks()[bag]?.count == 1, "a file name cannot leave its folder, a time without sense is left out")
}
try checkDetails()

check(app.statusMenu().items.contains { $0.title == "Connect to poco…" && $0.isEnabled && $0.target === app }, "the menu offers to connect")
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
check(vaultRead, "a saved connection is picked up at the start")

// The whole way against a poco on this Mac: LOGBOOK_POCO=http://localhost:3000 ./build.sh test
if ["localhost", "127.0.0.1"].contains(Poco.base.host) { try live() }

for key in ["blocksIn", "hiddenCalendars"] { UserDefaults.standard.removeObject(forKey: key) }
for path in [copy, live1, live2] { for end in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + end) } }
for path in [live1, live2] { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
try? FileManager.default.removeItem(atPath: home)
print(failures == 0 ? "all passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
