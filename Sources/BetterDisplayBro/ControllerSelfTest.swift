import Foundation
import BetterDisplayBroCore

/// Exercises the production controller against its in-memory adapter. This flag
/// never invokes CoreGraphics writes, DDC, capture, or virtual-display creation.
@MainActor
enum ControllerSelfTest {
    static func run(_ controller: DisplayController) throws {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else {
                throw NSError(domain: "BetterDisplayBroSelfTest", code: checks + 1,
                              userInfo: [NSLocalizedDescriptionKey: message])
            }
            checks += 1
        }
        try check(controller.isDemo && controller.displays.count == 2, "Isolated adapter must expose two sample displays")
        let first = controller.displays[0]
        let second = controller.displays[1]
        try DisplayViewerIdentity.verify(expected: first.uuid, observed: first.uuid)
        let reusedID: Void? = try? DisplayViewerIdentity.verify(expected: first.uuid, observed: second.uuid)
        let disconnected: Void? = try? DisplayViewerIdentity.verify(expected: first.uuid, observed: nil)
        try check(reusedID == nil && disconnected == nil, "Viewer must reject a reused display ID or missing identity before capture")
        let ambiguous: Void? = try? DisplayViewerIdentity.verifyUnique(expected: first.uuid, displayID: first.id,
            online: [(first.id, first.uuid), (second.id, first.uuid)])
        try check(ambiguous == nil, "A viewer rejects two online displays reporting the same UUID")
        let frameIdentity = DisplayViewerFrameIdentity()
        var scans = 0
        for _ in 0..<60 { _ = frameIdentity.validate(generation: 1, canCache: true) { scans += 1 } }
        let duringChange = frameIdentity.validate(generation: nil, canCache: true) { scans += 1 }
        _ = frameIdentity.validate(generation: 2, canCache: true) { scans += 1 }
        try check(scans == 2 && duringChange == nil, "Stable viewer frames reuse the topology scan and drop frames during reconfiguration")
        _ = frameIdentity.validate(generation: 2, canCache: false) { scans += 1 }
        try check(scans == 3, "Viewer rechecks every frame when topology observation is unavailable")
        let originalBounds = controller.desktopBounds(for: second.id)
        try check(controller.desktopBounds(for: UInt32.max) == nil, "Arrangement map omits disconnected display IDs")
        controller.moveDisplay(second.id, placement: .left)
        try check(controller.desktopBounds(for: second.id)?.maxX == controller.desktopBounds(for: first.id)?.minX
                  && controller.pendingChange != nil, "Arrangement map reads the previewed desktop coordinates")
        controller.revertChanges()
        try check(controller.desktopBounds(for: second.id) == originalBounds,
                  "Arrangement map reflects restored coordinates after Revert")
        try check(controller.beginScalingSetup(), "Scaling setup acquires an exclusive configuration action")
        try check(!controller.canModifyDisplayConfiguration, "Scaling setup suspends native monitor and virtual display actions")
        controller.applyMode(first.id, modeID: first.modes.first { $0.id != first.currentModeID }!.id)
        try check(controller.pendingChange == nil && controller.selectedDisplay?.currentModeID == first.currentModeID,
                  "Administrator scaling setup prevents a competing mode preview")
        try check(!controller.beginScalingSetup(), "Another scaling setup cannot overlap administrator authorization")
        controller.endScalingSetup()
        try check(controller.canModifyDisplayConfiguration, "Scaling setup releases its configuration action")
        controller.setBrightness(first.id, value: -10)
        try check(controller.selectedDisplay?.brightness == 0.15, "Brightness clamps to safe minimum")
        controller.setWarmth(first.id, value: 9)
        try check(controller.selectedDisplay?.warmth == 1, "Warmth clamps to its range")
        let alternate = first.modes.first { $0.id != first.currentModeID }!
        var instant = ContinuousClock().now
        let timed = DisplayController(demo: true, now: { instant })
        timed.applyMode(first.id, modeID: alternate.id)
        instant = instant.advanced(by: .seconds(15))
        timed.keepChanges()
        try check(timed.pendingChange == nil && timed.selectedDisplay?.currentModeID == first.currentModeID
                  && timed.errorMessage?.contains("expired") == true,
                  "A Keep arriving at the deadline rolls back even before the first timer callback")
        timed.applyMode(first.id, modeID: alternate.id)
        instant = instant.advanced(by: .seconds(14))
        timed.keepChanges()
        try check(timed.pendingChange == nil && timed.selectedDisplay?.currentModeID == alternate.id,
                  "A later preview gets its own full confirmation interval")
        timed.moveDisplay(second.id, placement: .left)
        timed.displays.removeAll { $0.id == first.id }
        var replacement = first
        replacement.uuid = "replacement-at-same-id"
        timed.displays.append(replacement)
        timed.keepChanges()
        try check(timed.pendingChange?.isRestorationRequired == true && timed.desktopBounds(for: second.id) == originalBounds
                  && timed.displays.contains(where: { $0.uuid == replacement.uuid && $0.currentModeID == first.currentModeID }),
                  "Keep after replacement restores available originals and retains recovery without touching the replacement")
        timed.keepChanges()
        try check(timed.pendingChange?.isRestorationRequired == true, "A partial restoration cannot be confirmed")
        var reconnectedOriginal = first
        reconnectedOriginal.id = 77
        timed.displays.append(reconnectedOriginal)
        timed.revertChanges()
        try check(timed.pendingChange == nil && timed.displays.first(where: { $0.id == 77 })?.currentModeID == alternate.id
                  && timed.displays.contains(where: { $0.uuid == replacement.uuid }),
                  "Retry resolves a returning original by UUID and preserves newly attached displays")
        timed.shutdown()

