import AppKit
import ApplicationServices
import BetterDisplayBroCore

/// Down, repeat, and up must have the same owner for the duration of a press.
/// Keep the original target if the pointer moves or a display reconnects.
struct BrightnessKeyPresses {
    private var owners: [Int: String] = [:]

    mutating func down(_ key: Int, repeated: Bool, display: DisplayInfo?, adjust: (DisplayInfo) -> Bool) -> Bool {
        if repeated {
            guard let owner = owners[key] else { return false }
            if let display, display.uuid == owner { _ = adjust(display) }
            return true
        }
        owners[key] = nil
        guard let display, adjust(display) else { return false }
        owners[key] = display.uuid
        return true
    }

    mutating func up(_ key: Int) -> Bool { owners.removeValue(forKey: key) != nil }
}

/// Handles the brightness media keys for physical external-monitor brightness through DDC/CI.
/// The tap lives on the main run loop, alongside the display controller.
@MainActor
final class NativeBrightnessKeys {
    private weak var controller: DisplayController?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let brightness = MonitorKeyboardBrightness()
    private var presses = BrightnessKeyPresses()
    var isActive: Bool { tap != nil }

    init(controller: DisplayController) {
        self.controller = controller
        UserDefaults.standard.register(defaults: ["nativeBrightnessKeysEnabled": false])
        if UserDefaults.standard.bool(forKey: "nativeBrightnessKeysEnabled") { start(requestPermission: false) }
    }

    func setEnabled(_ enabled: Bool, requestPermission: Bool = true) {
        stop()
        if enabled { start(requestPermission: requestPermission) }
    }

    private func start(requestPermission: Bool) {
        if requestPermission {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            guard AXIsProcessTrustedWithOptions(options) else {
                controller?.statusMessage = "Allow BetterDisplayBro in System Settings → Privacy & Security → Accessibility, then enable brightness keys again."
                return
            }
        }
        // NX_SYSDEFINED is event type 14; brightness media keys use subtype 8.
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: CGEventMask(1) << 14,
                                          callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            return MainActor.assumeIsolated {
                let owner = Unmanaged<NativeBrightnessKeys>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    owner.presses = BrightnessKeyPresses()
                    if let tap = owner.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                return owner.handle(event) ? nil : Unmanaged.passUnretained(event)
            }
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            controller?.statusMessage = "Keyboard brightness needs Accessibility access. Enable brightness keys in Settings after granting access."
            return
        }
        tap = port
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        source = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        if let controller { brightness.observe(controller) }
    }

    private func handle(_ event: CGEvent) -> Bool {
        guard let keyEvent = NSEvent(cgEvent: event), keyEvent.type == .systemDefined,
              keyEvent.subtype.rawValue == 8 else { return false }
        let key = (keyEvent.data1 >> 16) & 0xffff
        guard key == 2 || key == 3 else { return false }
        let state = (keyEvent.data1 >> 8) & 0xff
        if state == 0x0b { return presses.up(key) }
        guard state == 0x0a else { return false }
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        let id = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        let display = controller?.displays.first { $0.id == id }
        let step = keyEvent.modifierFlags.contains(.shift) ? 1.0 / 64 : 1.0 / 16
        return presses.down(key, repeated: keyEvent.data1 & 1 != 0, display: display) { [brightness, controller] target in
            guard keyEvent.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  let controller else { return false }
            return brightness.adjust(target, delta: key == 2 ? step : -step, controller: controller)
        }
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        tap = nil
        presses = BrightnessKeyPresses()
        brightness.stop()
    }
}
