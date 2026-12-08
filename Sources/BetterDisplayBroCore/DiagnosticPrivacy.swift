import Foundation

/// Full reports preserve stable identities for local automation. Shared reports
/// retain troubleshooting facts without display, scene, or native mode identities.
public enum DiagnosticPrivacy: Sendable {
    case shared
    case fullIdentifiers
}

public enum DiagnosticReportPolicy {
    public static func report(_ report: [String: Any], privacy: DiagnosticPrivacy) -> [String: Any] {
        guard case .shared = privacy else { return report }

        // Use an allowlist so a new diagnostic field cannot silently become part
        // of a report intended for sharing.
        var result = fields(report, keys: [
            "application", "version", "macOS", "generatedAt", "displayCount",
            "demo", "pendingPreview", "virtualDisplayAPIAvailable"
        ])
        result["privacy"] = "shared"
        if let settings = report["settings"] as? [String: Any] {
            var safeSettings = fields(settings, keys: [
                "globalShortcutsEnabled", "brightnessKeysEnabled", "allowDisplayAutomation",
                "recreateVirtualScreensAtLaunch", "menuBarShowsResolution", "appearance"
            ])
            // Shortcut chords are rewritten from sanitized key labels, never from
            // free text, so the map is safe to keep whole.
            safeSettings["shortcutBindings"] = settings["shortcutBindings"] as? [String: String] ?? [:]
            result["settings"] = safeSettings
        }
        if let virtualScreens = report["virtualScreens"] as? [String: Any] {
            var safe = fields(virtualScreens, keys: ["supported", "activeCount", "awaitingRemovalCount", "savedDefinitionCount"])
            safe["savedDefinitions"] = (virtualScreens["savedDefinitions"] as? [[String: Any]] ?? [])
                .map { fields($0, keys: ["width", "height", "hiDPI", "refreshRate"]) }
            result["virtualScreens"] = safe
        }
        result["displays"] = (report["displays"] as? [[String: Any]] ?? []).enumerated().map { index, display in
            var safe = fields(display, keys: [
                "builtIn", "main", "mirrored", "logicalWidth", "logicalHeight",
                "pixelWidth", "pixelHeight", "refreshRate", "softwareBrightness",
                "warmth", "gammaSupported", "availableModeCount", "hiDPIModeCount"
            ])
            safe["name"] = "Display \(index + 1)"
            safe["gammaErrorPresent"] = hasText(display["gammaError"])
            if let depth = display["macOSScreenDepth"] as? [String: Any] {
                safe["macOSScreenDepth"] = fields(depth, keys: [
                    "source", "bitsPerSample", "bitsPerPixel", "connectionBitDepthVerified"
                ])
            }
            if let connection = display["connectionColorModes"] as? [String: Any] {
                var safeConnection = fields(connection, keys: ["source", "nativeReadbackAvailable"])
                safeConnection["unavailable"] = hasText(connection["unavailableReason"])
                safeConnection["current"] = (connection["current"] as? [String: Any]).map { colorMode($0) as Any } ?? NSNull()
                for key in ["supported", "selectable"] {
                    safeConnection[key] = (connection[key] as? [[String: Any]] ?? []).map(colorMode)
                }
                safe["connectionColorModes"] = safeConnection
            }
            if let modes = display["modes"] as? [[String: Any]] {
                safe["modes"] = modes.map { fields($0, keys: ["width", "height", "pixelWidth", "pixelHeight", "refreshRate"]) }
            }
            return safe
        }
        result["scenes"] = (report["scenes"] as? [[String: Any]] ?? []).enumerated().map { index, scene in
            var safe = fields(scene, keys: ["displayCount"])
            safe["name"] = "Scene \(index + 1)"
            return safe
        }
        return result
    }

    private static func fields(_ source: [String: Any], keys: [String]) -> [String: Any] {
        var result: [String: Any] = [:]
        for key in keys { result[key] = source[key] }
        return result
    }

    private static func colorMode(_ mode: [String: Any]) -> [String: Any] {
        fields(mode, keys: ["bitsPerComponent", "encoding", "range", "dynamicRange"])
    }

    private static func hasText(_ value: Any?) -> Bool {
        (value as? String).map { !$0.isEmpty } ?? false
    }
}
