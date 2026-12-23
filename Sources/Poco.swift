#if os(macOS)
import AppKit
#endif
import CryptoKit
import Foundation
import Network

/// Access to one space of one poco account.
struct Grant: Codable {
    var client: String, access: String, refresh: String, expires: Date, space = ""
}

/// Where the grant is kept. The tests keep it in memory.
struct Vault {
    var load: () -> Grant?, save: (Grant?) -> Void

    static let keychain = Vault(load: {
        var found: CFTypeRef?
        guard SecItemCopyMatching(entry.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess else { return nil }
        return (found as? Data).flatMap { try? JSONDecoder().decode(Grant.self, from: $0) }
    }, save: { grant in
        guard let data = grant.flatMap({ try? JSONEncoder().encode($0) }) else { SecItemDelete(entry as CFDictionary); return }
        var values: [CFString: Any] = [kSecValueData: data]
        #if os(iOS)
        // The last sync can end after the iPhone was locked.
        values[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        #endif
        if SecItemUpdate(entry as CFDictionary, values as CFDictionary) != errSecSuccess {
            SecItemDelete(entry as CFDictionary)
            SecItemAdd(entry.merging(values) { $1 } as CFDictionary, nil)
        }
    })
    private static let entry: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.logbook.poco", kSecAttrAccount: Poco.base.absoluteString]
}

/// Runs on the main thread, like the store. Keeps the list in step with poco. poco holds the tasks, the local file is a copy that answers every key at once.
final class Poco {
    enum State: Equatable { case off, connecting, syncing, synced(Date), offline, failed(String) }
    static let base = URL(string: ProcessInfo.processInfo.environment["LOGBOOK_POCO"] ?? "https://poco.carve-studio.de")!

    private(set) var state = State.off { didSet { if state != oldValue { turned() } } }
    /// Called when the state is another one.
    var turned: () -> Void = {}
    /// Called when a sync changed the list, and when something needs the user.
    var changed: () -> Void = {}, failed: (String) -> Void = { _ in }
    #if os(macOS)
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    #else
    var open: (URL) -> Void = { _ in }
    #endif
    /// Called when the page from `open` is no longer needed.
    var close: () -> Void = {}
    /// Whether the user can see the list. Then changes made elsewhere appear within a second or two.
    var watched: () -> Bool = { true }
    var connected: Bool { grant != nil }

    private let store: Store, vault: Vault
    private var grant: Grant?, running = false, again = false, loopback: Loopback?
    private var timer: Timer?, soon: DispatchWorkItem?, renewing: Task<Grant, Error>?
    /// The last question whether something is new, and the last time something was.
    private var peeked = Date.distantPast, lively = Date(), peeking = false
    private var prepared = false, loading = false, sending = false, lost: Set<Int64> = []
    /// How far large files are, from 0 to 1: on their way to poco, and from there.
    private(set) var leaving: [Int64: Double] = [:] { didSet { turned() } }
    private(set) var arriving: [Int64: Double] = [:] { didSet { turned() } }

    init(_ store: Store, _ vault: Vault = .keychain) { self.store = store; self.vault = vault }

    func start() {
        timer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer?.tolerance = 0.2
        Task { @MainActor in
            // The keychain may ask the user, which must not hold up the window.
            let vault = vault
            let found = await Task.detached { vault.load() }.value
            do {
                // The keychain can outlive the file, as on an iPhone where the app was deleted and installed again.
                if let found { try store.join(found.space) }
                grant = found
                sync()
            } catch { state = .failed(error.localizedDescription) }
        }
    }
    /// Collects quick changes into one sync.
    func syncSoon() {
        soon?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.sync() }
        soon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
    /// poco has no push for connected programs, so Logbook asks: often while the list is seen and in use, less often otherwise.
    private func tick() {
        let pause: Double = switch state {
        case .offline: 5
        case .failed: 30
        default: !watched() ? 15 : Date().timeIntervalSince(lively) < 120 ? 1 : 3
        }
        // The timer comes a little early or late.
        guard grant != nil, !running, !peeking, state != .connecting, Date().timeIntervalSince(peeked) > pause - 0.5 else { return }
        peeked = Date()
        guard case .synced = state, store.seen != nil else { return sync() }
        peeking = true
        Task { @MainActor in
            // A failure shows in the sync that follows.
            let newest = try? await changes().first.map { "\($0.at) \($0.id)" }
            peeking = false
            if newest == nil || newest != store.seen { sync() }
        }
    }
    func sync() {
        guard grant != nil, state != .connecting else { return }
        if running { again = true; return }
        running = true
        peeked = Date()
        let before = state
        state = .syncing
        Task { @MainActor in
            do {
                repeat { again = false; try await exchange() } while again
                state = grant == nil ? .off : .synced(Date())
                loadFiles()
                sendLarge()
            } catch is URLError {
                state = .offline
            } catch is CancellationError {
                state = .off
            } catch {
                state = .failed(error.localizedDescription)
                // Said once, not again on every retry.
                if state != before { failed(error.localizedDescription) }
            }
            running = false
        }
    }

    // MARK: Connecting

    /// Opens poco in the browser. The user signs in there, Logbook never sees the password.
    func connect() {
        #if os(iOS)
        // The app sees its sign-in page close. The Mac cannot see a closed tab, so there a second try starts over.
        if state == .connecting { return }
        #endif
        loopback?.stop()
        state = .connecting
        Task { @MainActor in
            do {
                let grant = try await authorize()
                try store.join(grant.space)
                vault.save(grant)
                self.grant = grant
                prepared = false
                state = .syncing
                sync()
            } catch is CancellationError {
            } catch {
                state = .failed(error.localizedDescription)
                failed(error.localizedDescription)
            }
        }
    }
    func disconnect() {
        loopback?.stop()
        vault.save(nil)
        grant = nil
        prepared = false
        state = .off
    }

    @MainActor private func authorize() async throws -> Grant {
        let loopback = Loopback()
        self.loopback = loopback
        defer { loopback.stop(); close() }
        let back = "http://127.0.0.1:\(try await loopback.start())/", scope = "poco:read poco:write offline_access"
        struct Client: Decodable { let client_id: String }
        let client: Client = try await send("POST", "/api/auth/oauth2/register", json: [
            "client_name": "Logbook", "redirect_uris": [back], "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"], "token_endpoint_auth_method": "none", "scope": scope,
        ])
        let verifier = Self.random(), state = Self.random()
        var page = URLComponents(url: Self.base.appending(path: "/api/auth/oauth2/authorize"), resolvingAgainstBaseURL: false)!
        page.queryItems = ["client_id": client.client_id, "redirect_uri": back, "response_type": "code", "scope": scope, "state": state,
                           "code_challenge": Self.base64(Data(SHA256.hash(data: Data(verifier.utf8)))), "code_challenge_method": "S256"].map(URLQueryItem.init)
        open(page.url!)
        let answer = try await loopback.answer(to: state)
        var grant = try await token(["grant_type": "authorization_code", "code": answer, "redirect_uri": back, "client_id": client.client_id, "code_verifier": verifier], client.client_id)
        struct Me: Decodable { struct Space: Decodable { let id: String, role: String }; let spaces: [Space] }
        let me: Me = try await send("GET", "/api/me", access: grant.access)
        guard let space = me.spaces.first(where: { $0.role == "owner" }) else { throw Failure("This poco account has no space of its own.") }
        grant.space = space.id
        try await prepare(grant)
        return grant
    }

    private struct Space: Decodable {
        struct Field: Decodable {}
        struct Collection: Decodable { let name: String, fields: [String: Field] }
        let collections: [Collection]
    }
    private struct Installed: Decodable { let ok: Bool, error: String? }
    private func field(_ name: String, _ type: String, _ label: String, _ more: [String: Any] = [:]) -> (String, Any) {
        (name, ["name": name, "type": type, "label": label].merging(more) { $1 })
    }

    /// Creates the two tables unless they are there.
    @MainActor private func prepare(_ grant: Grant) async throws {
        let times = [field("position", "integer", "Position"), field("erstellt", "datetime", "Erstellt"), field("archiviert", "datetime", "Archiviert")]
        let fields = [
            Line.projects: [field("name", "text", "Name", ["required": true])] + times,
            Line.tasks: [field("aufgabe", "text", "Aufgabe", ["required": true]), field("projekt", "relation", "Projekt", ["collection": Line.projects, "multiple": false]),
                         field("erledigt", "datetime", "Erledigt")] + times,
        ].mapValues { Dictionary(uniqueKeysWithValues: $0) }

        let space: Space = try await send("GET", "/api/space/\(grant.space)", access: grant.access)
        let there = space.collections.filter { fields[$0.name] != nil }
        for table in there {
            if let missing = fields[table.name]!.keys.first(where: { table.fields[$0] == nil }) { throw Failure("The poco table \(table.name) has no field \(missing).") }
        }
        if there.count == fields.count { return }
        guard there.isEmpty else { throw Failure("poco has only one of the two Logbook tables.") }
        let installed: Installed = try await send("POST", "/api/space/\(grant.space)/store/install", json: ["bundle": [
            "format": 1, "views": [],
            "pack": ["name": "logbook", "label": "Logbook", "skill": """
                Aufgabenliste der Mac-App Logbook. Offen ist eine Aufgabe ohne "erledigt". Abhaken setzt "erledigt" auf jetzt. \
                Aus der Liste verschwindet sie erst mit "archiviert". Ohne "projekt" liegt sie im Eingang. \
                "position" ordnet die Liste und bleibt bei neuen Zeilen leer, Logbook vergibt sie.
                """],
            "collections": [
                ["name": Line.projects, "kind": "shared_state", "pack": "logbook", "label": "Projekte", "title": "name", "fields": fields[Line.projects]!],
                ["name": Line.tasks, "kind": "shared_state", "pack": "logbook", "label": "Aufgaben", "title": "aufgabe", "fields": fields[Line.tasks]!],
            ],
        ]], access: grant.access)
        if !installed.ok { throw Failure(installed.error ?? "poco did not create the Logbook tables.") }
    }

    /// The table for the details came later. poco cannot add fields to a table of a connected program, so it is one of its own.
    @MainActor private func prepareDetails() async throws {
        if prepared { return }
        let fields = Dictionary(uniqueKeysWithValues: [
            field("art", "text", "Art", ["required": true]), field("gehoert_zu", "text", "Gehört zu", ["required": true]), field("text", "text", "Text"), field("daten", "text", "Daten"), field("datei", "file", "Datei"),
        ])
        if let there = (try await space("GET", "") as Space).collections.first(where: { $0.name == Detail.table }) {
            if let missing = fields.keys.first(where: { there.fields[$0] == nil }) { throw Failure("The poco table \(Detail.table) has no field \(missing).") }
        } else {
            let installed: Installed = try await space("POST", "/store/install", json: ["bundle": [
                "format": 1, "views": [],
                "pack": ["name": Detail.table, "label": "Logbook Details", "skill": """
                    Was in Logbook zu einer Aufgabe oder einem Projekt gehört. "gehoert_zu" ist die ID der Zeile in logbook_aufgaben oder logbook_projekte, \
                    bei Einträgen einer Unteraufgabe die ID ihrer Zeile hier. "art" ist note (Beschreibung), step (Unteraufgabe), block (geplante Zeit), \
                    file (Datei), icon (Symbol eines Projekts), agent (Auftrag an einen Agenten) oder report (Meldung eines Agenten). \
                    "daten" ist JSON, Zeiten darin sind Unix-Sekunden. Eine Unteraufgabe ist erledigt, wenn "done" gesetzt ist.
                    """],
                "collections": [["name": Detail.table, "kind": "shared_state", "pack": Detail.table, "label": "Details", "title": "text", "fields": fields]],
            ]])
            if !installed.ok { throw Failure(installed.error ?? "poco did not create the table for details.") }
        }
        prepared = true
    }

    // MARK: Exchange

    private struct Written: Decodable { let ids: [String]? }
    private struct Changes: Decodable { struct Change: Decodable { let id: String, at: String, record_id: String }; let changes: [Change] }

    /// Newest first. `seen` is "time id" of the newest change this copy contains.
    @MainActor private func changes() async throws -> [Changes.Change] {
        let since = store.seen?.split(separator: " ").first.map { "?since=\($0)" } ?? ""
        return (try await space("GET", "/changes\(since)") as Changes).changes
    }

    /// Sends the details. The entries they belong to are in poco by now, only subtasks can still hold some up.
    @MainActor private func exchangeDetails() async throws -> (sent: [String], gone: Bool) {
        var sent: [String] = [], gone = false
        // The originals of archived tasks stay on the Mac.
        #if os(macOS)
        try store.release()
        #endif
        // Somebody else may have described the same task meanwhile, and that text must not be lost.
        if try store.pending().new.contains(where: \.kind.single), try await merge() { changed() }
        for file in try store.unuploaded() { try store.uploaded(file.id, as: try await upload(file)) }
        for steps in [true, false] {
            let new = try store.pending().new.filter { ($0.kind == .step) == steps }
            for start in stride(from: 0, to: new.count, by: 200) {
                let part = Array(new[start..<min(start + 200, new.count)])
                let answer: Written = try await space("POST", "/ingest", json: [
                    "collection": Detail.table, "records": try part.map { ["external_id": try store.external($0), "values": $0.values] as [String: Any] },
                ])
                guard let ids = answer.ids, ids.count == part.count else { throw Failure("poco did not confirm the new details.") }
                for (detail, id) in zip(part, ids) { try store.confirm(detail, as: id) }
                sent += ids
            }
        }
        let pending = try store.pending()
        for (now, before) in pending.edited {
            // What a newer Logbook wrote into the row stays there.
            var now = now
            now.data = before.data.merging(now.data) { $1 }
            do {
                let _: Written = try await space("PATCH", "/records/\(Detail.table)/\(now.remote!)", json: ["values": now.values])
                try store.confirm(now, as: now.remote!)
                sent.append(now.remote!)
            } catch Rejected.status(404, _) { gone = true }
        }
        for detail in pending.removed {
            do { let _: Written = try await space("DELETE", "/records/\(Detail.table)/\(detail.remote!)") } catch Rejected.status(404, _) {}
            try store.forget(detail)
            sent.append(detail.remote!)
        }
        return (sent, gone)
    }
    @MainActor private func merge() async throws -> Bool { try store.merge(try await fetch(), details: try await fetchDetails()) }

    /// Sends what poco does not know yet, then fetches the list if somebody else changed it.
    @MainActor private func exchange() async throws {
        try await prepareDetails()
        var sent: [String] = []
        // Projects first, the tasks refer to their record IDs.
        for headings in [true, false] {
            let lines = try store.unsent(headings: headings)
            for start in stride(from: 0, to: lines.count, by: 200) {
                let part = Array(lines[start..<min(start + 200, lines.count)])
                let answer: Written = try await space("POST", "/ingest", json: [
                    "collection": part[0].table, "records": try part.map { ["external_id": try store.external($0), "values": $0.values] as [String: Any] },
                ])
                guard let ids = answer.ids, ids.count == part.count else { throw Failure("poco did not confirm the new tasks.") }
                for (line, id) in zip(part, ids) { try store.confirm(line, as: id) }
                sent += ids
            }
        }
        var gone = false
        for (now, before) in try store.edited() {
            let known = before.values, values = now.values.filter { known[$0.key] != $0.value }
            do {
                let _: Written = try await space("PATCH", "/records/\(now.table)/\(now.remote!)", json: ["values": values])
                try store.confirm(now, as: now.remote!)
                sent.append(now.remote!)
            } catch Rejected.status(404, _) { gone = true } // Deleted in poco. The fetch below removes it here.
        }
        for line in try store.removed() {
            do { let _: Written = try await space("DELETE", "/records/\(line.table)/\(line.remote!)") } catch Rejected.status(404, _) {}
            try store.forget(line)
            sent.append(line.remote!)
        }

        let details = try await exchangeDetails()
        sent += details.sent
        if details.gone { gone = true }

        let seen = store.seen?.split(separator: " ").map(String.init), all = try await changes()
        let news = all.prefix { $0.id != seen?[1] }
        let known = seen != nil && news.count < all.count && news.count <= sent.count && news.allSatisfy { sent.contains($0.record_id) }
        if !known || gone {
            lively = Date()
            if try await merge() { changed() }
            if try store.waiting() > 0 { again = true }
        }
        if let newest = all.first { store.seen = "\(newest.at) \(newest.id)" }
    }

    /// Pages by ID, so a row that is deleted meanwhile cannot push another one out of sight.
    @MainActor private func fetch() async throws -> [String] {
        struct Answer: Decodable { struct Row: Decodable { let list: String, count: Int, last: String? }; let ok: Bool, error: String?, rows: [Row]? }
        var pages: [String] = [], after = ""
        while true {
            let sql = """
                SELECT json_group_array(json_array(id, heading, text, parent, pos, created, done, archived)) AS list, count(*) AS count, max(id) AS last FROM (
                    SELECT id, 1 AS heading, name AS text, NULL AS parent, position AS pos, unixepoch(coalesce(erstellt, _created_at)) AS created, NULL AS done, unixepoch(archiviert) AS archived FROM \(Line.projects) WHERE id > '\(after)'
                    UNION ALL
                    SELECT id, 0, aufgabe, projekt, position, unixepoch(coalesce(erstellt, _created_at)), unixepoch(erledigt), unixepoch(archiviert) FROM \(Line.tasks) WHERE id > '\(after)'
                    ORDER BY id LIMIT 2000)
                """
            let answer: Answer = try await space("POST", "/query", json: ["sql": sql])
            guard answer.ok, let row = answer.rows?.first else { throw Failure("poco cannot read the Logbook tables: \(answer.error ?? "no answer")") }
            pages.append(row.list)
            guard row.count == 2000, let last = row.last, UUID(uuidString: last) != nil else { return pages }
            after = last
        }
    }

    @MainActor private func fetchDetails() async throws -> [String] {
        struct Answer: Decodable { struct Row: Decodable { let list: String, count: Int, last: String? }; let ok: Bool, error: String?, rows: [Row]? }
        var pages: [String] = [], after = ""
        while true {
            let sql = """
                SELECT json_group_array(json_array(id, art, gehoert_zu, text, daten, datei)) AS list, count(*) AS count, max(id) AS last FROM (
                    SELECT id, art, gehoert_zu, text, daten, datei FROM \(Detail.table) WHERE id > '\(after)' ORDER BY id LIMIT 1000)
                """
            let answer: Answer = try await space("POST", "/query", json: ["sql": sql])
            guard answer.ok, let row = answer.rows?.first else { throw Failure("poco cannot read the details: \(answer.error ?? "no answer")") }
            pages.append(row.list)
            guard row.count == 1000, let last = row.last, UUID(uuidString: last) != nil else { return pages }
            after = last
        }
    }

    // MARK: Files

    /// What poco takes as it is. Anything else travels as text and is turned back on arrival.
    private static let types = ["pdf": "application/pdf", "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp", "avif": "image/avif", "txt": "text/plain", "csv": "text/csv", "zip": "application/zip"]
    private static let coded = ".base64"

    /// The reference to the content in poco. Empty if the file is gone, is a package, or is too large.
    @MainActor private func upload(_ file: Attachment) async throws -> String {
        guard file.size <= Self.limit, var data = await Task.detached(operation: { try? Data(contentsOf: file.url) }).value, !data.isEmpty else { return "" }
        var name = file.name, type = Self.types[file.url.pathExtension.lowercased()]
        if type == nil { data = data.base64EncodedData(); name = String(name.prefix(100)) + Self.coded; type = "text/plain" }
        guard data.count <= Self.limit else { return "" }
        do { return try await store(data, type!, name) } catch Rejected.status(let code, _) where [400, 413, 415].contains(code) { return "" }
    }
    @MainActor private func store(_ data: Data, _ type: String, _ name: String) async throws -> String {
        struct Stored: Decodable { let value: String }
        return (try await space("POST", "/images/\(Detail.table)?kind=file", body: (data, type, name)) as Stored).value
    }
    /// What poco takes in one upload, and how much of a file fits into it as text.
    private static let limit = 10 << 20, piece = limit / 4 * 3
    /// Files above this stay on their device.
    static let largest = 100_000_000

    /// Sends large files piece by piece beside the sync. What has arrived is not sent again after a break.
    private func sendLarge() {
        guard grant != nil, !sending, let file = try? store.large(over: Self.piece, upTo: Self.largest).first(where: { !lost.contains($0.id) }) else { return }
        sending = true
        Task { @MainActor in
            var pause = 0.0
            do {
                let count = (Int(file.size) + Self.piece - 1) / Self.piece
                var refs = try store.pieces(file.id)
                for at in 0..<count where refs[at] == nil {
                    // Deleted or archived meanwhile.
                    guard try store.large(over: Self.piece, upTo: Self.largest).contains(where: { $0.id == file.id }) else { throw CancellationError() }
                    leaving[file.id] = Double(at) / Double(count)
                    let data = try await Task.detached {
                        let handle = try FileHandle(forReadingFrom: file.url)
                        defer { try? handle.close() }
                        try handle.seek(toOffset: UInt64(at * Self.piece))
                        return try handle.read(upToCount: Self.piece) ?? Data()
                    }.value
                    guard data.count == min(Self.piece, Int(file.size) - at * Self.piece) else { throw Failure("\(file.name) has changed.") }
                    let ref = try await self.store(data.base64EncodedData(), "text/plain", "\(file.name.prefix(80)).\(at + 1)\(Self.coded)")
                    try store.uploaded(file.id, piece: at, as: ref)
                    refs[at] = ref
                }
                try store.uploaded(file.id, as: (0..<count).map { refs[$0]! }.joined(separator: "\n"))
                sync()
            } catch is URLError { pause = 30 } catch is CancellationError {} catch Rejected.status(500..., _) { pause = 30 } catch { lost.insert(file.id) }
            leaving[file.id] = nil
            sending = false
            if pause > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + pause) { [weak self] in self?.sendLarge() } } else { sendLarge() }
        }
    }
    /// Fetches a large file, on an iPhone only when the user asks for it. After a break it goes on where it was.
    @MainActor func fetch(_ file: Attachment) async throws {
        guard arriving[file.id] == nil, let ref = try store.missing().first(where: { $0.file.id == file.id })?.ref else { return }
        let ids = ref.split(separator: "\n").compactMap(Self.upload), part = file.url.appendingPathExtension("part")
        guard !ids.isEmpty, ids.count == ref.split(separator: "\n").count else { throw Failure("poco does not have this file.") }
        arriving[file.id] = 0
        defer { arriving[file.id] = nil }
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: part.path) { FileManager.default.createFile(atPath: part.path, contents: nil) }
        let handle = try FileHandle(forWritingTo: part)
        defer { try? handle.close() }
        let begun = Int(try handle.seekToEnd()) / Self.piece
        try handle.truncate(atOffset: UInt64(begun * Self.piece))
        for at in begun..<max(begun, ids.count) {
            arriving[file.id] = Double(at) / Double(ids.count)
            guard let data = Data(base64Encoded: try await load("GET", "/images/file/\(ids[at])")) else { throw Failure("\(file.name) is damaged in poco.") }
            try handle.write(contentsOf: data)
        }
        guard try handle.offset() == UInt64(file.size) else {
            try? FileManager.default.removeItem(at: part)
            throw Failure("\(file.name) did not arrive completely. Try again.")
        }
        try FileManager.default.moveItem(at: part, to: file.url)
        #if os(iOS)
        // poco has it, so it needs no place in the backup of the iPhone, and `sweep` may remove it.
        var values = URLResourceValues(), url = file.url
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        #endif
        changed()
    }
    /// The ID in "poco:file:ID/name".
    private static func upload(_ ref: Substring) -> String? {
        guard ref.hasPrefix("poco:file:"), let id = ref.dropFirst("poco:file:".count).split(separator: "/").first.map(String.init), UUID(uuidString: id) != nil else { return nil }
        return id
    }
    /// Fetches the content of files that were added elsewhere, after the list is up to date.
    private func loadFiles() {
        guard grant != nil, !loading else { return }
        loading = true
        Task { @MainActor in
            defer { loading = false }
            for (file, ref) in (try? store.missing()) ?? [] where !lost.contains(file.id) {
                if ref.contains("\n") {
                    #if os(macOS)
                    do { try await fetch(file) } catch is URLError { return } catch { lost.insert(file.id) }
                    #endif
                    continue
                }
                guard let id = Self.upload(Substring(ref)) else { lost.insert(file.id); continue }
                do {
                    var data = try await load("GET", "/images/file/\(id)")
                    if ref.hasSuffix(Self.coded), !file.name.hasSuffix(Self.coded) { data = Data(base64Encoded: data) ?? data }
                    try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: file.url, options: .atomic)
                    changed()
                } catch is URLError { return } catch { lost.insert(file.id) }
            }
        }
    }

    // MARK: HTTP

    private struct Message: Decodable { let error: String?, error_description: String? }
    private enum Rejected: LocalizedError {
        case status(Int, String)
        var errorDescription: String? { if case .status(let code, let text) = self { "poco: \(text) (\(code))" } else { nil } }
    }

    private typealias Body = (data: Data, type: String, name: String)
    @MainActor private func space<T: Decodable>(_ method: String, _ path: String, json: Any? = nil, body: Body? = nil) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await load(method, path, json: json, body: body))
    }
    @MainActor private func load(_ method: String, _ path: String, json: Any? = nil, body: Body? = nil) async throws -> Data {
        guard var now = grant else { throw CancellationError() }
        if now.expires < Date() { now = try await renew(now) }
        do { return try await data(method, "/api/space/\(now.space)\(path)", json: json, body: body, access: now.access) }
        catch Rejected.status(401, _) { return try await data(method, "/api/space/\(now.space)\(path)", json: json, body: body, access: try await renew(now).access) }
    }
    /// A refresh token works once, so requests that run side by side share one renewal.
    @MainActor private func renew(_ old: Grant) async throws -> Grant {
        if let grant, grant.access != old.access { return grant }
        if let renewing { return try await renewing.value }
        let task = Task { @MainActor in try await self.renewed(old) }
        renewing = task
        defer { renewing = nil }
        return try await task.value
    }
    @MainActor private func renewed(_ old: Grant) async throws -> Grant {
        do {
            var new = try await token(["grant_type": "refresh_token", "refresh_token": old.refresh, "client_id": old.client], old.client)
            new.space = old.space
            vault.save(new)
            grant = new
            return new
        } catch Rejected.status(400...401, _) {
            disconnect()
            throw Failure("Signed out of poco. Connect again.")
        }
    }
    @MainActor private func token(_ form: [String: String], _ client: String) async throws -> Grant {
        struct Token: Decodable { let access_token: String, refresh_token: String, expires_in: Double }
        let token: Token = try await send("POST", "/api/auth/oauth2/token", form: form)
        return Grant(client: client, access: token.access_token, refresh: token.refresh_token, expires: Date(timeIntervalSinceNow: token.expires_in - 60))
    }
    @MainActor private func send<T: Decodable>(_ method: String, _ path: String, json: Any? = nil, form: [String: String]? = nil, access: String? = nil) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await data(method, path, json: json, form: form, access: access))
    }
    @MainActor private func data(_ method: String, _ path: String, json: Any? = nil, form: [String: String]? = nil, body: Body? = nil, access: String? = nil) async throws -> Data {
        var request = URLRequest(url: URL(string: path, relativeTo: Self.base)!, timeoutInterval: body == nil ? 20 : 120)
        request.httpMethod = method
        if let access { request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization") }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        } else if let form {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let plain = CharacterSet.alphanumerics.intersection(.init(charactersIn: "\u{0}"..."\u{7F}")).union(.init(charactersIn: "-._~"))
            request.httpBody = Data(form.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: plain)!)" }.joined(separator: "&").utf8)
        } else if let body {
            request.setValue(body.type, forHTTPHeaderField: "Content-Type")
            request.setValue(body.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics), forHTTPHeaderField: "x-file-name")
            request.httpBody = body.data
        }
        let (data, response) = try await Self.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard 200..<300 ~= status else {
            let message = try? JSONDecoder().decode(Message.self, from: data)
            throw Rejected.status(status, message?.error_description ?? message?.error ?? "no answer")
        }
        return data
    }
    /// Keeps neither cookies nor answers on disk.
    private static let session = URLSession(configuration: .ephemeral)

    private static func random() -> String { base64(Data(SymmetricKey(size: .bits256).withUnsafeBytes(Array.init))) }
    private static func base64(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// Waits on this Mac for the browser to come back with the code.
private final class Loopback {
    private var listener: NWListener?, started: CheckedContinuation<UInt16, Error>?, waiting: CheckedContinuation<String, Error>?, state = ""

    @MainActor func start() async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        return try await withCheckedThrowingContinuation { continuation in
            started = continuation
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, let started = self.started else { return }
                switch state {
                case .ready: self.started = nil; started.resume(returning: listener.port!.rawValue)
                case .failed(let error): self.started = nil; started.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .main)
        }
    }
    @MainActor func answer(to state: String) async throws -> String {
        self.state = state
        return try await withCheckedThrowingContinuation { waiting = $0 }
    }
    func stop() {
        listener?.cancel()
        listener = nil
        started?.resume(throwing: CancellationError()); started = nil
        waiting?.resume(throwing: CancellationError()); waiting = nil
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            let target = String(decoding: data ?? Data(), as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let query = Dictionary((URLComponents(string: target)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
            // Anything without our state, such as a request for an icon, is not the answer.
            let ours = self?.waiting != nil && query["state"] == self?.state && (query["code"] ?? query["error"]) != nil
            let text = !ours ? "Not found" : query["code"] != nil ? "Logbook is connected. You can close this tab." : "Logbook was not connected. You can close this tab."
            let page = "<!doctype html><meta charset=utf-8><meta name=color-scheme content='light dark'><title>Logbook</title><body style='font:17px system-ui;display:grid;place-items:center;height:90vh'>\(text)"
            let head = "HTTP/1.1 \(ours ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data((head + page).utf8), completion: .contentProcessed { _ in
                connection.cancel()
                guard ours, let self, let waiting = self.waiting else { return }
                self.waiting = nil
                if let code = query["code"] { waiting.resume(returning: code) } else { waiting.resume(throwing: Failure("The connection was declined in poco.")) }
            })
        }
    }
}
