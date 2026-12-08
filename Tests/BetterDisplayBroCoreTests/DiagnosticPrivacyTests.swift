import XCTest
@testable import BetterDisplayBroCore

final class DiagnosticPrivacyTests: XCTestCase {
    func testSharedReportRemovesIdentitiesAndFreeTextAtEveryLevel() throws {
        let safe = DiagnosticReportPolicy.report(report(), privacy: .shared)
        let encoded = try JSONSerialization.data(withJSONObject: safe, options: [.sortedKeys])
        let text = String(decoding: encoded, as: UTF8.self)
        for sensitive in ["PRIVATE-", "987654321", "987654322", "987654323"] {
            XCTAssertFalse(text.contains(sensitive), "Shared report leaked \(sensitive)")
        }
        XCTAssertEqual(safe["privacy"] as? String, "shared")
        let display = try XCTUnwrap((safe["displays"] as? [[String: Any]])?.first)
        XCTAssertEqual(display["name"] as? String, "Display 1")
        XCTAssertEqual(display["gammaErrorPresent"] as? Bool, true)
        XCTAssertNil(display["id"])
        XCTAssertNil(display["uuid"])
        XCTAssertNil(display["currentModeID"])
        XCTAssertNil(display["gammaError"])
        let connection = try XCTUnwrap(display["connectionColorModes"] as? [String: Any])
        XCTAssertEqual(connection["unavailable"] as? Bool, true)
        for key in ["endpointID", "configurationID", "unavailableReason"] { XCTAssertNil(connection[key]) }
        let mode = try XCTUnwrap(connection["current"] as? [String: Any])
        XCTAssertNil(mode["id"])
        XCTAssertNil(mode["nativeModeID"])
        let scene = try XCTUnwrap((safe["scenes"] as? [[String: Any]])?.first)
        XCTAssertEqual(scene["name"] as? String, "Scene 1")
        XCTAssertNil(scene["id"])
    }

