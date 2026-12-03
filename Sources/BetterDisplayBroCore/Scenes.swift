import Foundation

public struct DisplayScene: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var displays: [SceneDisplay]

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date(), displays: [SceneDisplay]) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.displays = displays
    }

    /// Reject contradictory saved topology before changing any display settings.
    public func validate() throws {
        var identities = Set<String>()
        var mirrorSources: [String: String] = [:]
        for display in displays {
            guard !display.uuid.isEmpty else { throw SceneValidationError.missingDisplayIdentity }
            guard identities.insert(display.uuid).inserted else { throw SceneValidationError.duplicateDisplayIdentity }
            if let source = display.layout?.mirrorSourceUUID { mirrorSources[display.uuid] = source }
        }
        try Self.validateMirrorGraph(mirrorSources, identities: identities)
    }

    /// A partial scene retains the layout of displays it does not change. Check
    /// that combined topology, since an otherwise valid saved edge can close a
    /// cycle through one of those retained live relationships.
    public func validate(connectedDisplayUUIDs: Set<String>, currentMirrorSources: [String: String]) throws {
        try validate()
        var proposed = currentMirrorSources.filter {
            connectedDisplayUUIDs.contains($0.key) && connectedDisplayUUIDs.contains($0.value)
        }
        for display in displays where connectedDisplayUUIDs.contains(display.uuid) {
            guard let layout = display.layout else { continue }
            proposed[display.uuid] = layout.mirrorSourceUUID
        }
        try Self.validateMirrorGraph(proposed, identities: connectedDisplayUUIDs)
    }

    private static func validateMirrorGraph(_ mirrorSources: [String: String], identities: Set<String>) throws {
        for identity in identities {
            var visited = Set<String>()
            var cursor: String? = identity
            while let next = cursor {
                guard visited.insert(next).inserted else { throw SceneValidationError.cyclicMirroring }
                cursor = mirrorSources[next]
            }
        }
    }
}

public enum SceneValidationError: LocalizedError, Equatable {
    case missingDisplayIdentity, duplicateDisplayIdentity, cyclicMirroring, duplicateSceneIdentity, changedOnDisk

    public var errorDescription: String? {
        switch self {
        case .missingDisplayIdentity: return "A saved display has no stable identity."
        case .duplicateDisplayIdentity: return "A scene contains the same display more than once."
        case .cyclicMirroring: return "A scene contains a circular mirror relationship."
        case .duplicateSceneIdentity: return "The scene file contains duplicate scene identities."
        case .changedOnDisk: return "Saved scenes changed in another app instance. Reopen BetterDisplayBro before saving again."
        }
    }
}

public struct SceneDisplay: Codable, Equatable, Sendable {
    public var uuid: String
    public var name: String
    public var mode: DisplayMode?
    public var brightness: Double
    public var warmth: Double
    public var layout: SceneLayout?

    public init(uuid: String, name: String, mode: DisplayMode? = nil, brightness: Double = 1, warmth: Double = 0, layout: SceneLayout? = nil) {
        self.uuid = uuid
        self.name = name
        self.mode = mode
        self.brightness = DisplayAdjustments.clampBrightness(brightness)
        self.warmth = DisplayAdjustments.clampWarmth(warmth)
        self.layout = layout
    }

    public init(display: DisplayInfo) {
        self.init(
            uuid: display.uuid, name: display.name,
            mode: display.modes.first { $0.id == display.currentModeID },
            brightness: display.brightness, warmth: display.warmth
        )
    }

    /// Display names and runtime IDs are deliberately not fallbacks: two monitors
    /// may share a name and runtime IDs can change after a reconnection.
    public func resolve(in connected: [DisplayInfo]) -> DisplayInfo? {
        guard !uuid.isEmpty else { return nil }
        let matches = connected.filter { $0.uuid == uuid }
        return matches.count == 1 ? matches[0] : nil
    }

    private enum CodingKeys: String, CodingKey { case uuid, name, mode, brightness, warmth, layout }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            uuid: try container.decode(String.self, forKey: .uuid),
            name: try container.decode(String.self, forKey: .name),
            mode: try container.decodeIfPresent(DisplayMode.self, forKey: .mode),
            brightness: try container.decode(Double.self, forKey: .brightness),
            warmth: try container.decode(Double.self, forKey: .warmth),
            layout: try container.decodeIfPresent(SceneLayout.self, forKey: .layout)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(uuid, forKey: .uuid)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(mode, forKey: .mode)
        try container.encode(DisplayAdjustments.clampBrightness(brightness), forKey: .brightness)
        try container.encode(DisplayAdjustments.clampWarmth(warmth), forKey: .warmth)
        try container.encodeIfPresent(layout, forKey: .layout)
    }
}

/// Optional for compatibility with scenes saved before layout capture existed.
/// A mirror source is identified persistently, never by a transient display ID.
public struct SceneLayout: Codable, Equatable, Sendable {
    public let x: Int32
    public let y: Int32
    public let mirrorSourceUUID: String?

    public init(x: Int32, y: Int32, mirrorSourceUUID: String? = nil) {
        self.x = x
        self.y = y
        self.mirrorSourceUUID = mirrorSourceUUID
    }
}

/// Local, atomic JSON persistence. A corrupt file throws and is left untouched.
public struct SceneStore: Sendable {
    public let url: URL

    public static var defaultURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent("BetterDisplayBro", isDirectory: true).appendingPathComponent("scenes.json")
    }

    public init(url: URL = SceneStore.defaultURL) { self.url = url }

    public func load() throws -> [DisplayScene] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        let scenes = try decoder.decode([DisplayScene].self, from: data)
        try validate(scenes)
        return scenes
    }

    public func save(_ scenes: [DisplayScene], replacing expectedScenes: [DisplayScene]? = nil) throws {
        try validate(scenes)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Encode before creating directories so invalid data leaves no partial file.
        let data = try encoder.encode(scenes)
        // Coordinate cooperating app instances, then re-read inside the write
        // boundary. A load failure must never turn into an empty replacement.
        try LocalStoreWrite.coordinate(at: url) {
            let current = try load()
            if let expectedScenes, current != expectedScenes { throw SceneValidationError.changedOnDisk }
            try data.write(to: url, options: .atomic)
        }
    }

    private func validate(_ scenes: [DisplayScene]) throws {
        var identities = Set<UUID>()
        for scene in scenes {
            guard identities.insert(scene.id).inserted else { throw SceneValidationError.duplicateSceneIdentity }
            try scene.validate()
        }
    }
}
