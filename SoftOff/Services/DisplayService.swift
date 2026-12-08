import AppKit
import Combine
import CoreGraphics
import Foundation

@MainActor
final class DisplayService: ObservableObject {
    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var spiAvailable = false
    @Published var lastError: String?

    private(set) var softOffIDs: Set<CGDirectDisplayID> = []

    /// Called when external topology changes while built-in is soft-off.
    var onPotentialUnsafeUnplug: (() -> Void)?

    private var callbackRegistered = false
    private let usePreviewFixtures: Bool
    private let defaults: UserDefaults

    private enum Keys {
        static let softOffIDs = "display.softOffIDs"
    }

    init(usePreviewFixtures: Bool = false, defaults: UserDefaults = .standard) {
        self.usePreviewFixtures = usePreviewFixtures
        self.defaults = defaults

        restorePersistedSoftOffIDs()
        spiAvailable = SoftDisconnectSPI.isAvailable && !usePreviewFixtures
        refresh()
        registerDisplayCallbackIfNeeded()
    }

    deinit {
        if callbackRegistered {
            CGDisplayRemoveReconfigurationCallback(displayReconfigCallback, Unmanaged.passUnretained(self).toOpaque())
        }
    }

    func refresh() {
        if usePreviewFixtures {
            displays = DisplayInfo.previewSamples
            softOffIDs = Set(displays.filter(\.isSoftOff).map(\.id))
            spiAvailable = false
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
                lastError = "Can't soft-off the last display"
                return false
            }
        }

        if usePreviewFixtures {
            mutateSoftOffSet(enabled: enabled, id: id)
            lastError = nil
            return true
        }

        guard spiAvailable else {
            lastError = "Soft-disconnect SPI unavailable"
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

        switch mode {
        case .laptopOnly:
            var ok = true
            for display in displays where !display.isBuiltIn && display.isEnabled {
                ok = setEnabled(false, for: display.id, permanent: permanent) && ok
            }
            if let builtIn = displays.first(where: \.isBuiltIn), builtIn.isSoftOff {
                ok = setEnabled(true, for: builtIn.id, permanent: permanent) && ok
            }
            refresh()
            return ok

        case .externalsOnly:
            guard displays.contains(where: { !$0.isBuiltIn }) else {
                lastError = "Connect an external display"
                return false
            }

            var ok = true
            for display in displays where display.isBuiltIn && display.isEnabled {
                ok = setEnabled(false, for: display.id, permanent: permanent) && ok
            }
            for display in displays where !display.isBuiltIn && display.isSoftOff {
                ok = setEnabled(true, for: display.id, permanent: permanent) && ok
            }
            refresh()
            return ok

        case .extend:
            var ok = true
            for display in displays where display.isSoftOff {
                ok = setEnabled(true, for: display.id, permanent: permanent) && ok
            }
            refresh()
            return ok

        case .custom:
            return true
        }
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
        let persisted = defaults.array(forKey: Keys.softOffIDs) as? [Int] ?? []
        softOffIDs = Set(persisted.map { CGDirectDisplayID($0) })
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
            // If a soft-off display disappears physically, drop stale tracked state.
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
