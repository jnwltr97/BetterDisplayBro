import Foundation
import XCTest
@testable import BetterDisplayBroCore

final class DisplayCommandTests: XCTestCase {
    private func command(_ value: String) throws -> DisplayCommand {
        try DisplayCommand(url: XCTUnwrap(URL(string: value)))
    }

    func testRenamedSchemeAndLegacyBookmarksUseTheSameValidatedCommands() throws {
        XCTAssertEqual(try command("betterdisplaybro://brightness?display=main&value=0.6"),
                       try command("displaycraft://brightness?display=main&value=0.6"))
        XCTAssertThrowsError(try command("displaycraft://brightness?display=main&value=0.6&value=0.9"))
        XCTAssertThrowsError(try command("displaycraft://keep?unexpected=1"))
    }

    func testBrightnessAndWarmthRequireBoundedFiniteValuesAndExplicitTargets() throws {
        XCTAssertEqual(try command("betterdisplaybro://brightness?display=main&value=0.15"), .brightness(.main, 0.15))
        XCTAssertEqual(try command("betterdisplaybro://warmth?display=stable-id&value=1"), .warmth(.uuid("stable-id"), 1))
        for suffix in ["value=0.5", "display=main&value=NaN", "display=main&value=inf", "display=main&value=-1", "display=main&value=1.01", "display=main&value=0"] {
            XCTAssertThrowsError(try command("betterdisplaybro://brightness?\(suffix)"))
        }
        XCTAssertThrowsError(try command("betterdisplaybro://warmth?display=main&value=-0.1"))
    }

    func testModeLayoutMirrorAndSceneCommands() throws {
        let id = UUID()
        XCTAssertEqual(try command("betterdisplaybro://scene?id=\(id)"), .scene(id))
        XCTAssertEqual(try command("betterdisplaybro://mode?display=main&id=42"), .mode(.main, 42))
        XCTAssertEqual(try command("betterdisplaybro://primary?display=external"), .primary(.uuid("external")))
        XCTAssertEqual(try command("betterdisplaybro://arrange?display=external&position=above"), .arrange(.uuid("external"), .above))
        XCTAssertEqual(try command("betterdisplaybro://mirror?display=external&source=main"), .mirror(.uuid("external"), .display(.main)))
        XCTAssertEqual(try command("betterdisplaybro://mirror?display=external&source=off"), .mirror(.uuid("external"), .off))
        XCTAssertThrowsError(try command("betterdisplaybro://mode?display=main&id=2147483648"))
        XCTAssertThrowsError(try command("betterdisplaybro://arrange?display=main&position=diagonal"))
        XCTAssertThrowsError(try command("betterdisplaybro://scene?id=not-a-uuid"))
        XCTAssertThrowsError(try command("betterdisplaybro://mirror?display=main"))
    }

    func testRecoveryViewerAndRefreshCommands() throws {
        XCTAssertEqual(try command("betterdisplaybro://reset"), .reset(nil))
        XCTAssertEqual(try command("betterdisplaybro://reset?display=main"), .reset(.main))
        XCTAssertEqual(try command("betterdisplaybro://keep"), .keep)
        XCTAssertEqual(try command("betterdisplaybro://revert"), .revert)
        XCTAssertEqual(try command("betterdisplaybro://refresh"), .refresh)
        XCTAssertEqual(try command("betterdisplaybro://viewer?display=main"), .viewer(.main))
    }

    func testAmbiguousUnexpectedAndNonCommandURLsAreRejected() {
        for value in [
            "https://brightness?display=main&value=1",
            "betterdisplaybro://user:password@brightness?display=main&value=1",
            "betterdisplaybro://brightness:123?display=main&value=1",
            "betterdisplaybro://brightness/path?display=main&value=1",
            "betterdisplaybro://brightness?display=main&value=1#fragment",
            "betterdisplaybro://brightness?display=main&value=1&value=0.2",
            "betterdisplaybro://brightness?display=main&display=other&value=1",
            "betterdisplaybro://brightness?display=main&value=1&script=anything",
            "betterdisplaybro://keep?value=1", "betterdisplaybro://keep?unused",
            "betterdisplaybro://brightness?display=%0Amain&value=1",
            "betterdisplaybro://brightness?display=%20main&value=1",
            "betterdisplaybro://run?script=anything",
            "betterdisplaybro://viewer?display=\(String(repeating: "x", count: 129))"
        ] { XCTAssertThrowsError(try command(value), value) }
    }
}
