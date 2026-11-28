import Carbon.HIToolbox
import Foundation

enum HotKeyAction: UInt32, Sendable {
    case activeWindow = 1 // Option + X
    case fullScreen = 2   // Option + Z
}

struct HotKeyRegistrationResult: Sendable {
    let activeWindowRegistered: Bool
    let fullScreenRegistered: Bool

    var allRegistered: Bool {
        activeWindowRegistered && fullScreenRegistered
    }
}

private final class HotKeyCallbackBox: @unchecked Sendable {
    let signature: OSType
    let onTrigger: @MainActor @Sendable (HotKeyAction) -> Void

    init(signature: OSType, onTrigger: @escaping @MainActor @Sendable (HotKeyAction) -> Void) {
        self.signature = signature
        self.onTrigger = onTrigger
    }
}

@MainActor
final class GlobalHotKeyManager {
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private var callbackBox: HotKeyCallbackBox?

    /// Registers global hotkeys via Carbon Event Manager using the provided bindings.
    @discardableResult
    func registerAll(
        activeWindow: HotKeyBinding,
        fullScreen: HotKeyBinding,
        onTrigger: @escaping @MainActor @Sendable (HotKeyAction) -> Void
    ) -> HotKeyRegistrationResult {
        unregister()

        // Four-character code 'TKLN' (0x544B4C4E)
        let signature: OSType = 0x544B_4C4E
        let box = HotKeyCallbackBox(signature: signature, onTrigger: onTrigger)
        self.callbackBox = box

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handler: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let event, let userData else {
                return OSStatus(eventNotHandledErr)
            }

            let box = Unmanaged<HotKeyCallbackBox>.fromOpaque(userData).takeUnretainedValue()
            var receivedID = EventHotKeyID()
            let paramStatus = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &receivedID
            )

            guard paramStatus == noErr,
                  receivedID.signature == box.signature,
                  let action = HotKeyAction(rawValue: receivedID.id) else {
                return OSStatus(eventNotHandledErr)
            }

            let callback = box.onTrigger
            Task { @MainActor in
                callback(action)
            }
            return noErr
        }

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            Unmanaged.passUnretained(box).toOpaque(),
            &eventHandlerRef
        )

        guard installStatus == noErr else {
            unregister()
            return HotKeyRegistrationResult(activeWindowRegistered: false, fullScreenRegistered: false)
        }

        let activeWindowOK = registerHotKey(
            keyCode: activeWindow.keyCode,
            modifiers: activeWindow.modifiers,
            signature: signature,
            action: .activeWindow
        )
        let fullScreenOK = registerHotKey(
            keyCode: fullScreen.keyCode,
            modifiers: fullScreen.modifiers,
            signature: signature,
            action: .fullScreen
        )

        return HotKeyRegistrationResult(
            activeWindowRegistered: activeWindowOK,
            fullScreenRegistered: fullScreenOK
        )
    }

    private func registerHotKey(
        keyCode: UInt32,
        modifiers: UInt32,
        signature: OSType,
        action: HotKeyAction
    ) -> Bool {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs.append(ref)
            return true
        }
        return false
    }

    func unregister() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        callbackBox = nil
    }
}
