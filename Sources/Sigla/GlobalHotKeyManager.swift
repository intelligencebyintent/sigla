import AppKit
import Carbon.HIToolbox
import SiglaCore

@MainActor
final class GlobalHotKeyManager {
    nonisolated(unsafe) private var hotKeyRef: EventHotKeyRef?
    nonisolated(unsafe) private var eventHandlerRef: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: 0x5349474C, id: 1) // 'SIGL', 1
    var onTrigger: (() -> Void)?

    private(set) var currentDescriptor: HotKeyDescriptor?
    private(set) var lastRegistrationStatus: OSStatus = noErr

    init() {
        installHandlerIfNeeded()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var incomingID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &incomingID
                )
                guard status == noErr, incomingID.signature == 0x5349474C, incomingID.id == 1 else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    manager.onTrigger?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    @discardableResult
    func register(_ descriptor: HotKeyDescriptor) -> Bool {
        unregister()
        guard descriptor.isValid else {
            lastRegistrationStatus = OSStatus(paramErr)
            return false
        }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            descriptor.keyCode,
            descriptor.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        lastRegistrationStatus = status
        if status == noErr, let ref {
            hotKeyRef = ref
            currentDescriptor = descriptor
            return true
        }
        return false
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        currentDescriptor = nil
    }

    var statusMessage: String {
        if currentDescriptor != nil && lastRegistrationStatus == noErr {
            return "Active globally (no Accessibility permission required)"
        }
        if lastRegistrationStatus == OSStatus(eventHotKeyExistsErr) || lastRegistrationStatus == -9868 {
            return "Shortcut is already in use by another app. Choose a different chord."
        }
        if lastRegistrationStatus == OSStatus(paramErr) {
            return "Include Control, Option, or Command in your shortcut."
        }
        return "Hotkey unavailable (status \(lastRegistrationStatus))."
    }

    deinit {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }
}
