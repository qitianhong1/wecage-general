import Foundation
import Virtualization

/// Files and settings that belong to this installation. Nothing here is shipped inside the app.
struct Store {
    let dir: URL
    var system: URL { dir.appendingPathComponent("system.img") }
    var data: URL { dir.appendingPathComponent("data.img") }
    var token: URL { dir.appendingPathComponent("api-token") }
    private var settings: URL { dir.appendingPathComponent("settings.json") }

    struct Settings: Codable {
        var machineID: String
        var mac: String
        var platformID: Data
        var systemVersion: String?
    }

    init() throws {
        let fm = FileManager.default
        if let p = ProcessInfo.processInfo.environment["WXCAGE_HOME"], !p.isEmpty {
            dir = URL(fileURLWithPath: p, isDirectory: true)
        } else {
            dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("WeChatCage", isDirectory: true)
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func load() throws -> Settings {
        if let d = try? Data(contentsOf: settings) { return try JSONDecoder().decode(Settings.self, from: d) }
        let s = Settings(machineID: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
                         mac: VZMACAddress.randomLocallyAdministered().string,
                         platformID: VZGenericMachineIdentifier().dataRepresentation,
                         systemVersion: nil)
        try save(s)
        return s
    }

    func save(_ s: Settings) throws {
        try JSONEncoder().encode(s).write(to: settings, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settings.path)
    }

    /// Unpacks the bundled system disk on first start and after an app upgrade. The data disk is never replaced.
    func prepare() throws -> Settings {
        var s = try load()
        let fm = FileManager.default
        guard let res = Bundle.main.resourceURL,
              let want = try? String(contentsOf: res.appendingPathComponent("system.version"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines) else { throw Problem("软件包不完整，请重新安装。") }
        if s.systemVersion != want || !fm.fileExists(atPath: system.path) {
            let tmp = dir.appendingPathComponent("unpack", isDirectory: true)
            try? fm.removeItem(at: tmp)
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tmp) }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            p.arguments = ["-xf", res.appendingPathComponent("system.tar.xz").path, "-C", tmp.path]
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw Problem("系统解压失败，请检查磁盘空间。") }
            try? fm.removeItem(at: system)
            try fm.moveItem(at: tmp.appendingPathComponent("system.img"), to: system)
            s.systemVersion = want
            try save(s)
        }
        if !fm.fileExists(atPath: data.path) {
            guard fm.createFile(atPath: data.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw Problem("无法创建数据盘。")
            }
            let h = try FileHandle(forWritingTo: data)
            try h.truncate(atOffset: 64 << 30) // sparse: only used space is stored
            try h.close()
        }
        return s
    }
}

struct Problem: LocalizedError {
    let text: String
    init(_ t: String) { text = t }
    var errorDescription: String? { text }
}

enum Machine {
    static func configuration(store: Store, settings: Store.Settings, scale: Double, pixels: CGSize) throws -> VZVirtualMachineConfiguration {
        guard let res = Bundle.main.resourceURL else { throw Problem("软件包不完整，请重新安装。") }
        let c = VZVirtualMachineConfiguration()
        let platform = VZGenericPlatformConfiguration()
        if let id = VZGenericMachineIdentifier(dataRepresentation: settings.platformID) { platform.machineIdentifier = id }
        c.platform = platform

        let boot = VZLinuxBootLoader(kernelURL: res.appendingPathComponent("kernel"))
        boot.initialRamdiskURL = res.appendingPathComponent("initrd")
        boot.commandLine = "root=/dev/vda rw quiet loglevel=3 vt.global_cursor_default=0 systemd.show_status=false "
            + "systemd.machine_id=\(settings.machineID) wx.scale=\(scale) wx.tz=\(TimeZone.current.identifier)"
        c.bootLoader = boot

        let cpus = min(4, max(2, ProcessInfo.processInfo.processorCount / 2))
        c.cpuCount = min(max(cpus, VZVirtualMachineConfiguration.minimumAllowedCPUCount), VZVirtualMachineConfiguration.maximumAllowedCPUCount)
        c.memorySize = min(max(3 << 30, VZVirtualMachineConfiguration.minimumAllowedMemorySize), VZVirtualMachineConfiguration.maximumAllowedMemorySize)

        c.storageDevices = try [store.system, store.data].map {
            VZVirtioBlockDeviceConfiguration(attachment: try VZDiskImageStorageDeviceAttachment(
                url: $0, readOnly: false, cachingMode: .automatic, synchronizationMode: .full))
        }
        let net = VZVirtioNetworkDeviceConfiguration()
        net.attachment = VZNATNetworkDeviceAttachment()
        if let m = VZMACAddress(string: settings.mac) { net.macAddress = m }
        c.networkDevices = [net]

        let gpu = VZVirtioGraphicsDeviceConfiguration()
        gpu.scanouts = [VZVirtioGraphicsScanoutConfiguration(widthInPixels: Int(pixels.width), heightInPixels: Int(pixels.height))]
        c.graphicsDevices = [gpu]
        c.keyboards = [VZUSBKeyboardConfiguration()]
        c.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]

