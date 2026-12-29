import AppKit
import Virtualization

/// Sends clicks and keys to the VM's own USB pointer and keyboard, through the same view a person uses.
/// The events are handed to that view only: the Mac's pointer, focus and other apps are not touched.
final class Input: @unchecked Sendable {
    private let view: VZVirtualMachineView
    private let queue = DispatchQueue(label: "input")
    private var busy = false // main thread only, like the two below
    private var dropped: Set<String> = []
    private var monitor: Any?

    init(_ v: VZVirtualMachineView) {
        view = v
        // While an action runs, a hand on the mouse or keyboard must not shift it. A release is dropped only together with
        // its press, so nothing gets stuck.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                                              .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
                                                              .otherMouseDragged, .scrollWheel, .keyDown, .keyUp]) { [weak self] e in
            guard let self, e.window === self.view.window else { return e }
            switch e.type {
            case .leftMouseUp, .rightMouseUp, .otherMouseUp: return self.dropped.remove("b\(e.buttonNumber)") == nil ? e : nil
            case .keyUp: return self.dropped.remove("k\(e.keyCode)") == nil ? e : nil
            default: break
            }
            guard self.busy else { return e }
            switch e.type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown: self.dropped.insert("b\(e.buttonNumber)")
            case .keyDown: self.dropped.insert("k\(e.keyCode)")
            default: break
            }
            return nil
        }
    }
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    /// `screen` is the guest's size in pixels, the same coordinates as a screenshot. `done` gets an error text, or nil.
    func perform(_ q: [String: Any], screen: CGSize, done: @escaping @Sendable (String?) -> Void) {
        let run: () throws -> Void
        do {
            switch q["op"] as? String {
            case "click":
                let p = try point(q, screen), n = try number(q["count"] ?? 1, 1...3), b = try number(q["button"] ?? 1, 1...3)
                run = { try self.click(p, count: n, button: b) }
            case "scroll":
                let p = try point(q, screen), n = try number(q["amount"], -50...50)
                run = { try self.scroll(p, n) }
            case "key":
                let k = try Keys.parse(q["keys"] as? String ?? "")
                run = { try self.press(k) }
            default: throw Problem("unknown action")
            }
        } catch { return done(error.localizedDescription) }
        queue.async {
            DispatchQueue.main.sync { self.busy = true }
            defer { DispatchQueue.main.sync { self.busy = false } }
            do { try run(); done(nil) } catch { done(error.localizedDescription) }
        }
    }

    private func number(_ v: Any?, _ r: ClosedRange<Int>) throws -> Int {
        guard let n = (v as? NSNumber)?.intValue, r.contains(n) else { throw Problem("out of range") }
        return n
    }

    private func point(_ q: [String: Any], _ s: CGSize) throws -> CGPoint {
        guard s.width > 1, s.height > 1 else { throw Problem("screen not ready") }
        let x = try number(q["x"], 0...Int(s.width) - 1), y = try number(q["y"], 0...Int(s.height) - 1)
        return CGPoint(x: (Double(x) + 0.5) / s.width, y: (Double(y) + 0.5) / s.height)
    }

    /// Runs on the main thread; fails when the window is gone.
    private func send(_ make: (NSWindow) -> Void) throws {
        let ok = DispatchQueue.main.sync { () -> Bool in
            guard let w = view.window else { return false }
            make(w)
            return true
        }
        if !ok { throw Problem("window not ready") }
    }

    private func mouse(_ t: NSEvent.EventType, _ p: CGPoint, _ clicks: Int = 0) throws {
        try send { w in
            // The guest picture keeps its shape inside the view, which counts from the bottom left.
            let b = view.bounds
            let at = view.convert(CGPoint(x: b.minX + p.x * b.width, y: view.isFlipped ? p.y * b.height : (1 - p.y) * b.height), to: nil)
            let down = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(t)
            guard var e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks,
                                             pressure: down ? 1 : 0) else { return }
            // AppKit leaves the button number at 0 (left) here, and the view goes by that number.
            let button: Int64 = [.rightMouseDown, .rightMouseUp].contains(t) ? 1 : [.otherMouseDown, .otherMouseUp].contains(t) ? 2 : 0
            if button > 0 {
                guard let c = e.cgEvent else { return }
                c.setIntegerValueField(.mouseEventButtonNumber, value: button)
                guard let fixed = NSEvent(cgEvent: c) else { return }
                e = fixed
            }
            switch t {
            case .leftMouseDown: view.mouseDown(with: e)
            case .leftMouseUp: view.mouseUp(with: e)
            case .rightMouseDown: view.rightMouseDown(with: e)
            case .rightMouseUp: view.rightMouseUp(with: e)
            case .otherMouseDown: view.otherMouseDown(with: e)
            case .otherMouseUp: view.otherMouseUp(with: e)
            default: view.mouseMoved(with: e)
            }
        }
    }

    private func click(_ p: CGPoint, count: Int, button: Int) throws {
        let (down, up): (NSEvent.EventType, NSEvent.EventType) =
            [1: (.leftMouseDown, .leftMouseUp), 2: (.otherMouseDown, .otherMouseUp), 3: (.rightMouseDown, .rightMouseUp)][button]!
        try mouse(.mouseMoved, p)
        usleep(60_000)
        for i in 1...count {
            try mouse(down, p, i)
            usleep(50_000)
            try mouse(up, p, i)
            usleep(60_000)
        }
    }

    private func scroll(_ p: CGPoint, _ n: Int) throws {
        try mouse(.mouseMoved, p)
        usleep(60_000)
        for _ in 0..<abs(n) { // 12 lines arrive in the guest as one wheel notch
            try send { _ in
                if let c = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: n > 0 ? -12 : 12, wheel2: 0, wheel3: 0),
                   let e = NSEvent(cgEvent: c) { view.scrollWheel(with: e) }
            }
            usleep(30_000)
        }
    }

    private func key(_ t: NSEvent.EventType, _ code: UInt16, _ flags: NSEvent.ModifierFlags) throws {
        try send { w in
            guard let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                                           isARepeat: false, keyCode: code) else { return }
            switch t {
            case .keyDown: view.keyDown(with: e)
            case .keyUp: view.keyUp(with: e)
            default: view.flagsChanged(with: e)
            }
        }
    }

    private func press(_ k: Keys.Combo) throws {
        var flags: NSEvent.ModifierFlags = []
        for m in k.modifiers { flags.formUnion(m.flag); try key(.flagsChanged, m.code, flags); usleep(20_000) }
        defer {
            for m in k.modifiers.reversed() { flags.subtract(m.flag); try? key(.flagsChanged, m.code, flags); usleep(20_000) }
        }
        try key(.keyDown, k.code, flags)
        usleep(40_000)
        try key(.keyUp, k.code, flags)
        usleep(30_000)
    }
}

