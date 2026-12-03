import BetterDisplayBroVirtual
import Foundation
import XCTest

/// These tests call the pure validator only. No virtual screen is created.
final class VirtualDisplayValidationTests: XCTestCase {
    private func validate(name: String = "Test screen", width: UInt32 = 1920,
                          height: UInt32 = 1080, refresh: Double = 60) -> (Bool, String) {
        var buffer = [CChar](repeating: 0, count: 256)
        let valid = name.withCString { namePointer in
            buffer.withUnsafeMutableBufferPointer { error in
                DCValidateVirtualDisplayRequest(namePointer, width, height, refresh, error.baseAddress, error.count)
            }
        }
        return (valid, String(cString: buffer))
    }

    func testPresetAndBoundarySizesValidateWithoutCreation() {
        for size: (UInt32, UInt32) in [(1920, 1080), (2560, 1440), (3440, 1440), (640, 480), (4096, 2160)] {
            let result = validate(width: size.0, height: size.1)
            XCTAssertTrue(result.0)
            XCTAssertEqual(result.1, "")
        }
    }

    func testOutOfBoundsDimensionsAreRejectedWithoutCreation() {
        for size: (UInt32, UInt32) in [(639, 1080), (4097, 1080), (1920, 479), (1920, 2161), (0, 0), (.max, .max)] {
            let result = validate(width: size.0, height: size.1)
            XCTAssertFalse(result.0)
            XCTAssertFalse(result.1.isEmpty)
        }
    }

    func testInvalidRefreshRatesAreRejectedWithoutCreation() {
        for refresh in [Double.nan, .infinity, -.infinity, 0, 23.9, 120.1] {
            XCTAssertFalse(validate(refresh: refresh).0)
        }
    }

    func testEmptyAndOversizeNamesAreRejectedWithoutCreation() {
        XCTAssertFalse(validate(name: "").0)
        XCTAssertFalse(validate(name: " \n\t ").0)
        XCTAssertFalse(validate(name: String(repeating: "x", count: 81)).0)
        XCTAssertTrue(validate(name: " My virtual screen ").0)
        XCTAssertFalse(validate(name: "Screen\nname").0)
        XCTAssertFalse(validate(name: String(repeating: "😀", count: 41)).0)
        XCTAssertTrue(validate(name: String(repeating: "😀", count: 40)).0)
    }
}
