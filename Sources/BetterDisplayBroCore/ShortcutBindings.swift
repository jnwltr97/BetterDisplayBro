import Foundation

/// The five global actions. The raw identifiers are Carbon hot-key IDs and must
/// stay stable: a running app matches them in its event callback.
public enum ShortcutAction: String, CaseIterable, Codable, Sendable {
    case brighter
    case dimmer
    case cooler
    case warmer
    case restore

    public var identifier: UInt32 {
        switch self {
        case .brighter: return 1
        case .dimmer: return 2
        case .cooler: return 3
        case .warmer: return 4
        case .restore: return 5
        }
    }

    public var title: String {
        switch self {
        case .brighter: return "Brighter"
        case .dimmer: return "Dimmer"
        case .cooler: return "Cooler"
        case .warmer: return "Warmer"
        case .restore: return "Restore colors"
        }
    }

    public static func action(identifier: UInt32) -> ShortcutAction? {
        allCases.first { $0.identifier == identifier }
    }
}

/// One hot-key combination. Modifiers are stored as booleans so the portable
/// model never needs AppKit or Carbon.
public struct ShortcutBinding: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var label: String
    public var command: Bool
    public var shift: Bool
    public var option: Bool
    public var control: Bool

    public init(keyCode: UInt32, label: String,
                command: Bool = true, shift: Bool = false,
                option: Bool = true, control: Bool = true) {
        self.keyCode = keyCode
        self.label = label
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    /// Carbon's RegisterEventHotKey mask: control 4096, option 2048, shift 512, command 256.
    public var carbonModifiers: UInt32 {
        (control ? 4096 : 0) | (option ? 2048 : 0) | (shift ? 512 : 0) | (command ? 256 : 0)
    }

    /// Shift alone would capture ordinary typing, so it does not count.
    public var isUsable: Bool { command || option || control }

    public var chordLabel: String {
        var text = ""
        if control { text += "⌃" }
        if option { text += "⌥" }
        if shift { text += "⇧" }
        if command { text += "⌘" }
        return text + label
    }

    public var signature: String {
        "\(keyCode):\(command)\(shift)\(option)\(control)"
    }

    /// A hand-edited preferences file must not be able to inject long or
    /// control-character labels into the interface.
    func sanitized() -> ShortcutBinding {
        var result = self
        result.label = String(label.filter { !$0.isNewline && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }.prefix(8))
        if result.label.isEmpty { result.label = "?" }
        return result
    }
}

public struct ShortcutBindings: Codable, Equatable, Sendable {
    private var entries: [String: ShortcutBinding]

    private static let defaultEntries: [String: ShortcutBinding] = [
        ShortcutAction.brighter.rawValue: ShortcutBinding(keyCode: 126, label: "↑"),
        ShortcutAction.dimmer.rawValue: ShortcutBinding(keyCode: 125, label: "↓"),
        ShortcutAction.cooler.rawValue: ShortcutBinding(keyCode: 123, label: "←"),
        ShortcutAction.warmer.rawValue: ShortcutBinding(keyCode: 124, label: "→"),
        ShortcutAction.restore.rawValue: ShortcutBinding(keyCode: 29, label: "0")
    ]

    public static let standard = ShortcutBindings(entries: defaultEntries)

    public init(entries: [String: ShortcutBinding]) {
        self.entries = entries
    }

    public func binding(for action: ShortcutAction) -> ShortcutBinding {
        entries[action.rawValue] ?? Self.defaultEntries[action.rawValue] ?? ShortcutBinding(keyCode: 49, label: "Space")
    }

    public mutating func set(_ binding: ShortcutBinding, for action: ShortcutAction) {
        entries[action.rawValue] = binding.sanitized()
    }

    public var isStandard: Bool { self == Self.standard }

    /// Nil when every action has a usable, distinct combination.
    public func validationError() -> String? {
        var seen: [String: ShortcutAction] = [:]
        for action in ShortcutAction.allCases {
            let binding = binding(for: action)
            guard binding.isUsable else {
                return "\(action.title) needs at least one of Control, Option, or Command."
            }
            if let other = seen[binding.signature] {
                return "\(action.title) and \(other.title) cannot share the same key combination."
            }
            seen[binding.signature] = action
        }
        return nil
    }

    public func validated() throws -> ShortcutBindings {
        if let error = validationError() { throw ValidationError(error) }
        var cleaned = self
        for action in ShortcutAction.allCases {
            cleaned.set(binding(for: action), for: action)
        }
        return cleaned
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    /// Returns nil for unreadable or invalid stored data so the caller can fall
    /// back to the defaults instead of registering nothing.
    public static func decode(from data: Data) -> ShortcutBindings? {
        guard let decoded = try? JSONDecoder().decode(ShortcutBindings.self, from: data),
              decoded.validationError() == nil else { return nil }
        return decoded
    }

    public struct ValidationError: LocalizedError, Equatable {
        public let message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }
}
