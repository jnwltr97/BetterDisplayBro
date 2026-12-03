import XCTest
@testable import BetterDisplayBroCore

final class DisplayModeCatalogTests: XCTestCase {
    private func mode(_ id: Int32, width: Int = 2560, height: Int = 1440,
                      rate: Double = 60, scale: Int = 2) -> DisplayMode {
        DisplayMode(id: id, width: width, height: height, pixelWidth: width * scale,
                    pixelHeight: height * scale, refreshRate: rate)
    }

    func testResolutionGroupsKeepFractionalRatesAndBackingVariants() {
        let modes = [mode(1), mode(2, rate: 59.94), mode(3, rate: 120),
                     mode(4, scale: 3), mode(5, scale: 1), mode(6),
                     mode(7, width: 1920, height: 1080)]
        let groups = DisplayModeCatalog.resolutions(in: modes, currentModeID: 6)
        XCTAssertEqual(groups.map(\.id), ["1920x1080", "2560x1440"])
        XCTAssertEqual(groups[1].modes.map(\.id), [2, 6, 4, 3])
        XCTAssertEqual(groups[1].refreshRateCount, 3)
        XCTAssertEqual(groups[1].modes.first?.refreshRateLabel, "59.94 Hz")
    }

    func testChangingResolutionPreservesRefreshRatherThanJumpingToHighestRate() {
        let previous = mode(99, width: 1920, height: 1080, rate: 59.94)
        let group = DisplayModeCatalog.resolutions(in: [mode(1, rate: 120), mode(2), mode(3, rate: 59.94)])[0]
        XCTAssertEqual(group.preferredMode(preserving: previous)?.id, 3)
        let withoutFractional = DisplayModeCatalog.resolutions(in: [mode(1, rate: 120), mode(2)])[0]
        XCTAssertEqual(withoutFractional.preferredMode(preserving: previous)?.id, 2)
    }

    func testEqualRatePrefersTheSameBackingScaleAndExistingSelection() {
        let group = DisplayModeCatalog.resolutions(in: [mode(1, scale: 3), mode(2)])[0]
        XCTAssertEqual(group.preferredMode(preserving: mode(99, width: 1920, height: 1080))?.id, 2)
        XCTAssertEqual(group.preferredMode(preserving: mode(1, scale: 3))?.id, 1)
    }

    func testUnknownRatesRemainSelectableAndDoNotClaimVariableRefresh() {
        let group = DisplayModeCatalog.resolutions(in: [mode(1, rate: 0), mode(2), mode(3, rate: .nan)])[0]
        XCTAssertEqual(group.preferredMode(preserving: mode(99, rate: 0))?.id, 1)
        XCTAssertEqual(mode(1, rate: 0).refreshRateLabel, "System default")
        XCTAssertEqual(mode(1, rate: .infinity).refreshRateLabel, "System default")
        XCTAssertEqual(mode(1, rate: 120).refreshRateLabel, "120 Hz")
    }

    func testSearchAcceptsCopiedResolutionAndFractionalRefresh() {
        let group = DisplayModeCatalog.resolutions(in: [mode(1), mode(2, rate: 59.94)])[0]
        XCTAssertTrue(group.matches("2,560 × 1,440"))
        XCTAssertTrue(group.matches("2560x1440"))
        XCTAssertTrue(group.matches("59.94"))
        XCTAssertFalse(group.matches("1920"))
    }

    func testEmptyAndStandardDensityCatalogsOfferNoInventedModes() {
        XCTAssertTrue(DisplayModeCatalog.resolutions(in: []).isEmpty)
        XCTAssertTrue(DisplayModeCatalog.resolutions(in: [mode(1, scale: 1)]).isEmpty)
        let standard = DisplayModeCatalog.resolutions(in: [mode(1, scale: 1)], includeStandardDensity: true)
        XCTAssertEqual(standard.first?.matches("standard density"), true)
        XCTAssertEqual(standard.first?.matches("HiDPI"), false)
    }
}
