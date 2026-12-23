import SwiftUI
import UIKit

private enum Grid { static let left: CGFloat = 51, hour: CGFloat = 52, top: CGFloat = 12, high = hour * 24 + top * 2 }

/// The box of an entry, with the edge of a pen.
struct PenBox: Shape {
    func path(in box: CGRect) -> Path {
        let w = box.width, h = box.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x, y: box.minY + y) }
        var path = Path()
        path.move(to: at(1, 1.6))
        path.addCurve(to: at(w - 1, 0.8), control1: at(w * 0.3, 0.4), control2: at(w * 0.7, 2))
        path.addCurve(to: at(w - 0.8, h - 1), control1: at(w - 0.2, h * 0.35), control2: at(w - 1.6, h * 0.7))
        path.addCurve(to: at(1, h - 0.6), control1: at(w * 0.7, h - 0.2), control2: at(w * 0.3, h - 1.8))
        path.addCurve(to: at(1, 1.6), control1: at(0.4, h * 0.65), control2: at(1.8, h * 0.35))
        path.closeSubpath()
        return path
    }
}
/// A short stroke across the middle of its frame.
struct PenStroke: Shape {
    func path(in box: CGRect) -> Path {
        let w = box.width, y = box.midY
        var path = Path()
        path.move(to: CGPoint(x: box.minX, y: y + 0.5))
        path.addCurve(to: CGPoint(x: box.maxX, y: y - 0.4), control1: CGPoint(x: box.minX + w * 0.3, y: y - 0.9), control2: CGPoint(x: box.minX + w * 0.7, y: y + 0.9))
        return path
    }
}

/// The task that a finger carries, on its way through the system. It ends the carrying when it is gone.
final class Carrier: NSItemProvider {
    private var ended: () -> Void = {}
    convenience init(_ item: Item, _ ended: @escaping () -> Void) {
        self.init(object: item.text as NSString)
        suggestedName = "logbook \(item.id)"
        self.ended = ended
    }
    static func id(_ providers: [NSItemProvider]) -> Int64? { providers.first?.suggestedName.flatMap { $0.hasPrefix("logbook ") ? Int64($0.dropFirst(8)) : nil } }
    deinit { DispatchQueue.main.async(execute: ended) }
}
/// Where a carried task passes or lands.
struct Landing: DropDelegate {
    let planner: Planner
    var moved: (CGPoint) -> Void = { _ in }, left: () -> Void = {}, landed: () -> Bool = { false }
    func validateDrop(info: DropInfo) -> Bool { Carrier.id(info.itemProviders(for: [.text])) != nil }
    func dropEntered(info: DropInfo) {
        if planner.carried == nil, let id = Carrier.id(info.itemProviders(for: [.text])) { planner.carry(id) }
        planner.reach()
        moved(info.location)
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { moved(info.location); return DropProposal(operation: .move) }
    func dropExited(info _: DropInfo) { left() }
    func performDrop(info _: DropInfo) -> Bool { landed() }
}

/// The month and its week. A touch on a date shows that day, a swipe turns the weeks.
struct WeekView: View {
    @Environment(Journal.self) private var journal
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var side = Edge.trailing
    /// The date that a carried task rests on.
    @State private var rest: Int?
    private var planner: Planner { journal.planner }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Button { withAnimation(still ? nil : .smooth) { planner.goToday() } } label: { Text(When.date(planner.midnight(planner.day ?? 0)).formatted(.dateTime.month(.wide).locale(Journal.english))).hand(24) }
                        .buttonStyle(.plain).accessibilityHint("Goes to today").accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Corner()
                }
                .frame(minHeight: 44).padding(.leading, 24).padding(.trailing, 8)
                let first = planner.week
                GeometryReader { box in
                    HStack(spacing: 0) { ForEach(first..<first + 7, id: \.self) { day in date(day) } }
                        .id(first)
                        .transition(still ? .opacity : .push(from: side))
                        .onDrop(of: [.text], delegate: Landing(planner: planner) { rest = first + min(6, max(0, Int($0.x / box.size.width * 7))) } left: { rest = nil } landed: { planner.drop(false); return false })
                }
                .frame(height: 54).padding(.horizontal, 18).clipped()
                .gesture(DragGesture(minimumDistance: 16).onEnded { pull in
                    let way = pull.predictedEndTranslation.width
                    if abs(way) > 80 { turn(way < 0 ? 7 : -7) }
                })
            }
        }
        .task(id: rest) {
            guard let rest else { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { withAnimation(still ? nil : .smooth) { planner.day = rest } }
        }
        .sensoryFeedback(.selection, trigger: planner.day)
    }
    private func turn(_ by: Int) {
        side = by > 0 ? .trailing : .leading
        withAnimation(still ? nil : .smooth(duration: 0.3)) { planner.day = min(Planner.reach, max(-Planner.reach, (planner.day ?? 0) + by)) }
    }
    private func date(_ day: Int) -> some View {
        let date = When.date(planner.midnight(day)), here = planner.day ?? 0, on = (here..<here + (planner.isOpen ? planner.count : 1)).contains(day), today = day == planner.today
        return Button { withAnimation(still ? nil : .smooth) { planner.day = day; if !planner.isOpen { planner.showDays() } } } label: {
            VStack(spacing: 2) {
                Text(date.formatted(.dateTime.weekday(.narrow).locale(Journal.english))).hand(12).foregroundStyle(Tone.soft)
                Text(date.formatted(.dateTime.day().locale(Journal.english))).hand(16, bold: on || today).foregroundStyle(on ? Tone.paper : Tone.ink)
                    .frame(width: 34, height: 30).background { if on { PenBox().fill(Tone.ink) } }
                    .overlay(alignment: .bottom) { if today, !on { PenStroke().stroke(Tone.ink, lineWidth: 2).frame(width: 16, height: 2) } }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Journal.english)))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The hours of one to three days, with appointments in grey and tasks in black.
