import XCTest
@testable import BetterDisplayBroCore

final class ShortcutBindingsTests: XCTestCase {
    func testStandardBindingsAreUsableAndDistinct() {
        let bindings = ShortcutBindings.standard
        XCTAssertNil(bindings.validationError())
        XCTAssertEqual(Set(ShortcutAction.allCases.map { bindings.binding(for: $0).signature }).count,
                       ShortcutAction.allCases.count)
        for action in ShortcutAction.allCases {
            XCTAssertTrue(bindings.binding(for: action).isUsable, "\(action.title) must keep a modifier")
        }
    }

    func testStandardChordLabelsMatchTheDocumentedDefaults() {
        XCTAssertEqual(ShortcutBindings.standard.binding(for: .brighter).chordLabel, "⌃⌥⌘↑")
        XCTAssertEqual(ShortcutBindings.standard.binding(for: .dimmer).chordLabel, "⌃⌥⌘↓")
        XCTAssertEqual(ShortcutBindings.standard.binding(for: .cooler).chordLabel, "⌃⌥⌘←")
        XCTAssertEqual(ShortcutBindings.standard.binding(for: .warmer).chordLabel, "⌃⌥⌘→")
        XCTAssertEqual(ShortcutBindings.standard.binding(for: .restore).chordLabel, "⌃⌥⌘0")
    }

    func testCarbonMaskMatchesCarbonConstants() {
        let binding = ShortcutBinding(keyCode: 126, label: "↑", command: true, shift: true, option: true, control: true)
        XCTAssertEqual(binding.carbonModifiers, 256 + 512 + 2048 + 4096)
        let plain = ShortcutBinding(keyCode: 126, label: "↑", command: false, shift: false, option: false, control: false)
        XCTAssertEqual(plain.carbonModifiers, 0)
    }

    func testShiftAloneIsRejected() {
        var bindings = ShortcutBindings.standard
        bindings.set(ShortcutBinding(keyCode: 1, label: "S", command: false, shift: true, option: false, control: false),
                     for: .brighter)
        XCTAssertNotNil(bindings.validationError())
        XCTAssertThrowsError(try bindings.validated())
    }

    func testDuplicateCombinationsAreRejectedAndNamed() throws {
        var bindings = ShortcutBindings.standard
        let brighter = bindings.binding(for: .brighter)
        bindings.set(brighter, for: .warmer)
        let error = try XCTUnwrap(bindings.validationError())
        XCTAssertTrue(error.contains("Warmer"), error)
        XCTAssertTrue(error.contains("Brighter"), error)
    }

    func testValidChangeRoundTripsThroughCoding() throws {
        var bindings = ShortcutBindings.standard
        bindings.set(ShortcutBinding(keyCode: 8, label: "C", command: true, shift: false, option: true, control: false),
                     for: .cooler)
        let data = try bindings.encoded()
        let decoded = try XCTUnwrap(ShortcutBindings.decode(from: data))
        XCTAssertEqual(decoded, bindings)
        XCTAssertEqual(decoded.binding(for: .cooler).chordLabel, "⌥⌘C")
    }

    func testCorruptOrInvalidStoredDataIsRejected() throws {
        XCTAssertNil(ShortcutBindings.decode(from: Data("not json".utf8)))

        var duplicates = ShortcutBindings.standard
        duplicates.set(duplicates.binding(for: .brighter), for: .dimmer)
        let data = try JSONEncoder().encode(duplicates)
        XCTAssertNil(ShortcutBindings.decode(from: data))
    }

    func testMissingActionsFallBackToTheirDefaults() throws {
        let partial = ShortcutBindings(entries: [
            ShortcutAction.restore.rawValue: ShortcutBinding(keyCode: 8, label: "C", command: true, shift: false, option: true, control: false)
        ])
        let data = try JSONEncoder().encode(partial)
        let decoded = try XCTUnwrap(ShortcutBindings.decode(from: data))
        XCTAssertEqual(decoded.binding(for: .brighter).chordLabel, "⌃⌥⌘↑")
        XCTAssertEqual(decoded.binding(for: .restore).chordLabel, "⌥⌘C")
    }

    func testLabelsAreSanitized() {
        var bindings = ShortcutBindings.standard
        bindings.set(ShortcutBinding(keyCode: 1, label: "abcdefghij\n", command: true), for: .brighter)
        XCTAssertEqual(bindings.binding(for: .brighter).label, "abcdefgh")

        var empty = ShortcutBindings.standard
        empty.set(ShortcutBinding(keyCode: 1, label: "\n", command: true), for: .brighter)
        XCTAssertEqual(empty.binding(for: .brighter).label, "?")
    }

    func testActionIdentifiersAreStable() {
        XCTAssertEqual(ShortcutAction.brighter.identifier, 1)
        XCTAssertEqual(ShortcutAction.restore.identifier, 5)
        XCTAssertEqual(ShortcutAction.action(identifier: 3), .cooler)
        XCTAssertNil(ShortcutAction.action(identifier: 99))
    }

    func testIsStandardDetectsReset() {
        XCTAssertTrue(ShortcutBindings.standard.isStandard)
        var changed = ShortcutBindings.standard
        changed.set(ShortcutBinding(keyCode: 8, label: "C"), for: .warmer)
        XCTAssertFalse(changed.isStandard)
    }
}
