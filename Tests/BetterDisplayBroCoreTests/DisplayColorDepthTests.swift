import XCTest
@testable import BetterDisplayBroCore

final class DisplayColorDepthTests: XCTestCase {
    func testUnavailableDepthDoesNotAssumeEightOrTenBits() {
        XCTAssertFalse(DisplayColorDepth.unavailable.isAvailable)
        XCTAssertNil(DisplayColorDepth.unavailable.bitsPerSample)
        XCTAssertNil(DisplayColorDepth.unavailable.bitsPerPixel)
        XCTAssertEqual(DisplayColorDepth.unavailable.sampleLabel, "Unavailable")
        XCTAssertEqual(DisplayColorDepth.unavailable.pixelLabel, "Unavailable")
    }

    func testReportedValuesAreKeptSeparateRatherThanDividingPixelDepth() {
        let depth = DisplayColorDepth(bitsPerSample: 8, bitsPerPixel: 32)
        XCTAssertEqual(depth.bitsPerSample, 8)
        XCTAssertEqual(depth.bitsPerPixel, 32)
        XCTAssertEqual(depth.sampleLabel, "8 bits per sample")
        XCTAssertEqual(depth.pixelLabel, "32 bits per pixel")
    }

    func testNonpositiveValuesAreUnknownIndependently() {
        let noSample = DisplayColorDepth(bitsPerSample: 0, bitsPerPixel: 30)
        XCTAssertNil(noSample.bitsPerSample)
        XCTAssertEqual(noSample.bitsPerPixel, 30)
        XCTAssertTrue(noSample.isAvailable)

        let noPixel = DisplayColorDepth(bitsPerSample: 10, bitsPerPixel: -1)
        XCTAssertEqual(noPixel.bitsPerSample, 10)
        XCTAssertNil(noPixel.bitsPerPixel)
        XCTAssertTrue(noPixel.isAvailable)

        XCTAssertEqual(DisplayColorDepth(bitsPerSample: -1, bitsPerPixel: 0), .unavailable)
    }

    func testPixelDepthAloneDoesNotInventSampleDepth() {
        let depth = DisplayColorDepth(bitsPerPixel: 32)
        XCTAssertNil(depth.bitsPerSample)
        XCTAssertEqual(depth.sampleLabel, "Unavailable")
        XCTAssertEqual(depth.pixelLabel, "32 bits per pixel")
    }

    func testDisplayDefaultsToUnavailableScreenDepth() {
        let display = DisplayInfo(id: 1, uuid: "test", name: "Test display")
        XCTAssertEqual(display.colorDepth, .unavailable)
    }
}
