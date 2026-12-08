import AppKit
import BetterDisplayBroCore
import SwiftUI

extension ShortcutAction: Identifiable {
    public var id: String { rawValue }
}

/// Captures one key combination for a single action. The local event monitor
/// only exists while this sheet is on screen, and it swallows the captured key
/// so the shortcut cannot fire while it is being recorded.
struct ShortcutRecorderSheet: View {
    let action: ShortcutAction
    var onSave: (ShortcutBinding) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var captured: ShortcutBinding?
    @State private var message: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New shortcut for \(action.title)")
                .font(.headline)
            Text(captured?.chordLabel ?? "Press the keys you want…")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(18)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(captured.map { "Captured \($0.chordLabel)" } ?? "Waiting for a key combination")
            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Include Control, Option, or Command. Shift alone would capture ordinary typing. Escape cancels.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save shortcut") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(captured == nil)
            }
        }
        .padding(22)
        .frame(width: 440)
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                capture(event)
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }

    private func capture(_ event: NSEvent) -> NSEvent? {
        if event.keyCode == 53 {
            dismiss()
            return nil
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.contains(.command) || modifiers.contains(.option) || modifiers.contains(.control) else {
            message = "Add Control, Option, or Command."
            return nil
        }
        captured = ShortcutBinding(keyCode: UInt32(event.keyCode),
                                   label: Self.label(for: event),
                                   command: modifiers.contains(.command),
                                   shift: modifiers.contains(.shift),
                                   option: modifiers.contains(.option),
                                   control: modifiers.contains(.control))
        message = nil
        return nil
    }

    private func save() {
        guard let captured else { return }
        do {
            try onSave(captured)
            dismiss()
        } catch {
            message = error.localizedDescription
        }
    }

    private static func label(for event: NSEvent) -> String {
        switch event.keyCode {
        case 126: return "↑"
        case 125: return "↓"
        case 123: return "←"
        case 124: return "→"
        case 36: return "↩"
        case 48: return "⇥"
        case 49: return "Space"
        case 51: return "⌫"
        case 117: return "⌦"
        default:
            let characters = (event.charactersIgnoringModifiers ?? "").uppercased()
            return characters.isEmpty ? "Key \(event.keyCode)" : String(characters.prefix(8))
        }
    }
}
