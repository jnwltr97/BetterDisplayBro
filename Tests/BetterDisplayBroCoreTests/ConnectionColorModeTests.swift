import XCTest
@testable import BetterDisplayBroCore

final class ConnectionColorModeTests: XCTestCase {
    private let endpoint = ConnectionColorEndpoint(displayUUID: "display-a", endpointID: "dcp-service-a")
    private var original: ConnectionColorMode { mode("eight", depth: 8) }
    private var target: ConnectionColorMode { mode("ten", depth: 10) }

    private func mode(_ id: String, depth: Int, encoding: ConnectionColorEncoding = .rgb,
                      range: ConnectionColorRange = .full, eotf: ConnectionColorEOTF = .sdr) -> ConnectionColorMode {
        ConnectionColorMode(id: id, bitDepth: depth, encoding: encoding, range: range, eotf: eotf)
    }

    private func state(current: ConnectionColorMode? = nil, modes: [ConnectionColorMode]? = nil,
                       endpoint: ConnectionColorEndpoint? = nil, configurationID: String = "timing-and-catalog-a",
                       reason: String? = nil) -> ConnectionColorModeState {
        ConnectionColorModeState(endpoint: endpoint ?? self.endpoint, configurationID: configurationID,
                                 currentMode: current ?? original, supportedModes: modes ?? [original, target],
                                 unavailableReason: reason)
    }

