import CoreGraphics

// What the Mac and the iPhone draw alike. Each has its own `tone`, for its own kind of color.

/// Ink on paper, and at night the other way round. Only agents have a color.
enum Tone {
    static let paper = tone(0xF0EDE0, 0x1C1B18), ink = tone(0x161513, 0xEFEBDD), soft = tone(0x6A665A, 0xA29D8E)
    /// Labels on the ink of the bar, and a paused round.
    static let pebble = tone(0xABA799, 0x5F5B50)
    /// Time that other people's appointments take.
    static let taken = tone(0xDCD7C7, 0x35322B)
    static let claude = tone(0xD97757, 0xE08A6D), codex = tone(0x3B6CF6, 0x8FACFF)
    /// The same two as writing, which needs more contrast.
    static let claudeInk = tone(0xA44E30, 0xE8A088), codexInk = tone(0x2A50C0, 0x8FACFF)
    /// The sheet of an open task, the one below it, and its lines.
    static let sheet = tone(0xFBF9F1, 0x2A2823), under = tone(0xE6E2D3, 0x232119), rule = tone(0xDDE0E2, 0x38362F)
}

/// Everything that is written or drawn by hand.
enum Pen {
    // MARK: Icons, in a box of 28

    static let all = "M 3 20 C 9 19 18 20.6 25 19.6 M 7.5 19.5 C 7 13.5 10 9.6 14.2 9.5 C 18.6 9.5 21 13.5 20.6 19.5"
    static let inbox = "M 4 10 C 4.4 14.5 3.8 19 4.2 23 C 11 23.6 17 22.6 24 23.2 C 23.6 18.6 24.2 14 23.8 10"
    static let calendar = "M 4 5.4 C 11 4.8 17 5.8 24 5 C 24.3 11.2 23.7 17 24 23 C 17 23.6 11 22.8 4 23.4 C 3.7 17 4.3 11.2 4 5.4 Z"
    /// What an entry can do, and what stands beside it.
    enum Icon: String {
        case done, focus, plan, move, rename, note, steps, file, agent, delete, more, new, search, undo, send, time, today, days, grip, ask, work, hand, pause, stop, close
        var path: String {
            switch self {
            case .done: "M 5 14.6 C 7.4 16.8 9.2 18.8 11 21 C 14.6 15.6 18.8 10.6 23.4 6.2"
            case .focus: "M 14 4.4 C 19.6 4.2 24 8.6 23.8 14 C 23.8 19.6 19.4 23.8 14 23.8 C 8.4 23.8 4.2 19.4 4.2 14 C 4.2 8.6 8.6 4.6 14 4.4 Z M 11.6 9.8 C 13.8 11 16.2 12.6 18.4 14 C 16.2 15.6 13.8 17 11.6 18.4 C 11.4 15.4 11.8 12.6 11.6 9.8 Z"
            case .plan: "M 4 6.4 C 11 5.8 17 6.8 24 6 C 24.3 11.8 23.7 17.6 24 23.4 C 17 24 11 23.2 4 23.8 C 3.7 17.6 4.3 11.8 4 6.4 Z M 4.2 11.6 C 11 11.1 17 12 24 11.4 M 9.4 3.4 C 9.5 5 9.3 6.6 9.4 8.2 M 18.6 3.2 C 18.7 4.8 18.5 6.4 18.6 8"
            case .move: "M 4.4 14.2 C 10.6 13.8 16.8 14.4 23 14 M 16.8 7.6 C 19 9.6 21.2 11.8 23.4 14 C 21.2 16.2 19 18.4 17 20.6"
            case .rename: "M 5 23.4 C 5.4 21.4 5.8 19.6 6.4 17.8 C 11 13.2 15.4 9 19.8 4.6 C 21.4 5.6 22.6 6.8 23.6 8.4 C 19.2 12.8 14.8 17.2 10.2 21.6 C 8.6 22.4 6.8 22.8 5 23.4 Z M 17 7.6 C 18.4 8.6 19.6 9.8 20.6 11.2"
            case .note: "M 5 8 C 11 7.6 17 8.3 23 7.9 M 5 14.1 C 11 13.7 17 14.4 23 13.9 M 5 20.2 C 8 19.9 12 20.4 16 20"
            case .steps: "M 6.6 6.4 C 8 6.4 8.8 7.3 8.8 8.5 C 8.8 9.7 7.9 10.6 6.6 10.6 C 5.3 10.6 4.5 9.7 4.5 8.5 C 4.5 7.3 5.3 6.4 6.6 6.4 Z M 13 8.6 C 16.6 8.3 20 8.8 23.6 8.4 M 6.6 17.4 C 8 17.4 8.8 18.3 8.8 19.5 C 8.8 20.7 7.9 21.6 6.6 21.6 C 5.3 21.6 4.5 20.7 4.5 19.5 C 4.5 18.3 5.3 17.4 6.6 17.4 Z M 13 19.6 C 16.6 19.3 20 19.8 23.6 19.4"
            case .file: "M 20.6 12.6 C 17.6 15.6 14.8 18.6 11.8 21.4 C 9.6 23.4 6.6 23 5.2 21 C 3.8 19 4.4 16.8 6 15.2 C 9.4 11.8 12.8 8.4 16.2 5.2 C 17.8 3.8 20 4 21.2 5.4 C 22.4 6.8 22 8.8 20.6 10.2 C 17.6 13.2 14.6 16.2 11.6 19 C 10.6 19.8 9.2 19.6 8.8 18.6 C 8.4 17.6 8.8 16.8 9.6 16 C 12.2 13.4 14.8 10.8 17.4 8.4"
            case .agent: "M 5 6.4 C 11 5.6 17 6.4 23.4 5.8 C 24 10 23.8 14 23.4 18 C 19.4 18.6 15.6 18.2 12 18.4 C 10.4 20.4 8.6 22.2 6.6 23.6 C 6.8 21.8 6.8 20 6.6 18.2 C 4.2 18 4.6 11 5 6.4 Z"
            case .delete: "M 5 8 C 11 7.5 17 8.4 23 7.8 M 11 7.6 C 10.9 6.2 11 5.4 11.2 4.6 C 13 4.3 15 4.3 16.8 4.6 C 17 5.4 17.1 6.2 17 7.6 M 7 8.2 C 7.4 13.4 7.8 18.4 8.4 23.4 C 12 23.9 16 23.2 19.6 23.5 C 20.2 18.4 20.6 13.4 21 8.2 M 12 12 C 12.2 14.6 12.2 17 12.4 19.4 M 16 12 C 15.9 14.6 15.8 17 15.6 19.4"
            case .more: "M 5.6 14 C 6 13.6 6.4 14.4 6 14.4 M 13.8 14 C 14.2 13.6 14.6 14.4 14.2 14.4 M 22 14 C 22.4 13.6 22.8 14.4 22.4 14.4"
            case .new: "M 14 5 C 14.3 11 13.7 17 14 23 M 5 14.2 C 11 13.7 17 14.4 23 13.9"
            case .search: "M 12.4 4.6 C 17 4.5 20.2 8 20 12.4 C 19.8 16.8 16.6 20 12.3 19.9 C 8 19.8 4.7 16.6 4.8 12.2 C 4.9 8 8.2 4.7 12.4 4.6 Z M 17.9 17.8 C 20 19.8 21.8 21.6 23.6 23.6"
            case .undo: "M 9.6 5.4 C 7.8 7.2 6.2 8.8 4.6 10.6 C 6.4 12.4 8 14 9.8 15.6 M 4.8 10.6 C 10 10.4 14.6 10.2 18 10.8 C 21.6 11.6 23.6 14 23.4 17 C 23.2 20.2 20.6 22.2 17 22.4 C 15 22.5 13 22.4 11 22.4"
            case .send: "M 14 23.4 C 13.8 17.4 14.2 11.4 14 5.2 M 7 11.8 C 9.4 9.4 11.6 7.2 14 5 C 16.4 7.2 18.6 9.4 21 11.6"
            case .time: "M 14 4.4 C 19.6 4.2 24 8.6 23.8 14 C 23.8 19.6 19.4 23.8 14 23.8 C 8.4 23.8 4.2 19.4 4.2 14 C 4.2 8.6 8.6 4.6 14 4.4 Z M 14 8.6 C 14.1 10.6 13.9 12.4 14 14.4 C 15.4 15.2 16.6 16 18 17"
            case .today: "M 4 6.4 C 11 5.8 17 6.8 24 6 C 24.3 11.8 23.7 17.6 24 23.4 C 17 24 11 23.2 4 23.8 C 3.7 17.6 4.3 11.8 4 6.4 Z M 12.4 14.4 C 13.4 13.6 15 13.8 15.4 15 C 15.8 16.4 14.6 17.4 13.6 17.2 C 12.2 17 11.8 15.4 12.4 14.4 Z"
            case .days: "M 4 5.4 C 11 4.8 17 5.8 24 5 C 24.3 11.2 23.7 17 24 23 C 17 23.6 11 22.8 4 23.4 C 3.7 17 4.3 11.2 4 5.4 Z M 10.7 5.4 C 10.9 11 10.5 17 10.7 23 M 17.4 5.4 C 17.6 11 17.2 17 17.4 23"
            case .grip: "M 6 11 C 11 10.7 17 11.3 22 10.9 M 6 17 C 11 16.7 17 17.3 22 16.9"
            case .ask: "M 9.4 9.6 C 9.6 6.6 11.8 5 14.4 5 C 17.2 5 19.2 6.8 19 9.4 C 18.8 12.6 14.4 12.8 14.2 16.6 M 14.1 21.8 C 14.5 21.5 14.7 22.2 14.3 22.2"
            case .work: "M 14 11 C 15.8 11 17 12.2 17 14 C 17 15.8 15.8 17 14 17 C 12.2 17 11 15.8 11 14 C 11 12.2 12.2 11 14 11 Z M 14 5 C 19 5 23 9 23 14"
            case .hand: "M 4.4 14.6 C 10.6 11.4 17 8 23.6 4.8 C 21 11 18.6 17.2 16 23.4 C 14.8 20.8 13.6 18.2 12.2 15.8 C 9.6 15.4 7 15 4.4 14.6 Z M 12.2 15.8 C 15.8 12.2 19.6 8.6 23.6 4.8"
            case .pause: "M 10 6 C 10.3 11.4 9.7 16.8 10 22 M 18 6 C 18.3 11.4 17.7 16.8 18 22"
            case .stop: "M 7 7.4 C 12 6.8 16 7.8 21 7 C 21.3 12 20.7 16 21 21 C 16 21.6 12 20.8 7 21.4 C 6.7 16.4 7.3 12.4 7 7.4 Z"
            case .close: "M 7 7 C 11.6 11.8 16.4 16.4 21 21 M 21 7 C 16.4 11.4 11.6 16.4 7 21"
            }
        }
        /// The three points are dots, so they need a thick pen.
        var weight: CGFloat { self == .more ? 1.9 : 1 }
    }
    /// What a project can show in the margin instead of its first letter.
    static let icons: [(name: String, path: String)] = [
        ("Window", "M 4 6 C 11 5.4 17 6.4 24 5.6 C 24.3 11.5 23.7 17 24 22.6 C 17 23.2 11 22.4 4 23 C 3.7 17 4.3 11.5 4 6 Z M 4 11.4 C 11 10.9 17 11.8 24 11.2"),
        ("Plant", "M 14 24 C 13.6 19 14.4 15 14 11 M 14 16 C 9 16.4 6 13.6 5.4 9 C 10.4 8.8 13.6 11.4 14 16 M 14 12.4 C 14.4 7.6 17.6 4.8 22.4 4.6 C 22.4 9.4 19.4 12.4 14 12.4"),
        ("House", "M 4 14 C 7 11 11 7.6 14 4.6 C 17 7.4 21 11 24.2 13.8 M 6.6 12.4 C 6.8 16 6.4 20 6.8 23.4 C 12 23.8 17 23 21.6 23.4 C 21.2 20 21.8 16 21.4 12.2"),
        ("Book", "M 14 7.4 C 11 5 7.4 5 4 5.8 C 4.4 11 3.8 16.4 4.2 21.6 C 7.6 20.8 11.2 21 14 23.2 C 17 21 20.6 20.8 24 21.4 C 23.6 16 24.2 11 23.8 5.6 C 20.4 5 17 5.2 14 7.4 M 14 7.4 C 13.8 12.6 14.3 18 14 23.2"),
        ("Pencil", "M 5 23.4 C 5.4 21.4 5.8 19.6 6.4 17.8 C 11 13.2 15.4 9 19.8 4.6 C 21.4 5.6 22.6 6.8 23.6 8.4 C 19.2 12.8 14.8 17.2 10.2 21.6 C 8.6 22.4 6.8 22.8 5 23.4 Z M 17 7.6 C 18.4 8.6 19.6 9.8 20.6 11.2"),
        ("Bag", "M 4 10 C 11 9.4 17 10.4 24 9.6 C 24.3 14 23.7 18.6 24 22.8 C 17 23.4 11 22.6 4 23.2 C 3.7 18.8 4.3 14.4 4 10 Z M 10 9.6 C 9.8 7.6 10 6 10.4 5 C 13 4.6 15.4 4.6 17.8 5 C 18.2 6.2 18.2 7.8 18 9.4"),
        ("Cup", "M 5 9 C 10 8.4 15 9.4 19.6 8.8 C 19.8 13.6 19.6 18.4 17.6 22.6 C 14 23.2 10.4 23 7 22.8 C 5 18.4 4.6 13.6 5 9 Z M 19.6 11.6 C 22.6 11 24.2 12.4 23.8 14.6 C 23.4 16.8 21.4 17.8 19 17.4"),
        ("Speech", "M 5 6.4 C 11 5.6 17 6.4 23.4 5.8 C 24 10 23.8 14 23.4 18 C 19.4 18.6 15.6 18.2 12 18.4 C 10.4 20.4 8.6 22.2 6.6 23.6 C 6.8 21.8 6.8 20 6.6 18.2 C 4.2 18 4.6 11 5 6.4 Z"),
        ("Heart", "M 14 23.4 C 9 19.6 4.4 15.8 4.2 11 C 4 7 8 4.6 11 6 C 12.4 6.8 13.4 8 14 9.4 C 14.8 7.8 16 6.6 17.6 6 C 20.8 4.8 24.2 7.2 23.8 11.2 C 23.4 16 18.8 19.8 14 23.4 Z"),
        ("Star", "M 14 4.2 C 15 7.2 16 9.6 17 11.4 C 19.4 11.6 21.8 11.6 24.4 11.4 C 22.4 13.4 20.4 15 18.6 16.6 C 19.2 19 20 21.4 20.8 23.8 C 18.4 22.4 16.2 21 14 19.6 C 11.8 21.2 9.6 22.6 7.2 24 C 8 21.4 8.8 19 9.4 16.6 C 7.6 15 5.6 13.4 3.6 11.6 C 6.2 11.6 8.6 11.6 11 11.4 C 12 9.4 13 7 14 4.2 Z"),
        ("Bulb", "M 10.6 19.4 C 10.4 16.6 6.8 14.8 7 10.8 C 7.2 6.8 10.4 4.4 14 4.4 C 17.8 4.4 21 7 21 10.8 C 21 14.8 17.6 16.6 17.4 19.4 C 15.2 19.8 12.8 19.8 10.6 19.4 Z M 11.2 23 C 13 23.4 15 23.4 16.8 22.8"),
        ("Coin", "M 14 4.4 C 19.6 4.2 24 8.6 23.8 14 C 23.8 19.6 19.4 23.8 14 23.8 C 8.4 23.8 4.2 19.4 4.2 14 C 4.2 8.6 8.6 4.6 14 4.4 Z M 14 9.4 C 14.2 12.4 13.8 15.6 14 18.8"),
    ]

