import AppKit
/// 250 groups, with the drawn WeChat as slow as the real one: many <seconds> <messages per second> <seconds between two @> <@ at once at the end> [list]
/// "list" gives the groups one by one, as versions before 0.1.18 need them.
@main struct Main { static func main() throws {
    let a = CommandLine.arguments, long = Double(a[1])!, rate = Double(a[2])!, every = Double(a[3])!, burst = Int(a[4])!
    let key = FileManager.default.temporaryDirectory.appendingPathComponent("k\(getpid())"); try "real".write(to: key, atomically: true, encoding: .utf8)
    var g = SystemRandomNumberGenerator()
    func name(_ i: Int) -> String { String(format: "CN%03d有甲项有乙项分部", 100 + i) }
    let s = Sim((0..<250).map { i in .init(name: name(i), msgs: msgs(8), time: i < 120 ? "12:30" : i < 180 ? "昨天" : "12/20", pinned: i < 5) }); s.order = Array(0..<250); s.real = true; s.H = 1299; s.rowH = 55; s.trace = a.last == "trace"
    // Everything arrives while a picture is taken, so on the queue that also reads the drawing.
    let t0 = Date(); var last = t0, nextAt = t0.addingTimeInterval(25), n = 100, asked: [(id: Int, chat: Int, at: Date)] = [], owed = 0.0, over = false
    func clock() -> String { let m = 12 * 60 + 31 + Int(Date().timeIntervalSince(t0) / 60); return String(format: "%d:%02d", m / 60, m % 60) }
    func ask(_ i: Int) { n += 1; s.arrive(i, "@冒冒第\(n)号几点开门"); if s.open != i { s.chats[i].called = true }; s.raise(i, clock()); asked.append((n, i, Date())); s.say("@ \(n) in \(s.chats[i].name)") }
    s.onShot = { s in
        let now = Date(), dt = now.timeIntervalSince(last); last = now
        guard now.timeIntervalSince(t0) < long else { if !over { over = true; for i in (5..<250).shuffled().prefix(burst) { ask(i) } }; return }
        owed += dt * rate
        while owed >= 1 { owed -= 1; let i = Int.random(in: 0..<250, using: &g); s.arrive(i, "闲聊\(Int.random(in: 1000...9999))"); s.raise(i, clock()) }
        if now > nextAt { nextAt = now.addingTimeInterval(every); ask(Int.random(in: 5..<250, using: &g)) }
    }
    let m = Assistant(keyFile: key); m.groups = a.last == "list" ? (0..<250).map { String(name($0).prefix(5)) }.joined(separator: "，") : "CN*"; m.auto = true; m.when = .at; m.about = "昵称是“冒冒”"
    _ = Screen(try s.shot(), scale: 2).rows; m.connect(s, scale: 2); m.start()
    var when: [Int: Date] = [:], k = 0
    func answered() -> Int { while k < s.sent.count { let r = s.sent[k].1; for q in asked where r.contains("\(q.id)") && s.sent[k].0 == s.chats[q.chat].name { if when[q.id] == nil { when[q.id] = Date() } else { fails += 1; print("TWICE", q.id) } }; k += 1 }; return when.count }
    let end = t0.addingTimeInterval(long + 60 + Double(burst) * 9)
    while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)); if over, answered() == asked.count { break }; _ = answered() }
    m.stop(); spinDown()
    func show(_ t: String, _ l: ArraySlice<(id: Int, chat: Int, at: Date)>) {
        let d = l.compactMap { q in when[q.id].map { $0.timeIntervalSince(q.at) } }.sorted()
        print(t, "\(d.count) of \(l.count) answered", d.isEmpty ? "" : String(format: "middle %.0f s, slowest %.0f s", d[d.count / 2], d.last!))
        for q in l where when[q.id] == nil { print("  MISSED", q.id, s.chats[q.chat].name, "after", Int(q.at.timeIntervalSince(t0)), "called", s.chats[q.chat].called, "row", s.order!.firstIndex(of: q.chat)!) }
    }
    let one = asked.count - burst
    show("one by one:", asked[..<one]); show("at once:", asked[one...])
    print("opened \(s.visits.count) chats for \(asked.count) @;", "wrong group:", s.sent.count - when.count, "|", m.log.filter { !$0.contains("自动发送") }.prefix(5))
    print(fails == 0 && when.count == asked.count ? "ALL OK" : "FAILED")
    try? FileManager.default.removeItem(at: key); UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix("reply.") }.forEach(UserDefaults.standard.removeObject)
    func spinDown() { RunLoop.main.run(until: Date().addingTimeInterval(2)) }
} }