        var boundaryClock = ContinuousClock().now
        var nativeCommits = 0
        let slow = DisplayController(demo: true, now: { boundaryClock }, demoConfiguration: DemoDisplayConfiguration(
            prepareCommit: { _ in boundaryClock = boundaryClock.advanced(by: .seconds(16)) }, commit: { nativeCommits += 1 }))
        slow.applyMode(first.id, modeID: alternate.id)
        slow.keepChanges()
        try check(nativeCommits == 0 && slow.pendingChange == nil && slow.displays[0].currentModeID == first.currentModeID,
                  "A prepared confirmation expiring before the final native write is cancelled without a session commit")
        slow.shutdown()

        let changedConnection = DisplayController(demo: true, demoConfiguration: DemoDisplayConfiguration(
            prepareCommit: { $0.displays[0].id = 77 }, commit: { nativeCommits += 1 }))
        changedConnection.applyMode(first.id, modeID: alternate.id)
        changedConnection.keepChanges()
        try check(nativeCommits == 0 && changedConnection.pendingChange == nil
                  && changedConnection.displays[0].currentModeID == first.currentModeID,
                  "A connection renumbered after preparation cancels the session write even with an identical physical layout")
        changedConnection.shutdown()

        let quitting = DisplayController(demo: true)
        quitting.moveDisplay(second.id, placement: .left)
        quitting.displays.removeAll { $0.uuid == first.uuid }
        try check(!quitting.prepareForTermination() && !quitting.shutdown() && quitting.pendingChange?.isRestorationRequired == true,
                  "Ordinary Quit is refused while the only rollback snapshot still needs a disconnected display")
        quitting.displays.append(first)
        try check(quitting.prepareForTermination() && quitting.shutdown() && quitting.pendingChange == nil,
                  "After reconnection the same pending recovery succeeds and permits Quit")

        let colorScene = DisplayController(demo: true)
        colorScene.applyScene(DisplayScene(name: "Dim", displays: [SceneDisplay(uuid: first.uuid, name: first.name, brightness: 0.35)]))
        colorScene.colorProfilesChanged()
        colorScene.keepChanges()
        try check(colorScene.pendingChange == nil && colorScene.displays[0].brightness == 1
                  && colorScene.errorMessage?.contains("color profile changed") == true,
                  "A ColorSync reset invalidates a scene with nonneutral colors and never reports it kept")
        colorScene.shutdown()

