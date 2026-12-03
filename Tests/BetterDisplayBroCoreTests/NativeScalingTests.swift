import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import BetterDisplayBroCore

final class NativeScalingTests: XCTestCase {
    private var root: URL!
    private let sizes = [ScaledResolution(width: 2560, height: 1440), ScaledResolution(width: 1920, height: 1080)]
    private var install: NativeScalingRequest { NativeScalingRequest(action: .install, vendorID: 0x1234, productID: 0x5678, resolutions: sizes) }
    private var restore: NativeScalingRequest { NativeScalingRequest(action: .restore, vendorID: 0x1234, productID: 0x5678) }
    private var target: URL { root.appendingPathComponent(install.relativePath) }
    private var record: URL { root.appendingPathComponent("Application Support/BetterDisplayBro/DisplayOverrides/\(install.recordFile)") }
    private var store: NativeScalingStore { NativeScalingStore(libraryRoot: root, expectedOwner: geteuid()) }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("NativeScalingTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    func testHiDPIEncodingContainsLogicalWorkspaceAndFlagWithoutTimings() throws {
        // Apple stores the requested logical size in the 12-byte descriptor:
        // DisplayVendorID-610/DisplayProductID-a030 lists 1280 × 800 there, not
        // its 2560 × 1600 backing. Doubling it here requests twice the workspace.
        XCTAssertEqual(try sizes[0].encodedHiDPI(), Data([0, 0, 0x0a, 0, 0, 0, 0x05, 0xa0, 0, 0, 0, 1]))
        XCTAssertThrowsError(try ScaledResolution(width: Int.max, height: Int.max).encodedHiDPI())
        XCTAssertEqual(ScaledResolution(width: Int.max, height: 480).backingLabel, "Invalid size")
    }

    func test1440pRequestsIncludeExtendedDescriptorsAndCompanionSizes() throws {
        let entries = try ScaledResolution(width: 1920, height: 1080).encodedOverrides()
        XCTAssertEqual(entries.map(\.count), [12, 16, 16, 16, 8])
        XCTAssertEqual(entries[0], Data([0, 0, 7, 0x80, 0, 0, 4, 0x38, 0, 0, 0, 1]))
        XCTAssertEqual(entries[1], Data([0, 0, 0x0f, 0, 0, 0, 8, 0x70, 0, 0, 0, 1, 0, 0x20, 0, 0]))
        XCTAssertEqual(entries[2], Data([0, 0, 0x0f, 0, 0, 0, 8, 0x70, 0, 0, 0, 9, 0, 0x20, 0, 0]))
        XCTAssertEqual(entries[3], Data([0, 0, 0x0f, 0, 0, 0, 8, 0x70, 0, 0, 0, 9, 0, 0xa0, 0, 0]))
        XCTAssertEqual(entries[4], Data([0, 0, 0x0f, 0, 0, 0, 8, 0x70]))
        XCTAssertThrowsError(try ScaledResolution(width: Int.max, height: 1080).encodedOverrides())
    }

    func testSuggestionsKeepAspectAndStayInsideRenderBounds() {
        let suggestions = ScaledResolution.suggested(panelWidth: 2560, panelHeight: 1440)
        XCTAssertGreaterThan(suggestions.count, 6)
        XCTAssertEqual(suggestions.count, Set(suggestions).count)
        XCTAssertTrue(suggestions.allSatisfy { $0.isValid && abs(Double($0.width) / Double($0.height) - 16.0 / 9) < 0.005 })
        XCTAssertTrue(ScaledResolution.suggested(panelWidth: Int.max, panelHeight: 1440).isEmpty)
    }

    func testRequestRejectsInvalidIdentityDuplicatesAndExcessiveSizes() {
        for request in [NativeScalingRequest(action: .install, vendorID: 0, productID: 1, resolutions: sizes),
                        NativeScalingRequest(action: .install, vendorID: 1, productID: 1, resolutions: []),
                        NativeScalingRequest(action: .install, vendorID: 1, productID: 1, resolutions: sizes + sizes),
                        NativeScalingRequest(action: .restore, vendorID: 1, productID: 1, resolutions: sizes),
                        NativeScalingRequest(action: .install, vendorID: 1, productID: 1, resolutions: [ScaledResolution(width: 8192, height: 2160)])] {
            XCTAssertThrowsError(try request.validate())
        }
        XCTAssertNoThrow(try install.validate())
        XCTAssertNoThrow(try restore.validate())
        XCTAssertEqual(install.relativePath, "Displays/Contents/Resources/Overrides/DisplayVendorID-1234/DisplayProductID-5678")
    }

