import Foundation
import Combine

/// Global hotkeys for Laptop / Externals / Extend.
/// Wiring uses Carbon/HotKey or a small MASShortcut-style helper — stubbed for shell.
@MainActor
final class HotkeyService: ObservableObject {
    struct Binding: Identifiable, Hashable {
        let id: DeskMode
        var label: String
        var shortcutDisplay: String
    }

    @Published var bindings: [Binding] = [
        Binding(id: .laptopOnly, label: "Laptop only", shortcutDisplay: "⌃⌥⌘L"),
        Binding(id: .externalsOnly, label: "Externals only", shortcutDisplay: "⌃⌥⌘E"),
        Binding(id: .extend, label: "Extend", shortcutDisplay: "⌃⌥⌘X")
    ]

    @Published var panelShortcutDisplay = "⌃⌥⌘S"
    @Published var isRegistered = false

    func registerAll(handler: @escaping (DeskMode) -> Void) {
        // TODO: Register global hotkeys (Carbon RegisterEventHotKey or CGEvent tap).
        // Keep handlers calling into AppModel.applyMode.
        _ = handler
        isRegistered = false
    }

    func unregisterAll() {
        // TODO: Tear down hotkey registrations.
        isRegistered = false
    }
}
