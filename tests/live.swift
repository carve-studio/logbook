import Foundation

let live1 = NSTemporaryDirectory() + "logbook-live1-\(getpid())/list.sqlite3", live2 = NSTemporaryDirectory() + "logbook-live2-\(getpid())/list.sqlite3"

private final class Box<T>: @unchecked Sendable { var value: T; init(_ value: T) { self.value = value } }

/// Stands in for the browser and for other programs that use the same account.
private func request(_ method: String, _ path: String, _ body: Any? = nil, _ token: String = "", follow: Bool = true) -> (json: [String: Any], location: String?) {
    final class Stay: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    var request = URLRequest(url: URL(string: path, relativeTo: Poco.base)!)
    request.httpMethod = method
    if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let body { request.setValue("application/json", forHTTPHeaderField: "Accept"); request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.httpBody = try! JSONSerialization.data(withJSONObject: body) }
    let result = Box<([String: Any], String?)?>(nil), done = DispatchSemaphore(value: 0)
    URLSession(configuration: .ephemeral, delegate: follow ? nil : Stay(), delegateQueue: nil).dataTask(with: request) { data, response, error in
        let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let answer = (json ?? ["failed": error?.localizedDescription ?? ""], (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"))
        result.value = answer
        done.signal()
    }.resume()
    done.wait()
    return result.value!
}

func live() throws {
    let user = request("POST", "/api/auth/signup", ["email": "logbook-\(UUID().uuidString)@test.invalid", "password": "geheim123"]).json["token"] as! String
    let space = ((request("GET", "/api/me", nil, user).json["spaces"] as! [[String: Any]])[0]["id"]) as! String
    func rows(_ sql: String) -> [[String: Any]] { request("POST", "/api/space/\(space)/query", ["sql": sql], user).json["rows"] as? [[String: Any]] ?? [] }
    func tasks() -> String { rows("SELECT a.aufgabe || coalesce('@' || p.name, '') || iif(a.erledigt IS NULL, '', ' x') AS t FROM logbook_aufgaben a LEFT JOIN logbook_projekte p ON p.id = a.projekt ORDER BY a.position").map { $0["t"] as! String }.joined(separator: ", ") }
    func settle(_ poco: Poco, _ seconds: Double = 15) {
        let end = Date(timeIntervalSinceNow: seconds)
        repeat { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) } while (poco.state == .connecting || poco.state == .syncing) && Date() < end
    }
    func client(_ path: String) throws -> (Store, Poco, Box<Grant?>) {
        let store = try Store(path), kept = Box<Grant?>(nil)
        let poco = Poco(store, Vault(load: { kept.value }, save: { kept.value = $0 }))
        poco.open = { page in
            // Off the main thread, which has to answer the last request itself.
            DispatchQueue.global().async {
                let consent = request("GET", page.absoluteString, nil, user, follow: false).location!
                let query = "?" + consent.split(separator: "?", maxSplits: 1)[1]
                let back = request("POST", "/api/auth/oauth2/consent", ["accept": true, "oauth_query": query], user).json["url"] as! String
                _ = request("GET", back)
            }
        }
        return (store, poco, kept)
    }

    let (mine, poco, kept) = try client(live1)
    let web = try mine.add("Web", heading: true)
    _ = try mine.add("Inbox \"1\" ü 100%")
    let header = try mine.add("Header", to: web)
    poco.connect(); settle(poco)
    check({ if case .synced = poco.state { true } else { false } }(), "connects through the browser: \(poco.state)")
    check(tasks() == "Inbox \"1\" ü 100%, Header@Web" && (try! mine.waiting()) == 0, "the list is in poco: \(tasks())")

    try mine.toggle(header); try mine.move(header, to: nil); poco.sync(); settle(poco)
    check(tasks() == "Inbox \"1\" ü 100%, Header x", "a tick and a move arrive: \(tasks())")
    try mine.undo(); poco.sync(); settle(poco)
    check(tasks() == "Inbox \"1\" ü 100%, Header@Web x", "undo arrives")

    mine.wrote = { poco.syncSoon() }
    let typed = Date(), post = try mine.add("Post")
    while !tasks().contains("Post") && -typed.timeIntervalSinceNow < 10 { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }
    check(tasks().contains("Post"), "a change is saved by itself after \(Int(-typed.timeIntervalSinceNow * 1000)) ms")
    mine.wrote = {}
    settle(poco); try mine.delete(post); poco.sync(); settle(poco)

    let (second, other, _) = try client(live2)
    _ = try second.add("From the second Mac")
    other.connect(); settle(other)
    check(Set(try second.open().map(\.text)) == ["Web", "Inbox \"1\" ü 100%", "Header", "From the second Mac"], "a second Mac gets the list and adds its own")
    poco.sync(); settle(poco)
    check(try mine.open().contains { $0.text == "From the second Mac" }, "the first Mac gets it")
    check(rows("SELECT name FROM logbook_projekte").count == 1, "the tables exist once")

    let id = rows("SELECT id FROM logbook_aufgaben WHERE aufgabe = 'Header'")[0]["id"] as! String
    _ = request("PATCH", "/api/space/\(space)/records/logbook_aufgaben/\(id)", ["values": ["aufgabe": "Header bigger"]], user)
    try mine.toggle(header); poco.sync(); settle(poco)
    check(try mine.item(header).text == "Header bigger" && mine.item(header).done == nil && tasks().hasSuffix("Header bigger@Web"), "edits on both sides survive: \(tasks())")
    _ = request("POST", "/api/space/\(space)/records", ["collection": "logbook_aufgaben", "values": ["aufgabe": "Typed in poco"]], user)
    poco.sync(); settle(poco)
    check(try mine.open().last?.text == "Typed in poco" && rows("SELECT 1 FROM logbook_aufgaben WHERE position IS NULL").isEmpty, "a task typed in poco appears and gets a position")

    _ = request("DELETE", "/api/space/\(space)/records/logbook_aufgaben/\(id)", nil, user)
    try mine.edit(header, "Too late"); poco.sync(); settle(poco)
    check(!(try mine.open().contains { $0.id == header }) && !tasks().contains("Too late"), "deleted in poco wins over an edit here")
    try mine.delete(web); poco.sync(); settle(poco)
    check(rows("SELECT name FROM logbook_projekte").isEmpty, "a deletion here arrives")

    // Everything that belongs to a task, between two devices that only watch.
    for timer in [poco, other] { timer.watched = { true } }
    let trip = try mine.add("Trip", heading: true), pack = try mine.add("Pack", to: trip), socks = try mine.add("Socks", under: pack)
    try mine.describe(pack, "Not too much"); try mine.describe(socks, "The warm ones"); try mine.draw(trip, "Bag"); try mine.book(pack, 90_000, 93_600)
    let source = URL(fileURLWithPath: NSTemporaryDirectory() + "live-\(getpid()).md"), photo = source.deletingPathExtension().appendingPathExtension("png")
    let bytes = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    try "# Größe\n".write(to: source, atomically: true, encoding: .utf8); try bytes.write(to: photo)
    try mine.attach([source, photo], to: pack)
    let code = try mine.listen(pack)
    try mine.report(code, .question, "How many?", as: "claude")
    poco.sync(); settle(poco)
    check(try mine.waiting() == 0 && rows("SELECT id FROM logbook_details").count == 9, "all details are in poco: \(rows("SELECT art FROM logbook_details").count), \(poco.state)")
    func wait(_ what: String, _ seconds: Double = 8, _ ok: () throws -> Bool) rethrows {
        let began = Date()
        while try !ok(), -began.timeIntervalSinceNow < seconds { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }
        check(try ok(), "\(what), \(Int(-began.timeIntervalSinceNow * 1000)) ms")
    }
    other.start(); poco.start()
    second.wrote = { other.syncSoon() }; mine.wrote = { poco.syncSoon() }
    func bag() throws -> Int64 { try second.open().first { $0.text == "Pack" }?.id ?? 0 }
    try wait("the other device has files with the same content") {
        let files = try second.files()[try bag()] ?? []
        return files.count == 2 && files.allSatisfy { file in (try? Data(contentsOf: file.url)) == (file.name.hasSuffix("md") ? Data("# Größe\n".utf8) : bytes) }
    }
    check(try second.notes()[try bag()] == "Not too much" && second.steps(try bag()).map(\.text) == ["Socks"] && second.icons().values.contains("Bag") && second.blocks()[try bag()]?.count == 1, "and everything else")
    let film = source.deletingPathExtension().appendingPathExtension("mp4"), huge = source.deletingPathExtension().appendingPathExtension("mov")
    let frames = Data((0..<18_000_000).map { UInt8(truncatingIfNeeded: $0 &* 131 ^ $0 >> 9) })
    try frames.write(to: film)
    try Data(count: 100_000_001).write(to: huge)
    try mine.attach([film, huge], to: pack)
    try wait("a large file arrives whole", 30) { try second.files()[try bag()]?.contains { $0.name.hasSuffix("mp4") && (try? Data(contentsOf: $0.url)) == frames } == true }
    func large(_ type: String) -> [String: Any] { rows("SELECT datei, json_array_length(daten, '$.parts') AS n FROM logbook_details WHERE text LIKE '%.\(type)'").first ?? [:] }
    check(try mine.numbers("SELECT count(*) FROM piece") == [0] && mine.waiting() == 0 && large("mp4")["n"] as? Int == 3, "it went in three pieces")
    check(large("mov")["datei"] is NSNull && (try! second.missing().isEmpty) && (try! second.files()[try! bag()]!.contains { $0.name.hasSuffix("mov") }), "a file over 100 MB shows only its name")
    let copy = try second.files()[try bag()]!.first { $0.name.hasSuffix("mp4") }!
    other.watched = { false }
    try FileManager.default.removeItem(at: copy.url)
    try frames.prefix(10_000_000).write(to: copy.url.appendingPathExtension("part"))
    let whole = Box(false)
    Task { @MainActor in try? await other.fetch(copy); whole.value = true }
    try wait("a broken load goes on where it was") { try whole.value && Data(contentsOf: copy.url) == frames }
    other.watched = { true }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
    try second.toggle(try second.steps(try bag())[0].id)
    try wait("a subtask ticked there is ticked here") { try mine.item(socks).done != nil }
    try second.answer(try bag(), "Three pairs")
    try wait("an answer there reaches the agent here") { try mine.answer(for: code) == "Three pairs" }
    try mine.describe(pack, "Even less")
    try wait("a new description here shows there") { try second.notes()[try bag()] == "Even less" }
    // The other device takes no part in this, it would release its copies too.
    other.watched = { false }
    let day = mine.clock, held = { rows("SELECT id FROM logbook_details WHERE art = 'file' AND datei IS NOT NULL").count }
    try mine.toggle(pack); try mine.archive(); settle(poco)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
    check(held() == 3, "poco keeps the files on the day of archiving: \(held())")
    mine.clock = { Date(timeIntervalSinceNow: 90_000) }
    poco.sync()
    try wait("then it lets go of them") { try held() == 0 && mine.waiting() == 0 }
    check(try mine.files()[pack]!.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } && mine.numbers("SELECT count(*) FROM upload WHERE ref <> ''") == [0], "and they stay here")
    try mine.toggle(pack)
    try wait("a task that comes back brings its files", 30) { try held() == 3 && mine.waiting() == 0 && large("mp4")["n"] as? Int == 3 }
    mine.clock = day; other.watched = { true }
    try mine.delete(pack)
    try wait("a deleted task takes its details along") { rows("SELECT id FROM logbook_details WHERE art <> 'icon'").isEmpty }
    mine.wrote = {}; second.wrote = {}
    for timer in [poco, other] { timer.watched = { false } }
    try mine.delete(trip); settle(poco); poco.sync(); settle(poco); settle(other)

    kept.value!.access = "expired"
    let again = Poco(mine, Vault(load: { kept.value }, save: { kept.value = $0 })), refresh = kept.value!.refresh
    again.start(); settle(again, 1); settle(again)
    check(kept.value?.refresh != nil && kept.value?.refresh != refresh, "an expired access renews itself")

    for number in 1...2300 { try mine.add("Bulk \(number)") }
    let began = Date()
    again.sync(); settle(again, 60)
    check(rows("SELECT count(*) AS n FROM logbook_aufgaben")[0]["n"] as? Int == (try! mine.open().count), "2300 tasks arrive in \(String(format: "%.1f", -began.timeIntervalSinceNow)) s: \(again.state)")
    other.sync(); settle(other, 60)
    check(try second.open().count == mine.open().count, "and come back over several pages: \(other.state)")
    try mine.toggle(try mine.open()[0].id)
    let tick = Date()
    again.sync(); settle(again)
    print("      one tick with 2300 tasks: \(Int(-tick.timeIntervalSinceNow * 1000)) ms")

    kept.value!.access = "expired"; kept.value!.refresh = "revoked"
    let out = Poco(mine, Vault(load: { kept.value }, save: { kept.value = $0 })), count = try mine.open().count
    out.start(); settle(out, 1); settle(out)
    check(out.state == .failed("Signed out of poco. Connect again.") && kept.value == nil && (try! mine.open().count) == count, "a revoked access signs out and keeps the list: \(out.state)")
}