    func testPlistMergePreservesEDIDNamesAndExistingModes() throws {
        let edid = Data([0, 255, 0, 127])
        let existing = try sizes[0].encodedHiDPI()
        let original = try plist(["DisplayVendorID": 0x1234, "DisplayProductID": 0x5678,
                                  "IODisplayEDID": edid, "DisplayProductName": ["en": "Original"],
                                  "scale-resolutions": [existing], "unrelated-key": true])
        let merged = try XCTUnwrap(try PropertyListSerialization.propertyList(from: install.overrideData(preserving: original), format: nil) as? [String: Any])
        XCTAssertEqual(merged["IODisplayEDID"] as? Data, edid)
        XCTAssertEqual(merged["DisplayProductName"] as? [String: String], ["en": "Original"])
        XCTAssertEqual(merged["unrelated-key"] as? Bool, true)
        let entries = try XCTUnwrap(merged["scale-resolutions"] as? [Data])
        XCTAssertEqual(entries.count, 10)
        XCTAssertEqual(entries.count, Set(entries).count)
        let metadata = try XCTUnwrap(merged[NativeScalingRequest.metadataKey] as? Data)
        XCTAssertEqual(try JSONDecoder().decode(NativeScalingRequest.self, from: metadata), install)
    }

    func testPlistMergeRejectsOtherModelAndMalformedOverride() throws {
        XCTAssertThrowsError(try install.overrideData(preserving: plist(["DisplayVendorID": 12])))
        XCTAssertThrowsError(try install.overrideData(preserving: plist(["scale-resolutions": "bad"])))
        XCTAssertThrowsError(try install.overrideData(preserving: install.overrideData(preserving: nil)))
        XCTAssertThrowsError(try install.overrideData(preserving: Data("corrupt".utf8)))
    }

