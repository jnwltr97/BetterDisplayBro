import Foundation

/// A mode already advertised by macOS for a connected display.
public struct DisplayMode: Identifiable, Codable, Hashable, Sendable {
    public var id: Int32
    public var width: Int
    public var height: Int
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var refreshRate: Double

    public init(id: Int32, width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refreshRate: Double = 0) {
        self.id = id
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
    }

    public var isHiDPI: Bool {
        width > 0 && height > 0 && pixelWidth > width && pixelHeight > height
    }

    public var label: String { "\(width) × \(height)" }

    public var detail: String {
        var parts: [String] = []
        if isHiDPI { parts.append("HiDPI") }
        if refreshRate.isFinite && refreshRate > 0 {
            let rounded = refreshRate.rounded()
            let rate = abs(refreshRate - rounded) < 0.005
                ? String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), refreshRate)
                : String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), refreshRate)
            parts.append("\(rate) Hz")
        } else {
            parts.append("Variable / default refresh")
        }
        parts.append("\(pixelWidth) × \(pixelHeight) pixels")
        return parts.joined(separator: " · ")
    }

    /// Collapses equivalent advertised modes while retaining the active mode's ID.
    /// Physical pixel dimensions and refresh rates are part of the identity.
    public static func deduplicated(_ modes: [DisplayMode], currentModeID: Int32? = nil) -> [DisplayMode] {
        var keys: [ModeKey] = []
        var selected: [ModeKey: DisplayMode] = [:]
        for mode in modes {
            let key = ModeKey(mode)
            if selected[key] == nil { keys.append(key) }
            if selected[key] == nil || mode.id == currentModeID { selected[key] = mode }
        }
        return keys.compactMap { selected[$0] }
    }

    private struct ModeKey: Hashable {
        let width: Int
        let height: Int
        let pixelWidth: Int
        let pixelHeight: Int
        let refreshRate: Double

        init(_ mode: DisplayMode) {
            width = mode.width
            height = mode.height
            pixelWidth = mode.pixelWidth
            pixelHeight = mode.pixelHeight
            refreshRate = mode.refreshRate.isFinite ? mode.refreshRate : 0
        }
    }
}

public enum DisplayAdjustments {
    public static let minimumBrightness = 0.15

    public static func clampBrightness(_ value: Double) -> Double {
        value.isFinite ? min(1, max(minimumBrightness, value)) : 1
    }

    public static func clampWarmth(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}

public struct DisplayInfo: Identifiable, Sendable {
    public var id: UInt32
    public var uuid: String
    public var name: String
    public var isBuiltIn: Bool
    public var isMain: Bool
    public var isMirrored: Bool
    public var pointWidth: Int
    public var pointHeight: Int
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var refreshRate: Double
    public var currentModeID: Int32
    public var modes: [DisplayMode]
    public var brightness: Double
    public var warmth: Double
    public var colorSupported: Bool
    public var colorError: String?
    public var colorDepth: DisplayColorDepth

    /// The choices shown in display controls. Keep the complete catalog in
    /// `modes` so scenes and recovery can still restore a standard-density mode.
    public var hiDPIModes: [DisplayMode] { modes.filter(\.isHiDPI) }

    /// A standard-density current mode has no row in the HiDPI-only picker.
    public var preferredHiDPIModeID: Int32? {
        let choices = hiDPIModes
        return choices.first { $0.id == currentModeID }?.id ?? choices.first?.id
    }

    public init(
        id: UInt32, uuid: String, name: String,
        isBuiltIn: Bool = false, isMain: Bool = false, isMirrored: Bool = false,
        pointWidth: Int = 0, pointHeight: Int = 0, pixelWidth: Int = 0, pixelHeight: Int = 0,
        refreshRate: Double = 0, currentModeID: Int32 = 0, modes: [DisplayMode] = [],
        brightness: Double = 1, warmth: Double = 0, colorSupported: Bool = false,
        colorError: String? = nil, colorDepth: DisplayColorDepth = .unavailable
    ) {
        self.id = id
        self.uuid = uuid
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.isMain = isMain
        self.isMirrored = isMirrored
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
        self.currentModeID = currentModeID
        self.modes = modes
        self.brightness = DisplayAdjustments.clampBrightness(brightness)
        self.warmth = DisplayAdjustments.clampWarmth(warmth)
        self.colorSupported = colorSupported
        self.colorError = colorError
        self.colorDepth = colorDepth
    }
}

public struct PendingDisplayChange: Sendable {
    public var title: String
    public var secondsRemaining: Int
    public var isRestorationRequired: Bool

    public init(title: String, secondsRemaining: Int, isRestorationRequired: Bool = false) {
        self.title = title
        self.secondsRemaining = max(0, secondsRemaining)
        self.isRestorationRequired = isRestorationRequired
    }
}

public enum DisplayPlacement: String, Codable, CaseIterable, Equatable, Sendable {
    case left, right, above, below
}