    /// One calm line through a text, every seed with its own hand. It is built from the left, so a longer text only adds to its end.
    static func strike(_ seed: UInt64, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) -> [CGPoint] {
        var state = seed
        func random(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ z >> 30) &* 0xBF58476D1CE4E5B9
            z = (z ^ z >> 27) &* 0x94D049BB133111EB
            return from + (to - from) * CGFloat((z ^ z >> 31) >> 11) / CGFloat(1 << 53)
        }
        // A slow drift of the arm and a small tremor of the fingers.
        let drift = random(0.7, 1.3), long = random(90, 170), start = random(0, 2 * .pi)
        let tremor = random(0.15, 0.4), short = random(24, 42), shift = random(0, 2 * .pi)
        return stride(from: 0, through: width, by: 2).map {
            CGPoint(x: x + $0, y: y + drift * sin($0 / long * 2 * .pi + start) + tremor * sin($0 / short * 2 * .pi + shift))
        }
    }

    /// How far the torn edge of a sheet hangs down, every five points. The same for every sheet.
    static func tear(_ width: CGFloat) -> [CGPoint] {
        var seed = 7
        return stride(from: width - 5, to: 0, by: -5).map { x in
            seed = (seed * 73 + 41) % 101
            return CGPoint(x: x, y: CGFloat(seed) / 101 * 6)
        }
    }
}
