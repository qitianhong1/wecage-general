import AppKit
import SwiftUI
// Draws the assistant window with made-up drafts.
@main struct Main { static func main() {
    let app = NSApplication.shared; app.setActivationPolicy(.accessory)
    let v = Mark(print: [], sig: "")
    func shot(_ f: String, _ set: (Assistant) -> Void) {
        let m = Assistant(keyFile: nil); set(m)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        let h = NSHostingView(rootView: AssistantView(m: m)); w.contentView = h
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let r = h.bitmapImageRepForCachingDisplay(in: h.bounds)!; h.cacheDisplay(in: h.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: f))
    }
    shot("ui1.png") { _ in }
    shot("ui2.png") { m in
        m.hasKey = true; m.groups = "CN001\nCN002"; m.about = "示例小店，说话简短"; m.on = true; m.status = "运行中（14:20:05）"; m.auto = true; m.when = .at
        m.drafts = [Draft(group: "CN001 示例群", quote: "张三：今天的货能发吗\n张三：客户在催", reason: "张三在问发货时间，还没人回", sensitive: false, reply: "我查一下，稍等", seen: v),
                    Draft(group: "CN002 示例群", quote: "李四：上次多收的能退吗", reason: "对方在问退款", sensitive: true, reply: "我核对一下再回你", seen: v, note: "群里又有新消息，还没发。看过后可再点一次发送")]
        m.log = ["14:19  CN001 示例群：拟好了回复，等你确认", "14:10  CN002 示例群：不用回。最后一条是自己发的"]
    }
    for dark in [false, true] { app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        shot(dark ? "ui4.png" : "ui3.png") { m in
            m.hasKey = true; m.groups = "CN001"; m.on = true; m.status = "运行中（14:20:05）"; m.showStats = true; m.range = .week
            for (i, n) in [12, 30, 0, 7, 46, 21, 18].enumerated() where n > 0 { m.stats.add(Date().addingTimeInterval(-86400 * Double(6 - i))) { $0.sent = n; $0.mentions = n + 3; $0.ignored = n / 6; $0.passed = n * 2; $0.looked = n / 8; $0.timed = n; $0.seconds = Double(n) * 6.4; $0.tokens = n * 4200; $0.groups = ["示例群一": n - n / 3, "示例群二": n / 3] } }
        }
    }
    for k in ["auto", "autoAll", "when", "web", "stats", "follow", "followMinutes"] { UserDefaults.standard.removeObject(forKey: "reply." + k) }; UserDefaults.standard.removeObject(forKey: "reply.groups"); UserDefaults.standard.removeObject(forKey: "reply.about")
} }
