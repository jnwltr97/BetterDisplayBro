import AppKit
import Combine
import ColorSync
import CoreGraphics
import BetterDisplayBroCore
import Foundation

/// Owns the live macOS display state. No hardware settings are changed at launch.
@MainActor
final class DisplayController: ObservableObject {
    @Published var displays: [DisplayInfo] = []
    @Published var selectedDisplayID: UInt32?
    @Published var scenes: [DisplayScene] = []
    let hardwareWriteGate = DisplayHardwareWriteGate()
    @Published var pendingChange: PendingDisplayChange? {
        willSet { hardwareWriteGate.setPreviewBlocked(newValue != nil || scalingSetupInProgress) }
    }
    @Published var statusMessage: String?
    @Published var errorMessage: String?
    @Published private(set) var scalingSetupInProgress = false {
        willSet { hardwareWriteGate.setPreviewBlocked(newValue || pendingChange != nil) }
    }

    var selectedDisplay: DisplayInfo? { displays.first { $0.id == selectedDisplayID } }
    var canModifyDisplayConfiguration: Bool { !isShuttingDown && !scalingSetupInProgress && pendingChange == nil }
    let isDemo: Bool
    let connectionColors: ConnectionColorController
    lazy var preferences = DisplayPreferences(defaults: isDemo ? nil : .standard)

    private let sceneStore = SceneStore()
    private var persistedScenes: [DisplayScene] = []
    private var sceneLoadFailed = false
    private var screenObserver: AnyCancellable?
    private var lifecycleObservers: [AnyCancellable] = []
    private var displayRecoveryTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var rollback: DisplaySnapshot?
    private var preview: DisplayPreviewTransaction<UUID>?
    private let now: () -> ContinuousClock.Instant
    private let demoConfiguration: DemoDisplayConfiguration
    private var reviewedLayout: [String: PreviewDisplayLayout]?
    private var requested: [String: RequestedDisplayState] = [:]
    private var hasDiscoveredDisplays = false
    private static let previewSeconds = 15
    private var nativeModes: [UInt32: [Int32: CGDisplayMode]] = [:]
    private var originalGamma: [String: GammaTable] = [:]
    private var colorValues: [String: ColorValues] = [:]
    private var pendingColorRestores: Set<String> = []
    private var demoMirrorSources: [UInt32: UInt32] = [:]
    private var demoOrigins: [UInt32: CGPoint] = [:]
    private var isShuttingDown = false

