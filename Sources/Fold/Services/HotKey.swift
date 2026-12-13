import Carbon

final class HotKey {
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let identifier: UInt32
    private let action: () -> Void

    init(identifier: UInt32, action: @escaping () -> Void) {
        self.identifier = identifier
        self.action = action
    }

    func register(_ shortcut: GlobalShortcut) -> Bool {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let owner = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x464F4C44, id.id == owner.identifier else { return OSStatus(eventNotHandledErr) }
            owner.action()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return false }
        return RegisterEventHotKey(UInt32(shortcut.code), shortcut.modifiers, EventHotKeyID(signature: 0x464F4C44, id: identifier), GetApplicationEventTarget(), 0, &registration) == noErr
    }

    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
