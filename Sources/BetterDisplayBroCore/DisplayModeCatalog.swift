import Foundation

/// One workspace size, with every advertised timing and render-backing variant
/// kept intact. A resolution choice must never manufacture a display mode.
public struct DisplayResolutionGroup: Identifiable, Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let modes: [DisplayMode]

    public var id: String { "\(width)x\(height)" }
    public var label: String { "\(width) × \(height)" }
    public var refreshRateCount: Int { Set(modes.map { $0.refreshRate.isFinite && $0.refreshRate > 0 ? $0.refreshRate : 0 }).count }

    /// Preserve the exact timing when changing workspace size. If it is absent,
    /// use the nearest advertised timing, with the lower rate winning ties.
    /// Render scale breaks ties between equal-rate backing variants.
    public func preferredMode(preserving previous: DisplayMode?) -> DisplayMode? {
        if let previous, let same = modes.first(where: { $0.id == previous.id }) { return same }
        guard let previous else { return modes.first }
        let previousRate = previous.refreshRate.isFinite && previous.refreshRate > 0 ? previous.refreshRate : nil
        let previousScale = Double(previous.pixelWidth) / Double(max(1, previous.width))
        return modes.min { lhs, rhs in
            func distance(_ mode: DisplayMode) -> Double {
                let rate = mode.refreshRate.isFinite && mode.refreshRate > 0 ? mode.refreshRate : nil
                switch (previousRate, rate) {
                case let (.some(a), .some(b)): return abs(a - b)
                case (.none, .none): return 0
                default: return .infinity
                }
            }
            let left = distance(lhs), right = distance(rhs)
            if left != right { return left < right }
            let leftScale = abs(Double(lhs.pixelWidth) / Double(max(1, lhs.width)) - previousScale)
            let rightScale = abs(Double(rhs.pixelWidth) / Double(max(1, rhs.width)) - previousScale)
            if leftScale != rightScale { return leftScale < rightScale }
            let leftRate = lhs.refreshRate.isFinite ? lhs.refreshRate : 0
            let rightRate = rhs.refreshRate.isFinite ? rhs.refreshRate : 0
            if leftRate != rightRate { return leftRate < rightRate }
            return lhs.id < rhs.id
        }
    }

    public func matches(_ query: String) -> Bool {
        let terms = query.lowercased().replacingOccurrences(of: "×", with: " ")
            .replacingOccurrences(of: "x", with: " ")
            .replacingOccurrences(of: ",", with: "").split(whereSeparator: \.isWhitespace)
        let searchable = "\(width) \(height) " + modes.map {
            "\($0.pixelWidth) \($0.pixelHeight) \($0.refreshRateLabel) \($0.isHiDPI ? "hidpi" : "standard density")"
        }.joined(separator: " ").lowercased()
        return terms.allSatisfy { searchable.contains($0) }
    }
}

public enum DisplayModeCatalog {
    /// Stable workspace ordering, with exact duplicates collapsed. Standard
    /// density stays in the controller's full catalog for scenes and rollback.
    public static func resolutions(in modes: [DisplayMode], currentModeID: Int32? = nil, includeStandardDensity: Bool = false) -> [DisplayResolutionGroup] {
        let choices = DisplayMode.deduplicated(includeStandardDensity ? modes : modes.filter(\.isHiDPI), currentModeID: currentModeID)
        let grouped = Dictionary(grouping: choices) { "\($0.width)x\($0.height)" }
        return grouped.values.compactMap { variants -> DisplayResolutionGroup? in
            guard let first = variants.first else { return nil }
            let ordered = variants.sorted {
                let left = $0.refreshRate.isFinite ? $0.refreshRate : 0
                let right = $1.refreshRate.isFinite ? $1.refreshRate : 0
                if left != right { return left < right }
                if $0.pixelWidth != $1.pixelWidth { return $0.pixelWidth < $1.pixelWidth }
                if $0.pixelHeight != $1.pixelHeight { return $0.pixelHeight < $1.pixelHeight }
                return $0.id < $1.id
            }
            return DisplayResolutionGroup(width: first.width, height: first.height, modes: ordered)
        }.sorted {
            if $0.width != $1.width { return $0.width < $1.width }
            return $0.height < $1.height
        }
    }
}

extension DisplayMode {
    /// Keep fractional rates distinct everywhere in the interface. Unknown
    /// timing means macOS chooses it; it is not evidence of variable refresh.
    public var refreshRateLabel: String {
        guard refreshRate.isFinite, refreshRate > 0 else { return "System default" }
        let rounded = refreshRate.rounded()
        let rate = abs(refreshRate - rounded) < 0.005
            ? String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), refreshRate)
            : String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), refreshRate)
        return "\(rate) Hz"
    }

    public var backingLabel: String { "\(pixelWidth) × \(pixelHeight)" }
}
