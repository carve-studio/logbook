import AVFoundation

/// What a key or a click changed, as a key tap. The clips are in `assets/sounds`, for example `tick-1.wav`. Without them the app is silent.
enum Sound: String, CaseIterable {
    case step, add, tick, untick, move, fold, unfold, archive, delete, refuse

    /// The sound for the way from one state to another. Nil when nothing changed.
    static func between(_ old: Switch.State, _ new: Switch.State) -> Sound? {
        func done(_ state: Switch.State) -> Int { state.items.filter { $0.done != nil }.count }
        if new.error != nil { return .refuse }
        if new.archived > old.archived { return .archive }
        if new.items.count != old.items.count { return new.items.count > old.items.count ? .add : .delete }
        if new.archived < old.archived { return .delete }
        if done(new) != done(old) { return done(new) > done(old) ? .tick : .untick }
        if new.items.map(\.text).sorted() != old.items.map(\.text).sorted() { return .add }
        if new.items != old.items { return .move }
        if new.files != old.files { return new.files > old.files ? .add : .delete }
        if new.notes != old.notes { return .add }
        if new.blocks != old.blocks { return .move }
        if new.inside != old.inside { return new.inside != nil ? .unfold : .fold }
        if new.folded != old.folded { return new.folded.count > old.folded.count ? .fold : .unfold }
        if new.planning != old.planning { return new.planning ? .unfold : .fold }
        return new == old ? nil : .step
    }

    // MARK: Playing

    // Starting the audio device can take a while, so it never happens on the main thread.
    private static let queue = DispatchQueue(label: "sound", qos: .userInteractive)
    /// The takes of each sound, so repeated keys do not sound like a machine. Only used on the queue.
    private static var takes: [Sound: [AVAudioPlayer]] = [:]

    func play() {
        Self.queue.async {
            var players = Self.takes[self] ?? (Bundle.main.urls(forResourcesWithExtension: "wav", subdirectory: "sounds") ?? [])
                .filter { $0.lastPathComponent.hasPrefix(rawValue + "-") }.compactMap { try? AVAudioPlayer(contentsOf: $0) }
            guard !players.isEmpty else { return }
            let player = players.removeFirst()
            Self.takes[self] = players + [player]
            player.currentTime = 0
            player.play()
        }
    }
}