    init(demo: Bool = false, now: @escaping () -> ContinuousClock.Instant = { ContinuousClock().now },
         demoConfiguration: DemoDisplayConfiguration = DemoDisplayConfiguration()) {
        isDemo = demo
        self.now = now
        self.demoConfiguration = demoConfiguration
        connectionColors = ConnectionColorController(backend: demo ? DemoConnectionColorBackend() : NativeConnectionColorBackend())
        connectionColors.onPendingChange = { [weak self] pending in self?.pendingChange = pending }
        connectionColors.onError = { [weak self] message in self?.errorMessage = message }
        connectionColors.onStatus = { [weak self] message in self?.statusMessage = message }
        if !demo {
            do { scenes = try sceneStore.load(); persistedScenes = scenes }
            catch {
                sceneLoadFailed = true
                errorMessage = "Saved scenes could not be read: \(error.localizedDescription) Your existing file is preserved; repair it before saving new scenes."
            }
        }
        refresh()
        if demo {
            var x = 0
            for display in displays {
                demoOrigins[display.id] = CGPoint(x: x, y: 0)
                x += display.pointWidth
            }
        }
        if !demo {
            screenObserver = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, !self.isShuttingDown else { return }
                        self.scheduleDisplayRecovery()
                    }
                }
            for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
                lifecycleObservers.append(NSWorkspace.shared.notificationCenter.publisher(for: name)
                    .receive(on: RunLoop.main)
                    .sink { [weak self] _ in
                        Task { @MainActor [weak self] in self?.scheduleDisplayRecovery() }
                    })
            }
            for name in [kColorSyncDeviceProfilesNotification, kColorSyncDisplayDeviceProfilesNotification] {
                let notification = Notification.Name(name!.takeUnretainedValue() as String)
                lifecycleObservers.append(DistributedNotificationCenter.default().publisher(for: notification)
                    .receive(on: RunLoop.main)
                    .sink { [weak self] _ in
                        Task { @MainActor [weak self] in self?.colorProfilesChanged() }
                    })
            }
        }
    }

    /// WindowServer and ColorSync may settle after the initial wake/connect
    /// notification. Retry briefly, always resolving identities before writes.
    private func scheduleDisplayRecovery() {
        guard !isShuttingDown else { return }
        displayRecoveryTask?.cancel()
        displayRecoveryTask = Task { @MainActor [weak self] in
            for delay in [0, 300, 900, 1800] {
                if delay > 0 {
                    do { try await Task.sleep(for: .milliseconds(delay)) }
                    catch { return }
                }
                guard let self, !self.isShuttingDown, !Task.isCancelled else { return }
                if self.refreshDisplayState() { self.retryConnectedColorRestores(); self.reapplyColors() }
            }
        }
    }

    func colorProfilesChanged() {
        guard !isShuttingDown else { return }
        // A table captured under one ICC profile is not a baseline for another.
        // Ask ColorSync to restore the active profiles instead of replaying it.
        if discardGammaAdjustments() {
            statusMessage = "Color profiles changed. Software brightness and warmth were reset to the current macOS profiles."
        }
        if preview?.isActive == true, requested.values.contains(where: { $0.colors.map { $0 != .neutral } == true }) {
            failPreview("The color profile changed before the scene’s software colors could be confirmed.")
        }
        scheduleDisplayRecovery()
    }

    func refresh() { if refreshDisplayState() { retryConnectedColorRestores() } }

    private func refreshDisplayState() -> Bool {
        if isDemo {
            if displays.isEmpty { displays = Self.demoDisplays }
            if selectedDisplayID == nil { selectedDisplayID = displays.first?.id }
            connectionColors.refresh(displayUUIDs: displays.map(\.uuid))
            return true
        }
        guard let ids = onlineDisplayIDs() else { return false }
        let colorSafety = DisplayColorSafety.inspect(displayIDs: ids)
        if colorSafety != .available, !ids.isEmpty { _ = discardGammaAdjustments() }
        let previous = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0) })
        nativeModes = [:]
        displays = ids.compactMap { id in
            guard let current = CGDisplayCopyDisplayMode(id) else { return nil }
            let screen = NSScreen.screens.first { screenID($0) == id }
            let uuid = displayUUID(id)
            let values = colorValues[uuid] ?? ColorValues(brightness: 1, warmth: 0)
            let available = (CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]) ?? [current]
            var modeLookup: [Int32: CGDisplayMode] = [:]
            for mode in available where mode.isUsableForDesktopGUI() {
                modeLookup[mode.ioDisplayModeID] = mode
            }
            modeLookup[current.ioDisplayModeID] = current
            nativeModes[id] = modeLookup
            let modes = DisplayMode.deduplicated(modeLookup.values.map(Self.modeInfo), currentModeID: current.ioDisplayModeID).sorted {
                if $0.width != $1.width { return $0.width > $1.width }
                if $0.height != $1.height { return $0.height > $1.height }
                if $0.isHiDPI != $1.isHiDPI { return $0.isHiDPI }
                return $0.refreshRate > $1.refreshRate
            }
            let previousColorError = previous[id]?.uuid == uuid ? previous[id]?.colorError : nil
            let oldSafetyWarning = previousColorError == DisplayColorSafety.customProfile.explanation
                || previousColorError == DisplayColorSafety.unverifiedProfile.explanation
            let colorError = colorSafety.explanation ?? (uuid.isEmpty
                ? "macOS did not provide a stable display identity. Safe color control is unavailable for this display."
                : oldSafetyWarning ? nil : previousColorError)
            // Reading a transfer table is harmless and determines whether software
            // dimming is supported before the user touches a slider.
            let supportsColor = colorSafety == .available && !uuid.isEmpty
                && (originalGamma[uuid] != nil || GammaTable.read(id) != nil)
            return DisplayInfo(
                id: id, uuid: uuid,
                name: screen?.localizedName ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in display" : "External display \(id)"),
                isBuiltIn: CGDisplayIsBuiltin(id) != 0,
                isMain: CGDisplayIsMain(id) != 0,
                isMirrored: CGDisplayIsInMirrorSet(id) != 0,
                pointWidth: current.width, pointHeight: current.height,
                pixelWidth: current.pixelWidth, pixelHeight: current.pixelHeight,
                refreshRate: current.refreshRate, currentModeID: current.ioDisplayModeID,
                modes: modes, brightness: values.brightness, warmth: values.warmth,
                colorSupported: supportsColor, colorError: colorError,
                colorDepth: screen.map {
                    DisplayColorDepth(bitsPerSample: $0.depth.bitsPerSample,
                                      bitsPerPixel: $0.depth.bitsPerPixel)
                } ?? .unavailable
            )
        }.sorted {
            if $0.isMain != $1.isMain { return $0.isMain }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        selectedDisplayID = Self.updatedSelection(previous: selectedDisplayID.flatMap { previous[$0] },
                                                  connected: displays, initial: !hasDiscoveredDisplays)
        if !displays.isEmpty { hasDiscoveredDisplays = true }
        connectionColors.refresh(displayUUIDs: displays.map(\.uuid))
        return true
    }

    func setBrightness(_ displayID: UInt32, value: Double) {
        guard colorChangeAllowed(), value.isFinite, let display = liveDisplay(displayID) else { return }
        applyColor(displayID, brightness: min(1, max(0.15, value)), warmth: display.warmth)
    }

    func setWarmth(_ displayID: UInt32, value: Double) {
        guard colorChangeAllowed(), value.isFinite, let display = liveDisplay(displayID) else { return }
        applyColor(displayID, brightness: display.brightness, warmth: min(1, max(0, value)))
    }

    static func updatedSelection(previous: DisplayInfo?, connected: [DisplayInfo], initial: Bool) -> UInt32? {
        guard let previous else { return initial ? connected.first?.id : nil }
        let matches = connected.filter { !$0.uuid.isEmpty && $0.uuid == previous.uuid }
        return matches.count == 1 ? matches[0].id : nil
    }

    func applyMode(_ displayID: UInt32, modeID: Int32, expectedDisplayUUID: String? = nil, expectedMode: DisplayMode? = nil) {
        let chosenMode = displays.first { $0.id == displayID }?.modes.first { $0.id == modeID }
        guard canBeginChange(targets: [displayID]), let display = displays.first(where: { $0.id == displayID }) else { return }
        guard expectedDisplayUUID == nil || expectedDisplayUUID == display.uuid else {
            errorMessage = "The selected display was replaced. Choose the display and resolution again."
            return
        }
        guard let target = display.modes.first(where: { $0.id == modeID }), target == chosenMode,
              expectedMode == nil || expectedMode == target else {
            errorMessage = "That mode is no longer available. Refresh the displays and choose another mode."
            return
        }
        guard display.currentModeID != modeID else { return }
        guard let snapshot = captureSnapshot() else { return }
        performPreview(title: "Keep \(target.label) · \(target.refreshRateLabel) on \(preferences.title(for: display))?",
                       snapshot: snapshot, requested: [display.uuid: RequestedDisplayState(mode: target)]) {
            if isDemo {
                updateDemoMode(displayID, mode: target)
                return true
            }
            guard let mode = nativeModes[displayID]?[modeID],
                  configure({ CGConfigureDisplayWithDisplayMode($0, displayID, mode, nil) }),
                  refreshDisplayState() else { return false }
            guard let result = displays.first(where: { $0.uuid == display.uuid }),
                  result.currentModeID == target.id else {
                errorMessage = "macOS did not activate the selected mode on the original display."
                return false
            }
            return true
        }
    }

    func restoreColors() {
        errorMessage = nil
        let hadPreview = pendingChange != nil
        if pendingChange != nil { revertChanges() }
        guard pendingChange == nil else { return }
        let managed = Set(colorValues.filter { $0.value != .neutral }.keys).union(originalGamma.keys)
        pendingColorRestores.formUnion(managed)
        for uuid in managed { colorValues[uuid] = .neutral }
        for display in displays { _ = restoreDisplayColors(display.id) }
        if errorMessage == nil {
            let result = pendingColorRestores.isEmpty ? "Display colors restored." : "Connected display colors restored. Disconnected displays will reset when they return."
            statusMessage = hadPreview ? "Preview reverted. " + result : result
        }
    }

    func restoreColors(_ displayID: UInt32) {
        errorMessage = nil
        let hadPreview = pendingChange != nil
        if pendingChange != nil { revertChanges() }
        guard pendingChange == nil else { return }
        if restoreDisplayColors(displayID) {
            statusMessage = hadPreview ? "Preview reverted. Selected display colors restored." : "Selected display colors restored."
        }
    }

    private func retryConnectedColorRestores() {
        for display in displays where pendingColorRestores.contains(display.uuid) {
            _ = restoreDisplayColors(display.id)
        }
    }

    @discardableResult
    private func restoreDisplayColors(_ displayID: UInt32) -> Bool {
        guard let index = displays.firstIndex(where: { $0.id == displayID }) else { return false }
        let uuid = displays[index].uuid
        guard displays.filter({ $0.uuid == uuid }).count == 1 else {
            errorMessage = "The display identity is ambiguous. Reconnect the affected screens before restoring their colors."
            return false
        }
        guard isDemo || (CGDisplayIsOnline(displayID) != 0 && displayUUID(displayID) == uuid) else {
            errorMessage = "That display disconnected. Refresh and try again."
            return false
        }
        if !isDemo, let table = originalGamma[uuid] {
            // An unsafe profile transition is recovered by ColorSync, never by
            // writing a stale table captured under the previous profile.
            if !gammaWriteAllowed() { return originalGamma[uuid] == nil }
            if GammaTable.read(displayID).map(table.matches) != true {
                let result = table.apply(displayID)
                guard result == .success else {
                    errorMessage = systemError("Restore display colors", result)
                    return false
                }
                guard GammaTable.read(displayID).map(table.matches) == true else {
                    errorMessage = "macOS did not confirm the original color table on \(displays[index].name). Try restoring its colors again."
                    return false
                }
            }
            originalGamma.removeValue(forKey: uuid)
        } else if isDemo, !demoConfiguration.acceptColorRestore(displays[index]) {
            errorMessage = "The original color table on \(displays[index].name) could not be verified. Try restoring its colors again."
            return false
        }
        colorValues[displays[index].uuid] = ColorValues(brightness: 1, warmth: 0)
        displays[index].brightness = 1
        displays[index].warmth = 0
        displays[index].colorError = nil
        pendingColorRestores.remove(uuid)
        return true
    }

    func keepChanges() {
        if connectionColors.hasPending { connectionColors.keep(); return }
        guard pendingChange != nil else { return }
        guard preview?.isActive == true else {
            errorMessage = "The previous restoration did not finish. Try Revert again before keeping another change."
            return
        }
        guard updatePreviewTime() else { return }
        guard let current = captureSnapshot(), let reviewedLayout, current.layout == reviewedLayout,
              matchesRequest(current) else {
            failPreview("The connected displays or their settings changed during the preview.")
            return
        }
        guard updatePreviewTime() else { return }
        let committed: Bool
        if isDemo {
            demoConfiguration.prepareCommit(self)
            committed = commitPreparedConfiguration(connections: current.connections, confirming: true, cancel: {}) {
                demoConfiguration.commit()
                return true
            }
        } else {
            committed = applySnapshotConfiguration(current, allowPartial: false)
        }
        guard updatePreviewTime() else { return }
        guard committed, let readback = captureSnapshot(), readback.layout == reviewedLayout, matchesRequest(readback) else {
            failPreview(errorMessage ?? "macOS could not verify the confirmed display configuration.")
            return
        }
        guard updatePreviewTime() else { return }
        if let token = preview?.token { _ = preview?.confirm(token: token) }
        cancelCountdown()
        statusMessage = isDemo ? "Demo changes kept." : "Display changes kept for this login session."
    }

    func revertChanges() {
        if connectionColors.hasPending { connectionColors.revert(); return }
        _ = restorePreview()
    }

    func applyConnectionColorMode(_ displayID: UInt32, modeID: String) {
        guard canBeginChange(targets: [displayID]), let display = liveDisplay(displayID) else { return }
        guard let reservation = hardwareWriteGate.reserveConfiguration() else { errorMessage = Self.busyHardware; return }
        defer { reservation.release() }
        connectionColors.apply(displayUUID: display.uuid, targetID: modeID, displayName: preferences.title(for: display))
    }

    func refreshConnectionColorModes() {
        connectionColors.refresh(displayUUIDs: displays.map(\.uuid))
    }

    private func restorePreview() -> Bool {
        guard let snapshot = rollback else { return pendingChange == nil }
        countdownTask?.cancel()
        countdownTask = nil
        _ = preview?.revert()
        let restored: Bool
        if isDemo {
            var restoreModes: [UInt32: DisplayMode] = [:]
            var colorsRestored = true
            let targets = snapshot.restorationTargets(in: displays.map { ($0.id, $0.uuid) }) { uuid, id in
                guard let display = displays.first(where: { $0.id == id }), let layout = snapshot.layout[uuid],
                      let mode = display.modes.first(where: { modeMatches($0, layout.mode) }) else { return false }
                restoreModes[id] = mode
                return true
            }
            for saved in snapshot.demoDisplays {
                guard let id = targets[saved.uuid], let mode = restoreModes[id],
                      let index = displays.firstIndex(where: { $0.id == id }) else { continue }
                updateDemoMode(id, mode: mode)
                displays[index].isMain = saved.isMain
                if demoConfiguration.acceptColorRestore(displays[index]) {
                    displays[index].brightness = saved.brightness
                    displays[index].warmth = saved.warmth
                    colorValues[saved.uuid] = snapshot.colors[saved.uuid]
                } else {
                    colorsRestored = false
                    errorMessage = "The restored colors on \(saved.name) could not be verified."
                }
                demoOrigins[id] = snapshot.demoOrigins[saved.id]
                demoMirrorSources[id] = snapshot.layout[saved.uuid]?.mirrorSource.flatMap { targets[$0] }
            }
            updateDemoMirrorFlags()
            restored = targets.count == snapshot.colors.count && colorsRestored
            if targets.count != snapshot.colors.count { errorMessage = Self.incompleteRestore }
        } else {
            let layoutRestored = applySnapshotConfiguration(snapshot, allowPartial: true)
            let configurationError = errorMessage
            let refreshed = refreshDisplayState()
            var colorsRestored = refreshed
            // Configuration/refresh can discover a profile transition and
            // neutralize the retained snapshot while restoration is underway.
            for (uuid, values) in (rollback?.colors ?? snapshot.colors) where refreshed {
                let matches = displays.filter { $0.uuid == uuid }
                if matches.count == 1 {
                    colorsRestored = applyColor(matches[0].id, brightness: values.brightness, warmth: values.warmth,
                                                verifyReadback: true) && colorsRestored
                } else {
                    colorsRestored = false
                    errorMessage = Self.incompleteRestore
                }
            }
            restored = layoutRestored && colorsRestored
            if !layoutRestored { errorMessage = configurationError }
        }
        guard restored else {
            statusMessage = nil
            let involved = snapshot.demoDisplays.filter { requested[$0.uuid] != nil }.map { preferences.title(for: $0) }
            pendingChange = PendingDisplayChange(title: "Retry restoration for \(Self.targetSummary(involved)).", secondsRemaining: 0,
                                                 isRestorationRequired: true)
            return false
        }
        cancelCountdown()
        errorMessage = nil
        statusMessage = "Previous display settings restored."
        return true
    }

    private static let incompleteRestore = "Reconnect the original displays and wait for their saved modes to become available, then try Revert again."

    private func failPreview(_ reason: String) {
        let restored = restorePreview()
        errorMessage = restored ? reason + " Previous settings restored." : reason + " " + (errorMessage ?? Self.incompleteRestore)
    }

    /// Startup migration can preserve an unreadable or unmoved legacy store.
    /// Keep the same write barrier as a load failure until the next launch.
    func blockScenePersistence(reason: String) {
        sceneLoadFailed = true
        errorMessage = reason
    }

    @discardableResult
    func saveScene(name: String) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            errorMessage = "Give your scene a name."
            return false
        }
        guard !displays.isEmpty else { errorMessage = "Connect a display before saving a scene."; return false }
        guard let snapshot = captureSnapshot() else { return false }
        let scene = DisplayScene(id: UUID(), name: String(cleanName.prefix(80)), createdAt: Date(), displays: displays.map { display in
            let configuration = snapshot.configurations.first { $0.uuid == display.uuid }
            let origin = configuration?.origin ?? demoOrigins[display.id] ?? CGPoint.zero
            let sourceUUID = configuration?.mirrorSourceUUID ?? demoMirrorSources[display.id].flatMap { id in displays.first { $0.id == id }?.uuid }
            return SceneDisplay(uuid: display.uuid, name: display.name,
                         mode: snapshot.layout[display.uuid]?.mode,
                         brightness: display.brightness, warmth: display.warmth,
                         layout: SceneLayout(x: Int32(clamping: Int(origin.x)), y: Int32(clamping: Int(origin.y)),
                                             mirrorSourceUUID: sourceUUID))
        })
        scenes.append(scene)
        if persistScenes() { errorMessage = nil; statusMessage = "Saved “\(scene.name)”."; return true }
        scenes.removeAll { $0.id == scene.id }
        return false
    }

    /// Uses the last discovered state without refreshing, writing colors, or
    /// changing status. Views can assess scenes without starting an operation.
    func sceneReadiness(_ scene: DisplayScene) -> SceneReadiness {
        var currentMirrorSources: [String: String] = [:]
        for display in displays {
            if let sourceID = mirrorSourceID(display.id), let source = displays.first(where: { $0.id == sourceID }) {
                currentMirrorSources[display.uuid] = source.uuid
            }
        }
        return SceneReadiness(scene: scene, connected: displays, currentMirrorSources: currentMirrorSources)
    }

    func applyScene(_ scene: DisplayScene) {
        guard canBeginChange() else { return }
        // Refresh first, then use the same preflight shown in the studio. A
        // cached Ready label never authorizes writes after a monitor changes.
        let readiness = sceneReadiness(scene)
        guard readiness.canApply else {
            errorMessage = "\(readiness.blockers.joined(separator: " ")) No scene settings were applied."
            return
        }
        let matched = scene.displays.compactMap { saved -> (SceneDisplay, DisplayInfo)? in
            guard let display = saved.resolve(in: displays) else { return nil }
            return (saved, display)
        }
        guard let snapshot = captureSnapshot() else { return }
        // Reject unsafe saved colors before applying even the scene's layout.
        // A neutral scene is allowed because it does not require gamma writes.
        if !isDemo, matched.contains(where: { $0.0.brightness != 1 || $0.0.warmth != 0 }), !gammaWriteAllowed() { return }
        var expected: [String: RequestedDisplayState] = [:]
        for (saved, display) in matched {
            let colors = ColorValues(brightness: saved.brightness, warmth: saved.warmth)
            var state = RequestedDisplayState(mode: resolvedMode(saved.mode, in: display), colors: colors)
            if colors == .neutral { state.neutralTable = originalGamma[display.uuid] }
            if let layout = saved.layout {
                state.mirror = layout.mirrorSourceUUID.map(RequestedMirror.source) ?? .extended
                if layout.mirrorSourceUUID == nil {
                    state.origin = CGPoint(x: Int(layout.x), y: Int(layout.y))
                    if state.origin == .zero { state.isMain = true }
                }
            }
            expected[display.uuid] = state
        }
        let targets = Self.targetSummary(matched.map { preferences.title(for: $0.1) })
        let applied = performPreview(title: "Keep “\(scene.name)” on \(targets)?", snapshot: snapshot, requested: expected) {
            var colorsApplied = true
            if isDemo {
                for (saved, display) in matched {
                    if let mode = resolvedMode(saved.mode, in: display) { updateDemoMode(display.id, mode: mode) }
                    colorsApplied = applyColor(display.id, brightness: saved.brightness, warmth: saved.warmth) && colorsApplied
                    if let layout = saved.layout {
                        demoOrigins[display.id] = demoConfiguration.resolveOrigin(CGPoint(x: Int(layout.x), y: Int(layout.y)))
                        demoMirrorSources[display.id] = layout.mirrorSourceUUID.flatMap { uuid in displays.first { $0.uuid == uuid }?.id }
                    }
                }
                updateDemoMirrorFlags()
                if let primary = expected.first(where: { $0.value.isMain == true })?.key {
                    for index in displays.indices { displays[index].isMain = displays[index].uuid == primary }
                }
            } else {
                var changes: [(UInt32, CGDisplayMode)] = []
                for (saved, display) in matched {
                    guard let mode = resolvedMode(saved.mode, in: display), let native = nativeModes[display.id]?[mode.id] else {
                        if saved.mode != nil {
                            errorMessage = "A saved resolution for \(display.name) is unavailable. No scene settings were applied."
                            return false
                        }
                        continue
                    }
                    changes.append((display.id, native))
                }
                if !changes.isEmpty || matched.contains(where: { $0.0.layout != nil }) {
                    guard configure({ config in
                        for (saved, display) in matched where saved.layout != nil {
                            let result = CGConfigureDisplayMirrorOfDisplay(config, display.id, kCGNullDirectDisplay)
                            if result != .success { return result }
                        }
                        for (id, mode) in changes {
                            let result = CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
                            if result != .success { return result }
                        }
                        for (saved, display) in matched {
                            guard let layout = saved.layout else { continue }
                            if let uuid = layout.mirrorSourceUUID,
                               let source = self.displays.first(where: { $0.uuid == uuid }), source.id != display.id {
                                let result = CGConfigureDisplayMirrorOfDisplay(config, display.id, source.id)
                                if result != .success { return result }
                            } else {
                                let result = CGConfigureDisplayOrigin(config, display.id, layout.x, layout.y)
                                if result != .success { return result }
                            }
                        }
                        return .success
                    }) else { return false }
                }
                guard refreshDisplayState() else { return false }
                for (saved, _) in matched {
                    // Resolve again after WindowServer commits; runtime IDs can
                    // change when a mirror set is rebuilt.
                    guard let connected = saved.resolve(in: displays) else { colorsApplied = false; continue }
                    colorsApplied = applyColor(connected.id, brightness: saved.brightness, warmth: saved.warmth) && colorsApplied
                }
            }
            return colorsApplied
        }
        guard applied else { return }
        let missing = scene.displays.count - matched.count
        if missing > 0 { statusMessage = "Applied to connected displays; \(missing) saved display(s) are disconnected." }
    }

    func deleteScene(_ scene: DisplayScene) {
        let before = scenes
        scenes.removeAll { $0.id == scene.id }
        if !persistScenes() { scenes = before }
    }

    func setMainDisplay(_ displayID: UInt32) {
        guard canBeginChange(targets: [displayID]), let display = displays.first(where: { $0.id == displayID }), !display.isMain else { return }
        guard !display.isMirrored else { errorMessage = "Turn off mirroring before changing the main display."; return }
        guard let snapshot = captureSnapshot() else { return }
        performPreview(title: "Keep \(preferences.title(for: display)) as the main display?", snapshot: snapshot,
                       requested: [display.uuid: RequestedDisplayState(origin: .zero, isMain: true)]) {
            if isDemo {
                let target = demoOrigins[displayID] ?? .zero
                for display in displays {
                    let origin = demoOrigins[display.id] ?? .zero
                    demoOrigins[display.id] = CGPoint(x: origin.x - target.x, y: origin.y - target.y)
                }
                for i in displays.indices { displays[i].isMain = displays[i].id == displayID }
            } else {
                let target = CGDisplayBounds(displayID).origin
                guard configure({ config in
                    for state in snapshot.configurations where state.mirrorSourceUUID == nil {
                        guard let x = self.displayCoordinate(state.origin.x - target.x),
                              let y = self.displayCoordinate(state.origin.y - target.y) else { return .illegalArgument }
                        let result = CGConfigureDisplayOrigin(config, state.id,
                                                              x, y)
                        if result != .success { return result }
                    }
                    return .success
                }) else { return false }
                return refreshDisplayState()
            }
            return true
        }
    }

    func moveDisplay(_ displayID: UInt32, placement: DisplayPlacement) {
        guard canBeginChange(targets: [displayID]), let display = displays.first(where: { $0.id == displayID }),
              let main = displays.first(where: { $0.isMain }), display.id != main.id else {
            if displays.count < 2 { errorMessage = "Connect a second display to arrange your desktop." }
            return
        }
        guard !display.isMirrored else { errorMessage = "Turn off mirroring before arranging this display."; return }
        guard let snapshot = captureSnapshot() else { return }
        guard let mainBounds = desktopBounds(for: main.id), let targetBounds = desktopBounds(for: displayID) else {
            errorMessage = "The current desktop bounds could not be verified."; return
        }
        let origin: CGPoint
        switch placement {
        case .left: origin = CGPoint(x: mainBounds.minX - targetBounds.width, y: mainBounds.minY)
        case .right: origin = CGPoint(x: mainBounds.maxX, y: mainBounds.minY)
        case .above: origin = CGPoint(x: mainBounds.minX, y: mainBounds.minY - targetBounds.height)
        case .below: origin = CGPoint(x: mainBounds.minX, y: mainBounds.maxY)
        }
        performPreview(title: "Keep the new position of \(preferences.title(for: display))?", snapshot: snapshot,
                       requested: [display.uuid: RequestedDisplayState(origin: origin, mirror: .extended)]) {
            if isDemo {
                demoOrigins[displayID] = demoConfiguration.resolveOrigin(origin)
            } else {
                guard let x = displayCoordinate(origin.x), let y = displayCoordinate(origin.y) else {
                    errorMessage = "That arrangement exceeds the desktop coordinate range."; return false
                }
                guard configure({ CGConfigureDisplayOrigin($0, displayID, x, y) }) else { return false }
                return refreshDisplayState()
            }
            return true
        }
    }

    func setMirroring(_ displayID: UInt32, enabled: Bool) {
        mirrorDisplay(displayID, to: enabled ? displays.first(where: \.isMain)?.id : nil)
    }

    func mirrorDisplay(_ displayID: UInt32, to sourceID: UInt32?) {
        let targets = [displayID, sourceID].compactMap { $0 }
        guard canBeginChange(targets: targets), let display = displays.first(where: { $0.id == displayID }) else { return }
        guard displays.count > 1 else { errorMessage = "Connect a second display to use mirroring."; return }
        if let sourceID {
            guard sourceID != displayID, displays.contains(where: { $0.id == sourceID }) else {
                errorMessage = "Choose another connected display as the mirror source."; return
            }
            var visited: Set<UInt32> = [displayID]
            var cursor: UInt32? = sourceID
            while let next = cursor {
                guard visited.insert(next).inserted else {
                    errorMessage = "That mirror relationship would form a loop. Turn off the existing mirror relationship first."
                    return
                }
                cursor = mirrorSourceID(next)
            }
        } else if !display.isMirrored { return }
        guard let snapshot = captureSnapshot() else { return }
        let source = sourceID.flatMap { id in displays.first { $0.id == id } }
        var expected = [display.uuid: RequestedDisplayState(mirror: source.map { .source($0.uuid) } ?? .extended)]
        if source == nil {
            for (uuid, layout) in snapshot.layout where layout.mirrorSource == display.uuid {
                expected[uuid] = RequestedDisplayState(mirror: .extended)
            }
        }
        let title = source.map { "Keep \(preferences.title(for: display)) mirroring \(preferences.title(for: $0))?" }
            ?? "Keep mirroring off for \(preferences.title(for: display))?"
        performPreview(title: title, snapshot: snapshot, requested: expected) {
            if isDemo {
                if sourceID == nil {
                    demoMirrorSources = demoMirrorSources.filter { $0.value != displayID }
                }
                demoMirrorSources[displayID] = sourceID
                updateDemoMirrorFlags()
            } else {
                let master = sourceID ?? kCGNullDirectDisplay
                guard configure({ config in
                    if sourceID == nil {
                        for state in snapshot.configurations where state.mirrorSourceUUID == display.uuid {
                            let result = CGConfigureDisplayMirrorOfDisplay(config, state.id, kCGNullDirectDisplay)
                            if result != .success { return result }
                        }
                    }
                    return CGConfigureDisplayMirrorOfDisplay(config, displayID, master)
                }) else { return false }
                return refreshDisplayState()
            }
            return true
        }
    }

    func prepareForTermination() -> Bool {
        if scalingSetupInProgress {
            errorMessage = "Finish the administrator scaling setup before quitting."
            return false
        }
        if pendingChange != nil { revertChanges() }
        guard pendingChange == nil else { return false }
        guard !managedColorTargets.isEmpty else { return true }
        if !isDemo {
            guard refreshDisplayState(), let ids = onlineDisplayIDs() else { return false }
            let managed = managedColorTargets
            for id in ids {
                let uuid = displayUUID(id)
                guard managed.contains(uuid) else { continue }
                guard displays.contains(where: { $0.id == id && $0.uuid == uuid }) else {
                    errorMessage = "A display is reconnecting. Wait for its color table to become available, then try quitting again."
                    return false
                }
            }
        }
        let managed = managedColorTargets
        let missing = managed.subtracting(displays.map(\.uuid))
        for uuid in missing {
            pendingColorRestores.insert(uuid)
            colorValues[uuid] = .neutral
        }
        for display in displays where managed.contains(display.uuid) {
            guard restoreDisplayColors(display.id) else { return false }
        }
        guard pendingColorRestores.isEmpty else {
            errorMessage = "Reconnect the display with pending color changes so BetterDisplayBro can restore its original colors before quitting."
            return false
        }
        return true
    }

    private var managedColorTargets: Set<String> {
        Set(originalGamma.keys).union(pendingColorRestores).union(colorValues.filter { $0.value != .neutral }.keys)
    }

    @discardableResult
    func shutdown() -> Bool {
        guard !isShuttingDown else { return true }
        guard prepareForTermination() else { return false }
        isShuttingDown = true
        screenObserver = nil
        lifecycleObservers.removeAll()
        displayRecoveryTask?.cancel()
        displayRecoveryTask = nil
        connectionColors.shutdown()
        cancelCountdown()
        originalGamma.removeAll()
        return true
    }

    @discardableResult
    private func applyColor(_ id: UInt32, brightness: Double, warmth: Double, verifyReadback: Bool = false) -> Bool {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return false }
        let brightness = DisplayAdjustments.clampBrightness(brightness)
        let warmth = DisplayAdjustments.clampWarmth(warmth)
        if brightness == displays[index].brightness, warmth == displays[index].warmth,
           originalGamma[displays[index].uuid] == nil { return true }
        if brightness == 1 && warmth == 0 { return restoreDisplayColors(id) }
        if !isDemo {
            guard gammaWriteAllowed() else { return false }
            let uuid = displays[index].uuid
            guard CGDisplayIsOnline(id) != 0, displayUUID(id) == uuid else {
                errorMessage = "That display disconnected. Refresh and try again."
                return false
            }
            if originalGamma[uuid] == nil { originalGamma[uuid] = GammaTable.read(id) }
            guard let baseline = originalGamma[uuid] else {
                let message = "macOS does not expose software color control for this display."
                displays[index].colorSupported = false
                displays[index].colorError = message
                errorMessage = message
                return false
            }
            let desired = baseline.adjusted(brightness: brightness, warmth: warmth)
            let result = desired.apply(id)
            guard result == .success else {
                let message = systemError("Adjust software colors", result)
                displays[index].colorError = message
                errorMessage = message
                return false
            }
            if verifyReadback && GammaTable.read(id).map(desired.matches) != true {
                errorMessage = "macOS did not confirm the restored colors on \(displays[index].name). Try restoring again."
                return false
            }
        }
        displays[index].brightness = brightness
        displays[index].warmth = warmth
        displays[index].colorError = nil
        colorValues[displays[index].uuid] = ColorValues(brightness: brightness, warmth: warmth)
        pendingColorRestores.remove(displays[index].uuid)
        return true
    }

    /// Do not issue a gamma-table write while any display has a custom or
    /// unverifiable profile. The macOS failure can affect a different display.
    private func gammaWriteAllowed() -> Bool {
        guard !isDemo else { return true }
        let safety = DisplayColorSafety.inspectConnectedDisplays()
        guard safety == .available else {
            _ = discardGammaAdjustments()
            for index in displays.indices {
                displays[index].colorSupported = false
                displays[index].colorError = safety.explanation
            }
            errorMessage = safety.explanation
            return false
        }
        return true
    }

    @discardableResult
    private func discardGammaAdjustments() -> Bool {
        // A pending preview still owns its mode/layout rollback, but its colors
        // were captured under the invalidated profile and must stay neutral.
        if var snapshot = rollback {
            snapshot.colors = snapshot.colors.mapValues { _ in ColorValues(brightness: 1, warmth: 0) }
            for index in snapshot.demoDisplays.indices {
                snapshot.demoDisplays[index].brightness = 1
                snapshot.demoDisplays[index].warmth = 0
            }
            rollback = snapshot
        }
        let hadAdjustments = !originalGamma.isEmpty
            || colorValues.values.contains(where: { $0.brightness != 1 || $0.warmth != 0 })
        guard hadAdjustments else { return false }
        if !isDemo { CGDisplayRestoreColorSyncSettings() }
        originalGamma.removeAll()
        colorValues.removeAll()
        pendingColorRestores.removeAll()
        for index in displays.indices {
            displays[index].brightness = 1
            displays[index].warmth = 0
        }
        return true
    }

    private func canBeginChange(targets: [UInt32] = []) -> Bool {
        guard !scalingSetupInProgress else {
            errorMessage = "Finish the administrator scaling setup before previewing display changes."
            return false
        }
        guard !isShuttingDown else { return false }
        guard pendingChange == nil else {
            errorMessage = "Keep or revert the pending display change before making another."
            return false
        }
        errorMessage = nil
        statusMessage = nil
        let previous = targets.compactMap { id in displays.first { $0.id == id } }
        guard refreshDisplayState() else { return false }
        guard previous.count == targets.count, previous.allSatisfy({ old in
            !old.uuid.isEmpty && displays.contains { $0.id == old.id && $0.uuid == old.uuid }
        }) else {
            errorMessage = "The selected display connection changed. Select the display again."
            return false
        }
        return true
    }

    func beginScalingSetup() -> Bool {
        guard canBeginChange() else { return false }
        guard let reservation = hardwareWriteGate.reserveConfiguration() else { errorMessage = Self.busyHardware; return false }
        defer { reservation.release() }
        scalingSetupInProgress = true
        return true
    }

    func endScalingSetup() { scalingSetupInProgress = false }

    private func colorChangeAllowed() -> Bool {
        guard !isShuttingDown else { return false }
        guard !scalingSetupInProgress else {
            errorMessage = "Finish the administrator scaling setup before adjusting colors."
            return false
        }
        guard pendingChange == nil else {
            errorMessage = "Keep or revert the pending change before adjusting colors. Restore colors remains available."
            return false
        }
        return true
    }

    private func liveDisplay(_ id: UInt32) -> DisplayInfo? {
        guard let display = displays.first(where: { $0.id == id }) else { return nil }
        guard !display.uuid.isEmpty, displays.filter({ $0.uuid == display.uuid }).count == 1 else {
            errorMessage = "The display identity is ambiguous. Reconnect the affected screens and try again."
            return nil
        }
        guard isDemo || (CGDisplayIsOnline(id) != 0 && displayUUID(id) == display.uuid) else {
            errorMessage = "That display disconnected. Refresh and try again."
            refresh()
            return nil
        }
        return display
    }

    private static let busyHardware = "A monitor hardware write is finishing. Try again."

    private static func targetSummary(_ names: [String]) -> String {
        guard let first = names.first else { return "the original displays" }
        if names.count < 3 { return names.joined(separator: " and ") }
        return "\(first) and \(names.count - 1) other displays"
    }

    @discardableResult
    private func performPreview(title: String, snapshot: DisplaySnapshot, requested: [String: RequestedDisplayState],
                                changes: () -> Bool) -> Bool {
        guard let reservation = hardwareWriteGate.reserveConfiguration() else { errorMessage = Self.busyHardware; return false }
        defer { reservation.release() }
        let transaction = DisplayPreviewTransaction(title: title, originalState: UUID(), secondsRemaining: Self.previewSeconds)
        rollback = snapshot
        preview = transaction
        self.requested = requested
        pendingChange = PendingDisplayChange(title: title, secondsRemaining: transaction.secondsRemaining)
        guard changes() else {
            failPreview(errorMessage ?? "The display preview could not be applied.")
            return false
        }
        if isDemo { demoConfiguration.afterApply(self) }
        guard let applied = captureSnapshot(), applied.layout.keys == snapshot.layout.keys, matchesRequest(applied) else {
            failPreview("The displays did not report the requested settings. A saved position, mode, mirror relationship or color may be unavailable.")
            return false
        }
        reviewedLayout = applied.layout
        guard updatePreviewTime() else { return false }
        countdownTask?.cancel()
        countdownTask = Task { @MainActor [weak self] in
            while true {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard let self, !Task.isCancelled, self.preview?.token == transaction.token, self.updatePreviewTime() else { return }
            }
        }
        return true
    }

    // Native reads and configuration commits can block the main run loop. The
    // same monotonic deadline governs the timer, Keep and native readback.
    private func updatePreviewTime() -> Bool {
        guard let rollback, let current = preview, current.isActive else { return false }
        let elapsed = max(0, min(Self.previewSeconds, Int(rollback.capturedAt.duration(to: now()).components.seconds)))
        let remaining = Self.previewSeconds - elapsed
        if preview?.advance(token: current.token, elapsedSeconds: current.secondsRemaining - remaining) != nil {
            failPreview("The display preview expired.")
            return false
        }
        pendingChange = PendingDisplayChange(title: current.title, secondsRemaining: preview?.secondsRemaining ?? 0)
        return true
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        pendingChange = nil
        rollback = nil
        preview = nil
        reviewedLayout = nil
        requested.removeAll()
    }

    private func onlineDisplayIDs() -> [UInt32]? {
        var count: UInt32 = 0
        let countResult = CGGetOnlineDisplayList(0, nil, &count)
        guard countResult == .success else {
            errorMessage = systemError("Read connected displays", countResult)
            return nil
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let result = CGGetOnlineDisplayList(count, &ids, &count)
        guard result == .success, count <= ids.count else {
            errorMessage = systemError("Read connected displays", result)
            return nil
        }
        return Array(ids.prefix(Int(count)))
    }

    private func captureSnapshot() -> DisplaySnapshot? {
        guard !displays.contains(where: { $0.uuid.isEmpty }), Set(displays.map(\.uuid)).count == displays.count,
              Set(displays.map(\.id)).count == displays.count else {
            errorMessage = "The connected displays have ambiguous identities. A safe rollback cannot be saved."
            return nil
        }
        let configurations = isDemo ? [] : displays.compactMap { display -> DisplayConfiguration? in
            guard CGDisplayIsOnline(display.id) != 0, displayUUID(display.id) == display.uuid,
                  let mode = CGDisplayCopyDisplayMode(display.id) else { return nil }
            let origin = CGDisplayBounds(display.id).origin
            guard displayCoordinate(origin.x) != nil, displayCoordinate(origin.y) != nil else { return nil }
            let sourceID = CGDisplayMirrorsDisplay(display.id)
            let sourceUUID = sourceID == kCGNullDirectDisplay ? nil : displays.first { $0.id == sourceID }?.uuid
            guard sourceID == kCGNullDirectDisplay || sourceUUID != nil else { return nil }
            return DisplayConfiguration(id: display.id, uuid: display.uuid, mode: mode,
                                        origin: origin, mirrorSourceUUID: sourceUUID)
        }
        guard isDemo || (!configurations.isEmpty && configurations.count == displays.count
                          && onlineDisplayIDs().map { Set($0) } == Set(configurations.map(\.id))) else {
            errorMessage = "The connected displays changed before a safe rollback could be saved. Refresh and try again."
            return nil
        }
        var colors: [String: ColorValues] = [:]
        for display in displays { colors[display.uuid] = ColorValues(brightness: display.brightness, warmth: display.warmth) }
        var layout: [String: PreviewDisplayLayout] = [:]
        if isDemo {
            for display in displays {
                let source = demoMirrorSources[display.id].flatMap { id in displays.first { $0.id == id }?.uuid }
                let mode = DisplayMode(id: display.currentModeID, width: display.pointWidth, height: display.pointHeight,
                                       pixelWidth: display.pixelWidth, pixelHeight: display.pixelHeight, refreshRate: display.refreshRate)
                layout[display.uuid] = PreviewDisplayLayout(mode: mode, origin: demoOrigins[display.id] ?? .zero,
                                                           mirrorSource: source, isMain: display.isMain)
            }
        } else {
            for state in configurations {
                layout[state.uuid] = PreviewDisplayLayout(mode: Self.modeInfo(state.mode), origin: state.origin,
                                                          mirrorSource: state.mirrorSourceUUID, isMain: CGDisplayIsMain(state.id) != 0)
            }
        }
        return DisplaySnapshot(capturedAt: now(), layout: layout, configurations: configurations, colors: colors,
                               demoDisplays: displays, demoMirrorSources: demoMirrorSources, demoOrigins: demoOrigins)
    }

    private func applySnapshotConfiguration(_ snapshot: DisplaySnapshot, allowPartial: Bool) -> Bool {
        guard let ids = onlineDisplayIDs() else { return false }
        guard Set(ids).count == ids.count else { errorMessage = Self.incompleteRestore; return false }
        let connections = Dictionary(uniqueKeysWithValues: ids.map { ($0, displayUUID($0)) })
        var restoreModes: [UInt32: CGDisplayMode] = [:]
        let targets = snapshot.restorationTargets(in: connections.map { ($0.key, $0.value) }) { uuid, id in
            guard let state = snapshot.configurations.first(where: { $0.uuid == uuid }) else { return false }
            var available = (CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]) ?? []
            if let current = CGDisplayCopyDisplayMode(id) { available.append(current) }
            let saved = Self.modeInfo(state.mode)
            let matches = available.filter { modeMatches(Self.modeInfo($0), saved) }
            let original = id == state.id ? matches.first { $0.ioDisplayModeID == state.mode.ioDisplayModeID } : nil
            guard let mode = original ?? matches.min(by: { abs($0.refreshRate - saved.refreshRate) < abs($1.refreshRate - saved.refreshRate) }) else {
                return false
            }
            restoreModes[id] = mode
            return true
        }
        let complete = targets.count == snapshot.configurations.count
        guard !targets.isEmpty, allowPartial || (complete && targets.count == ids.count) else {
            errorMessage = Self.incompleteRestore
            return false
        }
        let connected = snapshot.configurations.compactMap { state -> (DisplayConfiguration, UInt32)? in
            targets[state.uuid].map { (state, $0) }
        }
        // If the original main display is absent, the remaining displays use a
        // different origin. Restore their modes now and their positions on retry.
        let hasDesktopOrigin = connected.contains { $0.0.origin == .zero && $0.0.mirrorSourceUUID == nil }
        let applied = configure(option: .forSession, connections: connections, confirming: !allowPartial) { config in
            for (_, id) in connected {
                let result = CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay)
                if result != .success { return result }
            }
            for (state, id) in connected {
                guard let mode = restoreModes[id] else { return .illegalArgument }
                let modeResult = CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
                if modeResult != .success { return modeResult }
                if state.mirrorSourceUUID == nil, hasDesktopOrigin {
                    let originResult = CGConfigureDisplayOrigin(config, id, Int32(state.origin.x), Int32(state.origin.y))
                    if originResult != .success { return originResult }
                }
            }
            for (state, id) in connected {
                guard let sourceUUID = state.mirrorSourceUUID else { continue }
                guard let source = targets[sourceUUID] else { return .illegalArgument }
                let result = CGConfigureDisplayMirrorOfDisplay(config, id, source)
                if result != .success { return result }
            }
            return .success
        }
        guard applied else { return false }
        guard complete else { errorMessage = Self.incompleteRestore; return false }
        for (state, id) in connected {
            guard displayUUID(id) == state.uuid, let mode = CGDisplayCopyDisplayMode(id),
                  modeMatches(Self.modeInfo(mode), Self.modeInfo(state.mode)),
                  snapshot.layout[state.uuid]?.isMain == (CGDisplayIsMain(id) != 0),
                  CGDisplayMirrorsDisplay(id) == (state.mirrorSourceUUID.flatMap { targets[$0] } ?? kCGNullDirectDisplay),
                  state.mirrorSourceUUID != nil || CGDisplayBounds(id).origin == state.origin else {
                errorMessage = "macOS has not confirmed the saved resolution or arrangement. Try Revert again after the displays settle."
                return false
            }
        }
        return true
    }

    private func matchesRequest(_ actual: DisplaySnapshot) -> Bool {
        for (uuid, expected) in requested {
            guard let state = actual.layout[uuid] else { return false }
            if let mode = expected.mode, !modeMatches(mode, state.mode) { return false }
            if let origin = expected.origin, state.origin != origin { return false }
            if let main = expected.isMain, state.isMain != main { return false }
            switch expected.mirror {
            case .extended where state.mirrorSource != nil: return false
            case .source(let source) where state.mirrorSource != source: return false
            default: break
            }
            if let colors = expected.colors {
                guard actual.colors[uuid] == colors else { return false }
                if !isDemo {
                    let baseline = colors == .neutral ? expected.neutralTable : originalGamma[uuid]
                    if colors != .neutral && baseline == nil { return false }
                    if let baseline {
                        guard let id = actual.configurations.first(where: { $0.uuid == uuid })?.id,
                              let readback = GammaTable.read(id),
                              baseline.adjusted(brightness: colors.brightness, warmth: colors.warmth).matches(readback) else { return false }
                    }
                }
            }
        }
        return true
    }

    private func connectionsMatch(_ expected: [UInt32: String]) -> Bool {
        if isDemo {
            return displays.count == expected.count && displays.allSatisfy { expected[$0.id] == $0.uuid }
        }
        guard let ids = onlineDisplayIDs(), ids.count == expected.count else { return false }
        return ids.allSatisfy { id in expected[id] == displayUUID(id) }
    }

    private func commitPreparedConfiguration(connections: [UInt32: String], confirming: Bool,
                                             cancel: () -> Void, commit: () -> Bool) -> Bool {
        if confirming {
            guard let current = captureSnapshot(), current.layout == reviewedLayout, matchesRequest(current) else {
                cancel()
                errorMessage = "The display settings changed while the confirmation was being prepared."
                return false
            }
        }
        guard connectionsMatch(connections) else {
            cancel()
            errorMessage = "A display connection changed before macOS could apply the configuration."
            return false
        }
        // Do not start rollback while a CGDisplayConfigRef is still open.
        // Nothing that can block belongs between this deadline check and commit.
        if confirming || preview?.isActive == true {
            guard let rollback, preview?.isActive == true,
                  now() < rollback.capturedAt.advanced(by: .seconds(Self.previewSeconds)) else {
                cancel()
                errorMessage = "The display preview expired."
                return false
            }
        }
        return commit()
    }

    private func configure(option: CGConfigureOption = .forAppOnly, connections: [UInt32: String]? = nil, confirming: Bool = false,
                           _ changes: (CGDisplayConfigRef) -> CGError) -> Bool {
        guard let expected = connections ?? rollback?.connections, connectionsMatch(expected) else {
            errorMessage = "The display connections changed before macOS could prepare the configuration."
            return false
        }
        var configuration: CGDisplayConfigRef?
        let beginResult = CGBeginDisplayConfiguration(&configuration)
        guard beginResult == .success, let configuration else {
            errorMessage = systemError("Begin display change", beginResult)
            return false
        }
        let changeResult = changes(configuration)
        guard changeResult == .success else {
            CGCancelDisplayConfiguration(configuration)
            errorMessage = systemError("Configure display", changeResult)
            return false
        }
        guard commitPreparedConfiguration(connections: expected, confirming: confirming,
                                          cancel: { _ = CGCancelDisplayConfiguration(configuration) }, commit: {
            let result = CGCompleteDisplayConfiguration(configuration, option)
            if result != .success { errorMessage = systemError("Apply display configuration", result) }
            return result == .success
        }) else { return false }
        reapplyColors()
        return true
    }

    private func reapplyColors() {
        guard !isDemo, !originalGamma.isEmpty, gammaWriteAllowed() else { return }
        for display in displays {
            guard !pendingColorRestores.contains(display.uuid),
                  CGDisplayIsOnline(display.id) != 0, displayUUID(display.id) == display.uuid,
                  let original = originalGamma[display.uuid], let values = colorValues[display.uuid] else { continue }
            let result = original.adjusted(brightness: values.brightness, warmth: values.warmth).apply(display.id)
            if result != .success { errorMessage = systemError("Restore software color adjustment after display change", result) }
        }
    }

    private func persistScenes() -> Bool {
        guard !sceneLoadFailed else {
            errorMessage = "The existing scene file could not be read and has been preserved. Repair it and reopen BetterDisplayBro before saving new scenes."
            return false
        }
        if isDemo { return true }
        do { try sceneStore.save(scenes, replacing: persistedScenes); persistedScenes = scenes; return true }
        catch { errorMessage = "The scene could not be saved: \(error.localizedDescription)"; return false }
    }

    private func resolvedMode(_ saved: DisplayMode?, in display: DisplayInfo) -> DisplayMode? {
        saved?.resolved(in: display.modes)
    }

    private func modeMatches(_ available: DisplayMode, _ saved: DisplayMode) -> Bool {
        // A rollback restores the original timing even when a runtime mode ID
        // was recycled for a nearby refresh variant such as 59.94 versus 60 Hz.
        available.width == saved.width && available.height == saved.height &&
            available.pixelWidth == saved.pixelWidth && available.pixelHeight == saved.pixelHeight &&
            abs(available.refreshRate - saved.refreshRate) < 0.001
    }

    private static func modeInfo(_ mode: CGDisplayMode) -> DisplayMode {
        DisplayMode(id: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                    pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight, refreshRate: mode.refreshRate)
    }

    private func screenID(_ screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// A mirror-set source is also marked mirrored by CoreGraphics. The actual
    /// source ID is the only reliable way to describe the selected relationship.
    func mirrorSourceID(_ displayID: UInt32) -> UInt32? {
        if isDemo { return demoMirrorSources[displayID] }
        let source = CGDisplayMirrorsDisplay(displayID)
        return source == kCGNullDirectDisplay ? nil : source
    }

    /// Read-only desktop geometry for the arrangement overview, including the
    /// isolated demo adapter. Never asks macOS to change the display layout.
    func desktopBounds(for displayID: UInt32) -> CGRect? {
        guard let display = displays.first(where: { $0.id == displayID }),
              display.pointWidth > 0, display.pointHeight > 0 else { return nil }
        if isDemo {
            let origin = demoOrigins[demoMirrorSources[displayID] ?? displayID] ?? .zero
            return CGRect(origin: origin, size: CGSize(width: display.pointWidth, height: display.pointHeight))
        }
        let bounds = CGDisplayBounds(displayID)
        guard bounds.origin.x.isFinite, bounds.origin.y.isFinite,
              bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return nil }
        return bounds
    }

    private func displayCoordinate(_ value: CGFloat) -> Int32? {
        guard value.isFinite, value >= CGFloat(Int32.min), value <= CGFloat(Int32.max) else { return nil }
        return Int32(value)
    }

    private func displayUUID(_ id: UInt32) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else {
            // Vendor/model/serial/runtime-ID combinations are not persistent
            // identities: identical serial-less monitors can recycle an ID.
            // An empty identity keeps discovery visible and makes writes fail
            // closed through liveDisplay/captureSnapshot instead of guessing.
            return ""
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func systemError(_ operation: String, _ error: CGError) -> String {
        let reason: String
        switch error {
        case .cannotComplete: reason = "macOS could not complete the request. The display or another app may be busy."
        case .notImplemented: reason = "This display does not support that operation."
        case .illegalArgument: reason = "The requested setting is no longer available."
        default: reason = "macOS returned display error \(error.rawValue)."
        }
        return "\(operation): \(reason)"
    }

    private func updateDemoMode(_ id: UInt32, mode: DisplayMode) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
        displays[index].currentModeID = mode.id
        displays[index].pointWidth = mode.width
        displays[index].pointHeight = mode.height
        displays[index].pixelWidth = mode.pixelWidth
        displays[index].pixelHeight = mode.pixelHeight
        displays[index].refreshRate = mode.refreshRate
    }

    private func updateDemoMirrorFlags() {
        let sources = Set(demoMirrorSources.values)
        for index in displays.indices {
            let id = displays[index].id
            displays[index].isMirrored = demoMirrorSources[id] != nil || sources.contains(id)
        }
    }

    private static var demoDisplays: [DisplayInfo] {
        let studioModes = [
            DisplayMode(id: 101, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshRate: 60),
            DisplayMode(id: 102, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60),
            DisplayMode(id: 103, width: 3008, height: 1692, pixelWidth: 6016, pixelHeight: 3384, refreshRate: 60),
            DisplayMode(id: 104, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 60),
            DisplayMode(id: 105, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshRate: 59.94),
            DisplayMode(id: 106, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshRate: 120),
            DisplayMode(id: 107, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshRate: 144),
            DisplayMode(id: 108, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 120),
            DisplayMode(id: 109, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 144),
            DisplayMode(id: 110, width: 3008, height: 1692, pixelWidth: 6016, pixelHeight: 3384, refreshRate: 120),
            DisplayMode(id: 111, width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 60)
        ]
        let builtInModes = [
            DisplayMode(id: 201, width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, refreshRate: 120),
            DisplayMode(id: 202, width: 1800, height: 1169, pixelWidth: 3600, pixelHeight: 2338, refreshRate: 120)
        ]
        return [
            DisplayInfo(id: 1, uuid: "demo-studio", name: "Studio monitor · Demo", isBuiltIn: false, isMain: true,
                        isMirrored: false, pointWidth: 2560, pointHeight: 1440, pixelWidth: 5120, pixelHeight: 2880,
                        refreshRate: 60, currentModeID: 101, modes: studioModes,
                        brightness: 0.85, warmth: 0, colorSupported: true, colorError: nil,
                        colorDepth: DisplayColorDepth(bitsPerSample: 10, bitsPerPixel: 30)),
            DisplayInfo(id: 2, uuid: "demo-built-in", name: "Built-in Liquid Retina · Demo", isBuiltIn: true, isMain: false,
                        isMirrored: false, pointWidth: 1512, pointHeight: 982, pixelWidth: 3024, pixelHeight: 1964,
                        refreshRate: 120, currentModeID: 201, modes: builtInModes,
                        brightness: 1, warmth: 0, colorSupported: true, colorError: nil,
                        colorDepth: DisplayColorDepth(bitsPerSample: 8, bitsPerPixel: 32))
        ]
    }
}

