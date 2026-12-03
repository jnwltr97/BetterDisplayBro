import Foundation

/// A persistent definition gets the same descriptor serial on every recreate.
/// Swift's Hasher is deliberately randomized, so it cannot be used here.
public enum VirtualDisplayIdentity {
    public static func serialNumber(for definitionID: UUID) -> UInt32 {
        let value = definitionID.uuidString.utf8.reduce(UInt32(2_166_136_261)) { result, byte in
            (result ^ UInt32(byte)) &* 16_777_619
        }
        return value == 0 ? 1 : value
    }
}
