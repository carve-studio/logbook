import AuthenticationServices
import SwiftUI

@main struct LogbookApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var journal: Result<Journal, Error>
    private let signIn: SignIn, reminder = Reminder(), live = Live()

    init() {
        let journal = Result { Journal(try Store()) }, signIn = SignIn()
        if case .success(let journal) = journal { signIn.serve(journal.poco); journal.poco.watched = { UIApplication.shared.applicationState == .active }; journal.poco.start(); reminder.serve(journal.planner); live.serve(journal.planner) }
        _journal = State(initialValue: journal)
        self.signIn = signIn
    }

    var body: some Scene {
        WindowGroup {
            switch journal {
            case .success(let journal): JournalView().environment(journal)
            case .failure(let error): ContentUnavailableView("Logbook cannot open its database.", systemImage: "exclamationmark.triangle", description: Text(error.localizedDescription))
            }
        }
        .onChange(of: phase) { old, new in
            guard case .success(let journal) = journal else { return }
            if new == .background { finish(journal) } else if new == .active, old != .active { journal.reload(); journal.poco.sync() }
        }
    }

    /// Asks iOS for the time to send what was just written, to keep a renewed access, or to wait for a sign-in that needs another app.
    private func finish(_ journal: Journal) {
        let busy: [Poco.State] = [.syncing, .connecting]
        guard busy.contains(journal.poco.state) || journal.poco.connected && journal.waiting > 0 else { return }
        Task { @MainActor in
            var task = UIBackgroundTaskIdentifier.invalid
            @MainActor func end() { UIApplication.shared.endBackgroundTask(task); task = .invalid }
            task = UIApplication.shared.beginBackgroundTask { end() }
            if journal.waiting > 0 { journal.poco.sync() }
            while busy.contains(journal.poco.state), task != .invalid { try? await Task.sleep(for: .milliseconds(100)) }
            if task != .invalid { end() }
        }
    }
}

/// Shows the sign-in page of poco over the app. The app stays in front, so the way back to 127.0.0.1 works as on the Mac.
final class SignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func serve(_ poco: Poco) {
        poco.open = { [weak self, weak poco] page in
            guard let self else { return }
            // The scheme is never used. The session ends when poco closes it, or when the user does.
            var mine: ASWebAuthenticationSession?
            let session = ASWebAuthenticationSession(url: page, callback: .customScheme("com.logbook.app")) { [weak self] _, _ in
                // The end of an older session says nothing about this one.
                if let mine, mine === self?.session, poco?.state == .connecting { poco?.disconnect() }
                mine = nil
            }
            mine = session
            session.presentationContextProvider = self
            self.session = session
            if !session.start() { poco?.disconnect() }
        }
        poco.close = { [weak self] in self?.session?.cancel(); self?.session = nil }
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
}