/// In-memory display transport hooks for testing OS adjustments and a slow commit preparation.
struct DemoDisplayConfiguration {
    var afterApply: (DisplayController) -> Void = { _ in }
    var resolveOrigin: (CGPoint) -> CGPoint = { $0 }
    var acceptColorRestore: (DisplayInfo) -> Bool = { _ in true }
    var prepareCommit: (DisplayController) -> Void = { _ in }
    var commit: () -> Void = {}
}

private struct ColorValues: Equatable {
    let brightness: Double
    let warmth: Double
    static let neutral = ColorValues(brightness: 1, warmth: 0)
}

private enum RequestedMirror {
    case extended
    case source(String)
}

private struct RequestedDisplayState {
    var mode: DisplayMode?
    var origin: CGPoint?
    var isMain: Bool?
    var mirror: RequestedMirror?
    var colors: ColorValues?
    var neutralTable: GammaTable?
}

private struct DisplayConfiguration {
    let id: UInt32
    let uuid: String
    let mode: CGDisplayMode
    let origin: CGPoint
    let mirrorSourceUUID: String?
}

private struct PreviewDisplayLayout: Equatable {
    let mode: DisplayMode
    let origin: CGPoint
    let mirrorSource: String?
    let isMain: Bool
}

private struct DisplaySnapshot {
    let capturedAt: ContinuousClock.Instant
    let layout: [String: PreviewDisplayLayout]
    let configurations: [DisplayConfiguration]
    var colors: [String: ColorValues]
    var demoDisplays: [DisplayInfo]
    let demoMirrorSources: [UInt32: UInt32]
    let demoOrigins: [UInt32: CGPoint]

