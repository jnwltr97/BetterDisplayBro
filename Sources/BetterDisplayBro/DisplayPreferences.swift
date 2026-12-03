import Combine
import Darwin
import BetterDisplayBroCore
import Foundation

/// Personal display labels, mode bookmarks, and one software adjustment group.
/// Stable macOS UUIDs are used instead of display IDs, which can be recycled.
@MainActor
final class DisplayPreferences: ObservableObject {
    private struct Values: Codable {
        var aliases: [String: String] = [:]
        var favoriteModes: [String: Set<String>] = [:]
        var linkedDisplays: Set<String> = []
    }

    @Published private var values: Values
    @Published private(set) var persistenceError: String?
    private let defaults: UserDefaults?
    private let persistenceLockURL: URL
    private var canPersist = true
    private var baselineData: Data?
    private static let storageKey = "betterDisplayBro.displayPreferences.v1"

    init(defaults: UserDefaults?, persistenceLockURL: URL? = nil) {
        self.defaults = defaults
        self.persistenceLockURL = persistenceLockURL ?? SceneStore.defaultURL.deletingLastPathComponent().appendingPathComponent("display-preferences.lock")
        values = Values()
        defaults?.synchronize()
        if let stored = defaults?.object(forKey: Self.storageKey) {
            do {
                guard let data = stored as? Data else {
                    throw NSError(domain: "BetterDisplayBroPreferences", code: 1)
                }
                values = try JSONDecoder().decode(Values.self, from: data)
                baselineData = data
            } catch {
                // Never replace unreadable preferences with empty defaults.
                // The user may still edit an isolated session copy.
                canPersist = false
                persistenceError = "Saved display preferences could not be read. Your saved data is preserved; names, favorites, and linked-display changes apply only for this session."
            }
        }
    }

    func title(for display: DisplayInfo) -> String { values.aliases[display.uuid] ?? display.name }
    func alias(for display: DisplayInfo) -> String { values.aliases[display.uuid] ?? "" }

    func blockPersistence(reason: String) {
        canPersist = false
        persistenceError = reason
    }

    func setAlias(_ name: String, for display: DisplayInfo) {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).filter { !$0.isNewline && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }.prefix(80))
        if clean.isEmpty { values.aliases.removeValue(forKey: display.uuid) }
        else { values.aliases[display.uuid] = clean }
        persist()
    }

    func isFavorite(_ mode: DisplayMode, for display: DisplayInfo) -> Bool {
        values.favoriteModes[display.uuid]?.contains(Self.signature(mode)) == true
    }

    func toggleFavorite(_ mode: DisplayMode, for display: DisplayInfo) {
        let signature = Self.signature(mode)
        if values.favoriteModes[display.uuid]?.contains(signature) == true {
            values.favoriteModes[display.uuid]?.remove(signature)
        } else {
            values.favoriteModes[display.uuid, default: []].insert(signature)
        }
        persist()
    }

    func isLinked(_ display: DisplayInfo) -> Bool { values.linkedDisplays.contains(display.uuid) }

    func setLinked(_ display: DisplayInfo, _ linked: Bool) {
        if linked { values.linkedDisplays.insert(display.uuid) }
        else { values.linkedDisplays.remove(display.uuid) }
        persist()
    }

    /// The advertised mode ID can change across sessions. Bookmark its geometry,
    /// backing pixels, and precise refresh rate rather than that transient ID.
    private static func signature(_ mode: DisplayMode) -> String {
        let rate = mode.refreshRate.isFinite ? mode.refreshRate : 0
        return "\(mode.width)x\(mode.height):\(mode.pixelWidth)x\(mode.pixelHeight):\(rate)"
    }

    private func persist() {
        guard let defaults, canPersist else { return }
        do {
            let directory = persistenceLockURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let descriptor = open(persistenceLockURL.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
            guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { close(descriptor) }
            guard flock(descriptor, LOCK_EX) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { flock(descriptor, LOCK_UN) }
            guard defaults.synchronize() else {
                throw NSError(domain: "BetterDisplayBroPreferences", code: 2, userInfo: [NSLocalizedDescriptionKey: "macOS could not refresh stored preferences."])
            }
            let current = defaults.object(forKey: Self.storageKey)
            guard (current == nil || current is Data), current as? Data == baselineData else {
                canPersist = false
                persistenceError = "Another BetterDisplayBro process changed the saved display preferences. Its data is preserved; your changes apply only for this session. Restart BetterDisplayBro to load the saved preferences."
                return
            }
            let data = try JSONEncoder().encode(values)
            defaults.set(data, forKey: Self.storageKey)
            guard defaults.synchronize() else {
                throw NSError(domain: "BetterDisplayBroPreferences", code: 3, userInfo: [NSLocalizedDescriptionKey: "macOS could not confirm that preferences were saved."])
            }
            baselineData = data
        }
        catch {
            persistenceError = "Display preferences could not be saved. Your changes apply only for this session: \(error.localizedDescription)"
        }
    }
}

extension DisplayController {
    func displayTitle(_ display: DisplayInfo) -> String { preferences.title(for: display) }

    func setLinkedBrightness(_ displayID: UInt32, value: Double) {
        setLinkedAdjustment(displayID, value: value, brightness: true)
    }

    func setLinkedWarmth(_ displayID: UInt32, value: Double) {
        setLinkedAdjustment(displayID, value: value, brightness: false)
    }

    private func setLinkedAdjustment(_ displayID: UInt32, value: Double, brightness: Bool) {
        guard value.isFinite, let source = displays.first(where: { $0.id == displayID }) else { return }
        guard pendingChange == nil else {
            errorMessage = "Keep or revert the pending display change before adjusting linked displays."
            return
        }
        let targets = preferences.isLinked(source) ? displays.filter(preferences.isLinked) : [source]
        var failures: [String] = []
        for target in targets {
            guard target.colorSupported else {
                failures.append("\(displayTitle(target)): software color adjustment is unavailable.")
                continue
            }
            errorMessage = nil
            if brightness { setBrightness(target.id, value: value) }
            else { setWarmth(target.id, value: value) }
            if let errorMessage { failures.append(errorMessage) }
        }
        errorMessage = failures.isEmpty ? nil : failures.joined(separator: " ")
        statusMessage = nil
    }
}
