import AppKit
/// How long an answer takes, with the drawn WeChat as slow as the real one.
@main struct Main { static func main() throws {
    let key = FileManager.default.temporaryDirectory.appendingPathComponent("k\(getpid())"); try "auto".write(to: key, atomically: true, encoding: .utf8)
    let s = Sim([.init(name: "其他群", msgs: msgs(5)), .init(name: "CN001测试", msgs: msgs(40)), .init(name: "CN002测试", msgs: msgs(40))]); s.real = true
    let m = Assistant(keyFile: key); m.groups = "CN001，CN002"; m.auto = true; m.when = .at; m.about = "昵称是“冒冒”"
    func spin(_ n: Double, _ until: () -> Bool = { false }) { let e = Date().addingTimeInterval(n); while Date() < e, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
    _ = Screen(try s.shot(), scale: 2).title; m.connect(s, scale: 2); m.start(); spin(3)
    func time(_ n: String, _ g: Int, _ t: [String]) { let h = s.sent.count, c = s.scrolls, a = Date(); for x in t { s.arrive(g, x) }; spin(60) { s.sent.count > h }; print(String(format: "%.1f s", Date().timeIntervalSince(a)), n, s.sent.count > h ? s.sent.last!.1 : "NOTHING", "wheel \(s.scrolls - c)"); spin(5) }
    time("first visit", 1, ["@冒冒吃了没"]); time("chat already open", 1, ["@冒冒睡了没"]); time("other group, first visit", 2, ["@冒冒在不在"]); time("other group again", 1, ["@冒冒走了没"]); time("picture", 1, ["[pic]", "@冒冒看图"])
    m.stop(); try? FileManager.default.removeItem(at: key); UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix("reply.") }.forEach(UserDefaults.standard.removeObject)
} }