        let normalized = DisplayController(demo: true, demoConfiguration: DemoDisplayConfiguration(
            resolveOrigin: { CGPoint(x: $0.x + 10, y: $0.y) }))
        normalized.applyScene(DisplayScene(name: "Layout", displays: [
            SceneDisplay(uuid: second.uuid, name: second.name, layout: SceneLayout(x: -1512, y: 0))]))
        try check(normalized.pendingChange == nil && normalized.desktopBounds(for: second.id) == originalBounds
                  && normalized.errorMessage?.contains("requested settings") == true,
                  "An adjusted scene origin is rejected and restored before a confirmation is offered")
        normalized.moveDisplay(second.id, placement: .left)
        try check(normalized.pendingChange == nil && normalized.desktopBounds(for: second.id) == originalBounds,
                  "A direct placement also rejects a different origin supplied by the OS")
        normalized.shutdown()

        let refusedPrimary = DisplayController(demo: true, demoConfiguration: DemoDisplayConfiguration(afterApply: { model in
            for index in model.displays.indices { model.displays[index].isMain = model.displays[index].id == first.id }
        }))
        refusedPrimary.setMainDisplay(second.id)
        try check(refusedPrimary.pendingChange == nil && refusedPrimary.displays[0].isMain,
                  "Readback rejects an unfulfilled primary-display request even when the mode and origin were accepted")
        refusedPrimary.shutdown()

        let disconnectedColors = DisplayController(demo: true)
        disconnectedColors.setBrightness(first.id, value: 0.4)
        let offline = disconnectedColors.displays.removeFirst()
        disconnectedColors.restoreColors()
        try check(disconnectedColors.statusMessage?.contains("when they return") == true,
                  "Global color reset records restoration for a disconnected adjusted screen")
        try check(!disconnectedColors.prepareForTermination() && !disconnectedColors.shutdown()
                  && disconnectedColors.errorMessage?.contains("Reconnect") == true,
                  "Ordinary Quit retains a global color restoration owed to a disconnected display")
        disconnectedColors.displays.append(offline)
        disconnectedColors.refresh()
        try check(disconnectedColors.displays.first(where: { $0.uuid == offline.uuid })?.brightness == 1,
                  "Reconnection finishes the pending reset instead of reapplying old dimming")
        try check(disconnectedColors.shutdown(), "Quit succeeds once the returning display has finished the requested global reset")

        let disconnectedQuit = DisplayController(demo: true)
        disconnectedQuit.setBrightness(first.id, value: 0.52)
        let detached = disconnectedQuit.displays.removeFirst()
        try check(!disconnectedQuit.shutdown(), "Quit retains an offline managed color baseline even before a separate global reset")
        disconnectedQuit.displays.append(detached)
        try check(disconnectedQuit.shutdown() && disconnectedQuit.displays.last?.brightness == 1,
                  "The retry restores the original baseline when a previously dimmed display returns")

        var gammaReadbackMatches = false
        let unverifiedColors = DisplayController(demo: true, demoConfiguration: DemoDisplayConfiguration(
            acceptColorRestore: { _ in gammaReadbackMatches }))
        unverifiedColors.setBrightness(first.id, value: 0.48)
        unverifiedColors.applyMode(first.id, modeID: alternate.id)
        unverifiedColors.revertChanges()
        try check(unverifiedColors.pendingChange?.isRestorationRequired == true && !unverifiedColors.prepareForTermination(),
                  "An unverified gamma rollback preserves its preview and blocks Quit")
        gammaReadbackMatches = true
        unverifiedColors.revertChanges()
        gammaReadbackMatches = false
        try check(unverifiedColors.pendingChange == nil && !unverifiedColors.shutdown()
                  && unverifiedColors.displays[0].brightness == 0.48,
                  "A failed standalone color restoration also preserves its baseline and cancels Quit")
        gammaReadbackMatches = true
        try check(unverifiedColors.shutdown() && unverifiedColors.displays[0].brightness == 1,
                  "Retrying Quit can verify and restore the original color table")

