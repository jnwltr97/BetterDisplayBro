import Foundation

/// A calculation only: it does not install modes or alter display configuration.
public struct HiDPICalculator: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let diagonalInches: Double

    public init(width: Int, height: Int, diagonalInches: Double) throws {
        try Self.validatePhysicalDimensions(width: width, height: height)
        guard diagonalInches.isFinite, (1...200).contains(diagonalInches) else {
            throw ValidationError("Use a finite diagonal size between 1 and 200 inches.")
        }
        self.width = width
        self.height = height
        self.diagonalInches = diagonalInches
    }

    public var pixelsPerInch: Double { hypot(Double(width), Double(height)) / diagonalInches }

    public var aspectRatio: String {
        let divisor = Self.greatestCommonDivisor(width, height)
        return "\(width / divisor):\(height / divisor)"
    }

    /// Scale is interface size relative to a native 1× desktop. Every returned
    /// workspace describes a 2× HiDPI backing buffer, including the 1×-size row.
    public var workspaces: [HiDPIWorkspace] {
        (4...16).compactMap { try? workspace(scale: Double($0) / 4) }
    }

    public func workspace(scale: Double) throws -> HiDPIWorkspace {
        guard scale.isFinite, (1...4).contains(scale) else {
            throw ValidationError("Use a finite interface scale between 1× and 4×.")
        }
        let logicalWidth = Int((Double(width) / scale).rounded())
        let logicalHeight = Int((Double(height) / scale).rounded())
        return try HiDPIWorkspace(logicalWidth: logicalWidth, logicalHeight: logicalHeight,
                                  physicalWidth: width, physicalHeight: height, requestedScale: scale)
    }

    public func workspace(logicalWidth: Int, logicalHeight: Int) throws -> HiDPIWorkspace {
        try HiDPIWorkspace(logicalWidth: logicalWidth, logicalHeight: logicalHeight,
                           physicalWidth: width, physicalHeight: height)
    }

    /// Common "looks like" choices for a 2560 × 1440 physical monitor. These
    /// remain calculations when this calculator describes a different panel.
    public var presets1440p: [HiDPIWorkspace] {
        [(1280, 720), (1920, 1080), (2048, 1152), (2560, 1440)].compactMap {
            try? workspace(logicalWidth: $0.0, logicalHeight: $0.1)
        }
    }

    /// The same useful proportions on the selected panel, including ultrawide
    /// and portrait panels, rather than a hard-coded 1440p resolution list.
    public var presets: [HiDPIWorkspace] {
        [2.0, 4.0 / 3.0, 1.25, 1.0].compactMap { try? workspace(scale: $0) }
    }

    fileprivate static func validatePhysicalDimensions(width: Int, height: Int) throws {
        guard (240...32_768).contains(width), (240...32_768).contains(height) else {
            throw ValidationError("Use native pixel dimensions between 240 and 32768 on each side.")
        }
    }

    private static func greatestCommonDivisor(_ first: Int, _ second: Int) -> Int {
        var a = first
        var b = second
        while b != 0 { (a, b) = (b, a % b) }
        return a
    }

    public struct ValidationError: LocalizedError, Equatable {
        public let message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }
}

public struct HiDPIWorkspace: Identifiable, Equatable, Sendable {
    public let logicalWidth: Int
    public let logicalHeight: Int
    public let backingWidth: Int
    public let backingHeight: Int
    public let physicalWidth: Int
    public let physicalHeight: Int
    public let scale: Double

    public var id: String { "\(logicalWidth)x\(logicalHeight)" }
    public var isNativeInteger2x: Bool { backingWidth == physicalWidth && backingHeight == physicalHeight }
    public var requiresDownsampling: Bool { backingWidth > physicalWidth || backingHeight > physicalHeight }
    /// Allow the error introduced by rounding both dimensions to whole points.
    /// For example 135% on 1440p is 1896 × 1067, still the panel's proportions.
    public var matchesNativeAspect: Bool {
        abs(Double(logicalWidth) * Double(physicalHeight) - Double(logicalHeight) * Double(physicalWidth))
            <= (Double(physicalWidth) + Double(physicalHeight)) / 2
    }

    /// The private virtual-screen bridge accepts logical 640–4096 × 480–2160;
    /// HiDPI doubles these dimensions internally. Availability is checked later.
    public var canCreateVirtualScreen: Bool {
        (640...4096).contains(logicalWidth) && (480...2160).contains(logicalHeight)
    }

    public init(logicalWidth: Int, logicalHeight: Int, physicalWidth: Int, physicalHeight: Int) throws {
        try self.init(logicalWidth: logicalWidth, logicalHeight: logicalHeight,
                      physicalWidth: physicalWidth, physicalHeight: physicalHeight, requestedScale: nil)
    }

    fileprivate init(logicalWidth: Int, logicalHeight: Int, physicalWidth: Int, physicalHeight: Int,
                     requestedScale: Double?) throws {
        try HiDPICalculator.validatePhysicalDimensions(width: physicalWidth, height: physicalHeight)
        guard (1...32_768).contains(logicalWidth), (1...32_768).contains(logicalHeight) else {
            throw HiDPICalculator.ValidationError("Use logical workspace dimensions between 1 and 32768 on each side.")
        }
        self.logicalWidth = logicalWidth
        self.logicalHeight = logicalHeight
        // Inputs are bounded before multiplication, including Int.max/min.
        backingWidth = logicalWidth * 2
        backingHeight = logicalHeight * 2
        self.physicalWidth = physicalWidth
        self.physicalHeight = physicalHeight
        scale = requestedScale ?? Double(physicalWidth) / Double(logicalWidth)
    }
}
