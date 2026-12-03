import Foundation

/// Copies only this app's known stores. Existing destinations and legacy files
/// are preserved, so an interrupted first launch can safely retry.
public enum AppDataMigration {
    public static func copyLegacyStores(from source: URL, to destination: URL) throws {
        for name in ["scenes.json", "virtual-displays.json"] {
            let legacy = source.appendingPathComponent(name)
            let current = destination.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: legacy.path),
                  !FileManager.default.fileExists(atPath: current.path) else { continue }
            try LocalStoreWrite.coordinate(at: legacy) {
                try LocalStoreWrite.coordinate(at: current) {
                    guard !FileManager.default.fileExists(atPath: current.path) else { return }
                    // Preserve malformed data too: the normal store loader reports
                    // the error without replacing the user's original evidence.
                    try Data(contentsOf: legacy).write(to: current, options: .atomic)
                }
            }
        }
    }

    /// A narrow allowlist prevents another bundle's incidental preferences from
    /// becoming part of the new identity. Explicit new preferences always win.
    public static func legacyPreferences(_ legacy: [String: Any], existing: [String: Any]) -> [String: Any] {
        let keys = [
            "craftAppearance": "craftAppearance",
            "globalShortcutsEnabled": "globalShortcutsEnabled",
            "displayCraft.displayPreferences.v1": "betterDisplayBro.displayPreferences.v1"
        ]
        var result: [String: Any] = [:]
        for (oldKey, newKey) in keys where existing[newKey] == nil {
            if let value = legacy[oldKey] { result[newKey] = value }
        }
        return result
    }
}
