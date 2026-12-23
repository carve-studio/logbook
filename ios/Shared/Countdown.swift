import Foundation
#if canImport(ActivityKit) && !targetEnvironment(macCatalyst) && os(iOS)
import ActivityKit

struct FocusAttributes: ActivityAttributes { typealias ContentState = Countdown }
#endif

/// What the lock screen shows of a focus. iOS does not wake the app for it, so it also holds the break that follows.
struct Countdown: Codable, Hashable {
    struct Stretch: Codable, Hashable { let name: String, from: Date, to: Date }
    var title: String
    /// What runs now, and what runs once that is over.
    var now: Stretch?, next: Stretch?
    /// What was left when it was paused.
    var paused: Double?

    /// `over` says that the time of the first stretch has passed.
    func running(_ over: Bool) -> Stretch? { over ? next : now }
}