    func testInstallUpdateAndRemoveReturnToAbsence() throws {
        try store.apply(install)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
        try store.apply(NativeScalingRequest(action: .install, vendorID: 0x1234, productID: 0x5678, resolutions: [sizes[1]]))
        let updated = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: target), format: nil) as? [String: Any])
        XCTAssertEqual((updated["scale-resolutions"] as? [Data])?.count, 5)
        try store.apply(restore)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
    }

    func test1440pTargetDoesNotWriteNeighboring4KModel() throws {
        let other = NativeScalingRequest(action: .install, vendorID: 0x1234, productID: 0x9999, resolutions: sizes)
        let otherTarget = root.appendingPathComponent(other.relativePath)
        try FileManager.default.createDirectory(at: otherTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = try plist(["DisplayProductName": "4K monitor", "unrelated": true])
        try original.write(to: otherTarget)
        try store.apply(install)
        XCTAssertEqual(try Data(contentsOf: otherTarget), original)
        try store.apply(restore)
        XCTAssertEqual(try Data(contentsOf: otherTarget), original)
    }

    func testActivationKeyIsEnabledAndRestoredWithoutLosingOtherPreferences() throws {
        let preferences = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        try FileManager.default.createDirectory(at: preferences.deletingLastPathComponent(), withIntermediateDirectories: true)
        try plist(["DisplayResolutionEnabled": false, "KeepMe": "original"]).write(to: preferences)
        try store.apply(install)
        var values = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: preferences), format: nil) as? [String: Any])
        XCTAssertEqual(values["DisplayResolutionEnabled"] as? Bool, true)
        values["AddedLater"] = 42
        try plist(values).write(to: preferences)
        try store.apply(restore)
        values = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: preferences), format: nil) as? [String: Any])
        XCTAssertEqual(values["DisplayResolutionEnabled"] as? Bool, false)
        XCTAssertEqual(values["KeepMe"] as? String, "original")
        XCTAssertEqual(values["AddedLater"] as? Int, 42)
    }

    func testSharedActivationSurvivesUntilLastDisplayModelIsRestored() throws {
        let preferences = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        let other = NativeScalingRequest(action: .install, vendorID: 0x4321, productID: 0x9876, resolutions: sizes)
        try store.apply(install)
        try store.apply(other)
        try store.apply(restore)
        let values = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: preferences), format: nil) as? [String: Any])
        XCTAssertEqual(values["DisplayResolutionEnabled"] as? Bool, true)
        try store.apply(NativeScalingRequest(action: .restore, vendorID: other.vendorID, productID: other.productID))
        XCTAssertFalse(FileManager.default.fileExists(atPath: preferences.path))
    }

    func testPreferenceServiceChangesOnlyTheKeyAndPreservesConcurrentSystemWrites() throws {
        let file = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let service = SimulatedActivationPreference(file: file)
        let store = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: service)
        try store.apply(install)
        try store.apply(restore)
        XCTAssertEqual(service.writeCount, 2)
        let values = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Int])
        XCTAssertEqual(values, ["ConcurrentWindowServerWrite": 2])
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
    }

    func testPreferenceDomainDisagreementPreservesBackupAndNeverPublishesOverride() throws {
        let file = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        let service = SimulatedActivationPreference(file: file)
        service.value = true
        let store = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: service)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertEqual(service.writeCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
    }

    func testRestoringActivationPreservesOriginalNumericType() throws {
        let file = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try plist(["DisplayResolutionEnabled": 1]).write(to: file)
        let service = SimulatedActivationPreference(file: file)
        service.value = 1
        let store = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: service)
        try store.apply(install)
        XCTAssertEqual(CFGetTypeID(try XCTUnwrap(service.value) as CFTypeRef), CFBooleanGetTypeID())
        try store.apply(restore)
        XCTAssertEqual(CFGetTypeID(try XCTUnwrap(service.value) as CFTypeRef), CFNumberGetTypeID())
    }

    func testUnverifiedPreferenceReadbackKeepsRecoveryForRetry() throws {
        let file = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        let service = SimulatedActivationPreference(file: file)
        service.publishesToDisk = false
        let store = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: service)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
        service.value = nil
        service.publishesToDisk = true
        try store.apply(install)
        try store.apply(restore)
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
    }

    func testExistingEnabledActivationAndAbsentKeyArePreserved() throws {
        let preferences = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        try FileManager.default.createDirectory(at: preferences.deletingLastPathComponent(), withIntermediateDirectories: true)
        for original in [["DisplayResolutionEnabled": true, "Other": 7], ["Other": 7]] as [[String: Any]] {
            try plist(original).write(to: preferences)
            try store.apply(install)
            try store.apply(restore)
            let restored = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: preferences), format: nil) as? [String: Any])
            XCTAssertTrue(NSDictionary(dictionary: original).isEqual(to: restored))
        }
    }

    func testActivationConflictRefusesRestoreAndKeepsModelBackup() throws {
        try store.apply(install)
        let preferences = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        let outside = try plist(["DisplayResolutionEnabled": "outside change"])
        try outside.write(to: preferences)
        let installed = try Data(contentsOf: target)
        XCTAssertThrowsError(try store.apply(restore))
        XCTAssertEqual(try Data(contentsOf: preferences), outside)
        XCTAssertEqual(try Data(contentsOf: target), installed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
    }

    func testInterruptedActivationPublicationCanBeRetriedAndRestored() throws {
        try store.apply(install)
        let preferences = root.appendingPathComponent("Preferences/com.apple.windowserver.plist")
        try FileManager.default.removeItem(at: preferences)
        try store.apply(install)
        XCTAssertTrue(FileManager.default.fileExists(atPath: preferences.path))
        // Simulate a restore interrupted after the old absent key was restored.
        try FileManager.default.removeItem(at: preferences)
        try store.apply(restore)
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: preferences.path))
    }

    func testUnsafeActivationPathCannotPublishOverrideAndRetainsRecovery() throws {
        let directory = root.appendingPathComponent("Preferences")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let victim = root.appendingPathComponent("victim-preferences")
        let bytes = try plist(["Keep": true])
        try bytes.write(to: victim)
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("com.apple.windowserver.plist"), withDestinationURL: victim)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertEqual(try Data(contentsOf: victim), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
    }

    func testRestoreRetainsExactOriginalBytesPermissionsAndNeighborFiles() throws {
        let original = try plist(["DisplayProductName": "Keep me", "IODisplayEDID": Data([1, 2, 3]), "scale-resolutions": [Data([0, 1])]])
        try seed(original)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        let neighbor = target.deletingLastPathComponent().appendingPathComponent("DisplayProductID-9999")
        try Data("neighbor".utf8).write(to: neighbor)
        try store.apply(install)
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        try store.apply(restore)
        XCTAssertEqual(try Data(contentsOf: target), original)
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual(try Data(contentsOf: neighbor), Data("neighbor".utf8))
    }

    func testOutsideEditsRejectUpdateAndRestoreWithoutLosingBackup() throws {
        try store.apply(install)
        let backup = try Data(contentsOf: record)
        let outsideEdit = try plist(["DisplayProductName": "Changed by another tool"])
        try outsideEdit.write(to: target)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertThrowsError(try store.apply(restore))
        XCTAssertEqual(try Data(contentsOf: target), outsideEdit)
        XCTAssertEqual(try Data(contentsOf: record), backup)
    }

    func testUnownedMarkedOverrideDoesNotInventAnOriginalBackup() throws {
        let marked = try install.overrideData(preserving: nil)
        try seed(marked)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertThrowsError(try store.apply(restore))
        XCTAssertEqual(try Data(contentsOf: target), marked)
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
    }

    func testSymlinkTargetAndDirectoryAreRejected() throws {
        let victim = root.appendingPathComponent("victim")
        let original = Data("leave intact".utf8)
        try original.write(to: victim)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: target, withDestinationURL: victim)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertEqual(try Data(contentsOf: victim), original)
        try FileManager.default.removeItem(at: target.deletingLastPathComponent())
        try FileManager.default.createSymbolicLink(at: target.deletingLastPathComponent(), withDestinationURL: root)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertEqual(try Data(contentsOf: victim), original)
    }

    func testWritableDirectoriesHardLinksAndFIFOsAreRejected() throws {
        try seed(try plist([:]))
        let directory = target.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: directory.path)
        XCTAssertThrowsError(try store.apply(install))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        let linked = directory.appendingPathComponent("hardlink")
        XCTAssertEqual(link(target.path, linked.path), 0)
        XCTAssertThrowsError(try store.apply(install))
        try FileManager.default.removeItem(at: linked)
        try FileManager.default.removeItem(at: target)
        XCTAssertEqual(mkfifo(target.path, 0o600), 0)
        XCTAssertThrowsError(try store.apply(install))
    }

    func testInterruptedInstallBeforePublicationCanBeRestored() throws {
        try store.apply(install)
        var pending = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: record)) as? [String: Any])
        var accepted = try XCTUnwrap(pending["acceptedDigests"] as? [String])
        accepted.append("absent")
        pending["acceptedDigests"] = accepted
        try JSONSerialization.data(withJSONObject: pending).write(to: record)
        try FileManager.default.removeItem(at: target)
        try store.apply(restore)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
    }

    func testMetadataOnlyChangeBlocksUpdateAndRestore() throws {
        try store.apply(install)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertThrowsError(try store.apply(restore))
        let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
    }

    func testConcurrentInstallPublisherWinsWithoutLosingItsFile() throws {
        let original = try plist(["Name": "original"])
        let concurrent = try plist(["Name": "managed replacement"])
        try seed(original)
        let racing = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: nil,
            beforeOverridePublication: { try concurrent.write(to: self.target, options: .atomic) })
        XCTAssertThrowsError(try racing.apply(install))
        XCTAssertEqual(try Data(contentsOf: target), concurrent)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.deletingLastPathComponent()
            .appendingPathComponent(".betterdisplaybro-swap-" + install.productFile).path))
    }

    func testConcurrentPublisherAtPreviouslyEmptyDestinationWins() throws {
        let concurrent = try plist(["Managed": true])
        let racing = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: nil,
            beforeOverridePublication: { try concurrent.write(to: self.target) })
        XCTAssertThrowsError(try racing.apply(install))
        XCTAssertEqual(try Data(contentsOf: target), concurrent)
    }

    func testConcurrentRestoreDoesNotUnlinkInterveningPublication() throws {
        try store.apply(install)
        let concurrent = try plist(["Managed": "new config"])
        let racing = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: nil,
            beforeOverridePublication: { try concurrent.write(to: self.target, options: .atomic) })
        XCTAssertThrowsError(try racing.apply(restore))
        XCTAssertEqual(try Data(contentsOf: target), concurrent)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
    }

    func testNewPublicationDuringAtomicReplacementKeepsBothVersions() throws {
        let original = try plist(["Name": "original"])
        let latest = try plist(["Managed": "new publication"])
        try seed(original)
        let racing = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: nil,
            afterOverrideClaim: { try latest.write(to: self.target, options: .atomic) })
        XCTAssertThrowsError(try racing.apply(install))
        let held = target.deletingLastPathComponent().appendingPathComponent(".betterdisplaybro-swap-" + install.productFile)
        XCTAssertEqual(try Data(contentsOf: target), latest)
        XCTAssertEqual(try Data(contentsOf: held), original)
        XCTAssertThrowsError(try store.apply(restore))
        XCTAssertEqual(try Data(contentsOf: target), latest)
        XCTAssertEqual(try Data(contentsOf: held), original)
    }

    func testNewPublicationWhileRemovingPreservesVisibleAndClaimedEntries() throws {
        try store.apply(install)
        let installed = try Data(contentsOf: target)
        let latest = try plist(["Managed": "new publication"])
        let racing = NativeScalingStore(libraryRoot: root, expectedOwner: geteuid(), preference: nil,
            afterOverrideClaim: { try latest.write(to: self.target, options: .atomic) })
        XCTAssertThrowsError(try racing.apply(restore))
        let held = target.deletingLastPathComponent().appendingPathComponent(".betterdisplaybro-held-" + install.productFile)
        XCTAssertEqual(try Data(contentsOf: target), latest)
        XCTAssertEqual(try Data(contentsOf: held), installed)
    }

    func testInterruptedRemovalReturnsClaimedEntryBeforeRetry() throws {
        try store.apply(install)
        let held = target.deletingLastPathComponent().appendingPathComponent(".betterdisplaybro-held-" + install.productFile)
        try FileManager.default.moveItem(at: target, to: held)
        try store.apply(restore)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: held.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
    }

    func testACLInspectionFailureRefusesFileAndDirectory() {
        XCTAssertThrowsError(try verifyACL(-1, directory: true))
        XCTAssertThrowsError(try verifyACL(-1, directory: false))
    }

    func testExistingFileACLAndWritableDirectoryACLArePreserved() throws {
        let original = try plist(["Owned": "elsewhere"])
        try seed(original)
        func changeACL(_ args: [String], at url: URL) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/chmod")
            process.arguments = args + [url.path]
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        try changeACL(["+a", "everyone allow read"], at: target)
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertEqual(try Data(contentsOf: target), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
        try changeACL(["-N"], at: target)

        let directory = target.deletingLastPathComponent()
        try changeACL(["+a", "everyone allow add_file"], at: directory)
        defer { try? changeACL(["-N"], at: directory) }
        XCTAssertThrowsError(try store.apply(install))
        XCTAssertEqual(try Data(contentsOf: target), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
    }

    private func plist(_ values: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    }
    private func seed(_ data: Data) throws {
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target)
    }
}

private final class SimulatedActivationPreference: ActivationPreference {
    let file: URL
    var value: Any?
    var publishesToDisk = true
    private(set) var writeCount = 0

    init(file: URL) { self.file = file }
    func read() -> Any? { value }

    func set(_ value: Any?) throws {
        writeCount += 1
        self.value = value
        guard publishesToDisk else { return }
        // Inject another writer at the instant the preference service commits.
        // Only the service can see this update in time to preserve it.
        var values: [String: Any] = ["ConcurrentWindowServerWrite": writeCount]
        values["DisplayResolutionEnabled"] = value
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: file)
    }
}
