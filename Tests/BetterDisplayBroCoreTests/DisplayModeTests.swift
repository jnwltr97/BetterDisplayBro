import XCTest
@testable import BetterDisplayBroCore

final class DisplayModeTests: XCTestCase {
    func testModeLabelsDistinguishLogicalPixelsAndFractionalRefresh() {
        let mode = DisplayMode(id: 10, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 59.94)
        XCTAssertTrue(mode.isHiDPI)
        XCTAssertEqual(mode.label, "1920 × 1080")
        XCTAssertEqual(mode.detail, "HiDPI · 59.94 Hz · 3840 × 2160 pixels")
    }

    func testUnknownRefreshNeverClaimsZeroHertz() {
        let mode = DisplayMode(id: 10, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080)
        XCTAssertFalse(mode.isHiDPI)
        XCTAssertTrue(mode.detail.contains("Variable / default refresh"))
        XCTAssertFalse(mode.detail.contains("0 Hz"))
    }

    func testWholeNumberRefreshHasNoUnnecessaryDecimal() {
        let mode = DisplayMode(id: 10, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 120)
        XCTAssertEqual(mode.detail, "120 Hz · 1920 × 1080 pixels")
    }

    func testHiDPIRequiresValidLogicalDimensionsAndHigherDensityOnBothAxes() {
        for size in [(0, 1080, 3840, 2160), (1920, -1, 3840, 2160),
                     (1920, 1080, 3840, 1080), (1920, 1080, 1920, 2160),
                     (1920, 1080, 1280, 720)] {
            let mode = DisplayMode(id: 1, width: size.0, height: size.1,
                                   pixelWidth: size.2, pixelHeight: size.3)
            XCTAssertFalse(mode.isHiDPI)
        }
    }

    func testHiDPIChoicesHideStandardModesButPreserveCurrentModeForScenes() {
        let standard = DisplayMode(id: 1, width: 1920, height: 1080,
                                   pixelWidth: 1920, pixelHeight: 1080, refreshRate: 60)
        let retina = DisplayMode(id: 2, width: 1920, height: 1080,
                                 pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60)
        let fast = DisplayMode(id: 3, width: 1920, height: 1080,
                               pixelWidth: 3840, pixelHeight: 2160, refreshRate: 120)
        var display = DisplayInfo(id: 1, uuid: "test", name: "Test display",
                                  currentModeID: standard.id, modes: [standard, retina, fast])
        XCTAssertEqual(display.hiDPIModes.map(\.id), [2, 3])
        XCTAssertEqual(display.preferredHiDPIModeID, retina.id)
        XCTAssertEqual(SceneDisplay(display: display).mode, standard)

        display.currentModeID = fast.id
        XCTAssertEqual(display.preferredHiDPIModeID, fast.id)
        display.modes = [standard]
        XCTAssertTrue(display.hiDPIModes.isEmpty)
        XCTAssertNil(display.preferredHiDPIModeID)
        display.modes = []
        XCTAssertNil(display.preferredHiDPIModeID)
    }

    func testDeduplicationPreservesHiDPIAndRefreshVariants() {
        let low = DisplayMode(id: 1, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 60)
        let high = DisplayMode(id: 2, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60)
        let fast = DisplayMode(id: 3, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 120)
        let duplicate = DisplayMode(id: 4, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60)
        XCTAssertEqual(DisplayMode.deduplicated([low, high, fast, duplicate]).map(\.id), [1, 2, 3])
        XCTAssertEqual(DisplayMode.deduplicated([low, high, fast, duplicate], currentModeID: 4).map(\.id), [1, 4, 3])
    }

    func testAdjustmentBoundsAndNonfiniteDefaults() {
        XCTAssertEqual(DisplayAdjustments.clampBrightness(-1), 0.15)
        XCTAssertEqual(DisplayAdjustments.clampBrightness(2), 1)
        XCTAssertEqual(DisplayAdjustments.clampBrightness(.nan), 1)
        XCTAssertEqual(DisplayAdjustments.clampBrightness(.infinity), 1)
        XCTAssertEqual(DisplayAdjustments.clampWarmth(-1), 0)
        XCTAssertEqual(DisplayAdjustments.clampWarmth(2), 1)
        XCTAssertEqual(DisplayAdjustments.clampWarmth(.nan), 0)
    }
}
