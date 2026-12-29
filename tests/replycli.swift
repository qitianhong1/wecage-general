import AppKit
// Drives the installed app over its local API to test ReplyCore without the assistant window.
struct Problem: LocalizedError { let t: String; init(_ s: String) { t = s }; var errorDescription: String? { t } }
struct HTTPHands: Hands {
    let token: String
    func call(_ op: String, _ q: [String: Any]? = nil) throws -> Data {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:17890/" + op)!, timeoutInterval: 20)
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let q { r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: q) }
        let s = DispatchSemaphore(value: 0); var out: Data?; var code = 0
        URLSession.shared.dataTask(with: r) { d, p, _ in out = d; code = (p as? HTTPURLResponse)?.statusCode ?? 0; s.signal() }.resume(); s.wait()
        guard code == 200, let out else { throw Problem("\(op) \(code)") }
        return out
    }
    func shot() throws -> CGImage { NSBitmapImageRep(data: try call("screenshot"))!.cgImage! }
    func click(_ x: Int, _ y: Int) throws { _ = try call("click", ["x": x, "y": y]) }
    func scroll(_ x: Int, _ y: Int, _ n: Int) throws { _ = try call("scroll", ["x": x, "y": y, "amount": n]) }
    func key(_ k: String) throws { _ = try call("key", ["keys": k]) }
    func paste(_ t: String) throws { _ = try call("paste", ["text": t]) }
}
@main struct Main {
    static func main() throws {
        let a = CommandLine.arguments
        let tok = try String(contentsOfFile: NSHomeDirectory() + "/Library/Application Support/WeChatCage/api-token", encoding: .utf8)
        let h = HTTPHands(token: tok), r = Reader(h, scale: 2)
        switch a[1] {
        case "view":
            let t = Date(), v = Screen(try h.shot(), scale: 2)
            print("split", v.split ?? -1, "title [\(v.title)] canSend", v.canSend, "input", v.words(v.input).map(\.text))
            for x in v.rows { print(x.unread ? "●" : " ", x.name, x.y) }
            print(String(format: "%.1fs", Date().timeIntervalSince(t)))
        case "send": print(try r.send(a[3], to: a[2], seen: nil))
        case "read": // looks only; never sends
            let t = Date()
            try r.fresh([a[2]]) { c in
                print("title", c.title, "pages", c.images.count, "waiting", c.waiting ?? -1, "partial", c.partial, String(format: "%.1fs", Date().timeIntervalSince(t)))
                for (i, m) in c.images.enumerated() { try? NSBitmapImageRep(cgImage: m).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "page\(i + 1).png")) }
            }
            var n = 0; try r.fresh([a[2]]) { _ in n += 1 }; print("second look:", n)
        case "ask": // against a stand-in server; never a real chat
            var d = DeepSeek(key: a[2]); d.base = a[3]
            let v = Screen(NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: a[4])))!.cgImage!, scale: 2)
            let i = v.image.cropping(to: v.messages)!, c = Reader.Chat(title: v.title, images: [i, i, i], text: v.text, mark: v.mark, waiting: 7, partial: true)
            do { print(try d.ask(c, about: "测试说明")) } catch { print("error:", error.localizedDescription) }
        case "names":
            for (x, y, want) in [("CN001示例某某…", "CN001示例某某店分部-甲", true), ("CN003有甲项 有乙项", "CN003有甲项有乙项", true), ("CN004有甲项 有乙.", "CN001示例", false), ("CN00…", "CN001示例", false)] {
                print(Names.row(x, y) == want ? "ok" : "FAIL", x, y)
            }
            for (x, y, want) in [("CN001示例某某店分部-甲", "CN001", true), ("CN0011 店", "CN001", false), ("ＣＮ001 x", "cn 001", true), ("CN0O1", "CN001", true), ("CN004有甲项", "CN001", false), ("abc", "", false)] {
                print(Names.has(x, y) == want ? "ok" : "FAIL", x, y)
            }
            print(Names.alike("好的，还是原来的账户吗", "好的,还是原来的账户吗"), Names.alike("今天发货", "明天下午退款"))
        default: break
        }
    }
}