        var differentDisplay = first
        differentDisplay.uuid = "different-display"
        try check(DisplayController.updatedSelection(previous: first, connected: [differentDisplay, second], initial: false) == nil
                  && DisplayController.updatedSelection(previous: nil, connected: [differentDisplay, second], initial: false) == nil,
                  "A replacement at the former numeric ID clears selection and stays unselected on refresh")
        var sameDisplay = first
        sameDisplay.id = 889
        try check(DisplayController.updatedSelection(previous: first, connected: [differentDisplay, sameDisplay], initial: false) == sameDisplay.id,
                  "A unique returning display remains selected across an immediate runtime ID change")
        let staleEditor = DisplayController(demo: true)
        staleEditor.applyMode(first.id, modeID: alternate.id, expectedDisplayUUID: differentDisplay.uuid)
        try check(staleEditor.pendingChange == nil && staleEditor.displays[0].currentModeID == first.currentModeID,
                  "A mode editor tied to another UUID cannot preview a matching numeric mode")
        var staleMode = alternate
        staleMode.refreshRate += 12
        staleEditor.applyMode(first.id, modeID: staleMode.id, expectedDisplayUUID: first.uuid, expectedMode: staleMode)
        try check(staleEditor.pendingChange == nil && staleEditor.displays[0].currentModeID == first.currentModeID
                  && staleEditor.errorMessage?.contains("no longer available") == true,
                  "A recycled mode ID on the same screen cannot replace the editor’s selected timing")
        staleEditor.shutdown()

        let mirroredRecovery = DisplayController(demo: true)
        mirroredRecovery.mirrorDisplay(second.id, to: first.id)
        mirroredRecovery.keepChanges()
        mirroredRecovery.mirrorDisplay(second.id, to: nil)
        mirroredRecovery.displays.removeAll { $0.id == first.id }
        mirroredRecovery.revertChanges()
        try check(mirroredRecovery.pendingChange?.isRestorationRequired == true && mirroredRecovery.mirrorSourceID(second.id) == nil,
                  "Missing mirror sources retain the original relationship for later recovery")
        mirroredRecovery.displays.append(reconnectedOriginal)
        mirroredRecovery.revertChanges()
        try check(mirroredRecovery.pendingChange == nil && mirroredRecovery.mirrorSourceID(second.id) == reconnectedOriginal.id,
                  "Retry restores mirroring to the verified source's new connection ID")
        mirroredRecovery.shutdown()

        let missingMode = DisplayController(demo: true)
        let secondAlternate = second.modes.first { $0.id != second.currentModeID }!
        missingMode.applyScene(DisplayScene(name: "Two display modes", displays: [
            SceneDisplay(uuid: first.uuid, name: first.name, mode: alternate),
            SceneDisplay(uuid: second.uuid, name: second.name, mode: secondAlternate)
        ]))
        missingMode.displays[1].modes.removeAll { $0.id == second.currentModeID }
        missingMode.revertChanges()
        try check(missingMode.pendingChange?.isRestorationRequired == true
                  && missingMode.displays[0].currentModeID == first.currentModeID
                  && missingMode.displays[1].currentModeID == secondAlternate.id,
                  "An unavailable original mode must not prevent another monitor from reverting")
        missingMode.displays[1].modes = second.modes
        missingMode.revertChanges()
        try check(missingMode.pendingChange == nil && missingMode.displays[1].currentModeID == second.currentModeID,
                  "Retry completes rollback once the original timing returns")
        missingMode.shutdown()

        controller.applyMode(first.id, modeID: alternate.id)
        try check(controller.pendingChange?.secondsRemaining == 15 && controller.selectedDisplay?.currentModeID == alternate.id,
                  "Mode preview begins and applies to selected display")
        controller.setBrightness(first.id, value: 0.9)
        try check(controller.selectedDisplay?.brightness == 0.15, "Preview prevents competing color changes")
        controller.revertChanges()
        try check(controller.pendingChange == nil && controller.selectedDisplay?.currentModeID == first.currentModeID,
                  "Revert restores mode and clears transaction")
        controller.applyMode(first.id, modeID: alternate.id)
        controller.keepChanges()
        controller.revertChanges()
        try check(controller.selectedDisplay?.currentModeID == alternate.id && controller.pendingChange == nil,
                  "Keep accepts mode and invalidates old rollback")
        controller.errorMessage = nil
        controller.saveScene(name: "  Self-test  ")
        try check(controller.scenes.count == 1 && controller.scenes[0].name == "Self-test", "Scene captures current display setup")
        controller.restoreColors()
        try check(controller.selectedDisplay?.brightness == 1 && controller.selectedDisplay?.warmth == 0, "Reset restores neutral colors")
        controller.applyScene(controller.scenes[0])
        try check(controller.selectedDisplay?.brightness == 0.15 && controller.pendingChange != nil, "Scene restores values with preview")
        controller.revertChanges()
        try check(controller.selectedDisplay?.brightness == 1, "Scene rollback restores preceding colors")
        controller.setMainDisplay(second.id)
        try check(controller.displays.first { $0.id == second.id }?.isMain == true, "Main-display preview applies")
        controller.revertChanges()
        try check(controller.displays.first { $0.id == first.id }?.isMain == true, "Main-display rollback restores original")
        controller.setMirroring(second.id, enabled: true)
        try check(controller.displays.first { $0.id == second.id }?.isMirrored == true, "Mirroring preview applies")
        controller.revertChanges()
        try check(controller.displays.first { $0.id == second.id }?.isMirrored == false, "Mirroring rollback restores extended desktop")
        try check(controller.mirrorSourceID(second.id) == nil, "Mirror rollback removes the source relationship")

