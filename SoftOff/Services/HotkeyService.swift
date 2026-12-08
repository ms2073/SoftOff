import Carbon
import Foundation

@MainActor
final class HotkeyService: ObservableObject {
    struct KeyOption: Identifiable, Hashable {
        let id: UInt32
        let label: String
    }

    struct Binding: Identifiable, Hashable {
        let id: DeskMode
        var label: String
        var keyCode: UInt32
        var keyLabel: String

        var shortcutDisplay: String { "⌃⌥⌘\(keyLabel)" }
    }

    @Published var bindings: [Binding]
    @Published var panelShortcutDisplay = "⌃⌥⌘S"
    @Published var isRegistered = false

    static let keyOptions: [KeyOption] = [
        .init(id: UInt32(kVK_ANSI_A), label: "A"), .init(id: UInt32(kVK_ANSI_B), label: "B"),
        .init(id: UInt32(kVK_ANSI_C), label: "C"), .init(id: UInt32(kVK_ANSI_D), label: "D"),
        .init(id: UInt32(kVK_ANSI_E), label: "E"), .init(id: UInt32(kVK_ANSI_F), label: "F"),
        .init(id: UInt32(kVK_ANSI_G), label: "G"), .init(id: UInt32(kVK_ANSI_H), label: "H"),
        .init(id: UInt32(kVK_ANSI_I), label: "I"), .init(id: UInt32(kVK_ANSI_J), label: "J"),
        .init(id: UInt32(kVK_ANSI_K), label: "K"), .init(id: UInt32(kVK_ANSI_L), label: "L"),
        .init(id: UInt32(kVK_ANSI_M), label: "M"), .init(id: UInt32(kVK_ANSI_N), label: "N"),
        .init(id: UInt32(kVK_ANSI_O), label: "O"), .init(id: UInt32(kVK_ANSI_P), label: "P"),
        .init(id: UInt32(kVK_ANSI_Q), label: "Q"), .init(id: UInt32(kVK_ANSI_R), label: "R"),
        .init(id: UInt32(kVK_ANSI_S), label: "S"), .init(id: UInt32(kVK_ANSI_T), label: "T"),
        .init(id: UInt32(kVK_ANSI_U), label: "U"), .init(id: UInt32(kVK_ANSI_V), label: "V"),
        .init(id: UInt32(kVK_ANSI_W), label: "W"), .init(id: UInt32(kVK_ANSI_X), label: "X"),
        .init(id: UInt32(kVK_ANSI_Y), label: "Y"), .init(id: UInt32(kVK_ANSI_Z), label: "Z")
    ]

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private var handler: ((DeskMode) -> Void)?
    private let signature: OSType = 0x534F4654 // 'SOFT'
    private let defaults: UserDefaults

    private enum Keys {
        static let mapPrefix = "hotkey.mode."
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        func load(_ mode: DeskMode, fallback: UInt32) -> (UInt32, String) {
            let stored = defaults.object(forKey: Keys.mapPrefix + mode.rawValue) as? UInt32 ?? fallback
            let label = Self.keyOptions.first(where: { $0.id == stored })?.label
                ?? Self.keyOptions.first(where: { $0.id == fallback })?.label
                ?? "?"
            return (stored, label)
        }

        let l = load(.laptopOnly, fallback: UInt32(kVK_ANSI_L))
        let e = load(.externalsOnly, fallback: UInt32(kVK_ANSI_E))
        let x = load(.extend, fallback: UInt32(kVK_ANSI_X))

        self.bindings = [
            Binding(id: .laptopOnly, label: "Laptop only", keyCode: l.0, keyLabel: l.1),
            Binding(id: .externalsOnly, label: "Externals only", keyCode: e.0, keyLabel: e.1),
            Binding(id: .extend, label: "Extend", keyCode: x.0, keyLabel: x.1)
        ]
    }

    func setKey(_ keyCode: UInt32, for mode: DeskMode) -> Bool {
        guard let label = Self.keyOptions.first(where: { $0.id == keyCode })?.label else { return false }

        if bindings.contains(where: { $0.id != mode && $0.keyCode == keyCode }) {
            return false
        }

        guard let idx = bindings.firstIndex(where: { $0.id == mode }) else { return false }
        bindings[idx].keyCode = keyCode
        bindings[idx].keyLabel = label
        defaults.set(keyCode, forKey: Keys.mapPrefix + mode.rawValue)

        if let handler {
            registerAll(handler: handler)
        }
        return true
    }

    func registerAll(handler: @escaping (DeskMode) -> Void) {
        unregisterAll()
        self.handler = handler

        for (index, binding) in bindings.enumerated() {
            let hotKeyID = EventHotKeyID(signature: signature, id: UInt32(index + 1))
            var ref: EventHotKeyRef?
            let modifiers = UInt32(controlKey | optionKey | cmdKey)
            let status = RegisterEventHotKey(binding.keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
            if status == noErr {
                hotKeyRefs.append(ref)
            }
        }

        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                hotkeyEventHandler,
                1,
                &eventType,
                UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
                &eventHandlerRef
            )
            if status != noErr {
                eventHandlerRef = nil
            }
        }

        isRegistered = !hotKeyRefs.isEmpty && eventHandlerRef != nil
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            if let ref {
                UnregisterEventHotKey(ref)
            }
        }
        hotKeyRefs.removeAll()

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }

        handler = nil
        isRegistered = false
    }

    fileprivate func handleHotkeyPress(id: UInt32) {
        switch id {
        case 1: handler?(.laptopOnly)
        case 2: handler?(.externalsOnly)
        case 3: handler?(.extend)
        default: break
        }
    }
}

private let hotkeyEventHandler: EventHandlerUPP = { _, event, userData in
    guard let userData, let event else { return noErr }

    let service = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )

    if status == noErr {
        Task { @MainActor in
            service.handleHotkeyPress(id: hotKeyID.id)
        }
    }

    return noErr
}
