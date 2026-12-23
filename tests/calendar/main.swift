import Cocoa

// The calendar beside the list, by keys and by pointer.
setvbuf(stdout, nil, _IOLBF, 0)
UserDefaults.standard.removeObject(forKey: "blocksIn"); _ = app; UserDefaults.standard.set("work", forKey: "blocksIn")
app.show(days: 3)
let call = try store.add("Write offer")
let ended = try store.book(call, at(0, 10), at(0, 11))
app.reload(); core.openCalendar(true); app.reload(); app.compare()

// A block that is over is still the same block.
func drawn(_ title: String) -> [Range<Int64>] { app.days.content.mine.filter { $0.title == title }.map { $0.block.start..<$0.block.stop } }
drag(edge(0, 11), window(0, 11.25)); app.compare()
check(drawn("Write offer") == [at(0, 10)..<at(0, 11.25)], "a longer block that is over stays one block: \(drawn("Write offer").count)")
check(calendars.all.filter { $0.title == "Write offer" }.count == 1, "and one event in the calendar outside")
drag(window(0, 10.6), window(0, 7.6)); app.compare()
check(drawn("Write offer") == [at(0, 7)..<at(0, 8.25)], "moving it moves it: \(drawn("Write offer").count)")
let next = try store.book(call, at(0, 14), at(0, 15)); app.reload(); app.compare()
drag(edge(0, 8.25), window(0, 8.75)); app.compare()
check(drawn("Write offer") == [at(0, 7)..<at(0, 8.75), at(0, 14)..<at(0, 15)], "with a second block still to come, the one under the pointer changes")
drag(window(0, 14.5), window(1, 14.5)); keys("shift-down"); app.compare()
check(drawn("Write offer") == [at(0, 7)..<at(0, 8.75), at(1, 14)..<at(1, 15.25)] && calendars.all.count == 5, "after a drag the keys act on that block")
drag(window(0, 8), NSPoint(x: 200, y: 300)); app.compare()
check(drawn("Write offer") == [at(1, 14)..<at(1, 15.25)], "a block that is over can be taken away too")
keys("z"); app.compare(); check(drawn("Write offer").count == 2, "undo brings it back"); picture("c1-blocks")
_ = (ended, next)

// Keys reach every entry.
func event(_ title: String) -> Event? { calendars.all.first { $0.title == title } }
core.show(call); app.reload(); app.days.rewind(store.now); app.turned()
keys("esc esc t")
check(core.mode == .visiting && core.spot?.block?.start == at(1, 14), "t goes to the time of the selected task")
keys("t"); check(core.spot?.event?.title == nil && core.moment == store.now, "again it goes to now, where nothing is left today: \(core.selectedTitle)")
keys("down"); check(core.selectedTitle == "Lunch with Mara", "down goes to the next entry: \(core.selectedTitle)"); picture("c2-selected")
keys("down down"); check(core.selectedTitle == "Dentist", "over blocks and appointments: \(core.selectedTitle)")
keys("left"); check(core.selectedTitle == "Lunch with Mara", "left goes to the day before"); keys("left"); check(core.selectedTitle == "Write offer", "and further")
keys("right right right right"); check(core.spot == nil && (app.days.first..<app.days.midnight(3)).contains(core.moment), "a day without entries comes into sight")
keys("up"); check(core.selectedTitle == "Dentist", "up goes back to the last entry: \(core.selectedTitle)")

// Appointments.
keys("alt-down shift-down"); check(event("Dentist").map { [$0.start, $0.stop] } == [at(2, 9.25), at(2, 11)], "option-down moves an appointment, shift-down makes it longer")
keys("alt-right alt-left alt-left"); check(event("Dentist")?.start == at(1, 9.25), "option-left moves it to the day before")
keys("z z z z z"); check(event("Dentist").map { [$0.start, $0.stop] } == [at(2, 9), at(2, 10.5)], "undo takes each step back")
keys("t"); core.pick(.event(event("Dentist")!)); app.reload()
keys("e"); check(core.text == "Dentist" && core.mode == .titling, "e renames"); type(", 2nd floor"); picture("c3-rename"); keys("enter")
check(event("Dentist, 2nd floor") != nil && core.selectedTitle == "Dentist, 2nd floor" && core.mode == .visiting, "enter keeps the name")
keys("b"); check(core.text == "fri 9 to 10:30", "b shows the time: \(core.text)"); for _ in 0..<20 { send("\u{7F}", 51) }; type("fri 15 to 16"); picture("c4-time"); keys("enter")
check(event("Dentist, 2nd floor")?.start == at(2, 15), "and takes a new one")
let number = calendars.all.count
keys("d"); check(calendars.all.count == number + 1 && core.spot?.time == at(2, 16)..<at(2, 17), "d puts a copy right after it")
keys("delete"); check(calendars.all.count == number && core.spot == nil && core.freed == [at(2, 16)..<at(2, 17)], "delete deletes it"); picture("c5-deleted")
keys("z"); check(calendars.all.count == number + 1, "undo puts it back"); keys("z"); check(calendars.all.count == number, "the copy goes with the next undo")
keys("z z"); check(event("Dentist")?.start == at(2, 9), "steps from before a deletion still work")
keys("Z Z Z Z"); check(event("Dentist, 2nd floor") != nil && calendars.all.count == number, "redo goes the whole way again: \(calendars.all.map(\.title))"); keys("z z z z")
let tasks = try store.open().count
core.pick(.event(event("Dentist")!)); app.reload(); keys("m")
check(try store.open().count == tasks + 1 && event("Dentist") != nil, "m makes a task and leaves the appointment"); keys("z")