struct DaysView: View {
    @Environment(Journal.self) private var journal
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var down = ScrollPosition(y: Grid.hour * 7.5)
    @State private var seen: ClosedRange<CGFloat> = 0...1
    /// The time under the finger that holds something.
    @State private var finger: Int64?
    private var planner: Planner { journal.planner }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            GeometryReader { box in
                let work = planner.count == 1 ? planner.work(on: planner.midnight(planner.day ?? 0)) : [], lane: CGFloat = planner.count == 1 && journal.agents.values.contains { $0.reported != nil } ? 34 : 0
                let column = max(40, (box.size.width - Grid.left - 12 - lane) / CGFloat(planner.count))
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        hours
                        days(column, lane).padding(.trailing, lane == 0 ? 12 : 0)
                        if lane > 0 { Lane(work: work, day: planner.midnight(planner.day ?? 0)).frame(width: lane + 12, height: Grid.high) }
                    }
                    .frame(height: Grid.high)
                }
                .scrollIndicators(.hidden)
                .scrollPosition($down)
                .onScrollGeometryChange(for: ClosedRange<CGFloat>.self) { $0.contentOffset.y...$0.contentOffset.y + max(1, $0.containerSize.height) } action: { seen = $1; if $0.upperBound - $0.lowerBound != $1.upperBound - $1.lowerBound { uncover() } }
            }
        }
        .task(id: planner.hold != nil) { while planner.hold != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(130)); creep() } }
        .onChange(of: planner.mode) { uncover() }
        .onChange(of: planner.proposal) { uncover() }
        .sensoryFeedback(.impact, trigger: planner.hold != nil) { $1 }
        .sensoryFeedback(.selection, trigger: planner.hold?.time) { $0 != nil && $1 != nil }
        .sensoryFeedback(.selection, trigger: planner.mode)
    }

    /// Scrolls to what is picked or written, unless a finger holds it or it is in sight.
    private func uncover() {
        guard planner.hold == nil, let time = planner.proposal ?? planner.picked?.time else { return }
        let from = Self.y(time.lowerBound), to = min(Self.y(time.upperBound), from + 3 * Grid.hour)
        if from < seen.lowerBound || to > seen.upperBound { withAnimation(still ? nil : .smooth) { down.scrollTo(y: max(0, from - Grid.hour / 2)) } }
    }
    /// The hours run on under a finger that waits at their edge.
    private func creep() {
        guard planner.hold != nil, let old = finger else { return }
        let y = Self.y(old), way: Int64 = y < seen.lowerBound + 34 ? -1 : y > seen.upperBound - 34 ? 1 : 0, time = old + way * When.quarter
        guard way != 0, When.midnight(time) == When.midnight(old), seen.lowerBound > 0 || way > 0, seen.upperBound < Grid.high || way < 0 else { return }
        finger = time
        withAnimation(.linear(duration: 0.13)) { down.scrollTo(y: min(Grid.high - (seen.upperBound - seen.lowerBound), max(0, seen.lowerBound + CGFloat(way) * Grid.hour / 4))) }
        hold(over: time)
    }
    private func hold(over time: Int64) {
        finger = time
        if planner.carried != nil { planner.carry(over: time) } else { planner.pull(to: time) }
    }
    /// The place of a time of day.
    static func y(_ time: Int64) -> CGFloat { y(time, When.midnight(time)) }
    static func y(_ time: Int64, _ day: Int64) -> CGFloat { Grid.top + CGFloat(time - day) / 3600 * Grid.hour }

    private var hours: some View {
        let now = Self.y(planner.now), held = planner.hold.map { Self.y($0.time.lowerBound) }, shows = ((planner.day ?? 0)..<(planner.day ?? 0) + planner.count).contains(planner.today)
        return ZStack(alignment: .topTrailing) {
            ForEach(Array(stride(from: 0, through: 24, by: 1)), id: \.self) { hour in
                let y = Grid.top + CGFloat(hour) * Grid.hour
                if (!shows || abs(y - now) > 16) && held.map({ abs(y - $0) > 16 }) ?? true { Text("\(hour)").hand(14).foregroundStyle(Tone.soft).frame(height: 20).offset(y: y - 10) }
            }
            if let held, let time = planner.hold?.time { Text(When.full(time.lowerBound)).hand(14, bold: true).frame(height: 20).offset(y: held - 10) }
            if shows, held.map({ abs(now - $0) > 16 }) ?? true { Text(When.full(planner.now)).hand(14, bold: true).frame(height: 20).offset(y: now - 10) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(width: Grid.left - 5, height: Grid.high, alignment: .topTrailing).padding(.trailing, 5)
        .accessibilityHidden(true)
    }
    private func days(_ column: CGFloat, _ lane: CGFloat) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(-Planner.reach...Planner.reach, id: \.self) { day in DayColumn(day: planner.midnight(day)).frame(width: column - 10, height: Grid.high).padding(.horizontal, 5) }
            }
            .scrollTargetLayout()
            .contentShape(.rect)
            .onTapGesture { point in if let (time, part) = time(point, column) { planner.touch(time, part) } }
            .gesture(Press { point in if let (time, part) = time(point, column) { finger = time; planner.press(time, part) } }
                moved: { point in if let (time, _) = time(point, column) { hold(over: time) } }
                ended: { planner.letGo($0) })
            .onDrop(of: [.text], delegate: Landing(planner: planner) { point in if let (time, _) = time(point, column) { hold(over: time) } } left: { planner.carryAway() } landed: { planner.drop(); return true })
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: Binding { planner.day } set: { if let day = $0 { planner.day = day } }, anchor: .leading)
        // The width of a day is part of where a day is.
        .id("\(planner.count) \(lane) \(planner.midnight(0))")
    }
    /// The time under a finger, and how far across its day.
    private func time(_ point: CGPoint, _ column: CGFloat) -> (Int64, Double)? {
        let at = point.x / column, day = Int(at.rounded(.down))
        guard (0...2 * Planner.reach).contains(day) else { return nil }
        let hours = min(23.99, max(0, (point.y - Grid.top) / Grid.hour))
        return (planner.midnight(day - Planner.reach) + Int64(hours * 3600), min(0.999, max(0, ((at - CGFloat(day)) * column - 5) / (column - 10))))
    }
}