/// Key names as xdotool spells them ("Return", "ctrl+v"), mapped to key positions on a US keyboard.
enum Keys {
    struct Modifier { let code: UInt16, flag: NSEvent.ModifierFlags }
    struct Combo { let modifiers: [Modifier], code: UInt16 }

    // The low bits say "left-hand key", as real events do.
    private static func left(_ f: NSEvent.ModifierFlags, _ bit: UInt) -> NSEvent.ModifierFlags { f.union(.init(rawValue: bit)) }
    private static let modifiers: [String: Modifier] = [
        "ctrl": .init(code: 59, flag: left(.control, 0x1)), "control": .init(code: 59, flag: left(.control, 0x1)),
        "shift": .init(code: 56, flag: left(.shift, 0x2)), "alt": .init(code: 58, flag: left(.option, 0x20)),
        "super": .init(code: 55, flag: left(.command, 0x8))]
    private static let codes: [String: UInt16] = {
        var m: [String: UInt16] = [
            "return": 36, "enter": 36, "kp_enter": 76, "tab": 48, "space": 49, "backspace": 51, "escape": 53, "esc": 53, "delete": 117,
            "home": 115, "end": 119, "page_up": 116, "prior": 116, "page_down": 121, "next": 121, "left": 123, "right": 124, "down": 125, "up": 126,
            "minus": 27, "equal": 24, "bracketleft": 33, "bracketright": 30, "backslash": 42, "semicolon": 41, "apostrophe": 39,
            "comma": 43, "period": 47, "slash": 44, "grave": 50]
        for (c, k) in zip("abcdefghijklmnopqrstuvwxyz", [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6] as [UInt16]) { m[String(c)] = k }
        for (c, k) in zip("0123456789", [29, 18, 19, 20, 21, 23, 22, 26, 28, 25] as [UInt16]) { m[String(c)] = k }
        for (i, k) in ([122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111] as [UInt16]).enumerated() { m["f\(i + 1)"] = k }
        return m
    }()

    static func parse(_ s: String) throws -> Combo {
        var parts = s.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard s.count <= 60, let last = parts.popLast(), let code = codes[last.lowercased()] else { throw Problem("bad key") }
        var mods = try parts.map { p -> Modifier in
            guard let m = modifiers[p.lowercased()] else { throw Problem("bad key") }
            return m
        }
        if last.count == 1, last != last.lowercased(), !mods.contains(where: { $0.code == 56 }) { mods.append(modifiers["shift"]!) }
        return Combo(modifiers: mods, code: code)
    }
}
