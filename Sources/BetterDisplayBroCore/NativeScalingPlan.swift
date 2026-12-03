import Foundation

public struct ScaledResolution: Codable, Hashable, Identifiable, Sendable {
    public let width: Int
    public let height: Int
    public var id: String { "\(width)x\(height)" }
    public var label: String { "\(width) × \(height)" }
    public var backingLabel: String { isValid ? "\(width * 2) × \(height * 2)" : "Invalid size" }

    public init(width: Int, height: Int) { self.width = width; self.height = height }
    public var isValid: Bool { (640...4096).contains(width) && (480...2160).contains(height) }

    /// The 12-byte descriptor Apple ships in its own override files: two
    /// big-endian 32-bit dimensions and a flags word. Apple stores the requested
    /// *logical* workspace here (`DisplayVendorID-610/DisplayProductID-a030`
    /// lists 1280 × 800, 1440 × 900, 1920 × 1200), so a 1440p request must not
    /// be doubled here. This requests workspace sizes, not signal timings.
    public func encodedHiDPI() throws -> Data {
        guard isValid else { throw NativeScalingError.invalidResolution }
        return Self.encode([UInt32(width), UInt32(height), 1])
    }

    /// The companion descriptors Apple ships beside that logical entry. Every
    /// dimension below is a render buffer twice the requested workspace, never a
    /// physical signal timing: the 16-byte `1/0x00200000` form carries the HiDPI
    /// backing, the two `9` forms are the HiDPI variants Apple publishes for the
    /// same size (`0x00200000` and `0x00a00000` both occur in Apple's own
    /// files), and the 8-byte form is a bare backing request. Carrying all of
    /// them mirrors Apple's own duplicates so a driver that honours only one
    /// encoding still receives that size. Cross-checked against
    /// `DisplayVendorID-610/DisplayProductID-a030` and `-a027`, and against the
    /// public scale-resolutions descriptions in xzhih/one-key-hidpi and
    /// MaorGabay222/hidpi-switcher.
    public func encodedOverrides() throws -> [Data] {
        guard isValid else { throw NativeScalingError.invalidResolution }
        let backing = [UInt32(width * 2), UInt32(height * 2)]
        return [try encodedHiDPI(), Self.encode(backing + [1, 0x0020_0000]),
                Self.encode(backing + [9, 0x0020_0000]), Self.encode(backing + [9, 0x00a0_0000]),
                Self.encode(backing)]
    }

    private static func encode(_ words: [UInt32]) -> Data {
        var data = Data()
        for value in words {
            var word = value.bigEndian
            withUnsafeBytes(of: &word) { data.append(contentsOf: $0) }
        }
        return data
    }

    public static func suggested(panelWidth: Int, panelHeight: Int) -> [ScaledResolution] {
        guard (640...8192).contains(panelWidth), (480...8192).contains(panelHeight) else { return [] }
        var seen: Set<ScaledResolution> = []
        return [1.0, 1.125, 1.25, 1.375, 1.5, 1.625, 1.75, 2, 2.25, 2.5, 3, 4].compactMap { scale in
            let size = ScaledResolution(width: Int((Double(panelWidth) / scale).rounded()),
                                        height: Int((Double(panelHeight) / scale).rounded()))
            return size.isValid && seen.insert(size).inserted ? size : nil
        }
    }
}

public struct NativeScalingRequest: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable { case install, restore }
    public static let metadataKey = "BetterDisplayBroScalingV1"
    public let action: Action
    public let vendorID: UInt32
    public let productID: UInt32
    public let resolutions: [ScaledResolution]
    public var vendorDirectory: String { "DisplayVendorID-\(String(vendorID, radix: 16))" }
    public var productFile: String { "DisplayProductID-\(String(productID, radix: 16))" }
    public var relativePath: String { "Displays/Contents/Resources/Overrides/\(vendorDirectory)/\(productFile)" }
    public var recordFile: String { "\(vendorDirectory)-\(productFile).json" }

    public init(action: Action, vendorID: UInt32, productID: UInt32, resolutions: [ScaledResolution] = []) {
        self.action = action; self.vendorID = vendorID; self.productID = productID; self.resolutions = resolutions
    }

    public func validate() throws {
        guard vendorID > 0, productID > 0, vendorID < UInt32.max, productID < UInt32.max else { throw NativeScalingError.invalidIdentity }
        if action == .install {
            guard !resolutions.isEmpty, resolutions.count <= 32,
                  Set(resolutions).count == resolutions.count,
                  resolutions.allSatisfy(\.isValid) else { throw NativeScalingError.invalidResolution }
        } else if !resolutions.isEmpty { throw NativeScalingError.invalidResolution }
    }

    public func overrideData(preserving original: Data?) throws -> Data {
        try validate()
        guard action == .install else { throw NativeScalingError.invalidResolution }
        var plist: [String: Any] = [:]
        if let original {
            guard original.count <= 1_048_576,
                  let decoded = try PropertyListSerialization.propertyList(from: original, format: nil) as? [String: Any],
                  decoded[Self.metadataKey] == nil else { throw NativeScalingError.conflictingOverride }
            plist = decoded
            for (key, expected) in [("DisplayVendorID", vendorID), ("DisplayProductID", productID)] {
                if let existing = plist[key] {
                    guard let number = existing as? NSNumber, number.doubleValue == Double(expected) else { throw NativeScalingError.invalidIdentity }
                }
            }
        }
        var entries: [Data] = []
        if let existing = plist["scale-resolutions"] {
            guard let data = existing as? [Data] else { throw NativeScalingError.conflictingOverride }
            entries = data
        }
        for resolution in resolutions {
            for entry in try resolution.encodedOverrides() {
                if !entries.contains(entry) { entries.append(entry) }
            }
        }
        plist["DisplayVendorID"] = vendorID
        plist["DisplayProductID"] = productID
        plist["scale-resolutions"] = entries
        plist[Self.metadataKey] = try JSONEncoder().encode(self)
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }
}

public enum NativeScalingError: LocalizedError {
    case invalidIdentity, invalidResolution, conflictingOverride, changedOverride, unsafeFile, missingBackup
    case displacedOverride(String)
    public var errorDescription: String? {
        switch self {
        case .invalidIdentity: return "The display model identifiers could not be verified."
        case .invalidResolution: return "Choose 1–32 distinct sizes between 640 × 480 and 4096 × 2160. Render backing is twice each dimension."
        case .conflictingOverride: return "An existing display override has an unsupported format or belongs to another installation. It was left intact."
        case .changedOverride: return "The display override or HiDPI activation setting changed outside BetterDisplayBro. The current configuration and original backup were preserved."
        case .displacedOverride(let name): return "Another program changed this override during publication. The current file and the earlier entry named \(name) are preserved in the display vendor directory. Resolve the conflict before trying again."
        case .unsafeFile: return "The configuration path is not a regular, securely owned file or directory. No existing configuration was replaced."
        case .missingBackup: return "No matching original configuration backup is available. The display override was left intact."
        }
    }
}