private struct DayColumn: View {
    let day: Int64
    @Environment(\.dynamicTypeSize) private var type
    @Environment(Journal.self) private var journal
    private var planner: Planner { journal.planner }

    var body: some View {
        let slips = planner.slips(on: day), next = When.midnight(day, plus: 1), now = planner.now
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                Color.clear
                if (day..<next).contains(now) { PenStroke().stroke(Tone.ink, lineWidth: 1.5).frame(height: 2).offset(y: DaysView.y(now, day) - 1) }
                ForEach(slips, id: \.slip.id) { entry in
                    let wide = (box.size.width + 4) / CGFloat(entry.of)
                    slip(entry.slip, entry.slip.time.clamped(to: day..<next), wide - 4).offset(x: CGFloat(entry.lane) * wide)
                }
                if let time = planner.proposal, time.overlaps(day..<next) { outline(time.clamped(to: day..<next), box.size.width) }
                if let hold = planner.hold, let held = hold.slip, hold.time.overlaps(day..<next) {
                    slip(Planner.Slip(spot: held.spot, title: held.title), hold.time.clamped(to: day..<next), box.size.width, held: true)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(When.date(day).formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Journal.english)))
    }
    private func high(_ time: Range<Int64>) -> CGFloat { max(8, CGFloat(time.upperBound - time.lowerBound) / 3600 * Grid.hour - 3) }
    private func outline(_ time: Range<Int64>, _ wide: CGFloat) -> some View {
        PenBox().fill(Tone.paper.opacity(0.85)).overlay { PenBox().stroke(Tone.ink, lineWidth: 2) }
            .overlay(alignment: .topLeading) { Text(planner.label(time)).hand(13).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 8).padding(.top, 4).dynamicTypeSize(...DynamicTypeSize.xLarge) }
            .frame(width: wide, height: high(time)).offset(y: DaysView.y(time.lowerBound, day)).allowsHitTesting(false).accessibilityHidden(true)
    }
    /// A word that is wider than the box would break in the middle.
    private func breaks(_ title: String, _ wide: CGFloat) -> Bool {
        let font = Pen.font(14, bold: false, min(type, .xLarge))
        return title.split(separator: " ").contains { (String($0) as NSString).size(withAttributes: [.font: font]).width > wide }
    }
    private func slip(_ slip: Planner.Slip, _ time: Range<Int64>, _ wide: CGFloat, held: Bool = false) -> some View {
        let mine = slip.spot.block, high = high(time), from = DaysView.y(time.lowerBound, day), now = DaysView.y(planner.now, day)
        let picked = held || planner.picked == slip.spot, free = slip.spot.event?.free != false
        let done = mine.map { !journal.isOpen($0.item) || journal.item($0.item)?.done != nil } ?? false
        return PenBox().fill(mine != nil ? Tone.ink : Tone.taken)
            .overlay(alignment: high < 24 ? .leading : .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(slip.title.isEmpty ? "No title" : slip.title).hand(high < 20 ? 11 : 14).strikethrough(done).lineLimit(breaks(slip.title, wide - 16) ? 1 : nil)
                }
                .foregroundStyle(mine != nil ? Tone.paper : Tone.soft)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .padding(.horizontal, 8).padding(.vertical, high < 24 ? 0 : 4)
                .frame(maxWidth: .infinity, maxHeight: high, alignment: high < 24 ? .leading : .topLeading)
            }
            .overlay(alignment: .topTrailing) { if held, let time = planner.hold?.time { Text("\(When.clock(time.lowerBound)) to \(When.clock(time.upperBound))").hand(14).foregroundStyle(mine != nil ? Tone.paper : Tone.soft).padding(.horizontal, 8).padding(.vertical, 4).dynamicTypeSize(...DynamicTypeSize.xLarge) } }
            .overlay(alignment: .topLeading) {
                // The line of the present goes on through the black.
                if mine != nil, planner.now >= time.lowerBound, planner.now < time.upperBound, !held { PenStroke().stroke(Tone.paper, lineWidth: 1.5).frame(height: 2).offset(y: now - from - 1) }
            }
            .clipped()
            .overlay {
                if picked {
                    PenBox().stroke(Tone.ink, lineWidth: 2).padding(-3.5)
                    // The ends that a finger can pull.
                    if free, high > 30 {
                        VStack { PenStroke().stroke(Tone.ink, lineWidth: 2.4).frame(width: 24, height: 3); Spacer(); PenStroke().stroke(Tone.ink, lineWidth: 2.4).frame(width: 24, height: 3) }.padding(.vertical, -9)
                    }
                }
            }
            .frame(width: max(8, wide), height: high)
            .offset(y: from)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(slip.title.isEmpty ? "No title" : slip.title), \(planner.label(slip.time))")
            .accessibilityValue(mine != nil ? "Task" : "Appointment")
            .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { planner.pick(slip.spot) }
    }
}

