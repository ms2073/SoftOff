import Darwin
import Foundation
import IOKit.ps

/// SoftOff privileged Awake helper.
///
/// Modes:
/// - `daemon` — LaunchDaemon: Unix socket + lease watchdog + pmset disablesleep
/// - `install` / `uninstall` — used by SoftOff's admin install script (must run as root)
/// - default argv: treat as daemon if uid 0, else print usage
@main
enum SoftOffAwakeHelperMain {
    static func main() {
        let args = CommandLine.arguments.dropFirst()
        let mode = args.first ?? (geteuid() == 0 ? "daemon" : "help")

        switch mode {
        case "help", "-h", "--help":
            print("""
            SoftOffAwakeHelper
              daemon              Run LaunchDaemon (root)
              install <srcPath>   Copy self to PrivilegedHelperTools + load LaunchDaemon
              uninstall           Unload LaunchDaemon + remove files
              status              One-shot status over socket (non-root OK if daemon up)
            """)
            exit(0)

        case "install":
            guard geteuid() == 0 else { fputs("install requires root\n", stderr); exit(1) }
            let src = args.dropFirst().first ?? CommandLine.arguments[0]
            exit(Installer.install(from: src) ? 0 : 1)

        case "uninstall":
            guard geteuid() == 0 else { fputs("uninstall requires root\n", stderr); exit(1) }
            exit(Installer.uninstall() ? 0 : 1)

        case "status":
            let client = HelperSocketClient()
            if let response = try? client.send(.init(cmd: .status)) {
                print(String(data: try! AwakeHelperWire.encode(response), encoding: .utf8) ?? "")
                exit(response.ok ? 0 : 2)
            }
            fputs("helper not reachable\n", stderr)
            exit(2)

        case "daemon":
            guard geteuid() == 0 else { fputs("daemon requires root\n", stderr); exit(1) }
            Daemon().run()

        default:
            fputs("unknown mode \(mode)\n", stderr)
            exit(1)
        }
    }
}

// MARK: - Installer

