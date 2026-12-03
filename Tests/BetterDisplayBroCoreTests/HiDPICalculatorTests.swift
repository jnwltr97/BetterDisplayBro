import XCTest
@testable import BetterDisplayBroCore

final class HiDPICalculatorTests: XCTestCase {
    func test27Inch1440pDensityAndAspectRatio() throws {
        let calculator = try HiDPICalculator(width: 2560, height: 1440, diagonalInches: 27)
        XCTAssertEqual(calculator.pixelsPerInch, 108.785539, accuracy: 0.00001)
        XCTAssertEqual(calculator.aspectRatio, "16:9")
    }

    func test1440pPresetsUseExactlyDoubleLogicalBackingPixels() throws {
        let calculator = try HiDPICalculator(width: 2560, height: 1440, diagonalInches: 27)
        let presets = calculator.presets1440p
        XCTAssertEqual(presets.map(\.logicalWidth), [1280, 1920, 2048, 2560])
        XCTAssertEqual(presets.map(\.logicalHeight), [720, 1080, 1152, 1440])
        XCTAssertEqual(presets.map(\.backingWidth), [2560, 3840, 4096, 5120])
        XCTAssertEqual(presets.map(\.backingHeight), [1440, 2160, 2304, 2880])
        XCTAssertEqual(presets.map(\.isNativeInteger2x), [true, false, false, false])
        XCTAssertEqual(presets.map(\.requiresDownsampling), [false, true, true, true])
        XCTAssertTrue(presets.allSatisfy(\.matchesNativeAspect))
        XCTAssertTrue(presets.allSatisfy(\.canCreateVirtualScreen))
    }

    func testScaleRowsPreserveRequestedScaleAndRoundToWholeLogicalPixels() throws {
        let calculator = try HiDPICalculator(width: 2560, height: 1440, diagonalInches: 27)
        XCTAssertEqual(calculator.workspaces.map(\.scale), [1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25, 3.5, 3.75, 4])
        XCTAssertEqual(calculator.workspaces.map(\.logicalWidth), [2560, 2048, 1707, 1463, 1280, 1138, 1024, 931, 853, 788, 731, 683, 640])
        XCTAssertEqual(calculator.workspaces.map(\.logicalHeight), [1440, 1152, 960, 823, 720, 640, 576, 524, 480, 443, 411, 384, 360])
        XCTAssertEqual(calculator.workspaces[2].backingWidth, 3414)
        XCTAssertTrue(calculator.workspaces.allSatisfy { $0.backingWidth == $0.logicalWidth * 2 && $0.backingHeight == $0.logicalHeight * 2 })
    }

    func testThreeAndFourTimesInterfaceSizesKeepTwoTimesRenderBacking() throws {
        let calculator = try HiDPICalculator(width: 3840, height: 2160, diagonalInches: 32)
        let triple = try calculator.workspace(scale: 3)
        XCTAssertEqual(triple.logicalWidth, 1280)
        XCTAssertEqual(triple.logicalHeight, 720)
        XCTAssertEqual(triple.backingWidth, 2560)
        XCTAssertEqual(triple.backingHeight, 1440)
        XCTAssertFalse(triple.isNativeInteger2x)
        XCTAssertTrue(triple.canCreateVirtualScreen)

        let quadruple = try calculator.workspace(scale: 4)
        XCTAssertEqual(quadruple.logicalWidth, 960)
        XCTAssertEqual(quadruple.logicalHeight, 540)
        XCTAssertEqual(quadruple.backingWidth, 1920)
        XCTAssertEqual(quadruple.backingHeight, 1080)
        XCTAssertFalse(quadruple.isNativeInteger2x)
        XCTAssertTrue(quadruple.canCreateVirtualScreen)
    }

