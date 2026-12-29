import AppKit
import SwiftUI

/// Looks at the VM's screen and uses its USB pointer and keyboard, like the local API does.
final class AppHands: Hands, @unchecked Sendable {
    private let guest: Guest, input: Input
    private var size = CGSize.zero
    init(_ g: Guest, _ i: Input) { guest = g; input = i }

    private func ask(_ q: [String: Any]) throws -> [String: Any] {
        let s = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var out: [String: Any]?
        guest.call(q) { d in
            out = d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            s.signal()
        }
        s.wait()
        guard let out, out["ok"] as? Bool == true else { throw Problem("虚拟机还没有准备好") }
        return out
    }
    private func act(_ q: [String: Any]) throws {
        let s = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var problem: String?
        input.perform(q, screen: size) { problem = $0; s.signal() }
        s.wait()
        if let problem { throw Problem(problem) }
    }
    func shot() throws -> CGImage {
        guard let b = try ask(["op": "screenshot"])["png"] as? String, let d = Data(base64Encoded: b),
              let i = NSBitmapImageRep(data: d)?.cgImage else { throw Problem("截图失败") }
        size = CGSize(width: i.width, height: i.height)
        return i
    }
    func click(_ x: Int, _ y: Int) throws { try act(["op": "click", "x": x, "y": y]) }
    func scroll(_ x: Int, _ y: Int, _ n: Int) throws { try act(["op": "scroll", "x": x, "y": y, "amount": n]) }
    func paste(_ t: String) throws {
        _ = try ask(["op": "clipboard", "text": t])
        usleep(150_000)
        try act(["op": "key", "keys": "ctrl+v"])
    }
    func escape() throws { try act(["op": "key", "keys": "Escape"]) }
}

/// The reply assistant: looks for new messages in the chosen groups, has DeepSeek draft an answer, sends only what the user clicks.
final class Assistant: ObservableObject, @unchecked Sendable {
    @Published var on = false
    @Published var status = "未开始"
    @Published var drafts: [Draft] = []
    @Published var log: [String] = []
    @Published var sending: UUID?
    @Published var hasKey = false
    @Published var checking = false
    @Published var keyNote = ""
    @Published var typedKey = ""
    @Published var groups: String { didSet { save("reply.groups", groups) } }
    @Published var about: String { didSet { save("reply.about", about) } }
    /// Send without asking.
    @Published var auto: Bool { didSet { save("reply.auto", auto); if !auto { for i in drafts.indices { drafts[i].auto = false } } } }
    /// Also when it is about money or a promise.
    @Published var autoAll: Bool { didSet { save("reply.autoAll", autoAll) } }
    /// Take part in conversation, not only answer what is asked.
    @Published var when: DeepSeek.When { didSet { save("reply.when", when.rawValue) } }
    /// Mode "only @": somebody who was answered may go on for some minutes without another @.
    @Published var goesOn: Bool { didSet { save("reply.follow", goesOn) } }
    @Published var minutes: Int { didSet { let n = min(max(1, minutes), 60); if n != minutes { minutes = n }; save("reply.followMinutes", n) } }
    /// Look things up on the web when a question needs it.
    @Published var web: Bool { didSet { save("reply.web", web) } }
    @Published var stats = Stats.load() { didSet { stats.save() } }
    @Published var range = Stats.Range.today
    @Published var showStats = false
    private var limits = Limits() // main thread

    private let work = DispatchQueue(label: "assistant")
    private var keyFile: URL?
    private var ai: DeepSeek? // main thread
    private var reader: Reader? // main thread; used on `work`
    private var timer: Timer?
    private var looking = false
    private var before: [String: String] = [:] // text of each chat as last read
    private var todo: [Reader.Chat] = [] // read, but DeepSeek has not been asked yet
    /// True while a person is using the WeChat window: chats must not be switched under their hands.
    var personBusy: () -> Bool = { false }
    /// True from the first to the last step of a round or a send, so the local API stays out of it.
    private let lock = NSLock()
    private var handsOn = false
    private var awake: NSObjectProtocol?
    private var done: [String: [(to: String, text: String)]] = [:] // answered in each chat, so nothing is answered twice
    var acting: Bool { lock.lock(); defer { lock.unlock() }; return handsOn }

