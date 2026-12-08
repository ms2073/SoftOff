import Foundation
import CoreGraphics

struct DeskProfile: Identifiable, Hashable, Codable {
    var id: UUID
    var name: String
    /// Display IDs that should be enabled when this profile applies.
    var enabledDisplayIDs: [CGDirectDisplayID]
    var primaryDisplayID: CGDirectDisplayID?
    var applyOnConnect: Bool

    init(
        id: UUID = UUID(),
        name: String,
        enabledDisplayIDs: [CGDirectDisplayID],
        primaryDisplayID: CGDirectDisplayID? = nil,
        applyOnConnect: Bool = false
    ) {
        self.id = id
        self.name = name
        self.enabledDisplayIDs = enabledDisplayIDs
        self.primaryDisplayID = primaryDisplayID
        self.applyOnConnect = applyOnConnect
    }
}
