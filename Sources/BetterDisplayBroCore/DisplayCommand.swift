import Foundation

/// A deliberately small, typed automation surface. URLs never contain scripts,
/// paths, arbitrary DDC packets, or operations outside this display controller.
public enum DisplayCommand: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case main
        case uuid(String)
    }
    public enum MirrorSource: Equatable, Sendable {
        case off
        case display(Target)
    }
    case brightness(Target, Double)
    case warmth(Target, Double)
    case reset(Target?)
    case scene(UUID)
    case mode(Target, Int32)
    case primary(Target)
    case arrange(Target, DisplayPlacement)
    case mirror(Target, MirrorSource)
    case viewer(Target)
    case keep, revert, refresh

    public init(url: URL) throws {
        let url = try VerifiedLaunchCommand.unwrap(url)
        guard url.absoluteString.utf8.count <= 4096,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["betterdisplaybro", "displaycraft"].contains(scheme),
              let action = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.fragment == nil, parts.path.isEmpty || parts.path == "/" else {
            throw CommandError("Use a betterdisplaybro:// command URL without credentials, ports, fragments, or paths.")
        }
        var query: [String: String] = [:]
        for item in parts.queryItems ?? [] {
            guard let value = item.value, query[item.name] == nil else {
                throw CommandError("Every command parameter must have one value; duplicate parameters are not allowed.")
            }
            query[item.name] = value
        }
        func keys(_ allowed: Set<String>) throws {
            guard Set(query.keys).isSubset(of: allowed) else {
                throw CommandError("The command contains an unknown parameter.")
            }
        }
        func target(_ key: String = "display") throws -> Target {
            guard let value = query[key], !value.isEmpty, value.utf8.count <= 128,
                  !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  value == value.trimmingCharacters(in: .whitespacesAndNewlines) else {
                throw CommandError("Choose display=main or a stable display UUID from diagnostics.")
            }
            return value.lowercased() == "main" ? .main : .uuid(value)
        }
        switch action {
        case "brightness", "warmth":
            try keys(["display", "value"])
            guard let text = query["value"], let value = Double(text), value.isFinite,
                  (action == "brightness" ? 0.15...1 : 0...1).contains(value) else {
                throw CommandError(action == "brightness" ? "Brightness must be between 0.15 and 1." : "Warmth must be between 0 and 1.")
            }
            self = action == "brightness" ? .brightness(try target(), value) : .warmth(try target(), value)
        case "reset":
            try keys(["display"])
            self = .reset(query["display"] == nil ? nil : try target())
        case "scene":
            try keys(["id"])
            guard let text = query["id"], let id = UUID(uuidString: text) else {
                throw CommandError("Choose a saved scene using its UUID as id=.")
            }
            self = .scene(id)
        case "mode":
            try keys(["display", "id"])
            guard let text = query["id"], let id = Int32(text) else { throw CommandError("Choose a numeric mode id from diagnostics.") }
            self = .mode(try target(), id)
        case "primary":
            try keys(["display"])
            self = .primary(try target())
        case "arrange":
            try keys(["display", "position"])
            guard let text = query["position"], let placement = DisplayPlacement(rawValue: text) else {
                throw CommandError("Position must be left, right, above, or below.")
            }
            self = .arrange(try target(), placement)
        case "mirror":
            try keys(["display", "source"])
            let source: MirrorSource = query["source"] == "off" ? .off : .display(try target("source"))
            self = .mirror(try target(), source)
        case "viewer":
            try keys(["display"])
            self = .viewer(try target())
        case "keep", "revert", "refresh":
            try keys([])
            self = action == "keep" ? .keep : action == "revert" ? .revert : .refresh
        default:
            throw CommandError("Unknown BetterDisplayBro command “\(action)”. See docs/AUTOMATION.md for supported commands.")
        }
    }

    public struct CommandError: LocalizedError, Equatable {
        public let message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }
}
