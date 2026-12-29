import AppKit
/// A drawn stand-in for WeChat's window: chat list, scrolling messages, the "new messages" note, side panel, loading pictures.
final class Sim: Hands {
    struct C { var name: String, msgs: [(String, Bool)], unread = 0, off = 0.0, note = 0, called = false, time = "", pinned = false }
    var chats: [C]; var open = -1; var typed = ""; var sent: [(String, String)] = []
    var flaky = "", panel = false, loading = 0, notch = 100.0, shots = 0, clicks = 0
    var real = false, scrolls = 0 // real: as slow as the true pointer and screenshots
    var viewer: Int?, stubborn = 0, opened: [String] = []
    var onShot: ((Sim) -> Void)?
    let W = 1048.0, split = 301.0; var H = 868.0, rowH = 64.0
    var order: [Int]?, listOff = 0.0, visits: [Int] = [] // order: the list is sorted by the newest message, pinned ones first
    var trace = false; let born = Date()
    func say(_ t: @autoclosure () -> String) { if trace { print(String(format: "%6.1f  shot %d  ", Date().timeIntervalSince(born), shots) + t()) } }
    var rowsShown: [Int] { order ?? Array(chats.indices) }
    func raise(_ i: Int, _ time: String) { chats[i].time = time; guard order != nil else { return }; order!.removeAll { $0 == i }; order!.insert(i, at: chats[i].pinned ? 0 : order!.firstIndex { !chats[$0].pinned } ?? order!.count) }
    init(_ c: [C]) { chats = c }
    static func split(_ t: String) -> (String?, String) { let p = t.components(separatedBy: "|"); return p.count == 2 ? (p[0], p[1]) : (nil, t) } // "name|message"
    func height(_ i: Int) -> Double { Double(chats[i].msgs.count) * 90 + 20 }
    var view: Double { H - 142 - 82 }
    func arrive(_ i: Int, _ t: String) { chats[i].msgs.append((t, false)); if open == i { if chats[i].off > 0 { chats[i].off += 90 } } else { chats[i].unread += 1; if t.contains("@冒冒") { chats[i].called = true } } }
    func shot() throws -> CGImage {
        if real { usleep(70_000) }; shots += 1; onShot?(self)
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W*2), pixelsHigh: Int(H*2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = NSSize(width: W, height: H)
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ g: Double) { NSColor(srgbRed: g/255, green: g/255, blue: g/255, alpha: 1).setFill(); NSRect(x: x, y: H-y-h, width: w, height: h).fill() }
        func text(_ t: String, _ x: Double, _ y: Double, _ g: Double = 20, _ s: Double = 14) { (t as NSString).draw(at: NSPoint(x: x, y: H-y-s*1.4), withAttributes: [.font: NSFont.systemFont(ofSize: s), .foregroundColor: NSColor(white: g/255, alpha: 1)]) }
        box(0, 0, W, H, 235); box(split, 32, W-split, H-32, 250)
        if open >= 0 {
            let c = chats[open], top = H - 142 - height(open) + c.off
            for (i, whole) in c.msgs.enumerated() {
                let (who, body) = Sim.split(whole.0), m = (body, whole.1)
                let y = top + Double(i) * 90 + 10
                guard y < H - 142, y > 40 else { continue }
                box(m.1 ? W - 56 : split + 20, y, 36, 36, 120)
                if !m.1 { text(who ?? "成员\(i % 3)", split + 60, y, 130, 12) }
                if m.0 == "[pic]" { box(split + 70, y + 18, 90, 60, loading > 0 ? 235 : 90); if loading == 0 { text("图片字\(i)\(flaky)", split + 76, y + 30, 255) } }
                else if m.0 == "[video]" { box(split + 70, y + 18, 130, 66, 90); NSColor.white.setStroke(); let o = NSBezierPath(ovalIn: NSRect(x: split + 117, y: H - y - 69, width: 36, height: 36)); o.lineWidth = 2; o.stroke() }
                else if m.0 == "[clip]" { box(split + 70, y + 18, 130, 66, 90); text("0:36", split + 165, y + 64, 255, 12) }
                else if m.0 == "[card]" { box(split + 70, y + 18, 230, 66, 238); text("某某发布会今天召开", split + 80, y + 24); box(split + 240, y + 36, 40, 40, 60) }
                else if m.0.hasPrefix("[q]") { let t = String(m.0.dropFirst(3)); box(split + 70, y + 14, Double(t.count) * 14 + 20, 30, 237); text(t, split + 80, y + 19); box(split + 70, y + 50, 2, 34, 224); text("成员:", split + 80, y + 58, 130, 12); box(split + 120, y + 50, 34, 34, 70) }
                else { let w = Double(m.0.count) * 14 + 20; let x = m.1 ? W - 60 - w : split + 70; NSColor(srgbRed: m.1 ? 0.58 : 0.93, green: m.1 ? 0.92 : 0.93, blue: m.1 ? 0.41 : 0.93, alpha: 1).setFill(); NSRect(x: x, y: H - y - 50, width: w, height: 32).fill(); text(m.0, x + 10, y + 24) }
            }
            if loading > 0 { loading -= 1 }
            box(split, 32, W - split, 50, 250); text(c.name + " (10)", split + 16, 42, 20, 15)
            if c.note > 0 { let first = top + Double(c.msgs.count - c.note) * 90 + 10; if first >= 82 { chats[open].note = 0 } else { box(W - 130, 95, 110, 30, 255); text("\(c.note)条新消息", W - 105, 100, 60, 13) } }
            box(split, H - 142, W - split, 142, 250); box(W - 70, H - 48, 48, 28, 228)
            if !typed.isEmpty { text(typed, split + 20, H - 125); NSColor(srgbRed: 0.03, green: 0.76, blue: 0.38, alpha: 1).setFill(); NSRect(x: W-70, y: 20, width: 48, height: 28).fill() }
            if panel { box(W - 240, 82, 240, H - 82, 250); text("群聊名称", W - 230, 300) }
        }
        box(0, 0, W, 32, 225)
        for (k, i) in rowsShown.enumerated() { let c = chats[i], y = 90 + Double(k) * rowH - listOff; guard y > 40, y < H else { continue }
            if order != nil { if c.pinned { box(96, y - 8, split - 96, rowH, 226) }; text(c.time, split - 45, y, 150, 11) }
            if i == open, order != nil { NSColor(srgbRed: 0.09, green: 0.68, blue: 0.45, alpha: 1).setFill(); NSRect(x: 96, y: H - y + 8 - rowH, width: split - 96, height: rowH).fill(); text(c.name.count > 11 ? String(c.name.prefix(10)) + "…" : c.name, 118, y, 255); continue }
            text(c.name.count > 11 ? String(c.name.prefix(10)) + "…" : c.name, 118, y); if c.called { NSAttributedString(string: "[有人@我] 海鲜: 在吗", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(srgbRed: 0.98, green: 0.32, blue: 0.32, alpha: 1)]).draw(at: NSPoint(x: 118, y: H - (y + 22) - 15)) } else { text(order == nil ? "预览" : String((c.msgs.last?.0 ?? "").suffix(12)), 118, y + 22, 150, 12) }
            if c.unread > 0 { NSColor(srgbRed: 0.98, green: 0.32, blue: 0.32, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: 100, y: H - y - 8, width: 16, height: 16)).fill() } }
        if order != nil { box(60, 32, split - 60, 50, 235) }
        if let v = viewer { let vw = 700.0, vh = 500.0, x = (W - vw) / 2, y = (H - vh) / 2; box(x, y, vw, vh, 221); box(x + 1, y + 1, vw - 2, vh - 2, 247); box(x + 1, y + 1, vw - 2, 39, 230); box(x + 40, y + 60, vw - 80, vh - 90, 120); text("大图内容\(7000 + v)", x + 200, y + 200, 255, 30) }
        return r.cgImage!
    }
    func click(_ x: Int, _ y: Int) throws {
        if real { usleep(170_000) }; clicks += 1; let px = Double(x)/2, py = Double(y)/2
        if viewer != nil { if abs(px - (W + 700) / 2 + 23) < 8, abs(py - (H - 500) / 2 - 20) < 8 { viewer = nil }; return }
        if px > split, py > 82, py < H - 142, open >= 0 {
            let i = Int((py - (H - 142 - height(open) + chats[open].off) - 10) / 90); guard chats[open].msgs.indices.contains(i) else { return }
            let m = Sim.split(chats[open].msgs[i].0).1; opened.append(m); if m == "[pic]" || m.hasPrefix("[q]") { viewer = i }; return
        }
        if px < split { let k = Int((py - 82 + listOff) / rowH); if rowsShown.indices.contains(k) { let i = rowsShown[k]; say("open row \(k) \(chats[i].name) called \(chats[i].called)"); open = i; visits.append(i); chats[i].called = false; chats[i].note = chats[i].unread; chats[i].unread = 0; chats[i].off = 0 } }
        else if py > H - 60, px > W - 80, !typed.isEmpty { chats[open].msgs.append((typed, true)); chats[open].off = 0; say("send \(typed)"); sent.append((chats[open].name, typed)); typed = ""; raise(open, chats[open].time) }
    }
    func scroll(_ x: Int, _ y: Int, _ n: Int) throws { if real { usleep(UInt32(60_000 + 30_000 * abs(n))) }; scrolls += 1; if Double(x)/2 < split, order != nil { say("list \(n) at \(Int(listOff))"); listOff = min(max(0, listOff + Double(n) * 37.5 * min(4, 1 + 0.24 * Double(abs(n) - 1))), max(0, Double(chats.count) * rowH + 8 - (H - 82))); return }; guard Double(x)/2 > split, open >= 0 else { return }; if viewer != nil { if n != 0 { opened.append("zoomed") }; return }; chats[open].off = min(max(0, chats[open].off - Double(n) * notch * min(4, 1 + 0.25 * Double(abs(n) - 1))), max(0, height(open) - view)) }
    func paste(_ t: String) throws { typed += t }
    var escapes = 0
    func escape() throws { escapes += 1; if stubborn > 0 { stubborn -= 1 } else if viewer != nil { viewer = nil } else { opened.append("escape in the main window") } }
}
var fails = 0
func ok(_ c: Bool, _ n: String, _ d: Any = "") { print(c ? "ok  " : "FAIL", n, c ? "" : "\(d)"); if !c { fails += 1 } }
func msgs(_ n: Int, _ p: String = "消息") -> [(String, Bool)] { (0..<n).map { ("\(p)编号\(1000 + $0)", $0 % 7 == 3) } }