    private func save(_ k: String, _ v: Any) { UserDefaults.standard.set(v, forKey: k) }

    init(keyFile: URL?) {
        self.keyFile = keyFile
        groups = UserDefaults.standard.string(forKey: "reply.groups") ?? ""
        about = UserDefaults.standard.string(forKey: "reply.about") ?? ""
        auto = UserDefaults.standard.bool(forKey: "reply.auto")
        autoAll = UserDefaults.standard.bool(forKey: "reply.autoAll")
        let u = UserDefaults.standard // up to 0.1.7 there was only "join in" or not
        when = u.string(forKey: "reply.when").flatMap(DeepSeek.When.init) ?? (u.object(forKey: "reply.join") as? Bool == false ? .needed : .chat)
        web = u.object(forKey: "reply.web") as? Bool ?? true
        goesOn = u.object(forKey: "reply.follow") as? Bool ?? true
        minutes = min(max(1, u.object(forKey: "reply.followMinutes") as? Int ?? 3), 60)
        load(keyFile)
    }
    /// Again when the machine starts: the window may have been opened before the place of the key was known.
    func load(_ f: URL?) {
        guard let f else { return }
        keyFile = f
        if ai == nil, let k = try? String(contentsOf: f, encoding: .utf8), !k.isEmpty { ai = DeepSeek(key: k); hasKey = true }
    }

    var watch: [String] {
        groups.components(separatedBy: CharacterSet(charactersIn: "\n,，;；")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !Names.norm($0).isEmpty }
    }

    func connect(_ h: Hands, scale: Double) {
        let r = Reader(h, scale: scale)
        r.interrupted = { [weak self] in DispatchQueue.main.sync { self?.personBusy() ?? false } }
        r.reading = { [weak self] t in DispatchQueue.main.async { if let self, self.on { self.status = "正在读“\(t)”…" } } }
        reader = r
        if UserDefaults.standard.bool(forKey: "reply.on"), hasKey, !watch.isEmpty { start() }
    }

    func setKey(_ k: String) {
        let k = k.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, k.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else { keyNote = "密钥格式不对"; return }
        checking = true; keyNote = "正在验证…"
        let a = DeepSeek(key: k)
        DispatchQueue.global().async {
            var note: String?
            do { try a.check() } catch { note = error.localizedDescription }
            DispatchQueue.main.async {
                self.checking = false
                if let note { self.keyNote = note; return }
                if let f = self.keyFile {
                    try? FileManager.default.removeItem(at: f)
                    guard FileManager.default.createFile(atPath: f.path, contents: Data(k.utf8), attributes: [.posixPermissions: 0o600]) else { self.keyNote = "密钥保存失败"; return }
                }
                self.ai = a; self.hasKey = true; self.keyNote = ""
            }
        }
    }
    func removeKey() {
        stop()
        if let keyFile { try? FileManager.default.removeItem(at: keyFile) }
        ai = nil; hasKey = false; keyNote = ""
    }