    func testSharedReportPreservesTroubleshootingFactsAndModeAvailability() throws {
        let safe = DiagnosticReportPolicy.report(report(), privacy: .shared)
        XCTAssertEqual(safe["displayCount"] as? Int, 1)
        let display = try XCTUnwrap((safe["displays"] as? [[String: Any]])?.first)
        XCTAssertEqual(display["pixelWidth"] as? Int, 3840)
        XCTAssertEqual(display["logicalWidth"] as? Int, 1920)
        XCTAssertEqual(display["refreshRate"] as? Double, 59.94)
        XCTAssertEqual(display["gammaSupported"] as? Bool, false)
        XCTAssertEqual(display["availableModeCount"] as? Int, 12)
        let modes = try XCTUnwrap(display["modes"] as? [[String: Any]])
        XCTAssertEqual(modes.first?["width"] as? Int, 1920)
        XCTAssertNil(modes.first?["id"])
        let connection = try XCTUnwrap(display["connectionColorModes"] as? [String: Any])
        XCTAssertEqual(connection["nativeReadbackAvailable"] as? Bool, true)
        let current = try XCTUnwrap(connection["current"] as? [String: Any])
        XCTAssertEqual(current["bitsPerComponent"] as? Int, 10)
        XCTAssertEqual(current["encoding"] as? String, "RGB")
        XCTAssertEqual((connection["supported"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual((connection["selectable"] as? [[String: Any]])?.count, 0)
    }

    func testFullReportPreservesAutomationIdentifiersAndOriginalSchema() throws {
        let original = report()
        let full = DiagnosticReportPolicy.report(original, privacy: .fullIdentifiers)
        XCTAssertEqual(try JSONSerialization.data(withJSONObject: original, options: [.sortedKeys]),
                       try JSONSerialization.data(withJSONObject: full, options: [.sortedKeys]))
    }

    func testSharedReportFailsClosedForNewFieldsAndKeepsSummarySmall() throws {
        var original = report()
        original["futureIdentifier"] = "PRIVATE-future-root"
        var displays = try XCTUnwrap(original["displays"] as? [[String: Any]])
        displays[0]["futureIdentifier"] = "PRIVATE-future-display"
        displays[0].removeValue(forKey: "modes")
        original["displays"] = displays
        let safe = DiagnosticReportPolicy.report(original, privacy: .shared)
        XCTAssertNil(safe["futureIdentifier"])
        let display = try XCTUnwrap((safe["displays"] as? [[String: Any]])?.first)
        XCTAssertNil(display["futureIdentifier"])
        XCTAssertNil(display["modes"])
    }

    func testSharedReportRepresentsAbsentCurrentModeAndErrorsWithoutInventingThem() throws {
        var original = report()
        var displays = try XCTUnwrap(original["displays"] as? [[String: Any]])
        displays[0]["gammaError"] = ""
        var connection = try XCTUnwrap(displays[0]["connectionColorModes"] as? [String: Any])
        connection["current"] = NSNull()
        connection["unavailableReason"] = NSNull()
        displays[0]["connectionColorModes"] = connection
        original["displays"] = displays
        let safe = DiagnosticReportPolicy.report(original, privacy: .shared)
        let display = try XCTUnwrap((safe["displays"] as? [[String: Any]])?.first)
        XCTAssertEqual(display["gammaErrorPresent"] as? Bool, false)
        let safeConnection = try XCTUnwrap(display["connectionColorModes"] as? [String: Any])
        XCTAssertTrue(safeConnection["current"] is NSNull)
        XCTAssertEqual(safeConnection["unavailable"] as? Bool, false)
    }

    func testSharedReportKeepsStoredSettingsAndShortcutChords() throws {
        var original = report()
        original["settings"] = [
            "globalShortcutsEnabled": true, "brightnessKeysEnabled": false,
            "allowDisplayAutomation": true, "recreateVirtualScreensAtLaunch": true,
            "menuBarShowsResolution": false, "appearance": "dark",
            "shortcutBindings": ["brighter": "⌃⌥⌘↑", "cooler": "⌥⌘C"],
            "recentPaths": "/Users/person/PRIVATE-folder"
        ]
        let safe = DiagnosticReportPolicy.report(original, privacy: .shared)
        let settings = try XCTUnwrap(safe["settings"] as? [String: Any])
        XCTAssertEqual(settings["globalShortcutsEnabled"] as? Bool, true)
        XCTAssertEqual(settings["recreateVirtualScreensAtLaunch"] as? Bool, true)
        XCTAssertEqual(settings["appearance"] as? String, "dark")
        XCTAssertNil(settings["recentPaths"])
        let bindings = try XCTUnwrap(settings["shortcutBindings"] as? [String: String])
        XCTAssertEqual(bindings["cooler"], "⌥⌘C")
        let encoded = try JSONSerialization.data(withJSONObject: safe, options: [.sortedKeys])
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("PRIVATE-folder"))
    }

    func testSharedReportKeepsVirtualScreenSizesAndRedactsNames() throws {
        var original = report()
        original["virtualScreens"] = [
            "supported": true, "activeCount": 1, "awaitingRemovalCount": 0, "savedDefinitionCount": 1,
            "savedDefinitions": [["name": "PRIVATE-workspace", "width": 2560, "height": 1440,
                                  "hiDPI": true, "refreshRate": 60.0] as [String: Any]]
        ]
        let safe = DiagnosticReportPolicy.report(original, privacy: .shared)
        let virtual = try XCTUnwrap(safe["virtualScreens"] as? [String: Any])
        XCTAssertEqual(virtual["savedDefinitionCount"] as? Int, 1)
        XCTAssertEqual(virtual["supported"] as? Bool, true)
        let definitions = try XCTUnwrap(virtual["savedDefinitions"] as? [[String: Any]])
        XCTAssertNil(definitions.first?["name"])
        XCTAssertEqual(definitions.first?["width"] as? Int, 2560)
        XCTAssertEqual(definitions.first?["hiDPI"] as? Bool, true)
    }

    func testSharedReportOmitsSectionsThatAreAbsent() {
        let safe = DiagnosticReportPolicy.report(["application": "BetterDisplayBro"], privacy: .shared)
        XCTAssertNil(safe["settings"])
        XCTAssertNil(safe["virtualScreens"])
    }

    private func report() -> [String: Any] {
        let colorMode: [String: Any] = [
            "id": "PRIVATE-native-mode", "nativeModeID": "PRIVATE-native-id",
            "bitsPerComponent": 10, "encoding": "RGB", "range": "Full", "dynamicRange": "SDR"
        ]
        return [
            "application": "BetterDisplayBro", "version": "0.5.0", "macOS": "Version 15.0",
            "generatedAt": "2026-10-21T12:00:00Z", "displayCount": 1, "demo": false,
            "pendingPreview": false, "virtualDisplayAPIAvailable": true,
            "scenes": [["id": "PRIVATE-scene-uuid", "name": "PRIVATE-bedroom", "displayCount": 1]],
            "displays": [[
                "id": 987654321, "uuid": "PRIVATE-display-uuid", "name": "PRIVATE-person’s monitor",
                "currentModeID": 987654322, "builtIn": false, "main": true, "mirrored": false,
                "logicalWidth": 1920, "logicalHeight": 1080, "pixelWidth": 3840, "pixelHeight": 2160,
                "refreshRate": 59.94, "softwareBrightness": 0.8, "warmth": 0.2,
                "gammaSupported": false, "gammaError": "PRIVATE-/Users/person/ColorProfile.icc",
                "availableModeCount": 12, "hiDPIModeCount": 6,
                "macOSScreenDepth": ["source": "NSScreen.depth", "bitsPerSample": 10, "bitsPerPixel": 30,
                                      "connectionBitDepthVerified": false],
                "connectionColorModes": [
                    "source": "Native macOS output modes", "endpointID": "PRIVATE-endpoint",
                    "configurationID": "PRIVATE-configuration", "current": colorMode,
                    "supported": [colorMode], "selectable": [[String: Any]](),
                    "unavailableReason": "PRIVATE-display is not available for person@example.com",
                    "nativeReadbackAvailable": true
                ],
                "modes": [["id": 987654323, "width": 1920, "height": 1080,
                           "pixelWidth": 3840, "pixelHeight": 2160, "refreshRate": 59.94] as [String: Any]]
            ]]
        ]
    }
}
