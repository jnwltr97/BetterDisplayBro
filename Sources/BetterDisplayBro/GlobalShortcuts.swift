import AppKit
import BetterDisplayBroCore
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
    @Published var bindings: ShortcutBindings = .standard
}

/// Carbon hot keys are delivered by macOS without a keyboard event tap or
/// Accessibility permission. Each action's combination comes from ShortcutBindings.
@MainActor
final class GlobalShortcuts {
    static let bindingsKey = "globalShortcutBindings"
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
        registration.bindings = Self.storedBindings()
        setEnabled(UserDefaults.standard.bool(forKey: "globalShortcutsEnabled"))
    }

    /// Unreadable or invalid stored combinations fall back to the defaults
    /// rather than registering nothing.
    static func storedBindings(defaults: UserDefaults = .standard) -> ShortcutBindings {
        guard let data = defaults.data(forKey: bindingsKey),
              let decoded = ShortcutBindings.decode(from: data) else { return .standard }
        return decoded
    }

    /// Validates before touching anything, so a rejected combination leaves the
    /// working registrations in place.
    func apply(_ bindings: ShortcutBindings) throws {
        let validated = try bindings.validated()
        registration.bindings = validated
        UserDefaults.standard.set(try validated.encoded(), forKey: Self.bindingsKey)
        guard isEnabled else { return }
        setEnabled(true)
    }

    func resetBindings() throws {
        try apply(.standard)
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

        registration.state = Self.registerBindings(registration.bindings) { action, binding in
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(binding.keyCode, binding.carbonModifiers,
                                            EventHotKeyID(signature: Self.signature, id: action.identifier),
                                            GetApplicationEventTarget(), 0, &reference)
            guard status == noErr, let reference else { return false }
            hotKeys.append(reference)
            return true
        }
    }

    /// The planning step, separated from Carbon so the failure report can be
    /// exercised without registering anything.
    static func registerBindings(_ bindings: ShortcutBindings,
                                 register: (ShortcutAction, ShortcutBinding) -> Bool) -> ShortcutRegistration.State {
        var conflicts: [String] = []
        for action in ShortcutAction.allCases {
            let binding = bindings.binding(for: action)
            if !register(action, binding) {
                conflicts.append("\(binding.chordLabel) (\(action.title.lowercased()))")
            }
        }
        return conflicts.isEmpty ? .active : .conflicts(conflicts)
    }

    private func perform(_ action: UInt32) {
        guard isEnabled, let controller, let kind = ShortcutAction.action(identifier: action) else { return }
        if kind == .restore {
            controller.restoreColors()
            return
        }
        guard controller.pendingChange == nil else { return }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        let screenID = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        guard let display = controller.displays.first(where: { $0.id == screenID }),
              display.colorSupported else { return }
        switch kind {
        case .brighter: controller.setLinkedBrightness(display.id, value: display.brightness + 0.05)
        case .dimmer: controller.setLinkedBrightness(display.id, value: display.brightness - 0.05)
        case .cooler: controller.setLinkedWarmth(display.id, value: display.warmth - 0.1)
        case .warmer: controller.setLinkedWarmth(display.id, value: display.warmth + 0.1)
        case .restore: break
        }
    }

    deinit {
        // Carbon retains the raw context pointer, not this Swift object.
        // Remove registrations and the handler before the context can die.
        hotKeys.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
