import AppKit
import Combine
import CoreGraphics
import Foundation

@MainActor
final class DisplayService: ObservableObject {
    enum SPIPolicy: String, CaseIterable, Identifiable {
        case automatic
        case disabled
        case forceEnabled

        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: return "Automatic"
            case .disabled: return "Disabled"
            case .forceEnabled: return "Force SPI"
            }
        }
    }

    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var spiAvailable = false
    @Published var lastError: String?
    @Published var spiPolicy: SPIPolicy {
        didSet {
            defaults.set(spiPolicy.rawValue, forKey: Keys.spiPolicy)
            refreshSPIAvailability()
        }
    }

    private(set) var softOffIDs: Set<CGDirectDisplayID> = []

    /// Called when external topology changes while built-in is soft-off.
    var onPotentialUnsafeUnplug: (() -> Void)?

    private var callbackRegistered = false
    private let usePreviewFixtures: Bool
    private let defaults: UserDefaults

    private enum Keys {
        static let softOffIDs = "display.softOffIDs"
        static let spiPolicy = "display.spiPolicy"
    }

    init(usePreviewFixtures: Bool = false, defaults: UserDefaults = .standard) {
        self.usePreviewFixtures = usePreviewFixtures
        self.defaults = defaults

        let storedPolicy = defaults.string(forKey: Keys.spiPolicy)
        self.spiPolicy = SPIPolicy(rawValue: storedPolicy ?? "") ?? .automatic

        restorePersistedSoftOffIDs()
        refreshSPIAvailability()
        refresh()
        registerDisplayCallbackIfNeeded()
    }

    deinit {
        if callbackRegistered {
            CGDisplayRemoveReconfigurationCallback(displayReconfigCallback, Unmanaged.passUnretained(self).toOpaque())
        }
    }

    var isSoftDisconnectEnabled: Bool {
        guard !usePreviewFixtures else { return true }
        if spiPolicy == .disabled { return false }
        return spiAvailable
    }

    var availabilityMessage: String? {
        if usePreviewFixtures { return nil }
        if spiPolicy == .disabled {
            return "Soft-disconnect disabled in Settings"
        }
        if !spiAvailable {
            return "Soft-disconnect unavailable on this macOS build"
        }
        return nil
    }

    func refreshSPIAvailability() {
        guard !usePreviewFixtures else {
            spiAvailable = false
            return
        }

        let symbolsAvailable = SoftDisconnectSPI.isAvailable
        switch spiPolicy {
        case .automatic, .forceEnabled:
            spiAvailable = symbolsAvailable
        case .disabled:
            spiAvailable = false
        }
    }

    func refresh() {
        refreshSPIAvailability()

        if usePreviewFixtures {
            displays = DisplayInfo.previewSamples
            softOffIDs = Set(displays.filter(\.isSoftOff).map(\.id))
            persistSoftOffIDs()
            return
        }

        var result: [DisplayInfo] = []
        let maxDisplays: UInt32 = 32
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(maxDisplays))
        var count: UInt32 = 0
        let err = CGGetOnlineDisplayList(maxDisplays, &displayIDs, &count)
        guard err == .success else {
            lastError = "CGGetOnlineDisplayList failed (\(err.rawValue))"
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
            let isSoftOff = softOffIDs.contains(id)
            result.append(
                DisplayInfo(
                    id: id,
                    name: name,
                    isBuiltIn: builtIn,
                    isMain: id == mainID,
                    isEnabled: !isSoftOff,
                    resolution: "\(width)×\(height)",
                    isSoftOff: isSoftOff
                )
            )
        }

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

        persistSoftOffIDs()
        lastError = nil
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, for id: CGDirectDisplayID, permanent: Bool = false) -> Bool {
        refresh()

        if !enabled {
            let remaining = displays.filter { $0.id != id && $0.isEnabled && !$0.isSoftOff }
            if remaining.isEmpty {
                lastError = "Can't soft-off the last active display"
                return false
            }
        }

        if usePreviewFixtures {
            mutateSoftOffSet(enabled: enabled, id: id)
            lastError = nil
            return true
        }

        guard isSoftDisconnectEnabled else {
            lastError = availabilityMessage ?? "Soft-disconnect unavailable"
            return false
        }

        do {
            try SoftDisconnectSPI.setDisplay(id, enabled: enabled, permanent: permanent)
            mutateSoftOffSet(enabled: enabled, id: id)
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func applyMode(_ mode: DeskMode, permanent: Bool = false) -> Bool {
        refresh()

        guard isSoftDisconnectEnabled || usePreviewFixtures else {
            lastError = availabilityMessage ?? "Soft-disconnect unavailable"
            return false
        }

        let before = softOffIDs
        let ok: Bool

        switch mode {
        case .laptopOnly:
            var success = true
            for display in displays where !display.isBuiltIn && display.isEnabled {
                success = setEnabled(false, for: display.id, permanent: permanent) && success
            }
            if let builtIn = displays.first(where: \.isBuiltIn), builtIn.isSoftOff {
                success = setEnabled(true, for: builtIn.id, permanent: permanent) && success
            }
            ok = success

        case .externalsOnly:
            guard displays.contains(where: { !$0.isBuiltIn }) else {
                lastError = "Connect an external display"
                return false
            }
            var success = true
            for display in displays where display.isBuiltIn && display.isEnabled {
                success = setEnabled(false, for: display.id, permanent: permanent) && success
            }
            for display in displays where !display.isBuiltIn && display.isSoftOff {
                success = setEnabled(true, for: display.id, permanent: permanent) && success
            }
            ok = success

        case .extend:
            var success = true
            for display in displays where display.isSoftOff {
                success = setEnabled(true, for: display.id, permanent: permanent) && success
            }
            ok = success

        case .custom:
            ok = true
        }

        if !ok {
            rollback(to: before, permanent: false)
            lastError = "Display change failed; restored previous state"
        }

        refresh()
        return ok
    }

    func identify(_ id: CGDirectDisplayID) {
        CGDisplayMoveCursorToPoint(id, .init(x: 30, y: 30))
        NSSound.beep()
    }

    func restoreAllSoftOffs(permanent: Bool = false) {
        let ids = Array(softOffIDs)
        for id in ids {
            _ = setEnabled(true, for: id, permanent: permanent)
        }
        softOffIDs.removeAll()
        persistSoftOffIDs()
        refresh()
    }

    func restore(ids: [CGDirectDisplayID], permanent: Bool = false) {
        for id in ids {
            _ = setEnabled(true, for: id, permanent: permanent)
        }
        refresh()
    }

    func rollback(to previousSoftOffIDs: Set<CGDirectDisplayID>, permanent: Bool) {
        let currentlySoftOff = softOffIDs
        let toEnable = currentlySoftOff.subtracting(previousSoftOffIDs)
        let toDisable = previousSoftOffIDs.subtracting(currentlySoftOff)

        for id in toEnable { _ = setEnabled(true, for: id, permanent: permanent) }
        for id in toDisable { _ = setEnabled(false, for: id, permanent: permanent) }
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

    private func mutateSoftOffSet(enabled: Bool, id: CGDirectDisplayID) {
        if enabled {
            softOffIDs.remove(id)
        } else {
            softOffIDs.insert(id)
        }
        persistSoftOffIDs()
        refresh()
    }

    private func persistSoftOffIDs() {
        defaults.set(softOffIDs.map { Int($0) }, forKey: Keys.softOffIDs)
    }

    private func restorePersistedSoftOffIDs() {
        let persisted = Self.intArray(from: defaults, key: Keys.softOffIDs)
        softOffIDs = Set(persisted.map { CGDirectDisplayID($0) })
    }

    private static func intArray(from defaults: UserDefaults, key: String) -> [Int] {
        (defaults.array(forKey: key) as? [Any] ?? []).compactMap { value in
            if let i = value as? Int { return i }
            if let n = value as? NSNumber { return n.intValue }
            if let s = value as? String { return Int(s) }
            return nil
        }
    }

    private func registerDisplayCallbackIfNeeded() {
        guard !usePreviewFixtures, !callbackRegistered else { return }
        let err = CGDisplayRegisterReconfigurationCallback(displayReconfigCallback, Unmanaged.passUnretained(self).toOpaque())
        if err == .success {
            callbackRegistered = true
        } else {
            lastError = "CGDisplayRegisterReconfigurationCallback failed (\(err.rawValue))"
        }
    }

    fileprivate func handleDisplayReconfiguration(display: CGDirectDisplayID, flags: CGDisplayChangeSummaryFlags) {
        refresh()

        let builtInSoftOff = displays.contains(where: { $0.isBuiltIn && $0.isSoftOff })
        let externalOnlineCount = displays.filter { !$0.isBuiltIn && !$0.isSoftOff }.count

        if builtInSoftOff && externalOnlineCount == 0 {
            onPotentialUnsafeUnplug?()
        }

        if flags.contains(.removeFlag), softOffIDs.contains(display) {
            softOffIDs.remove(display)
            persistSoftOffIDs()
            refresh()
        }
    }

    private static func displayName(for id: CGDirectDisplayID) -> String? {
        if let screen = NSScreen.screens.first(where: { screen in
            let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return num == id
        }) {
            return screen.localizedName
        }
        return nil
    }
}

private let displayReconfigCallback: CGDisplayReconfigurationCallBack = { display, flags, context in
    guard let context else { return }
    let service = Unmanaged<DisplayService>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in
        service.handleDisplayReconfiguration(display: display, flags: flags)
    }
}
