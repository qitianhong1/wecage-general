import AppKit
import SwiftUI
import Virtualization

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, VZVirtualMachineDelegate {
    private var window: NSWindow!
    private let screen = VZVirtualMachineView()
    private let cover = NSView()
    private let label = NSTextField(labelWithString: "正在启动…")
    private let bar = NSProgressIndicator()
    private var vm: VZVirtualMachine?
    private var guest: Guest?
    private var api: API?
    private var input: Input?
    private var assistant: Assistant?
    private var helper: NSWindow?
    private var store: Store?
    private var timer: Timer?
    private var quitting = false
    private var lastAnswer = Date()
    private let apiItem = NSMenuItem(title: "允许本机自动化", action: #selector(toggleAPI), keyEquivalent: "")

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        buildWindow()
        guard VZVirtualMachine.isSupported else { return show("这台 Mac 不支持虚拟机。") }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let store = try Store()
                let settings = try store.prepare()
                DispatchQueue.main.async { self.boot(store, settings) }
            } catch {
                DispatchQueue.main.async { self.show(error.localizedDescription) }
            }
        }
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "微信笼子"
        #if TESTING
        window.title = "【测试用，请勿操作】微信笼子"
        #endif
        window.minSize = NSSize(width: 800, height: 600)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("main")
        let root = NSView()
        window.contentView = root
        screen.capturesSystemKeys = false
        if #available(macOS 14.0, *) { screen.automaticallyReconfiguresDisplay = true }
        cover.wantsLayer = true
        cover.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        for v in [screen, cover] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: root.leadingAnchor), v.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                                         v.topAnchor.constraint(equalTo: root.topAnchor), v.bottomAnchor.constraint(equalTo: root.bottomAnchor)])
        }
        label.alignment = .center
        label.font = .systemFont(ofSize: 15)
        label.maximumNumberOfLines = 0
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        let stack = NSStackView(views: [label, bar])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        cover.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: cover.centerXAnchor), stack.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
                                     bar.widthAnchor.constraint(equalToConstant: 280), label.widthAnchor.constraint(lessThanOrEqualToConstant: 480)])
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            main.addItem(top)
        }
        func item(_ t: String, _ a: Selector, _ k: String = "") -> NSMenuItem { NSMenuItem(title: t, action: a, keyEquivalent: k) }
        add("微信笼子", [item("关于微信笼子", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
                     item("隐藏", #selector(NSApplication.hide(_:)), "h"), item("退出微信笼子", #selector(NSApplication.terminate(_:)), "q")])
        add("微信", [item("重新打开微信", #selector(restartWeChat)), item("更新微信", #selector(updateWeChat)), .separator(),
                   item("回复助手…", #selector(showAssistant), "r"), .separator(), apiItem, item("复制自动化密钥", #selector(copyToken))])
        add("窗口", [item("显示主窗口", #selector(showWindow), "0"), item("最小化", #selector(NSWindow.performMiniaturize(_:)), "m"),
                   item("全屏", #selector(NSWindow.toggleFullScreen(_:)), "f")])
        apiItem.state = UserDefaults.standard.bool(forKey: "api") ? .on : .off
        NSApp.mainMenu = main
    }

    private func show(_ text: String, percent: Double? = nil, busy: Bool = false) {
        cover.isHidden = false
        label.stringValue = text
        bar.isHidden = percent == nil && !busy
        bar.isIndeterminate = percent == nil
        if let percent { bar.doubleValue = percent } else if busy { bar.startAnimation(nil) }
    }

    private func boot(_ store: Store, _ settings: Store.Settings) {
        do {
            self.store = store
            let scale = window.backingScaleFactor
            let size = window.contentView!.bounds.size
            let c = try Machine.configuration(store: store, settings: settings, scale: scale,
                                              pixels: CGSize(width: size.width * scale, height: size.height * scale))
            let vm = VZVirtualMachine(configuration: c)
            vm.delegate = self
            self.vm = vm
            screen.virtualMachine = vm
            vm.start { r in
                if case .failure(let e) = r { self.show("启动失败：\(e.localizedDescription)"); return }
                guard let d = vm.socketDevices.first as? VZVirtioSocketDevice else { return }
                let g = Guest(d)
                self.guest = g
                self.lastAnswer = Date()
                let input = Input(self.screen)
                self.input = input
                let a = self.helperModel()
                a.load(self.keyFile)
                a.connect(AppHands(g, input), scale: scale)
                if self.apiItem.state == .on { self.startAPI() }
                self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in self.poll() }
            }
        } catch { show(error.localizedDescription) }
    }

    private func poll() {
        guard !quitting else { return }
        if Date().timeIntervalSince(lastAnswer) > 60 { show("虚拟机 1 分钟没有响应。请按 Command+Q 退出后重新打开。", busy: true) }
        var share = api == nil && assistant?.on != true
        #if TESTING
        if FileManager.default.fileExists(atPath: "/tmp/wxcage-test-share") { share = true }
        #endif
        guest?.call(["op": "status", "share": share]) { d in
            guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
            let phase = j["phase"] as? String ?? "", percent = (j["percent"] as? NSNumber)?.doubleValue ?? 0
            let detail = j["detail"] as? String ?? "", running = j["running"] as? Bool ?? false
            DispatchQueue.main.async {
                guard !self.quitting else { return }
                self.lastAnswer = Date()
                switch phase {
                case "ready" where running:
                    if !self.cover.isHidden { self.cover.isHidden = true; self.window.makeFirstResponder(self.screen) }
                case "downloading" where !running: self.show("首次使用，正在从腾讯官网下载微信… \(Int(percent))%", percent: percent)
                case "installing" where !running: self.show("正在安装微信…", busy: true)
                case "error" where !running: self.show(detail == "network" ? "连不上腾讯下载服务器，正在重试…" : "微信安装包校验失败，正在重新下载…", busy: true)
                default: if !self.cover.isHidden { self.show("正在启动微信…", busy: true) }
                }
            }
        }
    }

    // MARK: menu

    @objc private func restartWeChat() { guest?.call(["op": "restart"]) { _ in } }
    @objc private func updateWeChat() {
        let a = NSAlert()
        a.messageText = "从腾讯官网更新微信？"
        a.informativeText = "下载完成后点“重新打开微信”即可使用新版，登录状态会保留。"
        a.addButton(withTitle: "更新")
        a.addButton(withTitle: "取消")
        if a.runModal() == .alertFirstButtonReturn { guest?.call(["op": "update"]) { _ in } }
    }
    @objc private func showWindow() { window.makeKeyAndOrderFront(nil) }
    @objc private func toggleAPI() {
        if apiItem.state == .on {
            api?.stop(); api = nil; apiItem.state = .off
        } else {
            apiItem.state = .on
            startAPI()
        }
        UserDefaults.standard.set(apiItem.state == .on, forKey: "api")
    }
    private func startAPI() {
        guard api == nil, let store, let guest, let input else { return }
        do {
            let a = try API(store: store, guest: guest, input: input)
            let helper = helperModel()
            a.taken = { [weak helper] in helper?.acting ?? false }
            try a.start()
            api = a
        } catch {
            apiItem.state = .off
            NSAlert(error: error).runModal()
        }
    }
    /// One assistant for the life of the app; its window is made when first opened.
    private var keyFile: URL? { store?.token.deletingLastPathComponent().appendingPathComponent("deepseek-key") }
    private func helperModel() -> Assistant {
        if let assistant { return assistant }
        let a = Assistant(keyFile: keyFile)
        a.personBusy = { [weak self] in
            guard let self, NSApp.isActive, self.window.isKeyWindow else { return false }
            return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 10
        }
        assistant = a
        return a
    }
    @objc private func showAssistant() {
        guard store != nil else { return }
        if helper == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "回复助手"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: AssistantView(m: helperModel()))
            w.center()
            w.setFrameAutosaveName("helper")
            helper = w
        }
        helper?.makeKeyAndOrderFront(nil)
    }
    @objc private func copyToken() {
        guard let store, let t = try? String(contentsOf: store.token, encoding: .utf8) else {
            let a = NSAlert()
            a.messageText = "请先打开“允许本机自动化”"
            a.runModal()
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(t, forType: .string)
    }

    #if TESTING
    func testResize() { showAssistant(); print("HELPER", helper?.isVisible ?? false, helperModel().on, helperModel().status, helperModel().watch); fflush(stdout); window.setContentSize(NSSize(width: 900, height: 640)) }
    #endif

    // MARK: life cycle

    func windowShouldClose(_ s: NSWindow) -> Bool { NSApp.hide(nil); return false } // WeChat keeps receiving
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { window.makeKeyAndOrderFront(nil); return true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let vm, vm.state == .running, !quitting else { return .terminateNow }
        quitting = true
        assistant?.stop(remember: false)
        api?.stop()
        show("正在关闭微信…", busy: true)
        guest?.call(["op": "poweroff"]) { _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            guard vm.canStop else { return NSApp.reply(toApplicationShouldTerminate: true) }
            vm.stop { _ in NSApp.reply(toApplicationShouldTerminate: true) }
        }
        return .terminateLater
    }
    func guestDidStop(_ v: VZVirtualMachine) {
        if quitting { NSApp.reply(toApplicationShouldTerminate: true) } else { timer?.invalidate(); show("微信虚拟机已关闭，请退出后重新打开。") }
    }
    func virtualMachine(_ v: VZVirtualMachine, didStopWithError e: Error) {
        if quitting { NSApp.reply(toApplicationShouldTerminate: true) } else { timer?.invalidate(); show("虚拟机意外停止：\(e.localizedDescription)") }
    }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
#if TESTING // not compiled into the released app
var sources: [DispatchSourceSignal] = []
for (sig, act) in [(SIGUSR1, { app.terminate(nil) }), (SIGUSR2, { delegate.testResize() })] as [(Int32, () -> Void)] {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler { RunLoop.main.perform(act) } // terminate must not run inside the main queue
    s.resume()
    sources.append(s)
}
#endif
app.run()