    func start() {
        guard reader != nil else { status = "微信还没启动好，稍等再点"; return }
        guard hasKey, !watch.isEmpty else { return }
        on = true; save("reply.on", true); status = "正在查看…"
        // Otherwise macOS slows the timer down while the window is in the background.
        if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "看群消息") }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.round() }
        round()
    }
    func stop(remember: Bool = true) {
        on = false; timer?.invalidate(); timer = nil; status = "已停止"
        if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        if remember { save("reply.on", false) }
    }

    private func note(_ t: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        log.insert(f.string(from: Date()) + "  " + t, at: 0)
        if log.count > 40 { log.removeLast() }
    }
    private func hold(_ v: Bool) { lock.lock(); handsOn = v; lock.unlock() }
    private var pressing = false // something waits for the window: an answer to send, a picture to open
    private func urgent(_ v: Bool) { lock.lock(); pressing = v; lock.unlock() }
    private func isUrgent() -> Bool { lock.lock(); defer { lock.unlock() }; return pressing }

    /// Looks at the window, reads what is new and hands it over. Meanwhile DeepSeek works on what was read before.
    private func round() {
        guard on, !looking, sending == nil, let reader else { return }
        if personBusy() { status = Reader.interruption; work.async { reader.lost() }; return }
        think()
        if sendNext() { return }
        looking = true; urgent(false)
        let watch = self.watch, quick = when == .at, names = Reader.nicks(about)
        let deep = asking.isEmpty && todo.isEmpty
        let going = follow.filter { $0.value.contains { goes($0) } }.map(\.key)
        work.async {
            var end: String?
            self.hold(true)
            reader.quick = quick; reader.names = names; reader.going = going
            do { try reader.fresh(watch, deep: deep, enough: self.isUrgent) { c in DispatchQueue.main.async { self.got(c) } } } catch { end = error.localizedDescription }
            self.hold(false)
            DispatchQueue.main.async {
                self.looking = false
                guard self.on else { return }
                let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
                let busy = self.asking.count, text = end ?? (Date() < self.rest ? self.trouble : busy > 0 ? "DeepSeek 正在看 \(busy) 个群" : "运行中")
                self.status = "\(text)（\(f.string(from: Date()))）"
                self.sendNext()
            }
        }
    }

    /// Chats are thought about several at a time, but each by itself in order. All of this on the main thread.
    static let atOnce = 4
    private var asking: Set<String> = []
    private var rest = Date.distantPast, trouble = "" // after a problem, a pause
    private let minds = DispatchQueue(label: "assistant.minds", attributes: .concurrent)

    private func got(_ c: Reader.Chat) {
        guard on else { return }
        put(c)
        think()
    }
    /// A newer reading replaces the one that is still waiting.
    private func put(_ c: Reader.Chat) {
        var c = c
        if todo.contains(where: { $0.title == c.title && $0.called }) { c.called = true }
        todo.removeAll { $0.title == c.title }
        todo.append(c)
    }
    private func think() {
        guard on, let ai, let reader, Date() > rest, !personBusy() else { return }
        let watch = self.watch
        todo.removeAll { c in !watch.contains { Names.has(c.title, $0) } }
        for c in todo {
            let k = Names.norm(c.title)
            guard asking.count < Assistant.atOnce else { return }
            // What was read last builds on the answer before it: that one goes out first.
            guard !asking.contains(k), !drafts.contains(where: { $0.auto && Names.norm($0.group) == k }) else { continue }
            todo.removeAll { $0.title == c.title }
            asking.insert(k)
            ask(c, k, ai, reader)
        }
    }
    private func ask(_ c: Reader.Chat, _ k: String, _ ai: DeepSeek, _ reader: Reader) {
        let about = self.about, when = self.when, web = self.web, before = self.before[k] ?? ""
        let done = (self.done[k] ?? []).map { "\($0.to) → \($0.text)" }
        let queued = auto ? drafts.filter { Names.norm($0.group) == k }.map { "\($0.quote) → \($0.reply)" } : []
        let people = when == .at ? (follow[k] ?? []).filter { goes($0, c.noticed) }.map(\.name) : []
        minds.async {
            var ai = ai, tokens = 0, away = 0.0 // away: spent opening pictures
            ai.used = { tokens += $0 }
            ai.view = { n in
                let t = Date()
                defer { away += Date().timeIntervalSince(t) }
                self.urgent(true) // the window is needed: reading stops after the chat it is at
                return try self.work.sync {
                    self.hold(true); defer { self.hold(false) }
                    do { return try reader.view(c, n) } catch {
                        if error.localizedDescription == Reader.interruption { throw error } // later
                        return nil // answered by the small picture
                    }
                }
            }
            // Only messages with an @ are answered: without one there is nothing to ask DeepSeek, which costs time and money.
            let skip = when == .at && !c.called && !Reader.mentioned(before, c.text, about: about) && !Reader.spoke(people, before, c.text)
            let t0 = Date()
            let r: Result<DeepSeek.Answer?, Error> = Result {
                if skip { return nil }
                var a = try ai.ask(c, about: about, when: when, web: web, before: before, done: done, queued: queued, follow: people)
                a.took = Date().timeIntervalSince(t0) - away
                return a
            }
            let now = Reader.history(before, c.text)
            DispatchQueue.main.async {
                self.asking.remove(k)
                if tokens > 0 || skip { self.stats.add { $0.tokens += tokens; $0.skipped = ($0.skipped ?? 0) + (skip ? 1 : 0) } }
                switch r {
                case .success(let a):
                    self.before[k] = now
                    guard self.on else { return }
                    if let a { self.take(c, a); self.urgent(true) }
                case .failure(let e): // asked again after a moment, unless there is a newer reading by then
                    self.trouble = e.localizedDescription; self.rest = Date().addingTimeInterval(2)
                    if self.todo.contains(where: { $0.title == c.title }) { if c.called, let i = self.todo.firstIndex(where: { $0.title == c.title }) { self.todo[i].called = true } } else { self.todo.insert(c, at: 0) }
                }
                self.think()
                self.sendNext()
            }
        }
    }

    private func take(_ c: Reader.Chat, _ a: DeepSeek.Answer) {
        let key = Names.norm(c.title)
        if !auto { // drafts are only a proposal: the newest reading replaces them, except what the user has changed
            drafts.removeAll { Names.norm($0.group) == key && !$0.edited }
            for i in drafts.indices where Names.norm(drafts[i].group) == key { drafts[i].note = "群里有新消息，你改过的内容先保留，请看过再发" }
        }
        if a.opened > 0 { note("\(c.title)：点开看了 \(a.opened) 张大图") }
        if a.looked > 0 { stats.add { $0.looked += a.looked } }
        if a.replies.isEmpty { stats.add { $0.passed += 1 }; note("\(c.title)：不用回。\(a.reason)"); return }
        var held = 0, why = ""
        for r in a.replies {
            if auto && !autoAll && r.sensitive {
                stats.add { $0.ignored += 1; if r.at { $0.mentions += 1 } }
                note("\(c.title)：敏感话题，已忽略“\(r.to)”"); remember(key, r.to, "（敏感，不回）")
                continue
            }
            // The model is told what was answered; this catches it answering the same message once more.
            if (done[key] ?? []).contains(where: { Names.alike($0.to, r.to) > 0.9 && ($0.text == Assistant.dropped || Names.alike($0.text, r.text) > 0.7) })
                || drafts.contains(where: { Names.norm($0.group) == key && Names.alike($0.quote, r.to) > 0.9 && !$0.quote.isEmpty }) { continue }
            var d = Draft(group: c.title, quote: r.to, reason: a.reason, sensitive: r.sensitive, reply: r.text, seen: c.mark)
            d.noticed = c.noticed; d.thought = a.took; d.at = r.at
            if c.partial { d.note = "新消息太多，只读了最近 \(c.images.count) 屏" }
            if auto {
                if Limits.risky(r.text) { d.note = "回复里有链接或长号码，没有自动发，等你确认" }
                else if Limits.promises(r.text) { d.note = "回复里答应了做不到的事，没有自动发，等你确认" }
                else if r.text.contains("\n") || r.text.count > 200 { d.note = "回复太长，没有自动发，等你确认" }
                else { d.auto = true }
            }
            drafts.append(d)
            stats.add { if r.at { $0.mentions += 1 }; if !d.auto { $0.held += 1 } }
            if !d.auto { held += 1; if auto { why = "（" + d.note.replacingOccurrences(of: "，没有自动发，等你确认", with: "") + "）" } }
        }
        if held > 0 {
            note("\(c.title)：读了 \(c.images.count) 屏，拟好 \(held) 条回复，等你确认\(why)")
            NSApp?.requestUserAttention(.informationalRequest)
        }
    }
    private func remember(_ key: String, _ to: String, _ text: String) { done[key] = Array(((done[key] ?? []) + [(to, text)]).suffix(20)) }

    /// Sends the next automatic reply that is due. True when it started one.
    @discardableResult private func sendNext() -> Bool {
        guard on, auto, sending == nil, !looking, !personBusy() else { return false }
        for i in drafts.indices where drafts[i].auto {
            guard watch.contains(where: { Names.has(drafts[i].group, $0) }) else { drafts[i].auto = false; continue }
            guard let w = limits.wait(drafts[i].group) else {
                drafts[i].auto = false
                drafts[i].note = "这个群一小时内已自动发了 \(Limits.perHour) 条，这条等你确认"
                note("\(drafts[i].group)：达到每小时上限，暂停自动发送")
                continue
            }
            if w == 0 { send(drafts[i]); return true }
        }
        return false
    }

    private var follow: [String: [(name: String, at: Date)]] = [:] // main thread, by chat: whose @ was answered, and when
    static var minute = 60.0
    private func goes(_ f: (name: String, at: Date), _ now: Date = Date()) -> Bool { goesOn && now < f.at.addingTimeInterval(Double(minutes) * Assistant.minute) }

    private static let dropped = "（用户选择不回）"
    func ignore(_ d: Draft) {
        drafts.removeAll { $0.id == d.id }
        if !d.quote.isEmpty { remember(Names.norm(d.group), d.quote, Assistant.dropped) } // not proposed again
        note("\(d.group)：已忽略")
    }

    func send(_ d: Draft) {
        let text = d.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sending == nil, let reader, !text.isEmpty else { return }
        sending = d.id
        // In a busy group something new always arrives, and every message to the user gets its answer: automatic replies go
        // out anyway, and what is new is read right afterwards.
        let key = Names.norm(d.group)
        work.async {
            self.hold(true)
            let r = Result { try reader.send(text, to: d.group, seen: d.auto ? nil : d.seen) }
            self.hold(false)
            DispatchQueue.main.async {
                self.sending = nil
                let i = self.drafts.firstIndex { $0.id == d.id }
                switch r {
                case .success(.ok):
                    if let i { self.drafts.remove(at: i) }
                    self.remember(key, d.quote, text)
                    if d.at, let n = Reader.sender(d.quote) {
                        self.follow[key] = (self.follow[key] ?? []).filter { $0.at > Date().addingTimeInterval(-3600) && !Reader.person($0.name, n) } + [(n, Date())]
                    }
                    self.stats.add {
                        $0.sent += 1; $0.groups[d.group, default: 0] += 1
                        if d.auto { $0.timed += 1; $0.seconds += Date().timeIntervalSince(d.noticed) }
                    }
                    if d.auto { self.limits.add(d.group) }
                    self.note("\(d.group)：\(d.auto ? "自动发送" : "已发送")“\(text)”" + (d.auto ? "（\(Int(Date().timeIntervalSince(d.noticed).rounded())) 秒，其中 DeepSeek \(Int(d.thought.rounded())) 秒）" : ""))
                case .success(.moved(let m)):
                    if let i { self.drafts[i].seen = m; self.drafts[i].note = "群里又有新消息，还没发。看过后可再点一次发送" }
                case .failure(let e):
                    if let i { self.drafts[i].note = e.localizedDescription; self.drafts[i].auto = false }
                    self.note("\(d.group)：\(e.localizedDescription)")
                }
                self.round()
            }
        }
    }
}

