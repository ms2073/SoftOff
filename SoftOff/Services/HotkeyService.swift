import Carbon
import Foundation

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

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private var handler: ((DeskMode) -> Void)?
    private let signature: OSType = 0x534F4654 // 'SOFT'

    func registerAll(handler: @escaping (DeskMode) -> Void) {
        unregisterAll()
        self.handler = handler

        let specs: [(DeskMode, UInt32)] = [
            (.laptopOnly, UInt32(kVK_ANSI_L)),
            (.externalsOnly, UInt32(kVK_ANSI_E)),
            (.extend, UInt32(kVK_ANSI_X))
        ]

        for (index, spec) in specs.enumerated() {
            let hotKeyID = EventHotKeyID(signature: signature, id: UInt32(index + 1))
            var ref: EventHotKeyRef?
            let modifiers = UInt32(controlKey | optionKey | cmdKey)
            let status = RegisterEventHotKey(spec.1, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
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
