import Foundation

/// The current screen depth reported by macOS, independently of the physical
/// display link and panel. Neither value verifies the cable's negotiated depth,
/// the panel's native bit depth, or whether the display uses dithering.
public struct DisplayColorDepth: Equatable, Sendable {
    public let bitsPerSample: Int?
    public let bitsPerPixel: Int?

    public init(bitsPerSample: Int? = nil, bitsPerPixel: Int? = nil) {
        self.bitsPerSample = bitsPerSample.flatMap { $0 > 0 ? $0 : nil }
        self.bitsPerPixel = bitsPerPixel.flatMap { $0 > 0 ? $0 : nil }
    }

    public static let unavailable = DisplayColorDepth()

    public var isAvailable: Bool { bitsPerSample != nil || bitsPerPixel != nil }

    public var sampleLabel: String {
        guard let bitsPerSample else { return "Unavailable" }
        return "\(bitsPerSample) \(bitsPerSample == 1 ? "bit" : "bits") per sample"
    }

    public var pixelLabel: String {
        guard let bitsPerPixel else { return "Unavailable" }
        return "\(bitsPerPixel) \(bitsPerPixel == 1 ? "bit" : "bits") per pixel"
    }
}
