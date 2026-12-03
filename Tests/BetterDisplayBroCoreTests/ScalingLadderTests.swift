import Foundation
import XCTest
@testable import BetterDisplayBroCore

final class ScalingLadderTests: XCTestCase {
    /// The panel in the field report: a 5120 × 2160-class ultrawide whose working
    /// workspace is 2752 × 1152 at 2×, with only a sparse advertised ladder.
    private let ultrawide = (width: 5504, height: 2304)

    func testLadderOffersUsefulStopsTheSystemDoesNotAdvertise() {
        let advertised: Set<ScaledResolution> = [ScaledResolution(width: 2752, height: 1152),
                                                ScaledResolution(width: 2580, height: 1080)]
        let entries = ScalingLadder.entries(nativeWidth: ultrawide.width, nativeHeight: ultrawide.height,
                                           advertised: advertised)
        let ids = entries.map(\.id)
        XCTAssertTrue(ids.contains("2752x1152"))
        XCTAssertTrue(ids.contains("3440x1440"))
        XCTAssertTrue(entries.first { $0.id == "3440x1440" }?.isAdvertised == false)
        XCTAssertTrue(entries.first { $0.id == "2752x1152" }?.isAdvertised == true)
    }

    func testLadderIsUniqueAndOrderedSmallestFirst() {
        let advertised: Set<ScaledResolution> = [ScaledResolution(width: 2580, height: 1080),
                                                ScaledResolution(width: 2580, height: 1080)]
        let entries = ScalingLadder.entries(nativeWidth: ultrawide.width, nativeHeight: ultrawide.height,
                                           advertised: advertised)
        XCTAssertEqual(Set(entries.map(\.id)).count, entries.count)
        XCTAssertEqual(entries.map(\.width), entries.map(\.width).sorted())
    }

    func testPixelExactWorkspaceAndScalePercentAgree() {
        let entries = ScalingLadder.entries(nativeWidth: ultrawide.width, nativeHeight: ultrawide.height)
        let exact = entries.first { $0.isPixelExact }
        XCTAssertEqual(exact?.id, "2752x1152")
        XCTAssertEqual(exact?.scalePercent, 200)
        XCTAssertEqual(entries.first { $0.id == "3440x1440" }?.scalePercent, 160)
        XCTAssertEqual(entries.first { $0.id == "1376x576" }?.scalePercent, 400)
    }

    func testInstallableExcludesAdvertisedAndOutOfBoundsSizes() {
        let advertised: Set<ScaledResolution> = [ScaledResolution(width: 1280, height: 720)]
        let installable = ScalingLadder.installable(nativeWidth: 2560, nativeHeight: 1440, advertised: advertised)
        XCTAssertFalse(installable.contains { $0.id == "1280x720" })
        XCTAssertTrue(installable.contains { $0.id == "1920x1080" })
        XCTAssertTrue(installable.allSatisfy { $0.resolution.isValid })
        // A 1× request for a 2560-wide panel is inside the installer bounds; a
        // 5120-wide panel's 1× workspace is not, so it never reaches the list.
        XCTAssertTrue(ScalingLadder.installable(nativeWidth: 2560, nativeHeight: 1440).contains { $0.id == "2560x1440" })
        XCTAssertFalse(ScalingLadder.installable(nativeWidth: ultrawide.width, nativeHeight: ultrawide.height)
            .contains { $0.id == "5504x2304" })
    }

    func testAdvertisedSizesCountOnlyHiDPIModes() {
        let modes = [DisplayMode(id: 1, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60),
                     DisplayMode(id: 2, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 60),
                     DisplayMode(id: 3, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 120)]
        XCTAssertEqual(ScalingLadder.advertisedSizes(in: modes), [ScaledResolution(width: 1920, height: 1080)])
    }

    func testUnverifiablePanelDimensionsProduceNoLadder() {
        XCTAssertTrue(ScalingLadder.entries(nativeWidth: 0, nativeHeight: 0).isEmpty)
        XCTAssertTrue(ScalingLadder.entries(nativeWidth: -1, nativeHeight: 2304).isEmpty)
        XCTAssertTrue(ScalingLadder.entries(nativeWidth: 40_000, nativeHeight: 2304).isEmpty)
        XCTAssertTrue(ScalingLadder.installable(nativeWidth: 0, nativeHeight: 0).isEmpty)
    }
}