        let unavailableMode = DisplayMode(id: 999, width: 1234, height: 567, pixelWidth: 2468, pixelHeight: 1134, refreshRate: 60)
        controller.applyScene(DisplayScene(name: "Unavailable mode", displays: [
            SceneDisplay(uuid: first.uuid, name: first.name, mode: unavailableMode, brightness: 0.2)
        ]))
        try check(controller.pendingChange == nil && controller.selectedDisplay?.brightness == 1 && controller.errorMessage != nil,
                  "An unavailable mode rejects the whole scene before changing colors")
        let duplicateDisplay = SceneDisplay(uuid: first.uuid, name: first.name, brightness: 0.2)
        controller.applyScene(DisplayScene(name: "Contradictory duplicate", displays: [duplicateDisplay, duplicateDisplay]))
        try check(controller.pendingChange == nil && controller.selectedDisplay?.brightness == 1,
                  "A duplicate scene identity is rejected without mutation")

        controller.setMirroring(second.id, enabled: true)
        try check(controller.mirrorSourceID(second.id) == first.id && controller.displays.first { $0.id == first.id }?.isMirrored == true,
                  "Demo mirrors retain their source and mark both members of the mirror set")
        controller.restoreColors()
        try check(controller.pendingChange == nil && controller.mirrorSourceID(second.id) == nil && controller.selectedDisplay?.brightness == 1,
                  "Color recovery first rolls back a pending display preview")
        controller.setMirroring(second.id, enabled: true)
        controller.keepChanges()
        controller.mirrorDisplay(first.id, to: second.id)
        try check(controller.pendingChange == nil && controller.errorMessage != nil && controller.mirrorSourceID(second.id) == first.id,
                  "A circular mirror request is rejected before changing topology")
        controller.applyScene(DisplayScene(name: "Partial cycle", displays: [
            SceneDisplay(uuid: first.uuid, name: first.name, brightness: 0.2,
                         layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: second.uuid))
        ]))
        try check(controller.pendingChange == nil && controller.errorMessage != nil
                  && controller.mirrorSourceID(second.id) == first.id && controller.selectedDisplay?.brightness == 1,
                  "A partial scene cannot create a mirror cycle through an unchanged display")
        controller.setMirroring(first.id, enabled: false)
        try check(controller.displays.allSatisfy { !$0.isMirrored }, "Turning off a mirror source detaches its dependent displays")
        controller.revertChanges()
        try check(controller.mirrorSourceID(second.id) == first.id, "Mirror-source rollback restores its dependent relationship")
        controller.setMirroring(second.id, enabled: false)
        controller.keepChanges()

        try check(DisplayColorSafety.evaluate(displayUUIDs: ["a", "b"], profiles: ["a": .factory, "b": .factory]) == .available,
                  "Verified factory profiles permit software gamma controls")
        try check(DisplayColorSafety.evaluate(displayUUIDs: ["a", "b"], profiles: ["a": .factory, "b": .custom]) == .customProfile,
                  "One custom profile blocks gamma controls across the connected workspace")
        try check(DisplayColorSafety.evaluate(displayUUIDs: ["a", "b"], profiles: ["a": .factory]) == .unverifiedProfile,
                  "Missing active profile information does not authorize gamma writes")
        try check(DisplayColorSafety.evaluate(displayUUIDs: ["a"], profiles: ["a": .unknown]) == .unverifiedProfile,
                  "Malformed profile information does not authorize gamma writes")
        try check(DisplayColorSafety.evaluate(displayUUIDs: ["a", "a"], profiles: ["a": .factory]) == .unverifiedProfile,
                  "Ambiguous display identities do not authorize gamma writes")
        try check(DisplayColorSafety.evaluate(displayUUIDs: [], profiles: [:]) == .unverifiedProfile,
                  "An empty display inventory does not authorize gamma writes")

        let profilePreview = DisplayController(demo: true)
        profilePreview.setBrightness(first.id, value: 0.5)
        profilePreview.applyMode(first.id, modeID: alternate.id)
        profilePreview.colorProfilesChanged()
        profilePreview.revertChanges()
        try check(profilePreview.pendingChange == nil && profilePreview.selectedDisplay?.currentModeID == first.currentModeID
                  && profilePreview.selectedDisplay?.brightness == 1 && profilePreview.selectedDisplay?.warmth == 0,
                  "Profile changes retain mode rollback without replaying colors from the previous profile")
        profilePreview.shutdown()

        let preferences = DisplayPreferences(defaults: nil)
        preferences.setAlias("  My desk\n ", for: first)
        var reconnected = first
        reconnected.id = 9999
        try check(preferences.title(for: reconnected) == "My desk", "Display aliases survive a runtime ID change")
        preferences.toggleFavorite(alternate, for: first)
        var renewedMode = alternate
        renewedMode.id = 9999
        try check(preferences.isFavorite(renewedMode, for: reconnected), "Favorite modes use stable geometry rather than runtime IDs")
        renewedMode.refreshRate += 60
        try check(!preferences.isFavorite(renewedMode, for: reconnected), "Favorite modes distinguish different refresh variants")
        try check(DisplayPreferences(defaults: nil).title(for: first) == first.name,
                  "In-memory preferences remain isolated from independent preference stores")
        controller.preferences.setAlias("Only this preview", for: first)
        let independentDemo = DisplayController(demo: true)
        try check(independentDemo.preferences.title(for: first) == first.name,
                  "Independent demo controllers do not share alias or bookmark state")
        independentDemo.shutdown()
        controller.preferences.setAlias("", for: first)
        let testDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("BetterDisplayBro-preferences-self-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: testDirectory) }
        let preferenceLock = testDirectory.appendingPathComponent("preferences.lock")
        let memoryDefaults = MemoryUserDefaults()
        let olderPreferences = DisplayPreferences(defaults: memoryDefaults, persistenceLockURL: preferenceLock)
        let newerPreferences = DisplayPreferences(defaults: memoryDefaults, persistenceLockURL: preferenceLock)
        newerPreferences.setAlias("Latest saved name", for: first)
        olderPreferences.setAlias("Stale session name", for: first)
        let reloadedPreferences = DisplayPreferences(defaults: memoryDefaults, persistenceLockURL: preferenceLock)
        try check(reloadedPreferences.title(for: first) == "Latest saved name" && olderPreferences.persistenceError != nil,
                  "Stale preference writers preserve the newer saved values and report session-only changes")
        let corruptDefaults = MemoryUserDefaults()
        let corruptData = Data("{ invalid saved preferences".utf8)
        corruptDefaults.set(corruptData, forKey: "betterDisplayBro.displayPreferences.v1")
        let corruptPreferences = DisplayPreferences(defaults: corruptDefaults, persistenceLockURL: preferenceLock)
        corruptPreferences.setAlias("Recovered in this session", for: first)
        try check(corruptDefaults.object(forKey: "betterDisplayBro.displayPreferences.v1") as? Data == corruptData && corruptPreferences.persistenceError != nil,
                  "Corrupt preferences remain intact after an isolated session edit")
        let blockedDefaults = MemoryUserDefaults()
        let blockedPreferences = DisplayPreferences(defaults: blockedDefaults, persistenceLockURL: preferenceLock)
        blockedPreferences.blockPersistence(reason: "Legacy data needs recovery")
        blockedPreferences.setAlias("Session-only alias", for: first)
        try check(blockedDefaults.object(forKey: "betterDisplayBro.displayPreferences.v1") == nil
                  && blockedPreferences.alias(for: first) == "Session-only alias" && blockedPreferences.persistenceError != nil,
                  "A migration barrier preserves preferences on disk while allowing session edits")
        let blockedController = DisplayController(demo: true)
        blockedController.blockScenePersistence(reason: "Legacy scenes need recovery")
        try check(!blockedController.saveScene(name: "Do not replace legacy scenes") && blockedController.scenes.isEmpty,
                  "A migration barrier rejects scene saves without changing the scene list")
        blockedController.shutdown()
        let preservedDefinition = VirtualDisplayDefinition(name: "Preserved", width: 1920, height: 1080)
        let isolatedDefinitionStore = VirtualDisplayStore(url: testDirectory.appendingPathComponent("virtual-displays.json"))
        try isolatedDefinitionStore.save([preservedDefinition])
        let blockedVirtualManager = VirtualDisplayManager(definitionStore: isolatedDefinitionStore)
        blockedVirtualManager.blockDefinitionPersistence(reason: "Legacy definitions need recovery")
        blockedVirtualManager.loadDefinitions()
        blockedVirtualManager.saveDefinition(VirtualDisplayDefinition(name: "Do not save", width: 1280, height: 720))
        blockedVirtualManager.deleteDefinition(preservedDefinition)
        let preservedDefinitions = try isolatedDefinitionStore.load()
        try check(preservedDefinitions == [preservedDefinition] && blockedVirtualManager.definitionError != nil,
                  "A migration barrier prevents definition saves and deletions from replacing preserved data")

        controller.preferences.setLinked(first, true)
        controller.preferences.setLinked(second, true)
        controller.setLinkedBrightness(first.id, value: 0.6)
        try check(controller.displays.allSatisfy { $0.brightness == 0.6 }, "Linked brightness adjusts every selected group member")
        controller.setLinkedWarmth(first.id, value: 0.4)
        try check(controller.displays.allSatisfy { $0.warmth == 0.4 }, "Linked warmth adjusts every selected group member")
        controller.applyMode(first.id, modeID: first.currentModeID)
        controller.setLinkedBrightness(first.id, value: 0.9)
        try check(controller.displays.allSatisfy { $0.brightness == 0.6 }, "Preview lock also prevents linked adjustments")
        controller.revertChanges()
        controller.preferences.setLinked(first, false)
        controller.preferences.setLinked(second, false)
        controller.restoreColors()
        controller.applyScene(DisplayScene(name: "Disconnected", displays: [SceneDisplay(uuid: "absent", name: "Absent")]))
        try check(controller.pendingChange == nil && controller.errorMessage != nil, "Missing scene display reports failure without mutation")
        let missingMirror = DisplayScene(name: "Missing source", displays: [
            SceneDisplay(uuid: first.uuid, name: first.name, brightness: 0.2,
                         layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "disconnected-source"))
        ])
        controller.applyScene(missingMirror)
        try check(controller.pendingChange == nil && controller.selectedDisplay?.brightness == 1,
                  "A missing mirror source rejects the scene before changing colors or layout")

        let sceneAssessment = DisplayController(demo: true)
        sceneAssessment.restoreColors()
        let assessmentFirst = sceneAssessment.displays[0]
        let assessmentSecond = sceneAssessment.displays[1]
        let partialScene = DisplayScene(name: "Partial workspace", displays: [
            SceneDisplay(uuid: assessmentFirst.uuid, name: assessmentFirst.name, brightness: 0.6),
            SceneDisplay(uuid: "disconnected", name: "Away display")
        ])
        sceneAssessment.errorMessage = "Preserved error"
        sceneAssessment.statusMessage = "Preserved status"
        let partialReadiness = sceneAssessment.sceneReadiness(partialScene)
        try check(partialReadiness.canApply && partialReadiness.skippedDisplayCount == 1
                  && sceneAssessment.pendingChange == nil && sceneAssessment.displays[0].brightness == 1
                  && sceneAssessment.errorMessage == "Preserved error" && sceneAssessment.statusMessage == "Preserved status",
                  "Scene readiness reports partial availability without changing displays or messages")
        sceneAssessment.applyScene(partialScene)
        try check(sceneAssessment.pendingChange != nil && sceneAssessment.displays[0].brightness == 0.6,
                  "A ready partial scene previews on connected displays")
        sceneAssessment.revertChanges()
        var duplicateLiveDisplay = assessmentSecond
        duplicateLiveDisplay.id = 9876
        sceneAssessment.displays.append(duplicateLiveDisplay)
        let ambiguousScene = DisplayScene(name: "Ambiguous workspace", displays: [
            SceneDisplay(uuid: assessmentFirst.uuid, name: assessmentFirst.name, brightness: 0.3),
            SceneDisplay(uuid: assessmentSecond.uuid, name: assessmentSecond.name)
        ])
        sceneAssessment.applyScene(ambiguousScene)
        try check(!sceneAssessment.sceneReadiness(ambiguousScene).canApply && sceneAssessment.pendingChange == nil
                  && sceneAssessment.displays[0].brightness == 1 && sceneAssessment.errorMessage != nil,
                  "An ambiguous connected identity blocks the whole scene before changing a uniquely matched display")
        sceneAssessment.displays.removeLast()
        sceneAssessment.displays[0].colorSupported = false
        let unavailableColorScene = DisplayScene(name: "Unavailable color", displays: [
            SceneDisplay(uuid: assessmentFirst.uuid, name: assessmentFirst.name, warmth: 0.4)
        ])
        sceneAssessment.applyScene(unavailableColorScene)
        try check(!sceneAssessment.sceneReadiness(unavailableColorScene).canApply
                  && sceneAssessment.pendingChange == nil && sceneAssessment.displays[0].warmth == 0,
                  "Unavailable saved software colors reject the scene before starting a preview")
        sceneAssessment.displays[0].colorSupported = true
        let savedMode = assessmentFirst.modes.first { $0.id == assessmentFirst.currentModeID }!
        var reconnectedMode = savedMode
        reconnectedMode.id = 54321
        let reusedIDMode = DisplayMode(id: savedMode.id, width: 1234, height: 567,
                                      pixelWidth: 2468, pixelHeight: 1134, refreshRate: 60)
        sceneAssessment.displays[0].modes = [reusedIDMode, reconnectedMode]
        // Reconnection changed the active ID's actual timing as well as its catalog entry.
        sceneAssessment.displays[0].pointWidth = reusedIDMode.width
        sceneAssessment.displays[0].pointHeight = reusedIDMode.height
        sceneAssessment.displays[0].pixelWidth = reusedIDMode.pixelWidth
        sceneAssessment.displays[0].pixelHeight = reusedIDMode.pixelHeight
        let reconnectedScene = DisplayScene(name: "Reconnected mode", displays: [
            SceneDisplay(uuid: assessmentFirst.uuid, name: assessmentFirst.name, mode: savedMode)
        ])
        sceneAssessment.applyScene(reconnectedScene)
        try check(sceneAssessment.pendingChange != nil && sceneAssessment.displays[0].currentModeID == reconnectedMode.id,
                  "Scene preview resolves a reconnected mode by geometry instead of a reused runtime mode ID")
        sceneAssessment.revertChanges()
        try check(sceneAssessment.displays[0].currentModeID == assessmentFirst.currentModeID,
                  "Reconnected scene preview retains the preceding state for rollback")
        sceneAssessment.shutdown()

        controller.deleteScene(controller.scenes[0])
        try check(controller.scenes.isEmpty, "Scene deletion updates isolated store")
        try check(!controller.saveScene(name: " \n ") && controller.scenes.isEmpty,
                  "Invalid scene names report failure without dismissing their editor")
        checks += try HardwareControlsSelfTest.run()
        print("Controller self-test passed: \(checks) checks; no hardware changed.")
    }
}

/// Exercises real preference serialization and conflict detection without
/// reaching the current app's persistent UserDefaults domain.
private final class MemoryUserDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    private let lock = NSLock()

    override func object(forKey defaultName: String) -> Any? {
        lock.lock()
        defer { lock.unlock() }
        return values[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.lock()
        defer { lock.unlock() }
        values[defaultName] = value
    }

    override func synchronize() -> Bool { true }
}