// Other people's.
calendars.all.append(Event(id: "g", tag: nil, title: "Board", start: at(1, 9), stop: at(1, 10), guests: true))
calendars.all.append(Event(id: "f", tag: nil, title: "Holiday plan", start: at(1, 10), stop: at(1, 11), fixed: true)); app.reload()
core.pick(.event(event("Board")!)); app.reload(); keys("alt-down"); check(event("Board")?.start == at(1, 9) && core.error != nil, "a meeting with others is not moved")
keys("delete"); check(event("Board") != nil && said.hasPrefix("Others are invited"), "delete asks first"); check(hint().hasPrefix("delete, key delete"), "with the key for it in front"); picture("c6-others")
keys("up"); core.pick(.event(event("Board")!)); app.reload(); keys("delete"); check(event("Board") != nil, "another key in between takes the question back")
keys("delete"); check(event("Board") == nil && core.news == .said("Deleted", undo: false), "a second delete does it, without an undo")
core.pick(.event(event("Holiday plan")!)); app.reload(); keys("delete delete e"); check(event("Holiday plan") != nil, "a calendar without changes keeps its entries"); keys("esc")
calendars.all.removeAll { $0.id == "f" }; app.reload()

// A series: only the one that is meant.
calendars.all += (0...2).map { Event(id: "s", tag: nil, title: "Standup", start: at($0, 8), stop: at($0, 8.5)) }; app.reload()
core.pick(.event(calendars.all.first { $0.id == "s" && $0.start == at(1, 8) }!)); app.reload(); keys("delete")
check(calendars.all.filter { $0.id == "s" }.map(\.start) == [at(0, 8), at(2, 8)], "delete takes one of a series"); calendars.all.removeAll { $0.id == "s" }; app.reload()

// Blocks and new entries.
core.show(call); app.reload(); keys("t delete"); app.compare()
check(drawn("Write offer") == [at(0, 7)..<at(0, 8.75)] && (try! store.item(call)).archived == nil, "delete on a block takes the time and keeps the task")
keys("z"); app.compare()
keys("esc t t n"); check(core.mode == .titling && core.proposal! == (at(0, 11.5), at(0, 12.5)), "n takes the next free quarter"); type("Call bank"); picture("c7-new"); keys("enter"); app.compare()
check(drawn("Call bank") == [at(0, 11.5)..<at(0, 12.5)] && event("Call bank") != nil && core.mode == .visiting, "enter makes a task with that time")
keys("alt-down shift-up"); check(drawn("Call bank") == [at(0, 11.75)..<at(0, 12.5)], "the keys go on with it")
keys("z z z"); app.compare(); check(drawn("Call bank").isEmpty && event("Call bank") == nil && !list().contains("Call bank"), "one undo takes task and time away")
keys("n esc"); check(core.mode == .visiting && core.proposal == nil, "esc makes nothing")
keys("n enter"); check(core.mode == .visiting && !list().contains(", ,"), "nor does an empty name")

