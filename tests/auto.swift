import AppKit
/// The whole assistant against the drawn WeChat and the stand-in for DeepSeek.
@main struct Main { static func main() throws {
    let key = FileManager.default.temporaryDirectory.appendingPathComponent("k\(getpid())"); try (CommandLine.arguments[1] == "slow" ? "slow" : "auto").write(to: key, atomically: true, encoding: .utf8)
    let s = Sim([.init(name: "其他群", msgs: msgs(5), unread: 2), .init(name: "CN001测试", msgs: msgs(30), unread: 3), .init(name: "CN002测试", msgs: msgs(6))])
    let m = Assistant(keyFile: nil); ok(!m.hasKey, "opened too early: no key yet"); m.load(key); ok(m.hasKey, "  key found once the machine starts")
    m.groups = "CN001\nCN002"; m.auto = false; m.autoAll = false; m.when = .chat; var busy = false; m.personBusy = { busy }
    func spin(_ n: Double, _ until: () -> Bool = { false }) { let e = Date().addingTimeInterval(n); while Date() < e, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } }
    let mode = CommandLine.arguments[1]
    s.chats[1].msgs.append(("你们在吗", false)); m.connect(s, scale: 2)
    if mode != "off" { m.auto = true }
    if mode == "at" { m.when = .at; m.web = false }
    _ = Screen(try s.shot(), scale: 2).title // the recogniser needs a while the first time
    let t0 = Date(); m.start()
    switch mode {
    case "off":
        spin(25) { !m.drafts.isEmpty }; ok(m.drafts.count == 1 && s.sent.isEmpty, "auto off: a draft, nothing sent", (m.drafts, s.sent, m.status, m.log))
        spin(7); ok(s.sent.isEmpty, "  still nothing sent"); if let d = m.drafts.first { m.send(d) }; spin(12) { !s.sent.isEmpty }; ok(s.sent.count == 1, "  sent on click", m.log)
    case "basic":
        spin(25) { !s.sent.isEmpty }; ok(s.sent.count == 1 && s.sent[0].0 == "CN001测试", "auto on: sent by itself", (s.sent, m.log, m.status)); print(String(format: "     first answer after %.0fs", Date().timeIntervalSince(t0)))
        spin(8); ok(s.sent.count == 1, "own message is not answered", s.sent)
        s.arrive(1, "那今天能来吗"); let t = Date(); spin(30) { s.sent.count == 2 }; ok(s.sent.count == 2, "next message answered", (s.sent, m.log)); print(String(format: "     after %.0fs (at least 2 s apart)", Date().timeIntervalSince(t)))
        // Several people at once, one of them about money: each gets its own answer, the money one none.
        let had = s.sent.count; for t in ["@冒冒今天星期几", "@冒冒帮我退款吧", "@冒冒吃饭了没有", "@冒冒明天来不来"] { s.arrive(1, t) }; let t2 = Date()
        spin(40) { s.sent.count == had + 3 }; print(String(format: "     three answers after %.0fs", Date().timeIntervalSince(t2))); spin(10)
        ok(s.sent.dropFirst(had).map(\.1) == ["回复今天星期几", "回复吃饭了没有", "回复明天来不来"], "every mention answered once, in order, sensitive left out", (s.sent, m.log))
        let h2 = s.sent.count; s.arrive(1, "@冒冒南京天气怎么样"); s.arrive(1, "@冒冒查不到的天气"); spin(30) { s.sent.count == h2 + 2 }; spin(4)
        ok(s.sent.dropFirst(h2).map(\.1) == ["南京今天阴， 0 到 10 度，不下雨", DeepSeek.nothing], "weather: looked up first; says so when nothing is found", (s.sent.dropFirst(h2), m.log.first ?? ""))
        let d = m.stats.total(.today); ok(d.sent == s.sent.count && d.groups["CN001测试"] == s.sent.count && d.ignored == 1 && d.looked == 2 && d.mentions == 6 && d.average != nil && Stats.load().total(.all).sent == d.sent, "numbers add up and are kept", d)
        let h3 = s.sent.count; s.arrive(1, "[pic]"); s.arrive(1, "@冒冒看图"); spin(30) { s.sent.count > h3 }; spin(4)
        ok(s.sent.dropFirst(h3).map(\.1) == ["看清了"] && s.opened == ["[pic]"] && s.viewer == nil, "picture asked about: opened, then answered once", (s.sent.dropFirst(h3), s.opened, m.log.first ?? ""))
        ok(s.chats[0].unread == 2, "a group not on the list untouched")
    case "held":
        spin(25) { !s.sent.isEmpty }; spin(3)
        s.arrive(1, "那我要退款"); spin(20) { m.log.first?.contains("已忽略") ?? false }; spin(6); ok(s.sent.count == 1 && m.drafts.isEmpty && m.log.first?.contains("已忽略") == true, "sensitive: ignored", (s.sent, m.drafts))
        s.arrive(2, "@冒冒发个网址"); spin(20) { m.drafts.count == 1 }; spin(6); ok(s.sent.count == 1 && m.drafts.count == 1, "link in the answer: waits", (s.sent, m.drafts.map(\.reply)))
        if let d = m.drafts.first { m.ignore(d) }
        busy = true; s.arrive(2, "在不在呀"); spin(8); ok(s.sent.count == 1, "person at the window: hands off"); busy = false
        spin(25) { s.sent.count == 2 }; ok(s.sent.count == 2 && s.sent.last?.0 == "CN002测试", "  goes on afterwards, in the right group", (s.sent, m.log))
        spin(4); ok(!m.drafts.contains { $0.quote.contains("网址") }, "ignored by the user: not proposed again", m.drafts.map(\.quote))
        let h = s.sent.count; s.arrive(2, "@冒冒催表格"); spin(20) { s.sent.count == h + 1 }; spin(4); ok(s.sent.last?.1 == "这个我发不了" && m.drafts.isEmpty, "a promise: written again, honestly", (s.sent, m.drafts.map(\.reply)))
        s.arrive(2, "@冒冒嘴硬的表格"); spin(20) { m.drafts.count == 1 }; spin(5); ok(s.sent.count == h + 1 && m.drafts.first?.note.contains("做不到") == true, "  promised again: waits for the user", (s.sent, m.drafts.map(\.note), m.log.first ?? ""))
        if let d = m.drafts.first { m.ignore(d) }
        m.stop(); s.arrive(2, "还在吗"); spin(8); ok(s.sent.count == h + 1, "stopped: nothing more")
    case "slow": // the first request never ends, it only sends blanks
        DeepSeek.patience = (3, 0, 4)
        spin(30) { !s.sent.isEmpty }; let t = Date().timeIntervalSince(t0); ok(s.sent.count == 1 && t < 25, "DeepSeek hangs: asked again, answered", (s.sent, t, m.status, m.log)); print(String(format: "     after %.0fs", t))
        s.arrive(1, "@冒冒吃了没"); spin(20) { s.sent.count == 2 }; ok(s.sent.last?.1 == "回复吃了没", "  the next @ too", (s.sent, m.status))
        spin(4); let had = s.sent.count, t3 = Date(); s.arrive(1, "@冒冒卡住"); spin(20) { s.sent.count > had }; let d3 = Date().timeIntervalSince(t3); ok(s.sent.last?.1 == "回复卡住" && d3 < 12, "  hangs in a running conversation: asked again soon", (s.sent, d3)); print(String(format: "     after %.0fs", d3))
    case "at":
        m.about = "用户的昵称是“冒冒”。"
        spin(8); s.arrive(1, "晚上吃什么"); spin(6); ok(s.sent.isEmpty && m.stats.total(.today).tokens == 0 && s.visits.isEmpty && s.chats[1].unread == 4, "only @: a chat without one is not opened and stays unread", (s.sent, s.visits, m.stats.days))
        s.arrive(1, "@冒冒吃了没"); spin(20) { !s.sent.isEmpty }; spin(4); ok(s.sent.map(\.1) == ["回复吃了没"], "  the @ is", (s.sent, m.log))
        s.arrive(1, "晚上吃什么"); let tk4 = m.stats.total(.today).tokens; spin(6); ok(s.sent.count == 1 && m.stats.total(.today).tokens == tk4 && (m.stats.total(.today).skipped ?? 0) >= 1, "  others in the open chat are not, DeepSeek not asked", (s.sent, m.stats.days))
        s.arrive(1, "@冒冒南京天气"); spin(20) { s.sent.count == 2 }; ok(s.sent.last?.1 == "不清楚" && m.stats.total(.today).looked == 0, "web off: nothing looked up", (s.sent, m.log))
        spin(5); let tk0 = m.stats.total(.today).tokens, n0 = s.sent.count; s.arrive(1, "@胖De.冒烟 你的bot能识图不"); spin(7); ok(s.sent.count == n0 && m.stats.total(.today).tokens == tk0, "  @ for somebody else: not answered, not asked", s.sent)
        let tk = m.stats.total(.today).tokens; s.arrive(1, "都散了吧"); spin(7); ok(m.stats.total(.today).tokens == tk, "  an answered @ still on the screen: not asked again", m.stats.days)
        // Somebody who was answered goes on without an @.
        let h1 = s.sent.count; s.arrive(1, "老王同学|@冒冒几点开门"); spin(20) { s.sent.count > h1 }; spin(3); ok(s.sent.last?.1 == "回复几点开门", "an @ by 老王同学", s.sent.last ?? ("", ""))
        s.arrive(1, "老王同学|那周末开不开"); spin(20) { s.sent.count > h1 + 1 }; spin(4); ok(s.sent.dropFirst(h1 + 1).map { $0.1.replacingOccurrences(of: " ", with: "") } == ["回复那周末开不开"], "  the same person goes on: answered once", (s.sent.dropFirst(h1), m.log.first ?? ""))
        s.arrive(1, "老李|周末去哪玩"); spin(8); ok(s.sent.count == h1 + 2, "  somebody else is not", (s.sent.last ?? ("", ""), m.log.first ?? ""))
        s.arrive(2, "老王同学|这边开门吗"); spin(8); ok(s.sent.count == h1 + 2, "  nor the same person in another group", s.sent.last ?? ("", ""))
        s.arrive(1, "老王同学|@胖De.冒烟 你来不来"); spin(8); ok(s.sent.count == h1 + 2, "  nor when they turn to somebody else with an @", s.sent.last ?? ("", ""))
        m.goesOn = false; let tk5 = m.stats.total(.today).tokens; s.arrive(1, "老王同学|停车方便吗"); spin(8); ok(s.sent.count == h1 + 2 && m.stats.total(.today).tokens == tk5, "  switched off: not answered, not asked", s.sent.last ?? ("", "")); m.goesOn = true
        m.minutes = 0; ok(m.minutes == 1, "  at least a minute", m.minutes); m.minutes = 500; ok(m.minutes == 60 && UserDefaults.standard.integer(forKey: "reply.followMinutes") == 60, "  at most an hour, and kept", m.minutes); m.minutes = 1
        Assistant.minute = 1; s.arrive(1, "老王同学|@冒冒有停车位吗"); spin(20) { s.sent.count > h1 + 2 }; spin(5); let tk2 = m.stats.total(.today).tokens
        s.arrive(1, "老王同学|收费不收费"); spin(8); ok(s.sent.count == h1 + 3 && m.stats.total(.today).tokens == tk2, "  nor after the time is over, and DeepSeek is not asked", (s.sent.last ?? ("", ""), m.log.first ?? ""))
        let old = try! JSONDecoder().decode(Stats.self, from: #"{"days":{"2026-12-29":{"held":0,"passed":25,"sent":7,"timed":7,"ignored":0,"looked":0,"seconds":88.7,"tokens":129505,"mentions":4,"groups":{"示例群":7}}}}"#.data(using: .utf8)!); ok(old.days["2026-12-29"]?.sent == 7, "  numbers from before are kept")
    default: // something new keeps coming
        var c = 0; s.onShot = { c += 1; if c % 5 == 0, $0.chats[1].msgs.count < 60 { $0.arrive(1, "热闹的群\(c)") } }
        spin(50) { s.sent.count >= 1 }; ok(s.sent.count >= 1, "busy group: still gets an answer", m.log); print(String(format: "     after %.0fs", Date().timeIntervalSince(t0)))
    }
    m.stop(); try? FileManager.default.removeItem(at: key); for k in ["on", "auto", "autoAll", "when", "web", "stats", "groups", "about", "follow", "followMinutes"] { UserDefaults.standard.removeObject(forKey: "reply." + k) }
    print(fails == 0 ? "ALL OK" : "\(fails) FAILED")
} }
