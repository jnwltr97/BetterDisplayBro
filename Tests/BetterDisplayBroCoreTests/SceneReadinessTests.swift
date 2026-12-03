import XCTest
@testable import BetterDisplayBroCore

final class SceneReadinessTests: XCTestCase {
    private func mode(_ id: Int32 = 1, refresh: Double = 60) -> DisplayMode {
        DisplayMode(id: id, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160,
                    refreshRate: refresh)
    }

    private func display(_ uuid: String = "a", id: UInt32 = 1, colorSupported: Bool = true,
                         modes: [DisplayMode]? = nil) -> DisplayInfo {
        DisplayInfo(id: id, uuid: uuid, name: uuid.uppercased(), modes: modes ?? [mode()],
                    colorSupported: colorSupported)
    }

    private func readiness(_ saved: [SceneDisplay], connected: [DisplayInfo],
                           mirrors: [String: String] = [:]) -> SceneReadiness {
        SceneReadiness(scene: DisplayScene(name: "Desk", displays: saved), connected: connected,
                       currentMirrorSources: mirrors)
    }

    func testPartialSceneSkipsDisconnectedDisplayAndPreservesItsSavedSettings() {
        let saved = [SceneDisplay(uuid: "a", name: "Desk", mode: mode()),
                     SceneDisplay(uuid: "away", name: "Travel", mode: mode(99, refresh: 120),
                                  brightness: 0.5, warmth: 0.3,
                                  layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "also-away"))]
        let result = readiness(saved, connected: [display()])
        XCTAssertTrue(result.canApply)
        XCTAssertEqual(result.matchedDisplayCount, 1)
        XCTAssertEqual(result.skippedDisplayCount, 1)
        XCTAssertEqual(result.displays.map(\.status), [.ready, .disconnected])
        XCTAssertTrue(result.blockers.isEmpty)
        XCTAssertEqual(result.warnings.count, 1)
        XCTAssertTrue(result.warnings[0].contains("Travel"))
        XCTAssertEqual(result.displays[1].savedDisplay, saved[1])
    }

    func testNoMatchingDisplaysAndEmptyScenesCannotApply() {
        let disconnected = readiness([SceneDisplay(uuid: "away", name: "Travel")], connected: [display()])
        XCTAssertFalse(disconnected.canApply)
        XCTAssertEqual(disconnected.matchedDisplayCount, 0)
        XCTAssertEqual(disconnected.skippedDisplayCount, 1)
        XCTAssertFalse(disconnected.blockers.isEmpty)

        let empty = readiness([], connected: [display()])
        XCTAssertFalse(empty.canApply)
        XCTAssertEqual(empty.skippedDisplayCount, 0)
        XCTAssertFalse(empty.blockers.isEmpty)
    }

    func testAmbiguousIdentityBlocksWholeSceneEvenWhenAnotherDisplayMatches() {
        let result = readiness([SceneDisplay(uuid: "a", name: "Desk"),
                                SceneDisplay(uuid: "b", name: "Other")],
                               connected: [display(), display(id: 2), display("b", id: 3)])
        XCTAssertFalse(result.canApply)
        XCTAssertEqual(result.matchedDisplayCount, 1)
        XCTAssertEqual(result.skippedDisplayCount, 0, "Ambiguity must never look like an allowed disconnected skip")
        XCTAssertEqual(result.displays[0].status, .blocked)
        XCTAssertNil(result.displays[0].connectedDisplayID)
        XCTAssertTrue(result.blockers.contains { $0.contains("more than one connected display") })
    }

    func testUnrelatedAmbiguousDisplayStillBlocksSafeWorkspaceRecovery() {
        let result = readiness([SceneDisplay(uuid: "a", name: "Desk")],
                               connected: [display(), display("b", id: 2), display("b", id: 3)])
        XCTAssertFalse(result.canApply)
        XCTAssertEqual(result.matchedDisplayCount, 1)
        XCTAssertEqual(result.displays[0].status, .ready, "The matched display is valid, but workspace recovery is ambiguous")
        XCTAssertTrue(result.blockers.contains { $0.contains("connected displays share the same stable identity") })
    }

    func testUnrelatedUnidentifiedDisplayStillBlocksSafeWorkspaceRecovery() {
        let result = readiness([SceneDisplay(uuid: "a", name: "Desk")],
                               connected: [display(), display("", id: 2)])
        XCTAssertFalse(result.canApply)
        XCTAssertEqual(result.matchedDisplayCount, 1)
        XCTAssertEqual(result.skippedDisplayCount, 0)
        XCTAssertTrue(result.blockers.contains { $0.contains("connected display has no stable identity") })
    }

    func testReconnectionResolvesByGeometryAndClosestRefreshRatherThanSavedID() {
        let saved = mode(7)
        var reusedID = saved
        reusedID.pixelWidth = 1920
        reusedID.pixelHeight = 1080
        let candidates = [reusedID, mode(10, refresh: 59.5), mode(11, refresh: 59.94), mode(12, refresh: 120)]
        let result = readiness([SceneDisplay(uuid: "a", name: "Desk", mode: saved)],
                               connected: [display(id: 987, modes: candidates)])
        XCTAssertTrue(result.canApply)
        XCTAssertEqual(result.displays[0].connectedDisplayID, 987)
        XCTAssertEqual(result.displays[0].resolvedMode?.id, 11)
        XCTAssertEqual(saved.resolved(in: candidates)?.id, 11)
    }

    func testModeResolutionRequiresExactLogicalAndBackingDimensions() {
        let saved = mode()
        var wrongLogical = saved
        wrongLogical.width = 2560
        var wrongBacking = saved
        wrongBacking.pixelWidth = 1920
        wrongBacking.pixelHeight = 1080
        let result = readiness([SceneDisplay(uuid: "a", name: "Desk", mode: saved)],
                               connected: [display(modes: [wrongLogical, wrongBacking])])
        XCTAssertFalse(result.canApply)
        XCTAssertEqual(result.matchedDisplayCount, 1)
        XCTAssertNil(result.displays[0].resolvedMode)
        XCTAssertTrue(result.blockers.contains { $0.contains("resolution") })
    }

    func testRefreshResolutionUsesStrictToleranceAndRejectsNonfiniteRates() {
        XCTAssertEqual(mode().resolved(in: [mode(2, refresh: 59.94)])?.id, 2)
        XCTAssertNil(mode(refresh: 0).resolved(in: [mode(2, refresh: 0.6)]))
        XCTAssertNil(mode().resolved(in: [mode(2, refresh: 120), mode(3, refresh: .infinity), mode(4, refresh: .nan)]))
        for refresh in [Double.nan, .infinity, -.infinity, -1] {
            let invalid = mode(refresh: refresh)
            let result = readiness([SceneDisplay(uuid: "a", name: "Desk", mode: invalid)],
                                   connected: [display(modes: [invalid])])
            XCTAssertFalse(result.canApply)
            XCTAssertNil(result.displays[0].resolvedMode)
        }
    }

    func testInvalidGeometryCannotBecomeAvailableByMatchingAnotherInvalidMode() {
        var invalid = mode()
        invalid.width = 0
        XCTAssertNil(invalid.resolved(in: [invalid]))
        invalid = mode()
        invalid.pixelHeight = -1
        XCTAssertNil(invalid.resolved(in: [invalid]))
    }

    func testSceneWithoutSavedModeDoesNotRequireAnAdvertisedCatalog() {
        let result = readiness([SceneDisplay(uuid: "a", name: "Desk")], connected: [display(modes: [])])
        XCTAssertTrue(result.canApply)
        XCTAssertNil(result.displays[0].resolvedMode)
    }

    func testUnsupportedSoftwareColorsBlockAdjustmentsButAllowNeutralScene() {
        let target = display(colorSupported: false)
        for saved in [SceneDisplay(uuid: "a", name: "Desk", brightness: 0.6),
                      SceneDisplay(uuid: "a", name: "Desk", warmth: 0.2)] {
            let result = readiness([saved], connected: [target])
            XCTAssertFalse(result.canApply)
            XCTAssertTrue(result.blockers.contains { $0.contains("brightness and warmth") })
        }
        let neutral = readiness([SceneDisplay(uuid: "a", name: "Desk")], connected: [target])
        XCTAssertTrue(neutral.canApply)
    }

    func testMutatedUnsafeColorValuesBlockBeforeAnySceneSettingsCanApply() {
        for (brightness, warmth) in [(Double.nan, 0.0), (1.0, .infinity), (0.1, 0.0), (1.0, -0.1)] {
            var saved = SceneDisplay(uuid: "a", name: "Desk")
            saved.brightness = brightness
            saved.warmth = warmth
            let result = readiness([saved], connected: [display()])
            XCTAssertFalse(result.canApply)
            XCTAssertTrue(result.blockers.contains { $0.contains("invalid") })
        }
    }

    func testMirrorSourceCanBeAConnectedDisplayOutsideSavedScene() {
        let saved = SceneDisplay(uuid: "a", name: "Desk",
                                 layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b"))
        let result = readiness([saved], connected: [display(), display("b", id: 2)])
        XCTAssertTrue(result.canApply)
        XCTAssertEqual(result.matchedDisplayCount, 1)
    }

    func testMissingOrAmbiguousMirrorSourceBlocksBeforeAnyChange() {
        let saved = SceneDisplay(uuid: "a", name: "Desk",
                                 layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b"))
        let missing = readiness([saved], connected: [display()])
        XCTAssertFalse(missing.canApply)
        XCTAssertTrue(missing.blockers.contains { $0.contains("mirror source") && $0.contains("disconnected") })
        let ambiguous = readiness([saved], connected: [display(), display("b", id: 2), display("b", id: 3)])
        XCTAssertFalse(ambiguous.canApply)
        XCTAssertTrue(ambiguous.blockers.contains { $0.contains("mirror source") && $0.contains("more than one") })
    }

    func testSavedSelfMirrorAndSavedCyclesBlockReadiness() {
        let a = SceneDisplay(uuid: "a", name: "Desk", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b"))
        let b = SceneDisplay(uuid: "b", name: "Other", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "a"))
        let cycle = readiness([a, b], connected: [display(), display("b", id: 2)])
        XCTAssertFalse(cycle.canApply)
        XCTAssertTrue(cycle.blockers.contains { $0.contains("circular") })

        let selfMirror = SceneDisplay(uuid: "a", name: "Desk", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "a"))
        let result = readiness([selfMirror], connected: [display()])
        XCTAssertFalse(result.canApply)
        XCTAssertEqual(result.displays[0].status, .blocked)
    }

    func testPartialSceneDetectsCycleThroughRetainedLiveTopology() {
        let a = SceneDisplay(uuid: "a", name: "Desk", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b"))
        let connected = [display(), display("b", id: 2)]
        let result = readiness([a], connected: connected, mirrors: ["b": "a"])
        XCTAssertFalse(result.canApply)
        XCTAssertTrue(result.blockers.contains { $0.contains("circular") })

        let legacyB = SceneDisplay(uuid: "b", name: "Other")
        XCTAssertFalse(readiness([a, legacyB], connected: connected, mirrors: ["b": "a"]).canApply,
                       "A legacy scene without layout leaves the live mirror relationship in place")
        let extendedB = SceneDisplay(uuid: "b", name: "Other", layout: SceneLayout(x: 1920, y: 0))
        XCTAssertTrue(readiness([a, extendedB], connected: connected, mirrors: ["b": "a"]).canApply,
                      "An explicit extended layout removes the old edge before checking for a cycle")
    }

    func testMalformedSavedIdentitiesReuseSceneValidation() {
        let saved = SceneDisplay(uuid: "a", name: "Desk")
        let duplicate = readiness([saved, saved], connected: [display()])
        XCTAssertFalse(duplicate.canApply)
        XCTAssertTrue(duplicate.blockers.contains { $0.contains("same display more than once") })
        let empty = readiness([SceneDisplay(uuid: "", name: "Unidentified")], connected: [display("", id: 2)])
        XCTAssertFalse(empty.canApply)
        XCTAssertEqual(empty.displays[0].status, .blocked)
        XCTAssertEqual(empty.skippedDisplayCount, 0)
    }
}