// By pointer.
drag(window(0, 16), window(0, 17.5), drop: false); check(app.sowing == at(0, 16)..<at(0, 17.5), "a drag over free time marks it"); picture("c8-sow")
keys("esc"); check(app.sowing == nil && core.mode != .titling, "esc lets it go")
drag(window(0, 17.5), window(0, 16)); check(core.mode == .titling, "upwards too"); type("Pack"); keys("enter"); app.compare(); check(drawn("Pack") == [at(0, 16)..<at(0, 17.5)], "and asks for a name")
press(window(2, 13.1), 1); press(window(2, 13.1), 2); check(core.mode == .titling && core.proposal! == (at(2, 13), at(2, 14)), "a double click on free time makes an hour"); keys("esc")
drag(window(2, 9.5), window(2, 12)); check(event("Dentist")?.start == at(2, 11.5), "an appointment is dragged to another time: \(core.selectedTitle)")
drag(edge(2, 13), window(2, 14)); check(event("Dentist")?.stop == at(2, 14) && event("Dentist")?.start == at(2, 11.5), "and pulled longer at its end"); picture("c9-dragged")
keys("z z"); check(event("Dentist")?.start == at(2, 9) && event("Dentist")?.stop == at(2, 10.5), "undo for both")
drag(window(2, 9.5), window(2, 12), drop: false); keys("esc"); check(event("Dentist")?.start == at(2, 9) && app.days.content.pull == nil, "esc leaves it")
press(window(2, 9.5), 1); check(core.selectedTitle == "Dentist" && core.mode == .visiting, "a click selects an appointment")
func right(_ point: NSPoint) -> NSMenu? { app.days.menu(for: NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
let menu = right(window(2, 9.5))!
check(menu.items.map(\.title) == ["Rename", "Change time", "Make a task", "Duplicate", "Open in Calendar", "", "Delete"], "a right click offers what the keys do: \(menu.items.map(\.title))")
app.chooseKey(menu.items.last!); check(event("Dentist") == nil, "delete from the menu"); keys("z"); check(event("Dentist") != nil, "undo")
let free = right(window(2, 13.1))!; check(free.items[0].title == "New at 13", "on free time it offers a new entry"); app.newHere(free.items[0]); check(core.mode == .titling, "which asks for a name"); keys("esc")
press(window(0, 16.5), 1); check(core.spot?.block != nil && core.selectedItem?.text == "Pack", "a click on a block selects its task too")
keys("x"); check(try store.open().contains { $0.text == "Pack" && $0.done != nil }, "x ticks it from the calendar"); keys("z"); app.compare(); press(window(0, 16.5), 1); keys("o"); check(calendars.opened.last == event("Pack")?.id, "o opens it in the calendar app")
keys("?"); picture("c10-keys"); keys("esc"); check(core.mode == .visiting, "the page of keys closes back to the calendar")

// Hints: all of them, in a row that scrolls and learns.
let strip = every(app.window.contentView!, Strip.self)[0]
func names() -> [String] { every(strip, Hint.self).compactMap { $0.accessibilityLabel() } }
keys("esc"); UserDefaults.standard.removeObject(forKey: "keys"); core.show(call); app.reload()
let fresh = names(); check(fresh.count > 15 && fresh.first == "change time, key B" && strip.wide > strip.frame.width, "the bar holds \(fresh.count) hints, more than fit"); picture("c11-hints")
check(every(app.window.contentView!, Hint.self).last { $0.accessibilityLabel() == "All keys" }.map { $0.frame.maxX <= app.window.frame.width } == true, "the way to all keys stays in sight")
func wheel(_ y: Int32, _ x: Int32 = 0) { strip.scrollWheel(with: NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)!)!) }
wheel(0, -120); check(strip.offset == 120, "a swipe scrolls it"); picture("c12-scrolled"); wheel(-90); check(strip.offset == 210, "a wheel too")
app.reload(); check(strip.offset == 210, "a new drawing keeps the place"); wheel(-9000); check(strip.offset == strip.wide - strip.frame.width, "it ends with the last hint"); wheel(9000); check(strip.offset == 0, "and with the first")
keys("d esc d esc e esc"); check(Array(names().prefix(3)) == ["describe, key D", "edit, key E", "change time, key B"], "what is used most comes first: \(names().prefix(3))"); picture("c13-learned")
for _ in 0..<4 { keys("e esc") }; check(names().first == "edit, key E", "and it changes with the habits")
let edit = every(strip, Hint.self)[0]; app.hint(edit); check(core.mode == .editing(call), "a click does the same"); keys("esc")
check(try! App(store, Vault(load: { nil }, save: { _ in }), calendars).core.store === store && (UserDefaults.standard.dictionary(forKey: "keys") as? [String: Double])?["list E"] ?? 0 > 4, "the use is saved")
let learned = names(); keys("t"); check(names().contains("longer, key shift ↓") && names().first == "remove time, key delete", "the calendar learns on its own: \(names().prefix(3))")
keys("delete"); check(names().first == "undo, key Z", "after a deletion undo leads"); keys("z esc"); check(names().first == learned.first && names() != learned, "the list keeps its own order, and has learned the way to the calendar")

// The first block asks where it is saved, wherever it was made.
UserDefaults.standard.removeObject(forKey: "blocksIn"); app.show(days: 1)
keys("t n"); type("First"); keys("enter"); check(core.mode == .choosing, "a new entry asks for a calendar too")
keys("right enter"); app.compare(); check(core.mode == .visiting && core.selectedTitle == "First" && event("First") != nil, "and the keys return to it"); picture("c14-one-day")

finish()
