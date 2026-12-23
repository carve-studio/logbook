import SwiftUI

/// Moves the focus on when a round or a break ends while the app is open.
struct Rounds: ViewModifier {
    @Environment(Journal.self) private var journal
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content
            .task(id: journal.planner.focus) {
                guard let focus = journal.planner.focus, focus.paused == nil, focus.phase != .ready else { return }
                try? await Task.sleep(for: .seconds(focus.left(journal.planner.clock) + 0.05))
                if !Task.isCancelled { journal.planner.pulse() }
            }
            .sensoryFeedback(.success, trigger: journal.planner.focus?.phase) { $0 != nil && $1 != nil && $0 != $1 }
    }
}

/// A round, or a part of it, from the top on with the clock.
struct Pie: Shape {
    let part: Range<Double>
    func path(in box: CGRect) -> Path {
        var path = Path()
        if part.isEmpty { return path }
        if part.upperBound - part.lowerBound >= 1 { return Path(ellipseIn: box) }
        let middle = CGPoint(x: box.midX, y: box.midY)
        path.move(to: middle)
        path.addArc(center: middle, radius: box.width / 2, startAngle: .degrees(part.lowerBound * 360 - 90), endAngle: .degrees(part.upperBound * 360 - 90), clockwise: false)
        path.closeSubpath()
        return path
    }
}
/// The running focus as a point that fills.
struct FocusPoint: View {
    let focus: Focus, size: CGFloat
    var line: CGFloat = 1.6
    @Environment(Journal.self) private var journal
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Pie(part: focus.filled(journal.planner.clock)).fill(focus.paused == nil ? Tone.ink : Tone.pebble)
                .overlay { Circle().stroke(Tone.ink, lineWidth: line) }
        }
        .frame(width: size, height: size)
    }
}
/// The point of a task: hollow, filled with a time in the calendar, a pie in focus.
struct Point: View {
    let item: Item
    @Environment(Journal.self) private var journal
    var body: some View {
        if let focus = journal.planner.focus, focus.item == item.id { FocusPoint(focus: focus, size: 12.4) }
        else if journal.planner.isTimed(item) { Circle().frame(width: 9, height: 9) }
        else { Circle().stroke(lineWidth: 1.6).frame(width: 7.5, height: 7.5) }
    }
}

/// The page or project of a group as it stands in the margin.
struct GroupMark: View {
    let group: Int64?
    var size: CGFloat = 28, width: CGFloat = 1.5, bold = false
    @Environment(Journal.self) private var journal
    var body: some View {
        let path = group == nil ? Pen.inbox : Pen.icons.first { $0.name == group.flatMap { journal.icons[$0] } }?.path
        if let path {
            Pen.path(path).applying(CGAffineTransform(scaleX: size / 28, y: size / 28))
                .stroke(style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)).frame(width: size, height: size)
        } else { Text(journal.name(of: group).prefix(1).uppercased()).hand(size * 0.78, bold: bold).dynamicTypeSize(...DynamicTypeSize.xxLarge).frame(width: size, height: size) }
    }
}

/// What stands at the top right of every page: the running focus, how the days look, and poco.
struct Corner: View {
    @Environment(Journal.self) private var journal
    var body: some View {
        let planner = journal.planner!
        HStack(spacing: 0) {
            if let focus = planner.focus, planner.page != .focus {
                Button { planner.showFocus() } label: { FocusPoint(focus: focus, size: 17).frame(width: 44, height: 44).contentShape(.rect) }
                    .accessibilityLabel("Focus")
                    .accessibilityValue(focus.words(planner.clock))
            }
            if planner.isOpen { DaysMenu() }
            PocoMenu()
        }
        .buttonStyle(.plain)
    }
}

