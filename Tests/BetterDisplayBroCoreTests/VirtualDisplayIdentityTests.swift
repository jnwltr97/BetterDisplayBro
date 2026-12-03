import BetterDisplayBroCore
import Foundation
import XCTest

final class VirtualDisplayIdentityTests: XCTestCase {
    func testDefinitionSerialHasAStableCrossProcessGoldenValue() {
        let identity = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        XCTAssertEqual(VirtualDisplayIdentity.serialNumber(for: identity), 3_175_583_038)
    }

    func testSerialUsesDefinitionIdentityAndAlwaysAvoidsZero() {
        let first = UUID(uuidString: "12345678-1234-1234-1234-123456789ABC")!
        let second = UUID(uuidString: "12345678-1234-1234-1234-123456789ABD")!
        XCTAssertEqual(VirtualDisplayIdentity.serialNumber(for: first),
                       VirtualDisplayIdentity.serialNumber(for: UUID(uuidString: first.uuidString.lowercased())!))
        XCTAssertNotEqual(VirtualDisplayIdentity.serialNumber(for: first), VirtualDisplayIdentity.serialNumber(for: second))
        XCTAssertNotEqual(VirtualDisplayIdentity.serialNumber(for: first), 0)
    }
}
