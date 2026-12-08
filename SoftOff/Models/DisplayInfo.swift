import Foundation
import CoreGraphics

struct DisplayInfo: Identifiable, Hashable, Codable {
    let id: CGDirectDisplayID
    var name: String
    var isBuiltIn: Bool
    var isMain: Bool
    var isEnabled: Bool
    var resolution: String
    /// True when SoftOff has soft-disconnected this display from the desktop.
    var isSoftOff: Bool

    var statusLabel: String {
        if isSoftOff { return "Soft-off" }
        return isEnabled ? "On" : "Off"
    }
}

extension DisplayInfo {
    static let previewSamples: [DisplayInfo] = [
        DisplayInfo(
            id: 1,
            name: "Built-in Retina",
            isBuiltIn: true,
            isMain: false,
            isEnabled: false,
            resolution: "3024×1964",
            isSoftOff: true
        ),
        DisplayInfo(
            id: 2,
            name: "LG UltraFine",
            isBuiltIn: false,
            isMain: true,
            isEnabled: true,
            resolution: "3840×2160",
            isSoftOff: false
        ),
        DisplayInfo(
            id: 3,
            name: "Dell U2723QE",
            isBuiltIn: false,
            isMain: false,
            isEnabled: true,
            resolution: "2560×1440",
            isSoftOff: false
        )
    ]
}
