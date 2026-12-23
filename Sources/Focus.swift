import Foundation

/// A stretch of work on one task, after the pomodoro technique: rounds with breaks between them.
struct Focus: Codable, Equatable {
    enum Phase: Codable { case round, rest, long, ready }
    struct Lengths: Equatable {
        var round = 25 * 60.0, rest = 5 * 60.0, long = 15 * 60.0
        /// What a length can be set to, under the name of its setting.
        static let choices: [(name: String, key: String, minutes: [Int], length: WritableKeyPath<Lengths, Double>)] = [
            ("Focus", "focus", [15, 20, 25, 30, 45, 50], \.round), ("Break", "break", [3, 5, 10], \.rest), ("Long Break", "longBreak", [10, 15, 20, 30], \.long)]
        static func read(_ defaults: UserDefaults) -> Lengths {
            var lengths = Lengths()
            for choice in choices { let minutes = defaults.double(forKey: choice.key); if minutes > 0 { lengths[keyPath: choice.length] = minutes * 60 } }
            return lengths
        }
    }
    static let rounds = 4
    let item: Int64
    var phase = Phase.round, length: Double, ends: Date
    /// What was left when it was paused.
    var paused: Double?
    /// Finished rounds since the last long break.
    var done = 0
    var block: Int64?, planned: Int64 = 0

    init(_ item: Int64, _ lengths: Lengths, at now: Date) { self.item = item; length = lengths.round; ends = now.addingTimeInterval(lengths.round) }

    func left(_ now: Date) -> Double { phase == .ready ? 0 : min(length, max(0, paused ?? ends.timeIntervalSince(now))) }
    func passed(_ now: Date) -> Double { phase == .ready || length == 0 ? 0 : 1 - left(now) / length }
    func minutes(_ now: Date) -> String { let count = Int((left(now) / 60).rounded(.up)); return count == 1 ? "1 minute" : "\(count) minutes" }
    /// The part of the point that is black. A break empties what the round has filled.
    func filled(_ now: Date) -> Range<Double> { let passed = passed(now); return switch phase { case .round: 0..<passed; case .ready: 0..<0; default: passed..<1 } }

    /// Pauses a round and goes on with it. In a break, or after it, the next round starts.
    mutating func pause(_ lengths: Lengths, at now: Date) {
        if phase != .round {
            done %= Self.rounds
            phase = .round; length = lengths.round; ends = now.addingTimeInterval(length)
        } else if let left = paused {
            paused = nil; ends = now.addingTimeInterval(left)
        } else { paused = left(now) }
    }
    /// Moves on when a round or a break is over. Returns what ended last.
    mutating func pulse(_ lengths: Lengths, at now: Date) -> Phase? {
        guard paused == nil else { return nil }
        var ended: Phase?
        while phase != .ready, left(now) == 0 {
            ended = phase
            if phase == .round {
                done += 1
                phase = done == Self.rounds ? .long : .rest
                length = phase == .long ? lengths.long : lengths.rest
                ends += length
            } else {
                done %= Self.rounds
                phase = .ready
            }
        }
        return ended
    }

    struct Alarm: Equatable { let at: Date, text: String }
    /// What ends from here on without a touch.
    func alarms(_ lengths: Lengths) -> [Alarm] {
        guard paused == nil, phase != .ready else { return [] }
        let over = "The break is over. Ready for the next round."
        if phase != .round { return [Alarm(at: ends, text: over)] }
        let rest = done + 1 == Self.rounds ? lengths.long : lengths.rest
        return [Alarm(at: ends, text: "The round is over. \(Int(rest / 60)) minutes of break."), Alarm(at: ends + rest, text: over)]
    }
}

extension Store {
    /// The block of the task covers the running round.
    func hold(_ focus: inout Focus) throws {
        guard focus.paused == nil else { return }
        let stop = Int64(focus.ends.timeIntervalSince1970.rounded(.up)), time = now, known = focus.block
        if let block = try blocks()[focus.item]?.first(where: { known == nil ? $0.start <= time && $0.stop > time : $0.id == known }) {
            if known == nil { focus.planned = block.stop }
            focus.block = block.id
            if block.stop < stop { try book(focus.item, block.start, stop, block: block.id, quiet: true) }
        } else {
            focus.block = try book(focus.item, time, stop, quiet: true)
            focus.planned = 0
        }
    }
    /// Ends a focus without finishing the task. Its block ends now, or where it was planned to.
    func halt(_ focus: Focus) throws {
        guard let block = try blocks()[focus.item]?.first(where: { $0.id == focus.block }) else { return }
        let stop = max(now, focus.planned)
        if stop - block.start < 60 { try unbook(block.id, quiet: true) } else if stop != block.stop { try book(focus.item, block.start, stop, block: block.id, quiet: true) }
    }
}
