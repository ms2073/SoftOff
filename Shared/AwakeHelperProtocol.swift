import Foundation

/// Shared constants + JSON wire protocol for SoftOff ↔ Awake privileged helper.
enum AwakeHelperConst {
    static let label = "app.softoff.SoftOff.AwakeHelper"
    static let socketPath = "/var/run/app.softoff.SoftOff.AwakeHelper.sock"
    static let installBinaryPath = "/Library/PrivilegedHelperTools/app.softoff.SoftOff.AwakeHelper"
    static let launchDaemonPlistPath = "/Library/LaunchDaemons/app.softoff.SoftOff.AwakeHelper.plist"
    static let bundleHelperName = "SoftOffAwakeHelper"
    /// SoftOff must renew before this many seconds elapse or helper clears sleep-disable.
    static let defaultLeaseSeconds = 30
    static let protocolVersion = 1
}

enum AwakeHelperCommand: String, Codable {
    case ping
    case status
    case enable
    case renew
    case disable
}

struct AwakeHelperRequest: Codable {
    var v: Int = AwakeHelperConst.protocolVersion
    var cmd: AwakeHelperCommand
    /// Soft lease heartbeat (seconds). Helper clears disablesleep if not renewed.
    var leaseSeconds: Int?
    /// Absolute max session length from first enable (seconds). Hard cap.
    var maxSeconds: Int?
    var requireAC: Bool?
    var batteryFloor: Int?
}

struct AwakeHelperResponse: Codable {
    var v: Int = AwakeHelperConst.protocolVersion
    var ok: Bool
    var message: String
    var active: Bool?
    var sleepDisabled: Bool?
    var leaseExpiresAt: TimeInterval?
    var sessionEndsAt: TimeInterval?
    var onAC: Bool?
    var batteryPercent: Int?
}

enum AwakeHelperWire {
    static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = try encoder.encode(value)
        data.append(0x0A) // newline-delimited JSON
        return data
    }

    static func decodeRequest(from data: Data) throws -> AwakeHelperRequest {
        let trimmed = data.prefix { $0 != 0x0A }
        return try JSONDecoder().decode(AwakeHelperRequest.self, from: Data(trimmed))
    }

    static func decodeResponse(from data: Data) throws -> AwakeHelperResponse {
        let trimmed = data.prefix { $0 != 0x0A }
        return try JSONDecoder().decode(AwakeHelperResponse.self, from: Data(trimmed))
    }
}
