import ActivityKit

/// Keeps the countdown on the lock screen the same as the focus.
final class Live {
    private var last: Task<Void, Never>?

    func serve(_ planner: Planner) {
        planner.display = { [weak self] in self?.show($0) }
        // A countdown can be left over from an app that iOS has ended.
        show(planner.countdown)
    }
    /// One change after the other, so an older one never comes last.
    private func show(_ new: Countdown?) {
        let before = last
        last = Task { @MainActor in
            await before?.value
            let shown = Activity<FocusAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
            guard let new else {
                for activity in shown { await activity.end(nil, dismissalPolicy: .immediate) }
                return
            }
            let content = ActivityContent(state: new, staleDate: new.paused == nil ? new.now?.to : nil)
            if let activity = shown.first { await activity.update(content) }
            // Without permission, or in the background, the focus goes on without a countdown.
            else if ActivityAuthorizationInfo().areActivitiesEnabled { _ = try? Activity.request(attributes: FocusAttributes(), content: content) }
        }
    }
}
