import Foundation

/// Pure IOAVService DDC/CI wire encoding. No I/O or display APIs are called.
/// IOAVService supplies the source subaddress separately, and its Get VCP
/// checksum differs from Set VCP. See the primary transport references in
/// HardwareControls.swift before changing either checksum seed.
public enum DDCProtocol {
    public struct Reading: Equatable, Sendable {
        public let current: UInt16
        public let maximum: UInt16
    }

    public enum ReplyError: Error, Equatable, LocalizedError {
        case invalidReply, unsupported, momentaryControl, invalidRange
        public var errorDescription: String? {
            switch self {
            case .invalidReply: return "The monitor returned an invalid or mismatched DDC reply."
            case .unsupported: return "The monitor reports this control is unsupported."
            case .momentaryControl: return "The monitor reports a momentary control; this adjustment is unavailable."
            case .invalidRange: return "The monitor reported an invalid current value or range."
            }
        }
    }

    public static func readRequest(control: UInt8) -> [UInt8] {
        let payload: [UInt8] = [0x82, 0x01, control]
        return payload + [payload.reduce(UInt8(0x6e), ^)]
    }

    public static func writeRequest(control: UInt8, value: UInt16) -> [UInt8] {
        let payload: [UInt8] = [0x84, 0x03, control, UInt8(value >> 8), UInt8(value & 0xff)]
        return payload + [payload.reduce(UInt8(0x6e ^ 0x51), ^)]
    }

    /// A discrete VCP value (input/power) need not have a nonzero maximum.
    /// It must still be a valid Set Parameter reply for the requested opcode.
    public static func parseReply(_ bytes: [UInt8], control: UInt8,
                                  continuous: Bool = true) throws -> Reading {
        guard bytes.count == 11, bytes[0] == 0x6e, bytes[1] == 0x88,
              bytes[2] == 0x02, bytes[4] == control,
              bytes.reduce(UInt8(0x50), ^) == 0 else { throw ReplyError.invalidReply }
        guard bytes[3] == 0 else { throw ReplyError.unsupported }
        guard bytes[5] == 0 else { throw ReplyError.momentaryControl }
        let maximum = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        let current = UInt16(bytes[8]) << 8 | UInt16(bytes[9])
        if continuous, maximum == 0 || current > maximum { throw ReplyError.invalidRange }
        return Reading(current: current, maximum: maximum)
    }
}
