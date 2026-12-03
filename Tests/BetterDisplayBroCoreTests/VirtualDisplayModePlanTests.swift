import BetterDisplayBroVirtual
import XCTest

/// These tests exercise integer arithmetic only; no private classes or screens.
final class VirtualDisplayModePlanTests: XCTestCase {
    private struct Size: Equatable, Hashable {
        let width: UInt32
        let height: UInt32
    }

    private func plan(width: UInt32, height: UInt32, hiDPI: Bool = true) -> [Size] {
        let count = DCPlanVirtualDisplayModes(width, height, hiDPI, nil, 0)
        var sizes = [DCVirtualDisplayModeSize](repeating: .init(), count: count)
        let written = sizes.withUnsafeMutableBufferPointer {
            DCPlanVirtualDisplayModes(width, height, hiDPI, $0.baseAddress, $0.count)
        }
        XCTAssertEqual(written, count)
        return sizes.map { Size(width: $0.width, height: $0.height) }
    }

    func testHiDPIPlanPreservesRequestedWorkspaceAndBackingAnchorFirst() {
        let modes = plan(width: 3840, height: 2160)
        XCTAssertEqual(Array(modes.prefix(2)), [Size(width: 7680, height: 4320), Size(width: 3840, height: 2160)])
        for size in [(3072, 1728), (2560, 1440), (1920, 1080), (1280, 720), (960, 540)] {
            let logical = Size(width: UInt32(size.0), height: UInt32(size.1))
            XCTAssertTrue(modes.contains(logical), "Missing logical workspace \(size)")
            XCTAssertTrue(modes.contains(Size(width: logical.width * 2, height: logical.height * 2)))
        }
        XCTAssertGreaterThan(modes.count, 2)
        XCTAssertEqual(Set(modes).count, modes.count)
        XCTAssertLessThanOrEqual(modes.count, Int(DCVirtualDisplayMaximumModeCount))
    }

    func testWholePixelRoundingFollowsEachQuarterScaleAndStaysWithinBackingBudget() {
        for dimensions: (UInt32, UInt32) in [(2559, 1439), (3440, 1440), (4096, 2160), (640, 2160)] {
            let modes = plan(width: dimensions.0, height: dimensions.1)
            for quarterScale in 4...16 {
                let scale = Double(quarterScale) / 4
                let width = UInt32((Double(dimensions.0) / scale).rounded())
                let height = UInt32((Double(dimensions.1) / scale).rounded())
                if width >= 640 && height >= 480 {
                    XCTAssertTrue(modes.contains(Size(width: width, height: height)))
                    XCTAssertTrue(modes.contains(Size(width: width * 2, height: height * 2)))
                    XCTAssertEqual(Double(width), Double(dimensions.0) / scale, accuracy: 0.5)
                    XCTAssertEqual(Double(height), Double(dimensions.1) / scale, accuracy: 0.5)
                }
            }
            XCTAssertTrue(modes.allSatisfy {
                $0.width >= 640 && $0.height >= 480 &&
                    $0.width <= dimensions.0 * 2 && $0.height <= dimensions.1 * 2
            })
        }
    }

    func testMinimumWorkspaceHasOnlyItsAnchorAndRequestedSize() {
        XCTAssertEqual(plan(width: 640, height: 480), [Size(width: 1280, height: 960), Size(width: 640, height: 480)])
    }

    func testStandardDensityKeepsSingleRequestedMode() {
        XCTAssertEqual(plan(width: 1920, height: 1080, hiDPI: false), [Size(width: 1920, height: 1080)])
    }

    func testInvalidDimensionsDoNotPlanModesOrOverflow() {
        for size: (UInt32, UInt32) in [(0, 0), (639, 1080), (1920, 479), (4097, 1080), (1920, 2161), (.max, .max)] {
            XCTAssertEqual(plan(width: size.0, height: size.1), [])
        }
    }

    func testLimitedBufferReturnsFullCountWithoutWritingPastCapacity() {
        let total = DCPlanVirtualDisplayModes(3840, 2160, true, nil, 0)
        let sentinel = DCVirtualDisplayModeSize(width: 1, height: 2)
        var buffer = [sentinel, sentinel, sentinel]
        let count = buffer.withUnsafeMutableBufferPointer {
            DCPlanVirtualDisplayModes(3840, 2160, true, $0.baseAddress, 1)
        }
        XCTAssertEqual(count, total)
        XCTAssertEqual(buffer[0].width, 7680)
        XCTAssertEqual(buffer[0].height, 4320)
        XCTAssertEqual(buffer[1].width, sentinel.width)
        XCTAssertEqual(buffer[1].height, sentinel.height)
        XCTAssertEqual(buffer[2].width, sentinel.width)
        XCTAssertEqual(buffer[2].height, sentinel.height)
    }
}