/// When agents worked on this day, and where that ended with a question or a result.
private struct Lane: View {
    let work: [Work], day: Int64
    @Environment(Journal.self) private var journal
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(work.enumerated()), id: \.offset) { _, work in
                let from = DaysView.y(work.start, day), high = max(8, DaysView.y(work.stop, day) - from), ends: Pen.Icon? = work.end == .question ? .ask : work.end == .result ? .done : nil
                Button { journal.lay(work.item) } label: {
                    VStack(spacing: 3) {
                        PenStroke().stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round)).frame(width: high, height: 3).rotationEffect(.degrees(90)).frame(width: 3, height: high)
                        if let ends { Mark(ends, 22, 2.2) }
                    }
                    .foregroundStyle(Tone.agent(work.who)).frame(width: 40, alignment: .top).contentShape(.rect)
                }
                .buttonStyle(.plain).offset(y: from)
                .accessibilityLabel("\(work.who?.capitalized ?? "An agent") worked on \(journal.item(work.item)?.text ?? "a task") from \(When.full(work.start)) to \(When.full(work.stop))")
            }
        }
    }
}

/// A line to write on, or ink with what the picked entry can do.
struct PlanBar: View {
    @Environment(Journal.self) private var journal
    @FocusState private var writing: Bool
    /// The meeting with others that a touch on delete asks about.
    @State private var asked: Spot?
    private var planner: Planner { journal.planner }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Trouble()
            if let said = planner.said { Text(said).hand(14).foregroundStyle(Tone.soft).padding(.horizontal, 24).padding(.vertical, 6) }
            switch planner.mode {
            case .looking: EmptyView()
            case .picked(let spot): ink(spot)
            case .placing: field("Touch a time, or write fri 13 to 15")
            case .timing: field("A time like fri 13 to 15")
            case .new, .naming: field("Name")
            }
        }
        .onChange(of: planner.writes, initial: true) { writing = planner.writes }
        .confirmationDialog("Others are invited. They hear of it, and undo does not bring it back.", isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } }, titleVisibility: .visible) {
            Button("Delete the appointment", role: .destructive) { if let asked { planner.remove(asked) } }
        }
    }
    private func field(_ prompt: String) -> some View {
        HStack(spacing: 4) {
            Mark(prompt == "Name" ? .rename : .time, 22, 1.7).foregroundStyle(Tone.soft).padding(.trailing, 8)
            TextField(prompt, text: Bindable(planner).text, prompt: Text(prompt).foregroundStyle(Tone.soft))
                .hand().focused($writing).submitLabel(.done).onSubmit { planner.submit() }.frame(minHeight: 64)
            Button { planner.back() } label: { Mark(.close, 22).foregroundStyle(Tone.soft).frame(width: 44, height: 64).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Cancel")
        }
        .padding(.leading, 24).padding(.trailing, 12)
    }
    private func ink(_ spot: Spot) -> some View {
        InkBar {
            if let block = spot.block, let item = journal.item(block.item) {
                Button { journal.lay(item.id) } label: { InkMark(.note, "Open") }
                Button { journal.toggle(item.id) } label: { InkMark(item.done == nil ? .done : .undo, item.done == nil ? "Done" : "Reopen") }
                if item.done == nil { Button { planner.begin(item.id) } label: { InkMark(.focus, "Focus") } }
            }
            if spot.event?.free != false {
                Button { planner.retime() } label: { InkMark(.time, "Time") }
                if spot.event != nil { Button { planner.rename() } label: { InkMark(.rename, "Rename") } }
            }
            if let event = spot.event { Button { planner.adopt(event) } label: { InkMark(.new, "Make a task") } }
            Menu {
                if spot.event?.fixed != true {
                    Choice(spot.block != nil ? "Remove the time" : "Delete", .delete, role: .destructive) { if spot.event?.guests == true { asked = spot } else { planner.remove(spot) } }
                    Choice("Duplicate", .new) { planner.duplicate(spot) }
                }
                if spot.block != nil { Choice("Rename", .rename) { planner.rename() } }
                if spot.event?.free != false {
                    Menu {
                        Button("15 minutes earlier") { planner.nudge(-When.quarter, -When.quarter) }
                        Button("15 minutes later") { planner.nudge(When.quarter, When.quarter) }
                        Button("15 minutes shorter") { planner.nudge(0, -When.quarter) }
                        Button("15 minutes longer") { planner.nudge(0, When.quarter) }
                        Button("A day earlier") { planner.nudge(days: -1) }
                        Button("A day later") { planner.nudge(days: 1) }
                    } label: { Label { Text("Move") } icon: { Pen.Icon.move.image() } }
                    .menuActionDismissBehavior(.disabled)
                }
                if spot.event != nil { Choice("Show in Calendar", .plan) { planner.open(spot) } }
            } label: { InkMark(.more, "More") }
        }
    }
}

/// A finger that rests, and then moves. The page still scrolls under one that moves at once.
private struct Press: UIGestureRecognizerRepresentable {
    let began: (CGPoint) -> Void, moved: (CGPoint) -> Void, ended: (Bool) -> Void
    init(_ began: @escaping (CGPoint) -> Void, moved: @escaping (CGPoint) -> Void, ended: @escaping (Bool) -> Void) { self.began = began; self.moved = moved; self.ended = ended }
    func makeUIGestureRecognizer(context _: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.3
        return press
    }
    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.localLocation
        switch press.state {
        case .began: began(point)
        case .changed: moved(point)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}
