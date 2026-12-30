// System-wide shortcuts. Apple's old "Carbon" API is still the standard way to do this without extra permissions.
import Carbon.HIToolbox
import SlifCore

@MainActor
final class HotKeys {
    private static var action: ((String) -> Void)?
    private static var ids: [String] = []
    private var registered: [EventHotKeyRef] = []

    init(action: @escaping (String) -> Void) {
        Self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let index = Int(id.id)
            MainActor.assumeIsolated {
                if HotKeys.ids.indices.contains(index) { HotKeys.action?(HotKeys.ids[index]) }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// Replaces all shortcuts. Returns the ids macOS refused.
    @discardableResult
    func register(_ shortcuts: [(id: String, shortcut: Shortcut)]) -> Set<String> {
        unregister()
        Self.ids = shortcuts.map(\.id)
        var refused: Set<String> = []
        for (index, item) in shortcuts.enumerated() {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(item.shortcut.keyCode, item.shortcut.modifiers,
                                             EventHotKeyID(signature: 0x534C4946, id: UInt32(index)),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { registered.append(ref) } else { refused.insert(item.id) }
        }
        return refused
    }

    /// Used while you record a new shortcut, so pressing an old one doesn't run it.
    func unregister() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
    }
}
