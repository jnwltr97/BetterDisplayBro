import BetterDisplayBroCore
import XCTest

final class DDCProtocolTests: XCTestCase {
    private func reply(control: UInt8 = 0x10, result: UInt8 = 0, type: UInt8 = 0,
                       maximum: UInt16 = 100, current: UInt16 = 50) -> [UInt8] {
        let payload: [UInt8] = [0x6e, 0x88, 0x02, result, control, type,
                                UInt8(maximum >> 8), UInt8(maximum & 0xff),
                                UInt8(current >> 8), UInt8(current & 0xff)]
        return payload + [payload.reduce(UInt8(0x50), ^)]
    }

    func testIOAVReadAndWriteUseTheirDistinctChecksumSeeds() {
        XCTAssertEqual(DDCProtocol.readRequest(control: 0x10), [0x82, 0x01, 0x10, 0xfd])
        XCTAssertEqual(DDCProtocol.writeRequest(control: 0x10, value: 50), [0x84, 0x03, 0x10, 0, 50, 0x9a])
        XCTAssertEqual(DDCProtocol.writeRequest(control: 0x12, value: 0x1234), [0x84, 0x03, 0x12, 0x12, 0x34, 0x8c])
    }

    func testReplyDecodesFullSixteenBitValues() throws {
        let reading = try DDCProtocol.parseReply(reply(maximum: 1000, current: 513), control: 0x10)
        XCTAssertEqual(reading.current, 513)
        XCTAssertEqual(reading.maximum, 1000)
    }

    func testTruncatedMismatchedAndCorruptRepliesAreRejected() {
        let valid = reply()
        for count in 0..<valid.count {
            XCTAssertThrowsError(try DDCProtocol.parseReply(Array(valid.prefix(count)), control: 0x10))
        }
        XCTAssertThrowsError(try DDCProtocol.parseReply(valid + [0], control: 0x10))
        XCTAssertThrowsError(try DDCProtocol.parseReply(valid, control: 0x12))
        for index in valid.indices {
            var corrupt = valid
            corrupt[index] ^= 1
            XCTAssertThrowsError(try DDCProtocol.parseReply(corrupt, control: 0x10))
        }
    }

    func testUnsupportedMomentaryAndInvalidRangesAreRejected() {
        for invalid in [reply(result: 1), reply(type: 1), reply(maximum: 0, current: 0), reply(current: 101)] {
            XCTAssertThrowsError(try DDCProtocol.parseReply(invalid, control: 0x10))
        }
    }

    func testDiscreteInputReplyDoesNotTreatZeroMaximumAsUnsupported() throws {
        let reading = try DDCProtocol.parseReply(reply(control: 0x60, maximum: 0, current: 0x11),
                                                control: 0x60, continuous: false)
        XCTAssertEqual(reading.current, 0x11)
        XCTAssertThrowsError(try DDCProtocol.parseReply(reply(control: 0x60, type: 1), control: 0x60, continuous: false))
    }
}
