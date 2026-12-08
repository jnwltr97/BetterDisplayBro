import Foundation
import BetterDisplayBroCore

/// Verifies the actual app report against an isolated controller. No settings
/// are persisted, files exported, native display modes changed, or data uploaded.
@MainActor
enum DiagnosticPrivacySelfTest {
    static func run() throws {
        let controller = DisplayController(demo: true)
        defer { controller.shutdown() }
        var checks = 0
        func check(_ result: Bool, _ message: String) throws {
            guard result else { throw DisplayCommand.CommandError("Diagnostic privacy self-test: \(message)") }
            checks += 1
        }
        func object(_ data: Data) throws -> [String: Any] {
            guard let report = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw DisplayCommand.CommandError("Diagnostic report is not a JSON object.")
            }
            return report
        }
        guard !controller.displays.isEmpty else {
            throw DisplayCommand.CommandError("Diagnostic demo fixture needs a display.")
        }
        let privateName = "PRIVATE-person’s bedroom display"
        let privateError = "PRIVATE-/Users/person/Library/ColorSync/custom.icc"
        let privateSceneName = "PRIVATE-customer workspace"
        controller.displays[0].name = privateName
        controller.displays[0].colorError = privateError
        let display = controller.displays[0]
        let scene = DisplayScene(name: privateSceneName, displays: controller.displays.map { SceneDisplay(display: $0) })
        controller.scenes = [scene]

        // This is also the default data path used by printJSON / --diagnose.
        let raw = try object(DisplayDiagnostics.data(controller: controller))
        let rawDisplays = raw["displays"] as? [[String: Any]] ?? []
        let rawScenes = raw["scenes"] as? [[String: Any]] ?? []
        try check(rawDisplays.first?["uuid"] as? String == display.uuid, "Raw diagnostics lost the display UUID")
        try check(rawDisplays.first?["id"] as? UInt32 == display.id, "Raw diagnostics lost the runtime display ID")
        try check(rawDisplays.first?["name"] as? String == privateName, "Raw diagnostics lost the original display name")
        try check(rawScenes.first?["id"] as? String == scene.id.uuidString, "Raw diagnostics lost the automation scene UUID")
        try check(rawScenes.first?["name"] as? String == privateSceneName, "Raw diagnostics lost the original scene name")

        let sharedData = try DisplayDiagnostics.data(controller: controller, privacy: .shared)
        let shared = try object(sharedData)
        let sharedText = String(decoding: sharedData, as: UTF8.self)
        for privateValue in [privateName, privateError, privateSceneName, display.uuid, scene.id.uuidString] {
            try check(!sharedText.contains(privateValue), "Shared diagnostics exposed a private value")
        }
        let safeDisplays = shared["displays"] as? [[String: Any]] ?? []
        let safeScenes = shared["scenes"] as? [[String: Any]] ?? []
        try check(shared["privacy"] as? String == "shared", "Shared diagnostics lack a privacy label")
        try check(safeDisplays.count == controller.displays.count, "Shared diagnostics lost the display count")
        try check(safeDisplays.first?["name"] as? String == "Display 1", "Shared display name is not generic")
        try check(safeScenes.first?["name"] as? String == "Scene 1" && safeScenes.first?["id"] == nil,
                  "Shared scenes exposed an identity")
        for key in ["id", "uuid", "currentModeID", "gammaError"] {
            try check(safeDisplays.allSatisfy { $0[key] == nil }, "Shared display diagnostics contain \(key)")
        }
        try check(safeDisplays.first?["gammaErrorPresent"] as? Bool == true, "Shared diagnostics lost gamma failure availability")
        try check(safeDisplays.first?["pixelWidth"] as? Int == display.pixelWidth, "Shared diagnostics lost display geometry")
        let modes = safeDisplays.first?["modes"] as? [[String: Any]] ?? []
        try check(modes.count == display.modes.count && modes.allSatisfy { $0["id"] == nil },
                  "Shared display mode IDs were exposed or mode facts lost")
        let connections = safeDisplays.compactMap { $0["connectionColorModes"] as? [String: Any] }
        try check(connections.count == safeDisplays.count, "Shared demo diagnostics lost native mode facts")
        for connection in connections {
            try check(connection["endpointID"] == nil && connection["configurationID"] == nil && connection["unavailableReason"] == nil,
                      "Shared connection diagnostics exposed identifiers or free text")
            let current = (connection["current"] as? [String: Any]).map { [$0] } ?? []
            let supported = connection["supported"] as? [[String: Any]] ?? []
            let selectable = connection["selectable"] as? [[String: Any]] ?? []
            try check((current + supported + selectable).allSatisfy { $0["id"] == nil && $0["nativeModeID"] == nil },
                      "Shared native color mode diagnostics exposed mode IDs")
        }
        let sharedSettings = shared["settings"] as? [String: Any] ?? [:]
        let sharedBindings = sharedSettings["shortcutBindings"] as? [String: String] ?? [:]
        try check(sharedBindings.count == ShortcutAction.allCases.count, "Shared diagnostics lost the shortcut bindings")
        try check(sharedBindings["brighter"] == ShortcutBindings.standard.binding(for: .brighter).chordLabel,
                  "Shared diagnostics changed the default shortcut")
        try check(sharedSettings["globalShortcutsEnabled"] != nil, "Shared diagnostics lost stored settings")
        let sharedVirtual = shared["virtualScreens"] as? [String: Any] ?? [:]
        try check(sharedVirtual["supported"] != nil && sharedVirtual["savedDefinitionCount"] != nil,
                  "Shared diagnostics lost virtual screen state")
        try check((sharedVirtual["savedDefinitions"] as? [[String: Any]] ?? []).allSatisfy { $0["name"] == nil },
                  "Shared virtual screen definitions exposed names")
        let summary = try object(DisplayDiagnostics.data(controller: controller, includeModes: false))
        let summaryDisplays = summary["displays"] as? [[String: Any]] ?? []
        let summaryScenes = summary["scenes"] as? [[String: Any]] ?? []
        try check(summaryDisplays.allSatisfy { $0["modes"] == nil }, "Raw summary unexpectedly includes mode catalogs")
        try check(summaryScenes.first?["id"] as? String == scene.id.uuidString, "Raw summary lost the automation scene UUID")
        print("Diagnostic privacy self-test passed: \(checks) checks; no hardware changed or data uploaded.")
    }
}
