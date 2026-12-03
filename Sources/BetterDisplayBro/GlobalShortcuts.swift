import AppKit
import Carbon
import Combine

@MainActor
final class ShortcutRegistration: ObservableObject {
    enum State: Equatable {
        case disabled
        case active
        case unavailable
        case conflicts([String])

        var warning: String? {
            switch self {
            case .disabled, .active: return nil
            case .unavailable: return "macOS could not register the keyboard shortcut handler."
            case .conflicts(let shortcuts):
                return "Unavailable shortcuts: " + shortcuts.joined(separator: ", ") + ". Check for conflicts in other apps or macOS Keyboard settings, then retry."
            }
        }
    }

    @Published var state: State = .disabled
}

/// Carbon hot keys are delivered by macOS without a keyboard event tap or
/// Accessibility permission. Only these exact modifier combinations are handled.
@MainActor
final class GlobalShortcuts {
    private weak var controller: DisplayController?
    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var isEnabled = false
    private let registration: ShortcutRegistration
    private static let signature: OSType = 0x44435246 // DCRF

    init(controller: DisplayController, registration: ShortcutRegistration) {
        self.controller = controller
        self.registration = registration
        UserDefaults.standard.register(defaults: ["globalShortcutsEnabled": true])
        setEnabled(UserDefaults.standard.bool(forKey: "globalShortcutsEnabled"))
    }

    private func installHandler() -> Bool {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                          EventParamType(typeEventHotKeyID), nil,
                                          MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr, identifier.signature == GlobalShortcuts.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let shortcut = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
            let action = identifier.id
            Task { @MainActor [weak shortcut] in shortcut?.perform(action) }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        return result == noErr
    }

    func setEnabled(_ enabled: Bool) {
        // A hot-key callback may already have queued a main-actor task when
        // Settings disables registration. Invalidate that callback as well.
        isEnabled = false
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys.removeAll()
        guard enabled else { registration.state = .disabled; return }
        guard handler != nil || installHandler() else { registration.state = .unavailable; return }
        isEnabled = true
        registration.state = Self.registerShortcuts { action, key in
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(key, UInt32(cmdKey | optionKey | controlKey),
                                            EventHotKeyID(signature: Self.signature, id: action),
                                            GetApplicationEventTarget(), 0, &reference)
            guard status == noErr, let reference else { return false }
            hotKeys.append(reference)
            return true
        }
    }

    static func registerShortcuts(_ register: (UInt32, UInt32) -> Bool) -> ShortcutRegistration.State {
        let keys: [(UInt32, UInt32, String)] = [
            (1, UInt32(kVK_UpArrow), "⌃⌥⌘↑ (brighter)"), (2, UInt32(kVK_DownArrow), "⌃⌥⌘↓ (dimmer)"),
            (3, UInt32(kVK_LeftArrow), "⌃⌥⌘← (cooler)"), (4, UInt32(kVK_RightArrow), "⌃⌥⌘→ (warmer)"),
            (5, UInt32(kVK_ANSI_0), "⌃⌥⌘0 (restore colors)")
        ]
        var conflicts: [String] = []
        for (action, key, name) in keys where !register(action, key) {
            conflicts.append(name)
        }
        return conflicts.isEmpty ? .active : .conflicts(conflicts)
    }

    private func perform(_ action: UInt32) {
        guard isEnabled, let controller else { return }
        if action == 5 {
            controller.restoreColors()
            return
        }
        guard controller.pendingChange == nil else { return }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        let screenID = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        guard let display = controller.displays.first(where: { $0.id == screenID }),
              display.colorSupported else { return }
        switch action {
        case 1: controller.setLinkedBrightness(display.id, value: display.brightness + 0.05)
        case 2: controller.setLinkedBrightness(display.id, value: display.brightness - 0.05)
        case 3: controller.setLinkedWarmth(display.id, value: display.warmth - 0.1)
        case 4: controller.setLinkedWarmth(display.id, value: display.warmth + 0.1)
        default: break
        }
    }

    deinit {
        // Carbon retains the raw context pointer, not this Swift object.
        // Remove registrations and the handler before the context can die.
        hotKeys.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
