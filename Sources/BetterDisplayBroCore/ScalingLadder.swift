import Foundation

/// One workspace size the panel can present, whether or not macOS advertises it
/// today. Advertised entries come from the display's own mode list. The rest are
/// requests the native override installer can add; they are offered, never
/// assumed, and never selected on the user's behalf.
public struct ScalingLadderEntry: Identifiable, Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let nativeWidth: Int
    public let nativeHeight: Int
    public let isAdvertised: Bool

    public init(width: Int, height: Int, nativeWidth: Int, nativeHeight: Int, isAdvertised: Bool) {
        self.width = width
        self.height = height
        self.nativeWidth = nativeWidth
        self.nativeHeight = nativeHeight
        self.isAdvertised = isAdvertised
    }

    public var id: String { "\(width)x\(height)" }
    public var label: String { "\(width) × \(height)" }
    public var resolution: ScaledResolution { ScaledResolution(width: width, height: height) }

    /// The 2× workspace that fills the panel without resampling.
    public var isPixelExact: Bool {
        nativeWidth > 0 && nativeHeight > 0 && width * 2 == nativeWidth && height * 2 == nativeHeight
    }

    /// Interface size relative to a 1× desktop on this panel. 200% is the
    /// pixel-exact workspace. Higher percentages render below the panel and are
    /// scaled up; lower percentages render above it and are downsampled.
    public var scalePercent: Int {
        guard nativeWidth > 0, width > 0 else { return 100 }
        return Int((Double(nativeWidth) / Double(width) * 100).rounded())
    }
}

public enum ScalingLadder {
    /// Interface scales used to propose sizes the panel does not advertise.
    /// Matches the suggestions the custom-resolution editor already generates.
    public static let steps: [Double] = [1.0, 1.125, 1.25, 1.375, 1.5, 1.625, 1.75, 2, 2.25, 2.5, 3, 4]

    /// Familiar desktop widths, measured on the panel's long edge and carried to
    /// its own proportions. This is what turns a 5504 × 2304 ultrawide's ladder
    /// into the 3440 × 1440 and 3840 × 1600 stops people expect instead of only
    /// the arbitrary divisions a scale list produces.
    public static let commonWidths: [Int] = [1280, 1366, 1440, 1536, 1600, 1680, 1728,
                                             1920, 2048, 2160, 2304, 2560, 2880, 3000,
                                             3200, 3360, 3440, 3600, 3840, 4096]

    /// Every workspace this panel can present, smallest first so an ascending
    /// index reads larger text → more space, the same order the studio slider
    /// already uses. Advertised sizes are always listed; proposals the installer
    /// could not encode are dropped rather than shown and refused later.
    public static func entries(nativeWidth: Int, nativeHeight: Int,
                               advertised: Set<ScaledResolution> = []) -> [ScalingLadderEntry] {
        guard (240...32_768).contains(nativeWidth), (240...32_768).contains(nativeHeight) else { return [] }
        var seen: Set<ScaledResolution> = []
        var entries: [ScalingLadderEntry] = []
        func add(_ size: ScaledResolution, advertised isAdvertised: Bool) {
            guard size.width > 0, size.height > 0, seen.insert(size).inserted else { return }
            entries.append(ScalingLadderEntry(width: size.width, height: size.height,
                                              nativeWidth: nativeWidth, nativeHeight: nativeHeight,
                                              isAdvertised: isAdvertised))
        }
        for size in advertised.sorted(by: { $0.width != $1.width ? $0.width > $1.width : $0.height > $1.height }) {
            add(size, advertised: true)
        }
        for size in proposals(nativeWidth: nativeWidth, nativeHeight: nativeHeight) {
            add(size, advertised: advertised.contains(size))
        }
        return entries.sorted { $0.width != $1.width ? $0.width < $1.width : $0.height < $1.height }
    }

    /// Sizes worth requesting from the system: inside the installer's bounds and
    /// absent from the current mode list.
    public static func installable(nativeWidth: Int, nativeHeight: Int,
                                   advertised: Set<ScaledResolution> = []) -> [ScalingLadderEntry] {
        entries(nativeWidth: nativeWidth, nativeHeight: nativeHeight, advertised: advertised)
            .filter { !$0.isAdvertised && $0.resolution.isValid }
    }

    /// Advertised workspace sizes for a display, in the shape the ladder and the
    /// installer both consume.
    public static func advertisedSizes(in modes: [DisplayMode]) -> Set<ScaledResolution> {
        Set(modes.filter(\.isHiDPI).map { ScaledResolution(width: $0.width, height: $0.height) })
    }

    /// Aspect-matched candidates inside the installer's bounds. Landscape is
    /// generated first and transposed for portrait panels, so a rotated 4K
    /// display gets 1080 × 1920 rather than a list of impossible 3840-tall sizes.
    private static func proposals(nativeWidth: Int, nativeHeight: Int) -> [ScaledResolution] {
        let portrait = nativeHeight > nativeWidth
        let longEdge = Double(max(nativeWidth, nativeHeight))
        let shortEdge = Double(min(nativeWidth, nativeHeight))
        func size(long: Int, short: Int) -> ScaledResolution {
            portrait ? ScaledResolution(width: short, height: long) : ScaledResolution(width: long, height: short)
        }
        var sizes = steps.map { scale in
            size(long: Int((longEdge / scale).rounded()), short: Int((shortEdge / scale).rounded()))
        }
        sizes += commonWidths.map { width in
            size(long: width, short: Int((Double(width) * shortEdge / longEdge).rounded()))
        }
        return sizes.filter(\.isValid)
    }
}
