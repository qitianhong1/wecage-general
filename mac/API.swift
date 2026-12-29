import Foundation

/// Automation endpoint on 127.0.0.1. Off until switched on in the menu; every request needs the token.
final class API: @unchecked Sendable {
    static let port: UInt16 = 17890
    private let token: String
    private let guest: Guest
    private let input: Input
    private var listener: Int32 = -1
    /// True while the reply assistant is in the middle of something in the same window.
    var taken: () -> Bool = { false }
    private let actions: Set<String> = ["status", "screenshot", "click", "scroll", "key", "paste", "restart"]

    init(store: Store, guest: Guest, input: Input) throws {
        self.guest = guest
        self.input = input
        if let t = try? String(contentsOf: store.token, encoding: .utf8), t.count >= 32 {
            token = t.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            token = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
            guard FileManager.default.createFile(atPath: store.token.path, contents: Data(token.utf8),
                                                 attributes: [.posixPermissions: 0o600]) else { throw Problem("无法保存接口密钥。") }
        }
    }

    func start() throws {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { throw Problem("无法启动自动化接口。") }
        var one: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, 4)
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = API.port.bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let ok = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard ok == 0, listen(s, 16) == 0 else {
            close(s)
            throw Problem("端口 \(API.port) 已被占用，自动化接口没有启动。")
        }
        listener = s
        Thread.detachNewThread { [weak self] in
            while true {
                let c = accept(s, nil, nil)
                if c < 0 { return }
                guard let self else { close(c); return }
                DispatchQueue.global().async { self.handle(c) }
            }
        }
    }

    func stop() {
        if listener >= 0 { shutdown(listener, SHUT_RDWR); close(listener); listener = -1 }
    }

    private func reply(_ c: Int32, _ code: String, _ type: String, _ body: Data) {
        var d = Data("HTTP/1.1 \(code)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8)
        d.append(body)
        _ = writeAll(c, d)
        close(c)
    }

    private func fail(_ c: Int32, _ code: String, _ text: String) {
        let d = (try? JSONSerialization.data(withJSONObject: ["ok": false, "error": text])) ?? Data()
        reply(c, code, "application/json; charset=utf-8", d)
    }

    private func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private func handle(_ c: Int32) {
        var tv = timeval(tv_sec: 10, tv_usec: 0), one: Int32 = 1
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
        var d = Data()
        var buf = [UInt8](repeating: 0, count: 16384)
        let mark = Data("\r\n\r\n".utf8)
        var end: Range<Data.Index>?
        while end == nil, d.count < 65536 {
            let n = read(c, &buf, buf.count)
            if n <= 0 { break }
            d.append(contentsOf: buf[0..<n])
            end = d.range(of: mark)
        }
        guard let e = end, let head = String(data: d[..<e.lowerBound], encoding: .utf8) else { close(c); return }
        let lines = head.components(separatedBy: "\r\n")
        var h: [String: String] = [:]
        for l in lines.dropFirst() {
            if let i = l.firstIndex(of: ":") { h[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) }
        }
        // Web pages must not reach this port, even with a guessed address.
        guard h["origin"] == nil, ["127.0.0.1:\(API.port)", "localhost:\(API.port)"].contains(h["host"] ?? "") else {
            return fail(c, "403 Forbidden", "forbidden")
        }
        guard same(h["authorization"] ?? "", "Bearer " + token) else { return fail(c, "401 Unauthorized", "bad token") }
        let first = lines[0].split(separator: " ")
        guard first.count >= 2, first[1].hasPrefix("/") else { return fail(c, "400 Bad Request", "bad request") }
        let op = String(first[1].dropFirst()), method = String(first[0])
        guard actions.contains(op) else { return fail(c, "404 Not Found", "unknown action") }
        guard method == "POST" || (method == "GET" && (op == "status" || op == "screenshot")) else {
            return fail(c, "405 Method Not Allowed", "use POST")
        }
        guard let want = Int(h["content-length"] ?? "0"), (0...200_000).contains(want) else { return fail(c, "413 Content Too Large", "too large") }
        var body = Data(d[e.upperBound...])
        while body.count < want {
            let n = read(c, &buf, buf.count)
            if n <= 0 { break }
            body.append(contentsOf: buf[0..<n])
        }
        var q: [String: Any] = [:]
        if want > 0 {
            guard let j = try? JSONSerialization.jsonObject(with: body.prefix(want)) as? [String: Any] else { return fail(c, "400 Bad Request", "bad json") }
            q = j
        }
        q["op"] = op
        if ["click", "scroll", "key", "paste", "restart"].contains(op), taken() { return fail(c, "409 Conflict", "回复助手正在操作微信，请稍后再试") }
        switch op {
        case "click", "scroll", "key": type(c, q)
        case "paste": // the text goes in through the guest's clipboard, the key press through the USB keyboard
            guard let t = q["text"] as? String, !t.isEmpty, t.count <= 20000 else { return fail(c, "400 Bad Request", "bad text") }
            guest.call(["op": "clipboard", "text": t]) { a in
                guard let a, let j = try? JSONSerialization.jsonObject(with: a) as? [String: Any], j["ok"] as? Bool == true else {
                    return self.fail(c, "503 Service Unavailable", "虚拟机还没有准备好")
                }
                usleep(150_000)
                self.type(c, ["op": "key", "keys": "ctrl+v"])
            }
        default: forward(c, q)
        }
    }

    /// Clicks and keys: asks the guest only for its current screen size, then uses the VM's USB pointer and keyboard.
    private func type(_ c: Int32, _ q: [String: Any]) {
        guest.call(["op": "status"]) { a in
            guard let a, let j = try? JSONSerialization.jsonObject(with: a) as? [String: Any],
                  let s = j["screen"] as? [NSNumber], s.count == 2 else {
                return self.fail(c, "503 Service Unavailable", "虚拟机还没有准备好")
            }
            self.input.perform(q, screen: CGSize(width: s[0].doubleValue, height: s[1].doubleValue)) { problem in
                if let problem { return self.fail(c, "400 Bad Request", problem) }
                self.reply(c, "200 OK", "application/json; charset=utf-8", Data("{\"ok\": true}\n".utf8))
            }
        }
    }

    private func forward(_ c: Int32, _ q: [String: Any]) {
        let op = q["op"] as? String
        guest.call(q) { answer in
            guard let answer, let j = try? JSONSerialization.jsonObject(with: answer) as? [String: Any] else {
                return self.fail(c, "503 Service Unavailable", "虚拟机还没有准备好")
            }
            if op == "screenshot", let s = j["png"] as? String, let png = Data(base64Encoded: s) {
                return self.reply(c, "200 OK", "image/png", png)
            }
            self.reply(c, (j["ok"] as? Bool) == true ? "200 OK" : "400 Bad Request", "application/json; charset=utf-8", answer)
        }
    }
}
