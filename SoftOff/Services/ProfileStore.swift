import Foundation
import Combine

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [DeskProfile] = []

    private let defaults: UserDefaults
    private let storageKey = "softoff.profiles"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
        if profiles.isEmpty {
            profiles = [
                DeskProfile(name: "Home dock", enabledDisplayIDs: [], applyOnConnect: true),
                DeskProfile(name: "Laptop only", enabledDisplayIDs: [], applyOnConnect: false)
            ]
        }
    }

    func load() {
        guard let data = defaults.data(forKey: storageKey) else { return }
        if let decoded = try? JSONDecoder().decode([DeskProfile].self, from: data) {
            profiles = decoded
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: storageKey)
        }
    }

    func saveCurrent(name: String, from displays: [DisplayInfo]) {
        let enabled = displays.filter { $0.isEnabled && !$0.isSoftOff }.map(\.id)
        let primary = displays.first(where: \.isMain)?.id
        let profile = DeskProfile(
            name: name,
            enabledDisplayIDs: enabled,
            primaryDisplayID: primary,
            applyOnConnect: false
        )
        profiles.append(profile)
        save()
    }

    func apply(_ profile: DeskProfile, displayService: DisplayService) {
        displayService.refresh()
        for display in displayService.displays {
            let shouldEnable = profile.enabledDisplayIDs.isEmpty
                ? true
                : profile.enabledDisplayIDs.contains(display.id)
            _ = displayService.setEnabled(shouldEnable, for: display.id)
        }
        // TODO(SPI): Set primary display when profile.primaryDisplayID is set.
    }

    func toggleApplyOnConnect(_ profile: DeskProfile) {
        guard let index = profiles.firstIndex(of: profile) else { return }
        profiles[index].applyOnConnect.toggle()
        save()
    }

    func delete(_ profile: DeskProfile) {
        profiles.removeAll { $0.id == profile.id }
        save()
    }
}
