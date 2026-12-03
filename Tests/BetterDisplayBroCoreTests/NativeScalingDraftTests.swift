import XCTest
@testable import BetterDisplayBroCore

final class NativeScalingDraftTests: XCTestCase {
    func testRequestStaysOn1440pTargetWhenAnotherDisplayIsSelected() throws {
        let twoK = DisplayInfo(id: 30, uuid: "1440p", name: "M27T6")
        let fourK = DisplayInfo(id: 10, uuid: "4k", name: "4K display")
        let target = NativeScalingTarget(display: twoK, vendorID: 0x1234, productID: 0x5678)
        XCTAssertEqual(try target.resolve(in: [fourK, twoK]).uuid, twoK.uuid)
        let request = try target.request(action: .install, sizes: [ScaledResolution(width: 1896, height: 1067)])
        XCTAssertEqual(request.vendorID, 0x1234)
        XCTAssertEqual(request.productID, 0x5678)
        XCTAssertEqual(request.resolutions, [ScaledResolution(width: 1896, height: 1067)])
    }

    func testDisconnectedRecycledAndAmbiguousTargetsCannotFallBackToAnotherDisplay() {
        let display = DisplayInfo(id: 30, uuid: "1440p", name: "M27T6")
        let target = NativeScalingTarget(display: display, vendorID: 1, productID: 2)
        for displays in [[], [DisplayInfo(id: 30, uuid: "4k", name: "Other")],
                         [DisplayInfo(id: 31, uuid: "1440p", name: "Reconnected")], [display, display],
                         [display, DisplayInfo(id: 30, uuid: "4k", name: "Duplicate ID")]] {
            XCTAssertThrowsError(try target.resolve(in: displays))
        }
    }

    func testReopeningAndGeneratingPreserveInstalledCustomSizesAndSelections() throws {
        let custom = ScaledResolution(width: 1896, height: 1067)
        let existing = ScaledResolution(width: 1920, height: 1080)
        var draft = NativeScalingDraft(installed: [custom, existing])
        draft.selected.remove(existing)
        draft.addSuggestions(ScaledResolution.suggested(panelWidth: 2560, panelHeight: 1440), available: [existing])
        XCTAssertTrue(draft.candidates.contains(custom))
        XCTAssertTrue(draft.requested.contains(custom))
        XCTAssertFalse(draft.requested.contains(existing))
        XCTAssertEqual(draft.candidates.count, Set(draft.candidates).count)
        try draft.add(existing)
        XCTAssertTrue(draft.requested.contains(existing))
    }

    func testDraftLimitRemovalAndInvalidInput() throws {
        var draft = NativeScalingDraft()
        for width in 1000..<1032 { try draft.add(ScaledResolution(width: width, height: 720)) }
        let extra = ScaledResolution(width: 1920, height: 1080)
        XCTAssertThrowsError(try draft.add(extra))
        XCTAssertThrowsError(try draft.add(ScaledResolution(width: Int.max, height: 720)))
        draft.remove(ScaledResolution(width: 1000, height: 720))
        try draft.add(extra)
        draft.addSuggestions(ScaledResolution.suggested(panelWidth: 3840, panelHeight: 2160), available: [])
        XCTAssertEqual(draft.candidates.count, 32)
        XCTAssertTrue(draft.requested.contains(extra))
    }
}