    func testCustomFractionalScaleAcceptsValuesBetweenMenuSteps() throws {
        let calculator = try HiDPICalculator(width: 2560, height: 1440, diagonalInches: 27)
        let workspace = try calculator.workspace(scale: 1.6)
        XCTAssertEqual(workspace.scale, 1.6)
        XCTAssertEqual(workspace.logicalWidth, 1600)
        XCTAssertEqual(workspace.logicalHeight, 900)
        XCTAssertEqual(workspace.backingWidth, 3200)
        XCTAssertEqual(workspace.backingHeight, 1800)
    }

    func testHalfPointDimensionsRoundUpBeforeComputingBacking() throws {
        let calculator = try HiDPICalculator(width: 2565, height: 1441, diagonalInches: 27)
        let workspace = try calculator.workspace(scale: 2)
        XCTAssertEqual(workspace.logicalWidth, 1283)
        XCTAssertEqual(workspace.logicalHeight, 721)
        XCTAssertEqual(workspace.backingWidth, 2566)
        XCTAssertEqual(workspace.backingHeight, 1442)
        XCTAssertFalse(workspace.isNativeInteger2x)
        XCTAssertTrue(workspace.matchesNativeAspect)
    }

    func testRoundedCustomScaleDoesNotReportFalseAspectMismatch() throws {
        let calculator = try HiDPICalculator(width: 2560, height: 1440, diagonalInches: 27)
        let workspace = try calculator.workspace(scale: 1.35)
        XCTAssertEqual(workspace.logicalWidth, 1896)
        XCTAssertEqual(workspace.logicalHeight, 1067)
        XCTAssertTrue(workspace.matchesNativeAspect)
        XCTAssertFalse(try calculator.workspace(logicalWidth: 1600, logicalHeight: 1200).matchesNativeAspect)
    }

    func testPresetsFollowSelectedPanelsProportions() throws {
        let calculator = try HiDPICalculator(width: 3440, height: 1440, diagonalInches: 34)
        XCTAssertEqual(calculator.presets.map(\.logicalWidth), [1720, 2580, 2752, 3440])
        XCTAssertTrue(calculator.presets.allSatisfy(\.matchesNativeAspect))
    }

    func testOddPhysicalPixelsNeverClaimAnExactIntegerMappingAfterRounding() throws {
        let calculator = try HiDPICalculator(width: 2559, height: 1439, diagonalInches: 27)
        XCTAssertFalse(try calculator.workspace(scale: 2).isNativeInteger2x)
    }

    func testVirtualBridgeBoundsUseLogicalDimensionsRatherThanBackingDimensions() throws {
        let calculator = try HiDPICalculator(width: 3840, height: 2160, diagonalInches: 32)
        XCTAssertTrue(try calculator.workspace(logicalWidth: 4096, logicalHeight: 2160).canCreateVirtualScreen)
        XCTAssertTrue(try calculator.workspace(logicalWidth: 640, logicalHeight: 480).canCreateVirtualScreen)
        for size in [(4097, 2160), (4096, 2161), (639, 480), (640, 479)] {
            XCTAssertFalse(try calculator.workspace(logicalWidth: size.0, logicalHeight: size.1).canCreateVirtualScreen)
        }
    }

    func testAllInvalidNumericInputsAreRejectedBeforeArithmetic() throws {
        for size in [(0, 1440), (2560, -1), (Int.max, 1440), (2560, Int.min), (32_769, 1440)] {
            XCTAssertThrowsError(try HiDPICalculator(width: size.0, height: size.1, diagonalInches: 27))
        }
        for diagonal in [Double.nan, .infinity, -.infinity, 0, -1, 200.1] {
            XCTAssertThrowsError(try HiDPICalculator(width: 2560, height: 1440, diagonalInches: diagonal))
        }
        let calculator = try HiDPICalculator(width: 2560, height: 1440, diagonalInches: 27)
        for scale in [Double.nan, .infinity, -.infinity, 0, 0.99, 4.01] {
            XCTAssertThrowsError(try calculator.workspace(scale: scale))
        }
        for size in [(0, 720), (1280, -1), (Int.max, 720), (1280, Int.min)] {
            XCTAssertThrowsError(try calculator.workspace(logicalWidth: size.0, logicalHeight: size.1))
        }
    }
}
