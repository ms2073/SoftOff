import AppKit
import Darwin
import Foundation

/// Talks to the SoftOffAwakeHelper LaunchDaemon over a Unix socket.
/// Install/uninstall uses a one-time admin `osascript` privilege prompt.
@MainActor
final class AwakeHelperClient {
    enum ClientError: LocalizedError {
        case helperMissing
        case notReachable
        case installFailed(String)
        case commandFailed(String)

        var errorDescription: String? {
            switch self {
            case .helperMissing: return "Awake helper binary missing from SoftOff.app"
            case .notReachable: return "Awake helper is not running"
            case .installFailed(let s): return "Helper install failed: \(s)"
            case .commandFailed(let s): return s
            }
        }
    }

    var isReachable: Bool {
        (try? send(.init(cmd: .ping)))?.ok == true
    }

    var isInstalledOnDisk: Bool {
        FileManager.default.fileExists(atPath: AwakeHelperConst.installBinaryPath)
            && FileManager.default.fileExists(atPath: AwakeHelperConst.launchDaemonPlistPath)
    }

    func bundledHelperURL() -> URL? {
        Bundle.main.url(forAuxiliaryExecutable: AwakeHelperConst.bundleHelperName)
            ?? Bundle.main.bundleURL
                .appendingPathComponent("Contents/MacOS/\(AwakeHelperConst.bundleHelperName)")
    }

    @discardableResult
    func send(_ request: AwakeHelperRequest) throws -> AwakeHelperResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ClientError.notReachable }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        AwakeHelperConst.socketPath.withCString { src in
            withUnsafeMutablePointer(to: &addr.sun_path) { dst in
                dst.withMemoryRebound(to: CChar.self, capacity: 104) { dstPtr in
                    strncpy(dstPtr, src, 103)
                }
            }
        }

        let connected = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { throw ClientError.notReachable }

        let payload = try AwakeHelperWire.encode(request)
        let wrote = payload.withUnsafeBytes { raw -> Int in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return -1 }
            return write(fd, base, payload.count)
        }
        guard wrote > 0 else { throw ClientError.notReachable }

        var buffer = [UInt8](repeating: 0, count: 8192)
        let n = read(fd, &buffer, buffer.count)
        guard n > 0 else { throw ClientError.notReachable }
        return try AwakeHelperWire.decodeResponse(from: Data(buffer.prefix(Int(n))))
    }

    func installHelper() throws {
        guard let helperURL = bundledHelperURL(),
              FileManager.default.fileExists(atPath: helperURL.path) else {
            throw ClientError.helperMissing
        }

        let src = helperURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let script = """
        do shell script "'\(src)' install '\(src)'" with administrator privileges
        """
        let appleScript = NSAppleScript(source: script)
        var error: NSDictionary?
        _ = appleScript?.executeAndReturnError(&error)
        if let error {
            let message = error[NSAppleScript.errorMessage] as? String ?? String(describing: error)
            throw ClientError.installFailed(message)
        }

        for _ in 0..<20 {
            if isReachable { return }
            Thread.sleep(forTimeInterval: 0.15)
        }
        if isInstalledOnDisk { return }
        throw ClientError.installFailed("Daemon did not come up after install")
    }

    func uninstallHelper() throws {
        let binary: String
        if let helperURL = bundledHelperURL(),
           FileManager.default.fileExists(atPath: helperURL.path) {
            binary = helperURL.path
        } else if FileManager.default.fileExists(atPath: AwakeHelperConst.installBinaryPath) {
            binary = AwakeHelperConst.installBinaryPath
        } else {
            throw ClientError.helperMissing
        }

        let src = binary.replacingOccurrences(of: "'", with: "'\\''")
        let script = """
        do shell script "'\(src)' uninstall" with administrator privileges
        """
        let appleScript = NSAppleScript(source: script)
        var error: NSDictionary?
        _ = appleScript?.executeAndReturnError(&error)
        if let error {
            let message = error[NSAppleScript.errorMessage] as? String ?? String(describing: error)
            throw ClientError.installFailed(message)
        }
    }
}
