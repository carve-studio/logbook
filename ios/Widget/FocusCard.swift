import SwiftUI

/// The time that is left. iOS counts it down without the app. Nothing while the next round waits.
struct Clock: View {
    let count: Countdown, over: Bool
    var body: some View {
        if let left = count.paused { Text(Duration.seconds(left.rounded(.up)).formatted(.time(pattern: .minuteSecond))) }
        else if let stretch = count.running(over) { Text(timerInterval: stretch.from...stretch.to, countsDown: true) }
    }
}
/// A ring that fills with the time. Outside a widget, iOS and the Mac draw it as a spinner.
struct Ring: View {
    let count: Countdown, over: Bool
    var body: some View {
        Group {
            if let left = count.paused, let now = count.now { ProgressView(value: min(1, max(0, 1 - left / now.to.timeIntervalSince(now.from)))) { EmptyView() } }
            else if let stretch = count.running(over) { ProgressView(timerInterval: stretch.from...stretch.to, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() } }
            else { ProgressView(value: 0) { EmptyView() } }
        }
        .progressViewStyle(.circular)
        .tint(count.paused == nil ? Tone.ink : Tone.pebble)
        .accessibilityHidden(true)
    }
}
/// The card on the lock screen.
struct FocusCard: View {
    let count: Countdown, over: Bool
    var body: some View {
        HStack(spacing: 14) {
            Ring(count: count, over: over).frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(count.title).hand(17, bold: true).lineLimit(2)
                Text(count.words(over)).hand(14).foregroundStyle(Tone.soft)
            }
            Spacer(minLength: 8)
            Clock(count: count, over: over).hand(28).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 96, alignment: .trailing)
        }
        .foregroundStyle(Tone.ink)
        .padding(16)
    }
}
extension Countdown {
    func words(_ over: Bool) -> String { paused != nil ? "Paused" : running(over)?.name ?? "Ready for the next round" }
}
