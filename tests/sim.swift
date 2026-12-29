import AppKit
import Vision
struct Problem: LocalizedError { let t: String; init(_ s: String) { t = s }; var errorDescription: String? { t } }
@main struct Main { static func main() throws {
    func run(_ r: Reader, _ w: [String]) -> (got: [Reader.Chat], err: String?) { var g: [Reader.Chat] = []; do { try r.fresh(w) { g.append($0) }; return (g, nil) } catch { return (g, error.localizedDescription) } }
    let only = CommandLine.arguments.dropFirst().first
    func has(_ c: Reader.Chat?, _ r: ClosedRange<Int>) -> Bool { r.allSatisfy { (c?.text ?? "").contains("\($0)") } }
    for notch in [20.0, 37, 100, 160, 300] where only == nil || only == "\(Int(notch))" {
        let s = Sim([.init(name: "其他群", msgs: msgs(5)), .init(name: "CN001测试", msgs: msgs(60), unread: 45)]); s.notch = notch
        let r = Reader(s, scale: 2), z = run(r, ["CN001"])
        let low = (1000...1059).first { (z.got.first?.text ?? "").contains("\($0)") } ?? 0
        ok(z.got.count == 1 && has(z.got.first, 1040...1059) && low >= 1033 && z.got[0].first && (notch == 300 || !z.got[0].partial), "notch \(Int(notch)): first visit reads about 20 of 45 new", (z.err ?? "", low, z.got.first?.images.count ?? 0))
        for i in 0..<20 { s.arrive(1, "消息编号\(1060 + i)") }
        let t = Date(), a = run(r, ["CN001"])
        ok(a.got.count == 1 && has(a.got.first, 1060...1079) && !a.got[0].first && (notch == 300 || !a.got[0].partial), "  20 new, all read", (a.err ?? "", a.got.first?.images.count ?? 0, a.got.first?.text ?? ""))
        ok(s.chats[1].off == 0, "  back at the newest"); print("     pages", a.got.first?.images.count ?? 0, "shots", s.shots, String(format: "%.0fs", Date().timeIntervalSince(t)))
        ok(run(r, ["CN001"]).got.isEmpty && run(r, ["CN001"]).got.isEmpty, "  nothing new: silent twice")
        let nums = a.got.first.map { c in c.text.components(separatedBy: "第").dropFirst().map { $0.components(separatedBy: "\n").compactMap { l in Int(l.filter(\.isNumber).suffix(4)) }.filter { $0 >= 1000 } } } ?? []
        ok(zip(nums, nums.dropFirst()).allSatisfy { ($0.max() ?? 0) + 1 >= ($1.min() ?? 9999) }, "  no gap between screens", nums)
        if notch != 100 { continue }
        s.chats[1].off = 500; ok(run(r, ["CN001"]).got.isEmpty && s.chats[1].off == 0, "person scrolled up: not a new message")
        s.panel = true; let p = run(r, ["CN001"]); ok(p.got.isEmpty && p.err?.contains("资料栏") == true, "side panel open: waits", p.err ?? "nil")
        s.panel = false; ok(run(r, ["CN001"]).got.isEmpty, "panel closed again: silent")
        for i in 0..<12 { s.arrive(1, "追加编号\(2000 + i)") }
        let b = run(r, ["CN001"]); ok(b.got.count == 1 && has(b.got.first, 2000...2011), "12 arrive in the open chat: all read", (b.err ?? "", b.got.first?.text ?? "")); print("     pages", b.got.first?.images.count ?? 0)
        print("     tail before", b.got.first?.mark.lines.suffix(4) ?? []); s.arrive(1, "好"); print("     now", Screen(try s.shot(), scale: 2).mark.lines.suffix(6), Screen(try s.shot(), scale: 2).waiting ?? -1); let o = run(r, ["CN001"]); ok(o.got.count == 1 && o.got[0].images.count == 1, "one short new message noticed, without scrolling", o.got.first?.images.count ?? 0)
        for _ in 0..<3 { s.arrive(1, "[pic]") }; _ = run(r, ["CN001"]); s.flaky = "七八"
        for t in ["有人在吗", "今天几号"] { s.arrive(1, t) }; let fl = run(r, ["CN001"]); ok(fl.got.count == 1 && fl.got[0].images.count == 1, "old end is pictures read differently now: no long way up", fl.got.first?.images.count ?? 0); s.flaky = ""; _ = run(r, ["CN001"])
        s.arrive(1, "[pic]"); s.loading = 3; let c = run(r, ["CN001"]); ok(c.got.count == 1 && c.got[0].text.contains("图片字"), "picture that loads late: read after loading", c.got.first?.text ?? c.err ?? "")
        ok(run(r, ["CN001"]).got.isEmpty, "  and only once")
        let m = c.got[0].mark
        s.arrive(1, "拟稿后又来一条"); if case .moved = try r.send("不该发", to: "CN001测试", seen: m) { ok(s.sent.isEmpty, "send stops on a newer message") } else { ok(false, "send stops on a newer message") }
        let d = run(r, ["CN001"]); ok(d.got.count == 1, "  and the chat is read again", d.err ?? "")
        if case .ok = try r.send("好的我查一下", to: "CN001测试", seen: d.got[0].mark) { ok(s.sent.count == 1 && s.sent[0].1 == "好的我查一下", "send works", s.sent) } else { ok(false, "send works") }
        ok(run(r, ["CN001"]).got.isEmpty, "own message is not new")
        for t in ["2", "好", "2号", "哈哈"] { if case .ok = try r.send(t, to: "CN001测试", seen: nil) { ok(s.sent.last?.1 == t, "very short reply goes out: " + t) } else { ok(false, "very short reply: " + t) } }
        ok(!Reader.same("我正在自己打一句话", "2") && !Reader.same("别的内容在这里", "好的我查一下") && Reader.same("好的我查一卜", "好的我查一下"), "somebody else's text is not sent")
        _ = run(r, ["CN001"])
        var h = ""; for i in 0..<30 { h = Reader.history(h, (i..<(i + 8)).map { "[偏左] 第\($0)句话说的是\($0 * 7919)" }.joined(separator: "\n")) }
        let hl = h.split(separator: "\n"); ok(hl.count == 37 && Set(hl).count == 37 && hl.last!.contains("第36句"), "readings joined: each line once, in order", hl.count)
        let talk = ["[偏左] 海鲜", "[偏左] 在吗", "[偏左] 小王", "[偏左] 1", "[偏左] 海鲜", "[偏左] 今天发5件", "[偏左] 海鲜", "[偏左] 今天发6件", "[偏右] 好", "[偏左] 小王", "[偏左] 1", "[偏左] 海鲜", "[偏左] 收到"]
        h = "第1张：\n" + talk[0..<8].joined(separator: "\n") + "\n第2张：\n" + talk[3..<11].joined(separator: "\n")
        h = Reader.history(Reader.history("", h), "第1张：\n" + (["[偏左] 海鮮"] + talk[5...]).joined(separator: "\n"))
        ok(h.replacingOccurrences(of: "鮮", with: "鲜") == talk.joined(separator: "\n"), "  names and repeated words stay with their message", h)
        ok(Reader.history(h, h) == h, "  the same screen again adds nothing")
        let T = { (l: [String]) in "第1张：\n" + l.joined(separator: "\n") }, base = ["[偏左] 海鲜", "[偏左] @冒冒 在吗", "[偏左] 小王", "[偏左] 今天发5件"], H = Reader.history("", T(base)), nick = "用户叫“冒冒”。"
        ok(!Reader.mentioned(H, T(base), about: nick) && !Reader.mentioned(H, T(base + ["[偏左] 小王", "[偏左] 好的"]), about: nick), "old @ on the screen does not count again")
        ok(Reader.mentioned("", T(base), about: "") && Reader.mentioned(H, T(base + ["[偏左] 海鲜", "[偏左] ＠冒冒 在吗"]), about: ""), "  new @ does, the same words too")
        let H2 = Reader.history("", T(Array(base.prefix(2)))); ok(Reader.mentioned(H2, T(Array(base[0..<2]) + Array(base[0..<2])), about: ""), "  also twice in a row")
        ok(Reader.mentioned(H, T(base + ["[偏左] ©冒冒 在吗"]), about: nick) && !Reader.mentioned(H, T(base + ["[偏左] 老板在吗"]), about: nick), "  misread @: found by the name")
        let real = "用户的微信昵称是“冒冒”。消息里出现“@冒冒”就是在找用户，不要泛泛地回“啥事”；“某某事件”那篇，包括“@冒冒 分析一下这个文章”，一律不回；其他@照常回。"
        ok(Reader.nicks(real) == ["冒冒"] && Reader.nicks("示例小店，说话简短").isEmpty, "name taken from the notes", Reader.nicks(real))
        ok(!Reader.mentioned(H, T(base + ["[偏左] @胖De.冒烟 你的bot能识图不"]), about: real) && Reader.mentioned(H, T(base + ["[偏左] @昌冒 在吗"]), about: real) && Reader.mentioned(H, T(base + ["[偏左] @胖De.冒烟 @冒冒 都来"]), about: real), "  @ for others is not one for the user")
        ok(Reader.sender("测试老板：这个呢") == "测试老板" && Reader.sender("这个呢") == nil && Reader.sender("@冒冒 几点：三点") == nil, "who said it, from the quote")
        ok(Reader.person("今天到底吃什么？！", "今天到底吃什么?!") && Reader.person("Marvin.", "Marvn.") == (Names.alike("Marvin", "Marvn") > 0.75) && !Reader.person("老王", "老李") && !Reader.person("测试老板", "测试分部Bot") && !Reader.person("泡泡", "泡泡糖"), "  the same nickname or another")
        ok(Reader.spoke(["测试老板"], H, T(base + ["[偏左] 测试老板", "[偏左] 这个呢"])) && !Reader.spoke(["测试老板"], H, T(base + ["[偏左] 小豆子", "[偏左] 这个呢"])) && !Reader.spoke(["测试老板"], H, T(base)) && !Reader.spoke([], H, T(base + ["[偏左] 测试老板"])), "  whether this person wrote something new")
        ok(Reader.others("张三：@胖De.冒烟 你的bot能识图不", about: real) && Reader.others("张三：@测试分部Bot 查一下", about: real) && !Reader.others("张三：@冒冒 在吗", about: real) && !Reader.others("张三问在不在", about: real) && !Reader.others("张三：@小王 在吗", about: ""), "  the same for what DeepSeek quotes")
        let sc = Sim([.init(name: "CN001测试", msgs: msgs(6)), .init(name: "CN002测试", msgs: msgs(6), unread: 1, called: true), .init(name: "CN003测试", msgs: msgs(6), unread: 1)])
        let rs = Screen(try sc.shot(), scale: 2).rows; ok(rs.map(\.called) == [false, true, false], "[有人@我] in the list is read", rs)
        var k = 0; s.onShot = { k += 1; if k == 4 { $0.arrive(1, "发送时有人插话") } }
        if case .ok = try r.send("收到了哈", to: "CN001测试", seen: nil) { s.onShot = nil; ok(run(r, ["CN001"]).got.count == 1, "message slipping in while sending is read afterwards"); ok(run(r, ["CN001"]).got.isEmpty, "  once") } else { ok(false, "send while others write") }
    }
    if only == nil || only == "rest" { // interrupted in the middle, then the person leaves the chat
        let s = Sim([.init(name: "其他群", msgs: msgs(5)), .init(name: "CN001测试", msgs: msgs(40), unread: 15)]), r = Reader(s, scale: 2)
        var stop = false; r.interrupted = { stop }; s.onShot = { if $0.shots == 9 { stop = true } }
        let a = run(r, ["CN001"]); ok(a.got.isEmpty && a.err == Reader.interruption, "interrupted: stops", a.err ?? "nil")
        let n = s.shots; _ = run(r, ["CN001"]); ok(s.shots - n <= 2, "  stays out of the way"); s.open = 0; stop = false
        let b = run(r, ["CN001"]); ok(b.got.count == 1 && has(b.got.first, 1022...1039), "  later reads it although no longer unread", (b.err ?? "", b.got.first?.text ?? ""))
    }
    if only == nil || only == "rest" { // two groups, a message in the first while reading the second; far too many messages; no chat open at first
        let s = Sim([.init(name: "CN001测试", msgs: msgs(6), unread: 2), .init(name: "CN002很长的名字会被截断", msgs: msgs(30, "多"), unread: 25), .init(name: "CN003别碰", msgs: msgs(5), unread: 1)]), r = Reader(s, scale: 2)
        let a = run(r, ["CN001", "CN002"]); ok(a.got.map { Names.norm($0.title) } == ["CN001测试", "CN002很长的名字会被截断"].map(Names.norm), "two groups read", (a.got.map(\.title), a.err ?? ""))
        s.open = 0; for i in 0..<90 { s.arrive(1, "多编号\(1030 + i)") }
        let q = run(r, ["CN001", "CN002"]); ok(q.got.last?.partial == true && q.got.last?.images.count == 6, "90 new later: stops at 6 screens and says so", q.got.last?.images.count ?? 0)
        ok(s.chats[2].unread == 1, "a group not on the list is left alone")
        s.chats[1].off = 0; s.onShot = { if $0.shots % 9 == 0, $0.chats[1].msgs.count < 122 { $0.arrive(1, "读的时候来的") } }
        s.arrive(1, "先来一条"); var all = run(r, ["CN001", "CN002"]).got; all += run(r, ["CN001", "CN002"]).got; all += run(r, ["CN001", "CN002"]).got
        ok(Names.norm(all.last?.text ?? "").contains(Names.norm("读的时候来的")), "message arriving during a read is not lost", all.map(\.text))
        ok(all.allSatisfy { $0.images.count <= 4 }, "left-over note does not cause another long read", all.map(\.images.count))
        ok(Names.has("CN002很长名字会被截断", "很长的名字"), "的 skipped by the recogniser still matches")
    }
    if only == nil || only == "rest" { // only @ matters: a first visit reads one screen, but more when unread messages are above it
        let s = Sim([.init(name: "CN001测试", msgs: msgs(40), unread: 2, called: true), .init(name: "CN002测试", msgs: msgs(40), unread: 15, called: true)]), r = Reader(s, scale: 2); r.quick = true
        let q = run(r, ["CN001", "CN002"]).got; ok(q.count == 2 && q[0].images.count == 1 && has(q[0], 1035...1039), "quick first visit: one screen", q.map(\.images.count))
        ok(q.count == 2 && has(q[1], 1025...1039), "  unread ones above it are read too", q.last?.text ?? "")
    }
    if only == nil || only == "rest" { // pictures: only real ones are numbered, opened and closed again
        let s = Sim([.init(name: "CN001测试", msgs: msgs(2) + [("[video]", false), ("[clip]", false), ("[card]", false), ("[pic]", false), ("[q]@冒冒看图", false)]), .init(name: "其他群", msgs: msgs(4))]), r = Reader(s, scale: 2)
        s.open = 0; let c = run(r, ["CN001"]).got.first
        ok(c?.pics.count == 2, "pictures: a sent one and a quoted one; no video, link or text", c?.pics.map(\.box) ?? [])
        func big(_ i: CGImage?) -> String { guard let i else { return "none" }; let q = VNRecognizeTextRequest(); q.recognitionLanguages = ["zh-Hans"]; try? VNImageRequestHandler(cgImage: i).perform([q]); return (q.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined() }
        if let c {
            ok(big(try? r.view(c, 1)).contains("7005") && s.viewer == nil, "  opened, taken in full size, closed", s.opened)
            s.arrive(0, "又来一条"); s.stubborn = 9; ok(big(try? r.view(c, 2)).contains("7006") && s.viewer == nil, "  the quoted one, after the chat moved; closed with the button when Esc fails", s.opened)
            s.stubborn = 0; ok((try? r.view(c, 3)) == .some(nil), "  a number that is not there: nothing"); s.chats[0].msgs.remove(at: 5); ok((try? r.view(c, 1)) == .some(nil), "  a picture taken back: nothing", s.opened)
            ok(s.opened == ["[pic]", "[q]@冒冒看图"] && s.viewer == nil, "  nothing else was clicked, zoomed or closed", s.opened)
        }
        s.viewer = 1; s.arrive(0, "新的"); let w = run(r, ["CN001"]); ok(w.got.isEmpty && s.viewer != nil && s.opened.count == 2, "  one a person opened is left alone at first", w.err ?? "")
    }
    if only == nil || only == "rest" {
        var l = Limits(); let t = Date(); ok(l.wait("G", t) == 0, "limits: first goes"); l.add("G", t)
        ok(l.wait("G", t + 1) == 1 && l.wait("G", t + 3) == 0 && l.wait("H", t + 1) == 0, "limits: 2 s apart, per group")
        for i in 1..<60 { l.add("G", t + Double(i) * 20) }; ok(l.wait("G", t + 700) == nil && l.wait("G", t + 3700) != nil, "limits: 60 an hour")
        ok(Names.row("某地CN003 店", "CN") && Names.has("CN001示例某某店", "CN") && !Names.has("某某售后群", "CN"), "CN alone finds every name with CN in it")
        ok(Names.has("CN001示例某某店", "CN*") && Names.has("ＣＮ8店", "CN*") && !Names.has("示例CN001", "CN*") && !Names.has("x", "*"), "CN* finds every name beginning with CN")
        ok(Names.row("CN001示例某某…", is: "CN001示例某某店分部") && !Names.row("CN001示例某某…", is: "CN002示例某某店分部") && !Names.row("CN00", is: "CN001") && Names.row("tests群", is: "tests群"), "a row and the title of its chat")
        func old(_ t: String) -> Bool { Screen.Row(name: "x", unread: true, x: 0, y: 0, called: false, time: t).old }
        ok(!["19:31", "8:05", "昨天", "昨天 19:31", "", "下午3:20"].contains(where: old) && ["星期五", "12/26", "2025/12/26"].allSatisfy(old), "how old a row of the list is")
        for x in ["快了，整理得差不多了，弄好直接发你", "在弄的，图里列错位了得一行行对，马上发你", "真弄好了，马上把表格发出来", "没骗你，确实弄好了，这就贴出来", "行，这就贴，货号、尺码一起发出来", "你把原表发我，我直接给你转", "嗯，在呢，原表发我我就转好给你", "我查一下", "稍等", "等会告诉你", "我帮你问问", "交给我"] { ok(Limits.promises(x), "a promise: \(x)") }
        for x in ["这个我发不了", "表格我弄不了，你找别人要一下", "现在给不了，别等我", "图里是两件AB1234，折后1000.50", "你弄好了吗", "你自己看一眼吧", "他们在处理", "没有在弄", "南京今天阴，0 到 10 度", "在呢，啥事", "周末去爬山挺好", "这个没查到，你自己看一眼吧", "明天下雨，记得带伞", "确实贵"] { ok(!Limits.promises(x), "no promise: \(x)") }
        for x in ["看 http://a.b", "加我 13800138000", "去 abc.com 看", "6222 0212 3456 7890", "138 0013 8000", "单号 12345678", "0755-1234567"] { ok(Limits.risky(x), "held back: \(x)") }
        for x in ["马上可以取了", "2026 年 12 月 29 日", "100 块", "两件AB1234 50折 各500.25，总计2001，折后付款1000.50", "2001 1000 两个价", "2026-12-29 12:30", "Model 3 挺好的"] { ok(!Limits.risky(x), "fine: \(x)") }
    }
    print(fails == 0 ? "ALL OK" : "\(fails) FAILED")
} }