    var connections: [UInt32: String] {
        Dictionary(uniqueKeysWithValues: demoDisplays.map { ($0.id, $0.uuid) })
    }

    // Leave newly connected displays, ambiguous identities, and mirrors whose
    // original source is missing alone. Other originals can be restored now.
    func restorationTargets(in online: [(id: UInt32, uuid: String)], hasMode: (String, UInt32) -> Bool) -> [String: UInt32] {
        let identities = Dictionary(grouping: online, by: \.uuid)
        var available: [String: UInt32] = [:]
        for uuid in layout.keys {
            guard let matches = identities[uuid], matches.count == 1, hasMode(uuid, matches[0].id) else { continue }
            available[uuid] = matches[0].id
        }
        var targets: [String: UInt32] = [:]
        for (uuid, id) in available {
            var source = layout[uuid]?.mirrorSource
            var visited: Set<String> = [uuid]
            while let current = source, available[current] != nil, visited.insert(current).inserted {
                source = layout[current]?.mirrorSource
            }
            if source == nil { targets[uuid] = id }
        }
        return targets
    }
}

private struct GammaTable {
    let red: [CGGammaValue]
    let green: [CGGammaValue]
    let blue: [CGGammaValue]

    static func read(_ id: UInt32) -> GammaTable? {
        let capacity = max(256, Int(CGDisplayGammaTableCapacity(id)))
        guard capacity <= 65_536 else { return nil }
        var red = [CGGammaValue](repeating: 0, count: capacity)
        var green = red
        var blue = red
        var count: UInt32 = 0
        let result = CGGetDisplayTransferByTable(id, UInt32(capacity), &red, &green, &blue, &count)
        guard result == .success, count > 0, count <= UInt32(capacity) else { return nil }
        let size = Int(count)
        return GammaTable(red: Array(red.prefix(size)), green: Array(green.prefix(size)), blue: Array(blue.prefix(size)))
    }

    func adjusted(brightness: Double, warmth: Double) -> GammaTable {
        let intensity = Float(brightness)
        let greenGain = Float(1 - warmth * 0.22)
        let blueGain = Float(1 - warmth * 0.58)
        return GammaTable(red: red.map { min(1, max(0, $0 * intensity)) },
                          green: green.map { min(1, max(0, $0 * intensity * greenGain)) },
                          blue: blue.map { min(1, max(0, $0 * intensity * blueGain)) })
    }

    func apply(_ id: UInt32) -> CGError {
        CGSetDisplayTransferByTable(id, UInt32(red.count), red, green, blue)
    }

    func matches(_ other: GammaTable) -> Bool {
        // An 8-bit LUT can quantize each requested transfer value by one step.
        func same(_ lhs: [CGGammaValue], _ rhs: [CGGammaValue]) -> Bool {
            lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { abs($0 - $1) <= 1.0 / 255.0 + 0.00001 }
        }
        return same(red, other.red) && same(green, other.green) && same(blue, other.blue)
    }
}