/// How many days, and which calendars.
private struct DaysMenu: View {
    @Environment(Journal.self) private var journal
    var body: some View {
        let planner = journal.planner!
        Menu {
            Picker("Days", selection: Binding { planner.count } set: { planner.show(days: $0) }) { ForEach(1...3, id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) } }
            if planner.allowed == false {
                Button("Allow the calendar in Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            } else {
                Menu("Calendars") {
                    ForEach(planner.calendars, id: \.id) { calendar in Toggle(calendar.account.isEmpty ? calendar.name : "\(calendar.name), \(calendar.account)", isOn: Binding { planner.shows(calendar.id) } set: { planner.show(calendar.id, $0) }) }
                }
                .menuActionDismissBehavior(.disabled)
            }
        } label: { Mark(.days, 22, 1.6).foregroundStyle(Tone.soft).frame(width: 44, height: 44).contentShape(.rect) }
        .accessibilityLabel("Days and calendars")
    }
}

/// An icon with its name on the ink of the bar.
struct InkMark: View {
    let icon: Pen.Icon, name: String
    init(_ icon: Pen.Icon, _ name: String) { self.icon = icon; self.name = name }
    var body: some View {
        VStack(spacing: 4) { Mark(icon, 24); Text(name).hand(13).lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.xLarge) }
            .foregroundStyle(Tone.paper).frame(maxWidth: .infinity, minHeight: 72).contentShape(.rect)
    }
}
/// The dark bar.
struct InkBar<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: 0) { content }.buttonStyle(.plain).padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background { Ink().fill(Tone.ink).ignoresSafeArea(edges: .bottom) }
    }
}
/// What went wrong, above the bar. A touch takes it away.
struct Trouble: View {
    @Environment(Journal.self) private var journal
    var body: some View {
        if let error = journal.error {
            Button { journal.error = nil } label: { Text(error).hand(14).foregroundStyle(Tone.claude).padding(.horizontal, 24).padding(.vertical, 6) }.buttonStyle(.plain)
        }
    }
}

private extension Focus {
    func words(_ now: Date) -> String { paused != nil ? "Paused" : phase == .ready ? "Ready for the next round" : minutes(now) }
}

/// The running round: one big point that fills.
struct FocusView: View {
    @Environment(Journal.self) private var journal
    private var planner: Planner { journal.planner }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Spacer(); Corner() }.padding(.top, 10).padding(.trailing, 8).frame(minHeight: 48)
            if let focus = planner.focus {
                Spacer()
                VStack(spacing: 0) {
                    FocusPoint(focus: focus, size: 208, line: 2).accessibilityHidden(true)
                    Text(focus.phase == .rest ? "Break" : focus.phase == .long ? "Long break" : journal.item(focus.item)?.text ?? "")
                        .hand(26).multilineTextAlignment(.center).lineLimit(3).padding(.top, 44).accessibilityAddTraits(.isHeader)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in Text(focus.words(planner.clock)).hand().foregroundStyle(Tone.soft) }.padding(.top, 8)
                    HStack(spacing: 12) {
                        ForEach(0..<Focus.rounds, id: \.self) { round in
                            if round == focus.done, focus.phase == .round { FocusPoint(focus: focus, size: 8) }
                            else if round < focus.done { Circle().frame(width: 9, height: 9) }
                            else { Circle().stroke(lineWidth: 1.6).frame(width: 7.5, height: 7.5) }
                        }
                    }
                    .frame(height: 10).padding(.top, 28)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(focus.done) of \(Focus.rounds) rounds")
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 30)
                Spacer()
                Spacer()
                Trouble()
                InkBar {
                    Button { planner.pause() } label: {
                        if focus.phase == .ready { InkMark(.focus, "Next round") } else if focus.phase != .round { InkMark(.move, "Skip") }
                        else if focus.paused != nil { InkMark(.focus, "Go on") } else { InkMark(.pause, "Pause") }
                    }
                    Button { planner.finish() } label: { InkMark(.done, "Done") }
                    Button { planner.halt() } label: { InkMark(.stop, "Stop") }
                    Menu {
                        ForEach(Focus.Lengths.choices, id: \.key) { choice in
                            let now = Int(planner.lengths[keyPath: choice.length] / 60)
                            Picker("\(choice.name), \(now) minutes", selection: Binding { now } set: { planner.set(choice.key, $0) }) { ForEach(choice.minutes, id: \.self) { Text("\($0) minutes").tag($0) } }.pickerStyle(.menu)
                        }
                    } label: { InkMark(.time, "Lengths") }
                    Button { planner.showList() } label: { InkMark(.close, "Close") }
                }
            }
        }
    }
}
