import Foundation

enum DeskMode: String, CaseIterable, Identifiable, Codable {
    case laptopOnly
    case externalsOnly
    case extend
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .laptopOnly: return "Laptop"
        case .externalsOnly: return "Externals"
        case .extend: return "Extend"
        case .custom: return "Custom"
        }
    }

    var statusTitle: String {
        switch self {
        case .laptopOnly: return "Laptop only"
        case .externalsOnly: return "Externals only"
        case .extend: return "Extend"
        case .custom: return "Custom"
        }
    }

    var symbolName: String {
        switch self {
        case .laptopOnly: return "laptopcomputer"
        case .externalsOnly: return "display"
        case .extend: return "rectangle.split.2x1"
        case .custom: return "circle.grid.2x1"
        }
    }

    /// Modes shown as one-click primary actions (excludes Custom).
    static var quickModes: [DeskMode] { [.laptopOnly, .externalsOnly, .extend] }
}
