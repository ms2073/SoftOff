import AppKit
import CoreGraphics
import Foundation
import Combine

/// Owns display enumeration and soft-disconnect.
///
/// Public CoreGraphics APIs cover listing + main/mirror queries.
/// Soft enable/disable requires private CGS/SkyLight configure SPI used by
/// Blackout / BetterDisplay / DisplayToggle — stubbed until the API spike lands.
@MainActor
final class DisplayService: ObservableObject {
    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var spiAvailable = false
    @Published var lastError: String?

    /// IDs SoftOff has intentionally soft-disconnected this session.
    private(set) var softOffIDs: Set<CGDirectDisplayID> = []

    private var reconfigurationCallback: CGDisplayReconfigurationCallBack?
    private let usePreviewFixtures: Bool

    init(usePreviewFixtures: Bool = false) {
        self.usePreviewFixtures = usePreviewFixtures
        refresh()
        // TODO(SPI): Register CGDisplayRegisterReconfigurationCallback for hotplug.
    }

    func refresh() {
        if usePreviewFixtures {
            displays = DisplayInfo.previewSamples
            softOffIDs = Set(displays.filter(\.isSoftOff).map(\.id))
            spiAvailable = false
            return
        }

        var result: [DisplayInfo] = []
        let maxDisplays: UInt32 = 16
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(maxDisplays))
        var count: UInt32 = 0
        let err = CGGetActiveDisplayList(maxDisplays, &displayIDs, &count)
        guard err == .success else {
            lastError = "CGGetActiveDisplayList failed (\(err.rawValue))"
            displays = []
            return
        }

        let mainID = CGMainDisplayID()
        for index in 0..<Int(count) {
            let id = displayIDs[index]
            let bounds = CGDisplayBounds(id)
            let width = Int(bounds.width)
            let height = Int(bounds.height)
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let name = Self.displayName(for: id) ?? (builtIn ? "Built-in Display" : "Display \(id)")
            let softOff = softOffIDs.contains(id)
            result.append(
                DisplayInfo(
                    id: id,
                    name: name,
                    isBuiltIn: builtIn,
                    isMain: id == mainID,
                    isEnabled: !softOff,
                    resolution: "\(width)×\(height)",
                    isSoftOff: softOff
                )
            )
        }

        // Soft-off displays may drop out of the active list; keep ghost rows.
        for id in softOffIDs where !result.contains(where: { $0.id == id }) {
            result.append(
                DisplayInfo(
                    id: id,
                    name: "Display \(id)",
                    isBuiltIn: false,
                    isMain: false,
                    isEnabled: false,
                    resolution: "—",
                    isSoftOff: true
                )
            )
        }

        displays = result.sorted { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn { return lhs.isBuiltIn && !rhs.isBuiltIn }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        lastError = nil
    }

    /// Soft-enable or soft-disable a display.
    @discardableResult
    func setEnabled(_ enabled: Bool, for id: CGDirectDisplayID) -> Bool {
        // Guard: never soft-off the last active desktop display.
        if !enabled {
            let remaining = displays.filter { $0.id != id && $0.isEnabled && !$0.isSoftOff }
            if remaining.isEmpty {
                lastError = "Can't soft-off the last display"
                return false
            }
        }

        // TODO(SPI): Call private CGS/SkyLight configure to attach/detach `id`
        // from the desktop (session-scoped first; permanence behind FailSafe flag).
        // Mirror patterns from DisplayToggle / SimpleDisplay — do not ship until
        // spike covers Apple Silicon + one Intel path, sleep, and unplug restore.
        guard spiAvailable else {
            // Dev shell: simulate state so UI hierarchy can be exercised.
            if enabled {
                softOffIDs.remove(id)
            } else {
                softOffIDs.insert(id)
            }
            lastError = "SPI stub — soft-disconnect not wired yet"
            refresh()
            return true
        }

        // Real path placeholder:
        // let ok = SoftDisconnectSPI.setDisplay(id, enabled: enabled, permanent: false)
        lastError = "SPI path not implemented"
        return false
    }

    func applyMode(_ mode: DeskMode) -> Bool {
        refresh()
        switch mode {
        case .laptopOnly:
            for display in displays where !display.isBuiltIn && display.isEnabled {
                _ = setEnabled(false, for: display.id)
            }
            if let builtIn = displays.first(where: \.isBuiltIn), builtIn.isSoftOff {
                _ = setEnabled(true, for: builtIn.id)
            }
            return true
        case .externalsOnly:
            guard displays.contains(where: { !$0.isBuiltIn }) else {
                lastError = "Connect an external display"
                return false
            }
            for display in displays where display.isBuiltIn && display.isEnabled {
                _ = setEnabled(false, for: display.id)
            }
            for display in displays where !display.isBuiltIn && display.isSoftOff {
                _ = setEnabled(true, for: display.id)
            }
            return true
        case .extend:
            for display in displays where display.isSoftOff {
                _ = setEnabled(true, for: display.id)
            }
            return true
        case .custom:
            return true
        }
    }

    func identify(_ id: CGDirectDisplayID) {
        // TODO: Flash a full-screen label on the target display (public window on NSScreen).
        NSSound.beep()
    }

    func restoreAllSoftOffs() {
        let ids = Array(softOffIDs)
        for id in ids {
            _ = setEnabled(true, for: id)
        }
        softOffIDs.removeAll()
        refresh()
    }

    var softOffCount: Int { softOffIDs.count }

    var inferredMode: DeskMode {
        let builtInOn = displays.first(where: \.isBuiltIn).map { !$0.isSoftOff } ?? true
        let externals = displays.filter { !$0.isBuiltIn }
        let anyExternal = !externals.isEmpty
        let allExternalsOn = externals.allSatisfy { !$0.isSoftOff }
        let allExternalsOff = externals.allSatisfy(\.isSoftOff)

        if anyExternal && !builtInOn && allExternalsOn { return .externalsOnly }
        if builtInOn && (externals.isEmpty || allExternalsOff) { return .laptopOnly }
        if builtInOn && allExternalsOn { return .extend }
        return .custom
    }

    private static func displayName(for id: CGDirectDisplayID) -> String? {
        // Prefer NSScreen localized name when available.
        if let screen = NSScreen.screens.first(where: { screen in
            let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return num == id
        }) {
            return screen.localizedName
        }
        return nil
    }
}
