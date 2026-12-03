import Foundation

/// A reusable request, not a claim that macOS has created or accepted a screen.
public struct VirtualDisplayDefinition: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var width: Int
    public var height: Int
    public var hiDPI: Bool
    public var refreshRate: Double

    public init(id: UUID = UUID(), name: String, width: Int, height: Int,
                hiDPI: Bool = true, refreshRate: Double = 60) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.hiDPI = hiDPI
        self.refreshRate = refreshRate
    }

    /// Matches the Objective-C bridge's bounds, including NSString's UTF-16 length.
    public func validating() throws -> Self {
        var result = self
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.name.isEmpty, result.name.utf16.count <= 80,
              !result.name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw ValidationError("Use a virtual screen name of 1–80 characters without control characters.")
        }
        guard (640...4096).contains(width), (480...2160).contains(height),
              refreshRate.isFinite, (24...120).contains(refreshRate) else {
            throw ValidationError("Use width 640–4096, height 480–2160, and refresh 24–120 Hz.")
        }
        return result
    }

    public struct ValidationError: LocalizedError, Equatable {
        public let message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }
}

/// Definitions are local and atomic. Reading never creates a virtual display.
public struct VirtualDisplayStore: Sendable {
    public let url: URL
    public static var defaultURL: URL {
        SceneStore.defaultURL.deletingLastPathComponent().appendingPathComponent("virtual-displays.json")
    }
    public init(url: URL = VirtualDisplayStore.defaultURL) { self.url = url }

    public func load() throws -> [VirtualDisplayDefinition] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try validate(JSONDecoder().decode([VirtualDisplayDefinition].self, from: Data(contentsOf: url)))
    }

    public func save(_ definitions: [VirtualDisplayDefinition], replacing expectedDefinitions: [VirtualDisplayDefinition]? = nil) throws {
        let values = try validate(definitions)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(values)
        try LocalStoreWrite.coordinate(at: url) {
            // A failed initial read must never become an accidental store reset.
            let current = try load()
            if let expectedDefinitions, current != expectedDefinitions {
                throw VirtualDisplayDefinition.ValidationError("Saved virtual screens changed in another app instance. Reopen BetterDisplayBro before saving again.")
            }
            try data.write(to: url, options: .atomic)
        }
    }

    private func validate(_ definitions: [VirtualDisplayDefinition]) throws -> [VirtualDisplayDefinition] {
        guard Set(definitions.map(\.id)).count == definitions.count else {
            throw VirtualDisplayDefinition.ValidationError("Saved virtual screens have duplicate identities. The file was left intact.")
        }
        return try definitions.map { try $0.validating() }
    }
}
