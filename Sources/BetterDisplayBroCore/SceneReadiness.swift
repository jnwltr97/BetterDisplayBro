import Foundation

public extension DisplayMode {
    /// Resolve a saved mode against the current catalog. Runtime mode IDs can
    /// change after reconnection, so only geometry and refresh identify a mode.
    /// A fractional refresh difference below 0.6 Hz accommodates 59.94 / 60 Hz.
    func resolved(in availableModes: [DisplayMode]) -> DisplayMode? {
        guard hasValidSceneGeometry, refreshRate.isFinite, refreshRate >= 0 else { return nil }
        return availableModes.filter { available in
            available.hasValidSceneGeometry &&
            available.width == width && available.height == height &&
            available.pixelWidth == pixelWidth && available.pixelHeight == pixelHeight &&
            available.refreshRate.isFinite && available.refreshRate >= 0 &&
            abs(available.refreshRate - refreshRate) < 0.6
        }.min { abs($0.refreshRate - refreshRate) < abs($1.refreshRate - refreshRate) }
    }

    private var hasValidSceneGeometry: Bool {
        width > 0 && height > 0 && pixelWidth > 0 && pixelHeight > 0
    }
}

/// A read-only preflight for the complete scene. Call again immediately before
/// applying: displays, advertised modes, and mirror relationships can change.
public struct SceneReadiness: Sendable {
    public let displays: [SceneDisplayReadiness]
    public let blockers: [String]
    public let warnings: [String]

    /// Counts saved displays with one unambiguous connected match, including
    /// matches whose requested settings still have a blocker.
    public var matchedDisplayCount: Int { displays.filter { $0.connectedDisplayID != nil }.count }
    public var skippedDisplayCount: Int { displays.filter { $0.status == .disconnected }.count }
    public var canApply: Bool { blockers.isEmpty && matchedDisplayCount > 0 }

    public init(scene: DisplayScene, connected: [DisplayInfo], currentMirrorSources: [String: String] = [:]) {
        let connectedByUUID = Dictionary(grouping: connected, by: \.uuid)
        var sceneBlockers: [String] = []
        // A preview snapshots the whole workspace for recovery, including
        // screens this scene does not change. Every connected identity must
        // therefore be safe to resolve again when the user restores it.
        if connectedByUUID[""] != nil {
            sceneBlockers.append("A connected display has no stable identity. Reconnect that screen before applying this scene.")
        }
        if connectedByUUID.contains(where: { !$0.key.isEmpty && $0.value.count > 1 }) {
            sceneBlockers.append("Two or more connected displays share the same stable identity. Reconnect those screens before applying this scene.")
        }
        do {
            try scene.validate(connectedDisplayUUIDs: Set(connectedByUUID.keys),
                               currentMirrorSources: currentMirrorSources)
        } catch {
            sceneBlockers.append(error.localizedDescription)
        }

        displays = scene.displays.map { saved in
            guard !saved.uuid.isEmpty else {
                return SceneDisplayReadiness(savedDisplay: saved, status: .blocked,
                                             blockers: ["A saved display has no stable identity."])
            }
            let matches = connectedByUUID[saved.uuid] ?? []
            guard !matches.isEmpty else {
                return SceneDisplayReadiness(savedDisplay: saved, status: .disconnected,
                                             warnings: ["\(saved.name) is disconnected and will be skipped."])
            }
            guard matches.count == 1, let target = matches.first else {
                return SceneDisplayReadiness(savedDisplay: saved, status: .blocked,
                                             blockers: ["\(saved.name) matches more than one connected display. Reconnect those screens before applying this scene."])
            }

            var blockers: [String] = []
            let mode = saved.mode?.resolved(in: target.modes)
            if saved.mode != nil && mode == nil {
                blockers.append("The saved resolution for \(saved.name) is unavailable on the connected display.")
            }

            let validColors = saved.brightness.isFinite && saved.warmth.isFinite &&
                (DisplayAdjustments.minimumBrightness...1).contains(saved.brightness) &&
                (0...1).contains(saved.warmth)
            if !validColors {
                blockers.append("The saved brightness or warmth for \(saved.name) is invalid. Save this scene again before applying it.")
            } else if (saved.brightness != 1 || saved.warmth != 0) && !target.colorSupported {
                blockers.append("Software brightness and warmth are unavailable on \(saved.name), but this scene needs them.")
            }

            if let sourceUUID = saved.layout?.mirrorSourceUUID {
                let sources = connectedByUUID[sourceUUID] ?? []
                if sources.isEmpty {
                    blockers.append("The mirror source saved for \(saved.name) is disconnected. Connect that screen before applying this scene.")
                } else if sources.count != 1 {
                    blockers.append("The mirror source saved for \(saved.name) matches more than one connected display.")
                } else if sources[0].id == target.id {
                    blockers.append("\(saved.name) cannot mirror itself.")
                }
            }

            return SceneDisplayReadiness(savedDisplay: saved, connectedDisplayID: target.id,
                                         resolvedMode: mode, status: blockers.isEmpty ? .ready : .blocked,
                                         blockers: blockers)
        }
        if !displays.contains(where: { $0.connectedDisplayID != nil }) {
            sceneBlockers.append("None of the saved displays uniquely match a connected display.")
        }
        blockers = Self.uniqued(sceneBlockers + displays.flatMap(\.blockers))
        warnings = Self.uniqued(displays.flatMap(\.warnings))
    }

    private static func uniqued(_ messages: [String]) -> [String] {
        var seen = Set<String>()
        return messages.filter { seen.insert($0).inserted }
    }
}

public struct SceneDisplayReadiness: Sendable {
    public enum Status: Equatable, Sendable {
        case ready, disconnected, blocked
    }

    public let savedDisplay: SceneDisplay
    public let connectedDisplayID: UInt32?
    public let resolvedMode: DisplayMode?
    public let status: Status
    public let blockers: [String]
    public let warnings: [String]

    fileprivate init(savedDisplay: SceneDisplay, connectedDisplayID: UInt32? = nil,
                 resolvedMode: DisplayMode? = nil, status: Status,
                 blockers: [String] = [], warnings: [String] = []) {
        self.savedDisplay = savedDisplay
        self.connectedDisplayID = connectedDisplayID
        self.resolvedMode = resolvedMode
        self.status = status
        self.blockers = blockers
        self.warnings = warnings
    }
}