enum Installer {
    static func install(from sourcePath: String) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(
                atPath: "/Library/PrivilegedHelperTools",
                withIntermediateDirectories: true
            )
            if fm.fileExists(atPath: AwakeHelperConst.installBinaryPath) {
                try fm.removeItem(atPath: AwakeHelperConst.installBinaryPath)
            }
            try fm.copyItem(atPath: sourcePath, toPath: AwakeHelperConst.installBinaryPath)
            try fm.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: AwakeHelperConst.installBinaryPath
            )

            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
              <key>Label</key>
              <string>\(AwakeHelperConst.label)</string>
              <key>ProgramArguments</key>
              <array>
                <string>\(AwakeHelperConst.installBinaryPath)</string>
                <string>daemon</string>
              </array>
              <key>RunAtLoad</key>
              <true/>
              <key>KeepAlive</key>
              <true/>
              <key>StandardOutPath</key>
              <string>/var/log/softoff-awake-helper.log</string>
              <key>StandardErrorPath</key>
              <string>/var/log/softoff-awake-helper.log</string>
            </dict>
            </plist>
            """
            try plist.write(toFile: AwakeHelperConst.launchDaemonPlistPath, atomically: true, encoding: .utf8)
            try fm.setAttributes(
                [.posixPermissions: 0o644],
                ofItemAtPath: AwakeHelperConst.launchDaemonPlistPath
            )

            _ = shell("launchctl bootout system/\(AwakeHelperConst.label) >/dev/null 2>&1 || true")
            let boot = shell("launchctl bootstrap system \(AwakeHelperConst.launchDaemonPlistPath)")
            _ = shell("launchctl enable system/\(AwakeHelperConst.label)")
            _ = shell("launchctl kickstart -k system/\(AwakeHelperConst.label)")
            if boot != 0 {
                // Fallback older launchctl
                _ = shell("launchctl load -w \(AwakeHelperConst.launchDaemonPlistPath)")
            }
            // Give daemon a moment to bind the socket.
            usleep(400_000)
            return FileManager.default.fileExists(atPath: AwakeHelperConst.socketPath)
                || boot == 0
        } catch {
            fputs("install failed: \(error)\n", stderr)
            return false
        }
    }

    static func uninstall() -> Bool {
        _ = Power.setSleepDisabled(false)
        _ = shell("launchctl bootout system/\(AwakeHelperConst.label) >/dev/null 2>&1 || true")
        _ = shell("launchctl unload -w \(AwakeHelperConst.launchDaemonPlistPath) >/dev/null 2>&1 || true")
        let fm = FileManager.default
        try? fm.removeItem(atPath: AwakeHelperConst.socketPath)
        try? fm.removeItem(atPath: AwakeHelperConst.launchDaemonPlistPath)
        try? fm.removeItem(atPath: AwakeHelperConst.installBinaryPath)
        return true
    }

    @discardableResult
    private static func shell(_ command: String) -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-c", command]
        try? task.run()
        task.waitUntilExit()
        return task.terminationStatus
    }
}

// MARK: - Power / pmset

enum Power {
    @discardableResult
    static func setSleepDisabled(_ disabled: Bool) -> Bool {
        let flag = disabled ? "1" : "0"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["-a", "disablesleep", flag]
        try? task.run()
        task.waitUntilExit()
        return task.terminationStatus == 0
    }

    static func isSleepDisabled() -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["-g", "custom"]
        let pipe = Pipe()
        task.standardOutput = pipe
        try? task.run()
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        // Look for disablesleep in any custom domain output.
        for line in text.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if parts.count >= 2, parts[0] == "disablesleep" {
                return parts[1] == "1"
            }
        }
        // Fallback: parse SleepDisabled line from `pmset -g` (do not match other "1"s).
        let task2 = Process()
        task2.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task2.arguments = ["-g"]
        let pipe2 = Pipe()
        task2.standardOutput = pipe2
        try? task2.run()
        task2.waitUntilExit()
        let text2 = String(data: pipe2.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        for line in text2.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if parts.count >= 2, parts[0] == "SleepDisabled" {
                return parts[1] == "1"
            }
        }
        return false
    }

    static func onAC() -> Bool {
        let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in list {
            if let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
               let state = desc[kIOPSPowerSourceStateKey] as? String {
                return state == kIOPSACPowerValue
            }
        }
        return true
    }

    static func batteryPercent() -> Int {
        let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in list {
            if let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
               let cap = desc[kIOPSCurrentCapacityKey] as? Int {
                return cap
            }
        }
        return 100
    }
}

// MARK: - Daemon state

final class DaemonState: @unchecked Sendable {
    private let lock = NSLock()
    private var leaseExpires: Date?
    private var sessionEnds: Date?
    private var requireAC = true
    private var batteryFloor = 20
    private var active = false

    func enable(leaseSeconds: Int, maxSeconds: Int, requireAC: Bool, batteryFloor: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        if requireAC && !Power.onAC() { return "AC power required" }
        if Power.batteryPercent() <= batteryFloor { return "Battery at/under floor (\(batteryFloor)%)" }
        let maxSec = max(15, min(maxSeconds, 180 * 60))
        let lease = max(5, min(leaseSeconds, 120))
        if !Power.setSleepDisabled(true) { return "pmset disablesleep failed" }
        active = true
        self.requireAC = requireAC
        self.batteryFloor = batteryFloor
        leaseExpires = Date().addingTimeInterval(TimeInterval(lease))
        sessionEnds = Date().addingTimeInterval(TimeInterval(maxSec))
        return nil
    }

    func renew(leaseSeconds: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard active else { return "not active" }
        if let sessionEnds, Date() >= sessionEnds {
            clearLocked(reason: "session max duration")
            return "session expired"
        }
        if requireAC && !Power.onAC() {
            clearLocked(reason: "AC unplugged")
            return "AC unplugged"
        }
        if Power.batteryPercent() <= batteryFloor {
            clearLocked(reason: "battery floor")
            return "battery floor"
        }
        let lease = max(5, min(leaseSeconds, 120))
        leaseExpires = Date().addingTimeInterval(TimeInterval(lease))
        if !Power.isSleepDisabled() {
            _ = Power.setSleepDisabled(true)
        }
        return nil
    }

    func disable() {
        lock.lock(); defer { lock.unlock() }
        clearLocked(reason: "client disable")
    }

    func tick() {
        lock.lock(); defer { lock.unlock() }
        guard active else { return }
        if let leaseExpires, Date() >= leaseExpires {
            clearLocked(reason: "lease expired")
            return
        }
        if let sessionEnds, Date() >= sessionEnds {
            clearLocked(reason: "session max duration")
            return
        }
        if requireAC && !Power.onAC() {
            clearLocked(reason: "AC unplugged")
            return
        }
        if Power.batteryPercent() <= batteryFloor {
            clearLocked(reason: "battery floor")
            return
        }
    }

    func snapshot() -> AwakeHelperResponse {
        lock.lock(); defer { lock.unlock() }
        return AwakeHelperResponse(
            ok: true,
            message: active ? "active" : "idle",
            active: active,
            sleepDisabled: Power.isSleepDisabled(),
            leaseExpiresAt: leaseExpires?.timeIntervalSince1970,
            sessionEndsAt: sessionEnds?.timeIntervalSince1970,
            onAC: Power.onAC(),
            batteryPercent: Power.batteryPercent()
        )
    }

    private func clearLocked(reason: String) {
        _ = Power.setSleepDisabled(false)
        active = false
        leaseExpires = nil
        sessionEnds = nil
        NSLog("SoftOffAwakeHelper cleared disablesleep (%@)", reason)
    }
}

// MARK: - Daemon loop

final class Daemon {
    private let state = DaemonState()
    private var serverFD: Int32 = -1

    func run() {
        signal(SIGTERM) { _ in
            _ = Power.setSleepDisabled(false)
            try? FileManager.default.removeItem(atPath: AwakeHelperConst.socketPath)
            exit(0)
        }
        signal(SIGINT) { _ in
            _ = Power.setSleepDisabled(false)
            try? FileManager.default.removeItem(atPath: AwakeHelperConst.socketPath)
            exit(0)
        }

        // Ensure sleep is normal at daemon start (crash recovery).
        _ = Power.setSleepDisabled(false)
        bindSocket()

        DispatchQueue.global(qos: .utility).async { [state] in
            while true {
                state.tick()
                Thread.sleep(forTimeInterval: 2.0)
            }
        }

        NSLog("SoftOffAwakeHelper daemon listening on %@", AwakeHelperConst.socketPath)
        acceptLoop()
    }

    private func bindSocket() {
        try? FileManager.default.removeItem(atPath: AwakeHelperConst.socketPath)
        serverFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard serverFD >= 0 else {
            perror("socket")
            exit(1)
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = AwakeHelperConst.socketPath
        path.withCString { src in
            withUnsafeMutablePointer(to: &addr.sun_path) { dst in
                dst.withMemoryRebound(to: CChar.self, capacity: 104) { dstPtr in
                    strncpy(dstPtr, src, 103)
                }
            }
        }

        let bindOK = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(serverFD, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindOK == 0 else {
            perror("bind")
            exit(1)
        }
        // Allow SoftOff (user) to connect.
        _ = chmod(AwakeHelperConst.socketPath, 0o666)
        guard listen(serverFD, 8) == 0 else {
            perror("listen")
            exit(1)
        }
    }

    private func acceptLoop() {
        while true {
            let client = accept(serverFD, nil, nil)
            if client < 0 { continue }
            DispatchQueue.global(qos: .userInitiated).async {
                self.handle(client: client)
            }
        }
    }

    private func handle(client: Int32) {
        defer { close(client) }
        var buffer = [UInt8](repeating: 0, count: 8192)
        let n = read(client, &buffer, buffer.count)
        guard n > 0 else { return }
        let data = Data(buffer.prefix(n))
        let response: AwakeHelperResponse
        do {
            let request = try AwakeHelperWire.decodeRequest(from: data)
            response = process(request)
        } catch {
            response = AwakeHelperResponse(ok: false, message: "bad request: \(error)")
        }
        if let out = try? AwakeHelperWire.encode(response) {
            out.withUnsafeBytes { raw in
                if let base = raw.bindMemory(to: UInt8.self).baseAddress {
                    _ = write(client, base, out.count)
                }
            }
        }
    }

    private func process(_ request: AwakeHelperRequest) -> AwakeHelperResponse {
        switch request.cmd {
        case .ping:
            return AwakeHelperResponse(ok: true, message: "pong", active: state.snapshot().active)

        case .status:
            return state.snapshot()

        case .enable:
            let lease = request.leaseSeconds ?? AwakeHelperConst.defaultLeaseSeconds
            let maxSeconds = request.maxSeconds ?? (60 * 60)
            let requireAC = request.requireAC ?? true
            let floor = request.batteryFloor ?? 20
            if let err = state.enable(
                leaseSeconds: lease,
                maxSeconds: maxSeconds,
                requireAC: requireAC,
                batteryFloor: floor
            ) {
                return AwakeHelperResponse(ok: false, message: err, active: false, sleepDisabled: Power.isSleepDisabled())
            }
            var snap = state.snapshot()
            snap.message = "enabled"
            return snap

        case .renew:
            let lease = request.leaseSeconds ?? AwakeHelperConst.defaultLeaseSeconds
            if let err = state.renew(leaseSeconds: lease) {
                return AwakeHelperResponse(ok: false, message: err, active: false, sleepDisabled: Power.isSleepDisabled())
            }
            var snap = state.snapshot()
            snap.message = "renewed"
            return snap

        case .disable:
            state.disable()
            return AwakeHelperResponse(
                ok: true,
                message: "disabled",
                active: false,
                sleepDisabled: Power.isSleepDisabled(),
                onAC: Power.onAC(),
                batteryPercent: Power.batteryPercent()
            )
        }
    }
}

// MARK: - Client (used by status CLI)

struct HelperSocketClient {
    func send(_ request: AwakeHelperRequest) throws -> AwakeHelperResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw NSError(domain: "awake", code: 1) }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = AwakeHelperConst.socketPath
        path.withCString { src in
            withUnsafeMutablePointer(to: &addr.sun_path) { dst in
                dst.withMemoryRebound(to: CChar.self, capacity: 104) { dstPtr in
                    strncpy(dstPtr, src, 103)
                }
            }
        }
        let connected = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { throw NSError(domain: "awake", code: 2) }

        let payload = try AwakeHelperWire.encode(request)
        try payload.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            let wrote = write(fd, base, payload.count)
            if wrote < 0 { throw NSError(domain: "awake", code: 3) }
        }

        var buffer = [UInt8](repeating: 0, count: 8192)
        let n = read(fd, &buffer, buffer.count)
        guard n > 0 else { throw NSError(domain: "awake", code: 4) }
        return try AwakeHelperWire.decodeResponse(from: Data(buffer.prefix(n)))
    }
}
