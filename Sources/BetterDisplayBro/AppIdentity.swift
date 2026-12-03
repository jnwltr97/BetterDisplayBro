import BetterDisplayBroCore
import Foundation

enum AppIdentity {
    // Keep these two legacy identifiers stable across future renames.
    private static let legacyDirectory = "DisplayCraft"
    private static let legacyDomain = "local.jordan.DisplayCraft"

    static func migrateLegacyData() -> String? {
        var failures: [String] = []
        do {
            let destination = SceneStore.defaultURL.deletingLastPathComponent()
            let source = destination.deletingLastPathComponent().appendingPathComponent(legacyDirectory)
            try AppDataMigration.copyLegacyStores(from: source, to: destination)
        } catch {
            failures.append("Existing display settings could not be copied: \(error.localizedDescription)")
        }
        do {
            let defaults = UserDefaults.standard
            let currentDomain = Bundle.main.bundleIdentifier ?? "local.jordan.BetterDisplayBro"
            let values = AppDataMigration.legacyPreferences(
                defaults.persistentDomain(forName: legacyDomain) ?? [:],
                existing: defaults.persistentDomain(forName: currentDomain) ?? [:])
            for (key, value) in values { defaults.set(value, forKey: key) }
            if !values.isEmpty, !defaults.synchronize() {
                failures.append("macOS could not confirm the copied display preferences.")
            }
        }
        return failures.isEmpty ? nil : failures.joined(separator: "\n")
            + " Your original data is preserved. Saving scenes, virtual definitions, and display preferences is paused for this session. Resolve the copy error and reopen BetterDisplayBro to retry."
    }
}