struct AssistantView: View {
    @ObservedObject var m: Assistant

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button(m.on ? "停止" : "开始") { m.on ? m.stop() : m.start() }
                    .buttonStyle(.borderedProminent).disabled(!m.on && (!m.hasKey || m.watch.isEmpty))
                Text(!m.hasKey ? "先填 DeepSeek 密钥" : m.watch.isEmpty ? "先填要看的群" : m.status)
                    .foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Picker("", selection: $m.showStats) { Text("设置").tag(false); Text("数据").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if m.showStats { StatsView(m: m) } else { settings }
        }.padding(16).frame(minWidth: 480, minHeight: 600, alignment: .top)
    }

    @ViewBuilder private var settings: some View {
        Group {
            HStack(alignment: .firstTextBaseline) {
                Text("DeepSeek 密钥").frame(width: 96, alignment: .leading)
                if m.hasKey {
                    Text("已保存在这台 Mac").foregroundStyle(.secondary)
                    Button("更换") { m.removeKey() }
                } else {
                    SecureField("粘贴 API Key", text: $m.typedKey).onSubmit(saveKey)
                    Button("保存", action: saveKey).disabled(m.typedKey.isEmpty || m.checking)
                }
            }
            if !m.keyNote.isEmpty { Text(m.keyNote).foregroundStyle(.orange).font(.callout) }
            box("要看的群", "每行一个，写群名里独有的部分即可，如 CN001；只写 CN 就是所有带 CN 的群", $m.groups, 54)
            box("补充说明", "写上你的群昵称，别人 @ 你时才认得出。如：我叫小王，说话简短", $m.about, 40)
            HStack(alignment: .top) {
                Text("什么时候回").frame(width: 96, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Picker("", selection: $m.when) {
                        Text("也参与聊天").tag(DeepSeek.When.chat)
                        Text("只回需要我回的").tag(DeepSeek.When.needed)
                        Text("只回 @我 的").tag(DeepSeek.When.at)
                    }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
                    if m.when == .at {
                        HStack(spacing: 6) {
                            Toggle("接着回追问，回过 @ 之后", isOn: $m.goesOn)
                            TextField("", value: $m.minutes, format: .number).multilineTextAlignment(.trailing).frame(width: 40).disabled(!m.goesOn)
                            Stepper("", value: $m.minutes, in: 1...60).labelsHidden().disabled(!m.goesOn)
                            Text("分钟内").foregroundStyle(m.goesOn ? .primary : .secondary)
                        }
                        Text(m.goesOn ? "同一个人不带 @ 接着说的也回；再 @ 一次重新计时。没人 @ 你的群不点开" : "只回带 @ 的消息。没人 @ 你的群不点开").font(.caption).foregroundStyle(.secondary)
                    }
                    if m.when == .at && m.about.isEmpty { Text("先在“补充说明”里写上你的群昵称，否则认不出谁在 @ 你").font(.caption).foregroundStyle(.orange) }
                }
            }
            HStack(alignment: .top) {
                Text("自动发送").frame(width: 96, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("不用我确认，直接发到群里", isOn: $m.auto)
                    if m.auto { Toggle("涉及钱、承诺或敏感话题的也发（不勾就忽略）", isOn: $m.autoAll) }
                }
            }
            HStack(alignment: .top) {
                Text("联网").frame(width: 96, alignment: .leading)
                Toggle("天气、新闻这类问题先上网查再回", isOn: $m.web)
            }
            Text("这些群的聊天截图会发给 DeepSeek 处理。要看清图片才能回时，会点开大图再关掉。点开过的群，微信里的未读标记会消失。").font(.caption).foregroundStyle(.secondary)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if m.drafts.isEmpty { Text(m.auto ? "没有等着发的回复" : "没有等你确认的回复").foregroundStyle(.secondary).padding(.vertical, 8) }
                    ForEach($m.drafts) { $d in card($d) }
                    if !m.log.isEmpty {
                        Text("记录").font(.headline).padding(.top, 6)
                        ForEach(Array(m.log.enumerated()), id: \.offset) { Text($0.element).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func saveKey() { m.setKey(m.typedKey); m.typedKey = "" }

    private func box(_ title: String, _ hint: String, _ t: Binding<String>, _ h: CGFloat) -> some View {
        HStack(alignment: .top) {
            Text(title).frame(width: 96, alignment: .leading)
            TextField(hint, text: t, axis: .vertical).lineLimit(2...5).frame(minHeight: h, alignment: .top)
        }
    }

    private func card(_ d: Binding<Draft>) -> some View {
        let v = d.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(v.group).font(.headline)
                if v.sensitive { Text("敏感").font(.caption).padding(.horizontal, 6).padding(.vertical, 2).background(.orange.opacity(0.2), in: Capsule()) }
                Spacer()
                Text(v.time, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            if !v.quote.isEmpty { Text(v.quote).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
            TextField("回复内容", text: Binding(get: { d.wrappedValue.reply }, set: { d.wrappedValue.reply = $0; d.wrappedValue.edited = true; d.wrappedValue.auto = false }), axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(1...6)
            if !v.reason.isEmpty { Text("理由：\(v.reason)").font(.caption).foregroundStyle(.secondary) }
            if !v.note.isEmpty { Text(v.note).font(.callout).foregroundStyle(.orange) }
            HStack {
                Button(m.sending == v.id ? "正在发送…" : v.auto ? "马上自动发送" : "发送") { m.send(v) }
                    .buttonStyle(.borderedProminent).disabled(m.sending != nil || v.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("忽略") { m.ignore(v) }.disabled(m.sending == v.id)
            }
        }.padding(12).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
}