    private func assertError<T>(_ expected: ConnectionColorError, _ action: @autoclosure () throws -> T,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try action(), file: file, line: line) { error in
            XCTAssertEqual(error as? ConnectionColorError, expected, file: file, line: line)
        }
    }

    func testOnlyAdvertisedEightAndTenBitModesForCurrentTransferFunctionAreSelectable() {
        let twelve = mode("twelve", depth: 12)
        let hdr = mode("ten-hdr", depth: 10, eotf: .pq)
        let unknown = mode("unknown", depth: 10, encoding: .unknown("99"))
        let catalog = state(modes: [original, target, twelve, hdr, unknown])
        XCTAssertEqual(catalog.selectableModes, [original, target])
        XCTAssertEqual(target.label, "10-bit · RGB · Full range · SDR")
    }

    func testUnknownRangeTransferFunctionOrBitDepthCannotBeSelectedOrInvented() {
        let unknownRange = mode("range", depth: 10, range: .unknown("99"))
        let unknownTransfer = mode("eotf", depth: 10, eotf: .unknown("99"))
        let unknownDepth = mode("depth", depth: 0)
        let catalog = state(modes: [original, unknownRange, unknownTransfer, unknownDepth])
        XCTAssertEqual(catalog.selectableModes, [original])
        for candidate in [unknownRange, unknownTransfer, unknownDepth] {
            assertError(.unsupportedMode, try ConnectionColorSelection(state: catalog, targetID: candidate.id))
        }
    }

    func testUnavailableBackendProvidesNoFallbackModes() {
        let catalog = state(reason: "This backend does not expose supported output formats.")
        XCTAssertTrue(catalog.selectableModes.isEmpty)
        assertError(.unavailable("This backend does not expose supported output formats."),
                    try ConnectionColorSelection(state: catalog, targetID: target.id))
    }

    func testUnknownCurrentFormatOrMissingCatalogDisablesSelection() {
        let unknown = mode("unknown", depth: 0)
        XCTAssertTrue(state(current: unknown, modes: [unknown, target]).selectableModes.isEmpty)
        XCTAssertTrue(state(modes: []).selectableModes.isEmpty)
        let missingCurrent = ConnectionColorModeState(endpoint: endpoint, configurationID: "context",
                                                       currentMode: nil, supportedModes: [original, target])
        XCTAssertTrue(missingCurrent.selectableModes.isEmpty)
    }

    func testMissingStableEndpointOrSignalConfigurationDisablesSelection() {
        let missingUUID = ConnectionColorEndpoint(displayUUID: "", endpointID: "dcp-service-a")
        let missingEndpoint = ConnectionColorEndpoint(displayUUID: "display-a", endpointID: " ")
        for endpoint in [missingUUID, missingEndpoint] {
            let catalog = state(endpoint: endpoint)
            XCTAssertTrue(catalog.selectableModes.isEmpty)
            assertError(.invalidIdentity, try ConnectionColorSelection(state: catalog, targetID: target.id))
        }
        XCTAssertTrue(state(configurationID: "").selectableModes.isEmpty)
    }

    func testCompleteFormatIdentityIncludesEncodingRangeAndTransferFunction() {
        let limited = mode("limited", depth: 10, range: .limited)
        let subsampled = mode("subsampled", depth: 10, encoding: .ycbcr422)
        let hdr = mode("hdr", depth: 10, eotf: .pq)
        let alias = mode("other-native-id", depth: 10)
        XCTAssertFalse(target.hasSameFormat(as: limited))
        XCTAssertFalse(target.hasSameFormat(as: subsampled))
        XCTAssertFalse(target.hasSameFormat(as: hdr))
        XCTAssertTrue(target.hasSameFormat(as: alias))
        XCTAssertNotEqual(target, alias)
        XCTAssertEqual(Set([target, limited, subsampled, hdr, alias]).count, 5)
    }

    func testSelectorExposesEntireAdvertisedFormatInsteadOfOnlyBitDepth() {
        let limited = mode("limited", depth: 10, range: .limited)
        let subsampled = mode("subsampled", depth: 10, encoding: .ycbcr422)
        XCTAssertEqual(state(modes: [original, target, limited, subsampled]).selectableModes,
                       [original, target, limited, subsampled])
    }

    func testCannotTurnHDROnOrOffThroughBitDepthSelection() throws {
        let hdrEight = mode("eight-hdr", depth: 8, eotf: .pq)
        let hdrTen = mode("ten-hdr", depth: 10, eotf: .pq)
        let hlg = mode("ten-hlg", depth: 10, eotf: .hlg)
        let catalog = state(current: hdrEight, modes: [original, target, hdrEight, hdrTen, hlg])
        XCTAssertEqual(catalog.selectableModes, [hdrEight, hdrTen])
        XCTAssertEqual(try ConnectionColorSelection(state: catalog, targetID: hdrTen.id).targetMode, hdrTen)
        assertError(.unsupportedMode, try ConnectionColorSelection(state: catalog, targetID: target.id))
        assertError(.unsupportedMode, try ConnectionColorSelection(state: catalog, targetID: hlg.id))
    }

    func testDuplicateIdenticalAdvertisementsCollapseButConflictingIDsAreRejected() {
        XCTAssertEqual(state(modes: [original, target, target]).selectableModes, [original, target])
        let conflicting = mode(target.id, depth: 10, range: .limited)
        let catalog = state(modes: [original, target, conflicting])
        XCTAssertEqual(catalog.selectableModes, [original])
        assertError(.ambiguousMode, try ConnectionColorSelection(state: catalog, targetID: target.id))
    }

    func testCurrentModeMustMatchAdvertisedNativeIDAndCompleteTuple() {
        let incorrect = mode(original.id, depth: 10)
        let catalog = state(current: incorrect)
        XCTAssertTrue(catalog.selectableModes.isEmpty)
        assertError(.unsupportedMode, try ConnectionColorSelection(state: catalog, targetID: target.id))
    }

    func testNoOpSelectionIsRejectedEvenWhenAnotherNativeIDHasSameFormat() {
        let alias = mode("eight-alias", depth: 8)
        let catalog = state(modes: [original, target, alias])
        assertError(.noChange, try ConnectionColorSelection(state: catalog, targetID: original.id))
        assertError(.noChange, try ConnectionColorSelection(state: catalog, targetID: alias.id))
    }

    func testApplyRequiresFreshUnchangedEndpointAndConfiguration() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        XCTAssertEqual(try selection.modeToApply(in: state()), target)
        for changed in [ConnectionColorEndpoint(displayUUID: "display-b", endpointID: endpoint.endpointID),
                        ConnectionColorEndpoint(displayUUID: endpoint.displayUUID, endpointID: "dcp-service-b")] {
            assertError(.contextChanged, try selection.modeToApply(in: state(endpoint: changed)))
        }
        assertError(.contextChanged, try selection.modeToApply(in: state(configurationID: "different-timing")))
    }

    func testApplyRejectsChangedCurrentFormatOrDisappearedTarget() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        assertError(.currentModeChanged, try selection.modeToApply(in: state(current: target)))
        assertError(.unsupportedMode, try selection.modeToApply(in: state(modes: [original])))
        let reusedID = mode(target.id, depth: 10, range: .limited)
        assertError(.unsupportedMode, try selection.modeToApply(in: state(modes: [original, reusedID])))
    }

    func testKeepRequiresTargetReadbackWithFullTupleAndSameContext() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        XCTAssertNoThrow(try selection.verifyTarget(in: state(current: target)))
        assertError(.readbackMismatch, try selection.verifyTarget(in: state()))
        let differentRange = mode("limited", depth: 10, range: .limited)
        assertError(.readbackMismatch,
                    try selection.verifyTarget(in: state(current: differentRange, modes: [original, target, differentRange])))
        assertError(.contextChanged, try selection.verifyTarget(in: state(current: target, configurationID: "changed")))
    }

    func testRollbackResolvesOriginalTupleAfterNativeIDChangesOnSameEndpoint() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        let newOriginal = mode("eight-after-reconnect", depth: 8)
        let newTarget = mode("ten-after-reconnect", depth: 10)
        let reconnected = state(current: newTarget, modes: [newOriginal, newTarget], configurationID: "new-catalog")
        XCTAssertEqual(try selection.modeToRestore(in: reconnected), newOriginal)
        XCTAssertNoThrow(try selection.verifyRestored(in: state(current: newOriginal, modes: [newOriginal, newTarget], configurationID: "new-catalog")))
    }

    func testRollbackCannotFollowSameUUIDToDifferentBackendEndpoint() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        let changed = ConnectionColorEndpoint(displayUUID: endpoint.displayUUID, endpointID: "recycled-port")
        assertError(.contextChanged, try selection.modeToRestore(in: state(current: target, endpoint: changed)))
        assertError(.contextChanged, try selection.verifyRestored(in: state(endpoint: changed)))
    }

    func testRollbackDoesNotSubstituteDifferentRangeOrAnUnadvertisedOriginal() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        let incorrect = mode("eight-limited", depth: 8, range: .limited)
        assertError(.unsupportedMode, try selection.modeToRestore(in: state(current: target, modes: [incorrect, target])))
        assertError(.unsupportedMode, try selection.modeToRestore(in: state(current: target, modes: [target])))
        assertError(.readbackMismatch, try selection.verifyRestored(in: state(current: target)))
    }

    func testRollbackUsesCapturedNativeIDWhenPossibleAndOtherwiseRequiresUniqueAlias() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        let aliasOne = mode("alias-one", depth: 8)
        let aliasTwo = mode("alias-two", depth: 8)
        XCTAssertEqual(try selection.modeToRestore(in: state(current: target, modes: [original, aliasOne, aliasTwo, target])), original)
        assertError(.ambiguousMode,
                    try selection.modeToRestore(in: state(current: target, modes: [aliasOne, aliasTwo, target])))
    }

    func testRollbackCanResolveOriginalWhenCurrentReadbackTemporarilyUnavailable() throws {
        let selection = try ConnectionColorSelection(state: state(), targetID: target.id)
        let unknownCurrent = ConnectionColorModeState(endpoint: endpoint, configurationID: "context",
                                                       currentMode: nil, supportedModes: [original, target])
        XCTAssertEqual(try selection.modeToRestore(in: unknownCurrent), original)
        assertError(.unavailable("The active connection format could not be verified."),
                    try selection.verifyRestored(in: unknownCurrent))
    }
}
