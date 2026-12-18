import Carbon
import Foundation

/// Registers system-wide global hotkeys using Carbon RegisterEventHotKey (requires zero Accessibility permissions).
@MainActor
final class GlobalHotkeyService {
    var onAction: ((HotkeyAction) -> Void)?

    private var eventHandler: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var idToAction: [UInt32: HotkeyAction] = [:]
    private static weak var sharedInstance: GlobalHotkeyService?

    init() {
        Self.sharedInstance = self
        installHandler()
    }

    func register(bindings: [HotkeyAction: HotkeyBinding]) {
        unregisterAll()
        var nextID: UInt32 = 1
        for (action, binding) in bindings where binding.enabled {
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: OSType(0x484B5249), id: nextID) // 'HKRI'
            let status = RegisterEventHotKey(
                binding.keyCode,
                binding.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if status == noErr, let ref = hotKeyRef {
                hotKeyRefs[nextID] = ref
                idToAction[nextID] = action
                nextID += 1
            }
        }
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        idToAction.removeAll()
    }

    func shutdown() {
        unregisterAll()
        if let handler = eventHandler {
            RemoveEventHandler(handler)
            eventHandler = nil
        }
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, _ in
            guard let event else { return noErr }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            if err == noErr {
                Task { @MainActor in
                    GlobalHotkeyService.sharedInstance?.handlePressed(id: hkID.id)
                }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventSpec, nil, &eventHandler)
    }

    private func handlePressed(id: UInt32) {
        guard let action = idToAction[id] else { return }
        onAction?(action)
    }
}