        // Sound output only. The microphone stays off, so the Mac never has to grant it.
        let sound = VZVirtioSoundDeviceConfiguration()
        let speaker = VZVirtioSoundDeviceOutputStreamConfiguration()
        speaker.sink = VZHostAudioOutputStreamSink()
        sound.streams = [speaker]
        c.audioDevices = [sound]

        // Clipboard shared with the Mac.
        let console = VZVirtioConsoleDeviceConfiguration()
        let spice = VZVirtioConsolePortConfiguration()
        spice.name = VZSpiceAgentPortAttachment.spiceAgentPortName
        let agent = VZSpiceAgentPortAttachment()
        agent.sharesClipboard = true
        spice.attachment = agent
        console.ports[0] = spice
        c.consoleDevices = [console]

        if let log = ProcessInfo.processInfo.environment["WXCAGE_CONSOLE_LOG"], !log.isEmpty {
            let serial = VZVirtioConsoleDeviceSerialPortConfiguration()
            serial.attachment = try VZFileSerialPortAttachment(url: URL(fileURLWithPath: log), append: false)
            c.serialPorts = [serial]
            // Only valid while this port exists: without it the kernel hangs early in boot.
            boot.commandLine += " console=hvc0"
        }
        c.socketDevices = [VZVirtioSocketDeviceConfiguration()]
        c.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]
        c.memoryBalloonDevices = [VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]
        try c.validate()
        return c
    }
}

/// One JSON request and one JSON answer per vsock connection.
final class Guest: @unchecked Sendable {
    private let device: VZVirtioSocketDevice
    init(_ d: VZVirtioSocketDevice) { device = d }

    func call(_ request: [String: Any], done: @escaping @Sendable (Data?) -> Void) {
        guard var line = try? JSONSerialization.data(withJSONObject: request) else { return done(nil) }
        line.append(10)
        let payload = line
        DispatchQueue.main.async {
            self.device.connect(toPort: 7000) { result in
                guard case .success(let conn) = result else { return done(nil) }
                let fd = dup(conn.fileDescriptor)
                conn.close()
                guard fd >= 0 else { return done(nil) }
                DispatchQueue.global().async {
                    defer { Darwin.close(fd) }
                    var tv = timeval(tv_sec: 30, tv_usec: 0)
                    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                    guard writeAll(fd, payload) else { return done(nil) }
                    var out = Data()
                    var buf = [UInt8](repeating: 0, count: 65536)
                    while out.last != 10, out.count < 64 << 20 {
                        let n = read(fd, &buf, buf.count)
                        if n <= 0 { break }
                        out.append(contentsOf: buf[0..<n])
                    }
                    done(out.last == 10 ? out : nil)
                }
            }
        }
    }
}

func writeAll(_ fd: Int32, _ d: Data) -> Bool {
    d.withUnsafeBytes { p in
        var off = 0
        while off < p.count {
            let n = write(fd, p.baseAddress! + off, p.count - off)
            if n <= 0 { return false }
            off += n
        }
        return true
    }
}
