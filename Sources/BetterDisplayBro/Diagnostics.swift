import AppKit
import CoreGraphics
import SwiftUI
import BetterDisplayBroCore
import BetterDisplayBroVirtual
import ScreenCaptureKit

@MainActor
enum DisplayDiagnostics {
    static func data(controller: DisplayController, includeModes: Bool = true,
                     privacy: DiagnosticPrivacy = .fullIdentifiers) throws -> Data {
        let displays: [[String: Any]] = controller.displays.map { display in
            var result: [String: Any] = [
                "id": display.id,
                "uuid": display.uuid,
                "name": display.name,
                "builtIn": display.isBuiltIn,
                "main": display.isMain,
                "mirrored": display.isMirrored,
                "logicalWidth": display.pointWidth,
                "logicalHeight": display.pointHeight,
                "pixelWidth": display.pixelWidth,
                "pixelHeight": display.pixelHeight,
                "refreshRate": display.refreshRate,
                "currentModeID": display.currentModeID,
                "softwareBrightness": display.brightness,
                "warmth": display.warmth,
                "gammaSupported": display.colorSupported,
                "gammaError": display.colorError ?? "",
                "availableModeCount": display.modes.count,
                "hiDPIModeCount": display.hiDPIModes.count
            ]
            result["macOSScreenDepth"] = [
                "source": controller.isDemo ? "Demo fixture" : "NSScreen.depth",
                "bitsPerSample": display.colorDepth.bitsPerSample.map { $0 as Any } ?? NSNull(),
                "bitsPerPixel": display.colorDepth.bitsPerPixel.map { $0 as Any } ?? NSNull(),
                "connectionBitDepthVerified": false
            ] as [String: Any]
            if !controller.isDemo {
                var vendor: UInt32 = 0, product: UInt32 = 0, width: UInt32 = 0, height: UInt32 = 0
                let verified = DCReadPhysicalDisplayModel(display.id, &vendor, &product, &width, &height)
                result["nativeScaling"] = ["physicalExternalModelVerified": verified,
                    "referenceNativeWidth": width, "referenceNativeHeight": height]
            }
            if let connection = controller.connectionColors.state(for: display.uuid) {
                func format(_ mode: ConnectionColorMode) -> [String: Any] {
                    ["id": mode.id, "bitsPerComponent": mode.bitDepth,
                     "encoding": mode.encoding.label, "range": mode.range.label,
                     "dynamicRange": mode.eotf.label]
                }
                result["connectionColorModes"] = [
                    "source": controller.isDemo ? "Demo fixture" : "Native macOS output modes",
                    "endpointID": connection.endpoint.endpointID,
                    "configurationID": connection.configurationID,
                    "current": connection.currentMode.map { format($0) as Any } ?? NSNull(),
                    "supported": connection.supportedModes.map(format),
                    "selectable": connection.selectableModes.map(format),
                    "unavailableReason": connection.unavailableReason.map { $0 as Any } ?? NSNull(),
                    "nativeReadbackAvailable": !controller.isDemo && (try? connection.verifiedCurrentMode()) != nil
                ] as [String: Any]
            }
            if includeModes {
                result["modes"] = display.modes.map { mode in
                    ["id": mode.id, "width": mode.width, "height": mode.height,
                     "pixelWidth": mode.pixelWidth, "pixelHeight": mode.pixelHeight,
                     "refreshRate": mode.refreshRate] as [String: Any]
                }
            }
            return result
        }
        let report: [String: Any] = [
            "application": "BetterDisplayBro",
            "version": AppVersion.short,
            "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
            "generatedAt": ISO8601DateFormatter().string(from: Date()),
            "displayCount": displays.count,
            "demo": controller.isDemo,
            "pendingPreview": controller.pendingChange != nil,
            "scenes": controller.scenes.map { ["id": $0.id.uuidString, "name": $0.name, "displayCount": $0.displays.count] as [String: Any] },
            "virtualDisplayAPIAvailable": DCCanCreateVirtualDisplays(),
            "settings": settingsReport(),
            "virtualScreens": virtualScreensReport(),
            "displays": displays
        ]
        return try JSONSerialization.data(withJSONObject: DiagnosticReportPolicy.report(report, privacy: privacy),
                                          options: [.prettyPrinted, .sortedKeys])
    }

    /// Stored preferences only. No display names, paths, or free text enter this
    /// section, so the shared report can keep it whole.
    private static func settingsReport() -> [String: Any] {
        let defaults = UserDefaults.standard
        func flag(_ key: String, default fallback: Bool) -> Bool {
            defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
        }
        let bindings = GlobalShortcuts.storedBindings(defaults: defaults)
        return [
            "globalShortcutsEnabled": flag("globalShortcutsEnabled", default: true),
            "brightnessKeysEnabled": flag("nativeBrightnessKeysEnabled", default: false),
            "allowDisplayAutomation": flag("allowDisplayAutomation", default: false),
            "recreateVirtualScreensAtLaunch": flag("recreateVirtualScreensAtLaunch", default: false),
            "menuBarShowsResolution": flag("menuBarShowsResolution", default: false),
            "appearance": defaults.string(forKey: "craftAppearance") ?? "system",
            "shortcutBindings": Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.map {
                ($0.rawValue, bindings.binding(for: $0).chordLabel)
            })
        ]
    }

    private static func virtualScreensReport() -> [String: Any] {
        let manager = VirtualDisplayManager.shared
        return [
            "supported": manager.isSupported,
            "activeCount": manager.displays.count,
            "awaitingRemovalCount": manager.awaitingSystemRemoval.count,
            "savedDefinitionCount": manager.savedDefinitions.count,
            "savedDefinitions": manager.savedDefinitions.map { definition in
                ["name": definition.name, "width": definition.width, "height": definition.height,
                 "hiDPI": definition.hiDPI, "refreshRate": definition.refreshRate] as [String: Any]
            }
        ]
    }

    static func printJSON(controller: DisplayController, includeModes: Bool = true) {
        do {
            let json = try data(controller: controller, includeModes: includeModes)
            FileHandle.standardOutput.write(json)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } catch { fputs("Diagnostics failed: \(error.localizedDescription)\n", stderr) }
    }

    static func export(controller: DisplayController, includeIdentifiers: Bool = false) {
        let panel = NSSavePanel()
        panel.title = includeIdentifiers ? "Export Diagnostics with Identifiers" : "Export Shared Diagnostics"
        panel.message = includeIdentifiers
            ? "This local report includes display names, identifiers, scene names, and detailed error messages. Review it before sharing. Nothing is uploaded."
            : "This local report replaces display and scene names and omits identifiers and detailed error messages. Display specifications remain. Nothing is uploaded."
        panel.nameFieldStringValue = includeIdentifiers
            ? "BetterDisplayBro-diagnostics-full.json" : "BetterDisplayBro-diagnostics-shared.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data(controller: controller, privacy: includeIdentifiers ? .fullIdentifiers : .shared)
                .write(to: url, options: .atomic)
            controller.errorMessage = nil
            controller.statusMessage = "Saved \(includeIdentifiers ? "full" : "shared") diagnostics to “\(url.lastPathComponent)”. Nothing was uploaded."
        }
        catch { controller.errorMessage = "Could not export diagnostics: \(error.localizedDescription)" }
    }
    /// The shared report, straight to the clipboard, for pasting into an issue.
    static func copy(controller: DisplayController) {
        do {
            let json = try data(controller: controller, privacy: .shared)
            let text = String(decoding: json, as: UTF8.self)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            controller.errorMessage = nil
            controller.statusMessage = "Copied shared diagnostics to the clipboard. Nothing was uploaded."
        } catch {
            controller.errorMessage = "Could not build diagnostics: \(error.localizedDescription)"
        }
    }
}

@MainActor
enum PreviewRenderer {
    static func render(controller: DisplayController, path: String) throws {
        let arguments = ProcessInfo.processInfo.arguments
        let appearanceIndex = arguments.firstIndex(of: "--appearance")
        let requestedAppearance = appearanceIndex.flatMap { index -> CraftAppearance? in
            guard arguments.indices.contains(index + 1) else { return nil }
            return CraftAppearance(rawValue: arguments[index + 1])
        } ?? CraftAppearance(rawValue: UserDefaults.standard.string(forKey: "craftAppearance") ?? "system") ?? .system
        let application = NSApplication.shared
        switch requestedAppearance {
        case .light: application.appearance = NSAppearance(named: .aqua)
        case .dark: application.appearance = NSAppearance(named: .darkAqua)
        case .system: application.appearance = nil
        }
        let colorScheme = requestedAppearance.colorScheme
            ?? (application.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light)
        let nativeAppearance: NSAppearance.Name = arguments.contains("--increase-contrast")
            ? (colorScheme == .dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua)
            : (colorScheme == .dark ? .darkAqua : .aqua)
        application.appearance = NSAppearance(named: nativeAppearance)
        if controller.isDemo {
            if arguments.contains("--preview-1440p") {
                let modes = [
                    DisplayMode(id: 301, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 144),
                    DisplayMode(id: 302, width: 2048, height: 1152, pixelWidth: 4096, pixelHeight: 2304, refreshRate: 144),
                    DisplayMode(id: 303, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 144),
                    DisplayMode(id: 304, width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 144)
                ]
                controller.displays.append(DisplayInfo(id: 3, uuid: "demo-1440p", name: "M27T6 · 1440p Demo",
                    pointWidth: 2048, pointHeight: 1152, pixelWidth: 4096, pixelHeight: 2304, refreshRate: 144,
                    currentModeID: 302, modes: modes))
                controller.selectedDisplayID = 3
            }
            if arguments.contains("--preview-standard-mode") || arguments.contains("--preview-no-hidpi") {
                if let index = controller.displays.indices.first,
                   let standard = controller.displays[index].modes.first(where: { !$0.isHiDPI }) {
                    controller.displays[index].currentModeID = standard.id
                    controller.displays[index].pointWidth = standard.width
                    controller.displays[index].pointHeight = standard.height
                    controller.displays[index].pixelWidth = standard.pixelWidth
                    controller.displays[index].pixelHeight = standard.pixelHeight
                    controller.displays[index].refreshRate = standard.refreshRate
                    if arguments.contains("--preview-no-hidpi") {
                        controller.displays[index].modes = [standard]
                    }
                }
            }
            if arguments.contains("--preview-scenes") {
                controller.saveScene(name: "Morning light")
                if let display = controller.displays.first {
                    controller.setBrightness(display.id, value: 0.7)
                    controller.setWarmth(display.id, value: 0.35)
                }
                controller.saveScene(name: "A softer evening")
                controller.statusMessage = nil
                if arguments.contains("--preview-scenes-partial") {
                    controller.displays.removeLast()
                }
                if arguments.contains("--preview-scenes-blocked"), !controller.scenes.isEmpty {
                    controller.scenes[0].displays[0].mode = DisplayMode(
                        id: -1, width: 1234, height: 567, pixelWidth: 2468, pixelHeight: 1134, refreshRate: 60)
                }
            }
            if arguments.contains("--preview-long-names") {
                for index in controller.displays.indices {
                    controller.displays[index].name = "Jordan’s extra-wide creative workspace display \(index + 1)"
                }
            }
            if arguments.contains("--preview-recovery-panel") {
                try renderExternalRecovery(controller: controller, path: path)
                return
            }
            if arguments.contains("--preview-confirmation"), let display = controller.displays.first,
               let mode = display.modes.first(where: { $0.id != display.currentModeID }) {
                controller.applyMode(display.id, modeID: mode.id)
            }
            if arguments.contains("--preview-output-confirmation"), let display = controller.selectedDisplay,
               let state = controller.connectionColors.state(for: display.uuid),
               let target = state.selectableModes.first(where: { $0.id != state.currentMode?.id }) {
                controller.applyConnectionColorMode(display.id, modeID: target.id)
            }
        }
        let menu = arguments.contains("--preview-menu")
        let modeOptions = arguments.contains("--preview-mode-options")
        let scalingSetup = arguments.contains("--preview-scaling-setup")
        let settings = arguments.contains("--preview-settings")
        let colorDepth = arguments.contains("--preview-color-depth")
        let compact = arguments.contains("--preview-compact")
        let colorDepthHeight: CGFloat = arguments.contains("--preview-output-confirmation") ? 840 : 700
        let surface: AnyView
        if menu {
            surface = AnyView(MenuBarContent(controller: controller))
        }
        else if modeOptions, let display = controller.selectedDisplay { surface = AnyView(ModeOptionsPreview(display: display)) }
        else if scalingSetup, let display = controller.selectedDisplay {
            surface = AnyView(NativeScalingSetupView(controller: controller, originalDisplay: display,
                initialResolution: arguments.contains("--preview-custom-resolution") ? ScaledResolution(width: 1896, height: 1067) : nil))
        }
        else if settings { surface = AnyView(BetterDisplayBroSettings(controller: controller)) }
        else if colorDepth, let display = controller.selectedDisplay {
            surface = AnyView(VStack(alignment: .leading, spacing: 16) {
                if let change = controller.pendingChange {
                    ConfirmationBanner(change: change, keep: controller.keepChanges, revert: controller.revertChanges)
                }
                ColorDepthCard(controller: controller, display: display)
            }
                .padding(24)
                .frame(width: compact ? 540 : 700, height: colorDepthHeight, alignment: .top)
                .background { CraftBackdrop() })
        }
        else { surface = AnyView(ContentView(controller: controller)) }
        let view = NSHostingView(rootView: surface
            .environment(\.colorScheme, colorScheme)
            .environment(\.controlActiveState, .active)
            .environment(\.craftPreviewAccessibility, CraftPreviewAccessibility(
                reduceTransparency: arguments.contains("--reduce-transparency") ? true : nil,
                reduceMotion: arguments.contains("--reduce-motion") ? true : nil,
                increasedContrast: arguments.contains("--increase-contrast") ? true : nil))
            .tint(CraftTheme.accent))
        let size = menu ? NSHostingController(rootView: surface).sizeThatFits(in: NSSize(
            width: MenuBarContent.width, height: compact ? 420 : MenuBarContent.maximumControlsHeight + 100))
            : modeOptions ? NSSize(width: 790, height: 620)
            : scalingSetup ? NSSize(width: 650, height: 730)
            : settings ? NSSize(width: compact ? 540 : 580, height: arguments.contains("--preview-tall") ? 1400 : compact ? 540 : 740)
            : colorDepth ? NSSize(width: compact ? 540 : 700, height: colorDepthHeight)
            : compact ? NSSize(width: 640, height: 420)
            : NSSize(width: 1150, height: arguments.contains("--preview-tall") ? 1400 : 840)
        let composited = arguments.contains("--composited")
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: composited ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless], backing: .buffered, defer: false)
        window.title = "BetterDisplayBro"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: nativeAppearance)
        window.contentView = view
        view.frame = NSRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        if composited {
            application.setActivationPolicy(.accessory)
            application.finishLaunching()
            window.center()
            window.makeKeyAndOrderFront(nil)
            application.activate(ignoringOtherApps: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
            CATransaction.flush()
            defer { window.close() }
            try captureOwnWindow(windowNumber: window.windowNumber, path: path)
            print("Composited window preview: \(path)")
            return
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.18))
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw NSError(domain: "BetterDisplayBro", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create preview image."])
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "BetterDisplayBro", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not encode preview image."])
        }
        try png.write(to: URL(fileURLWithPath: path), options: .atomic)
        print("Preview: \(path)")
        window.close()
    }

    /// Exercises the real URL-to-panel path with sample displays and an Escape
    /// key equivalent delivered only to our own panel, without system event posting.
    private static func renderExternalRecovery(controller: DisplayController, path: String) throws {
        guard controller.isDemo, let original = controller.displays.first(where: \.isMain),
              let mode = original.modes.first(where: { $0.id != original.currentModeID }),
              let url = URL(string: "betterdisplaybro://mode?display=main&id=\(mode.id)") else {
            throw previewError("The external recovery fixture needs a sample display with another mode.")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let presenter = RecoveryPresentation()
        guard DisplayCommandRouter.execute(url, controller: controller, automationEnabled: true, presentRecovery: {
            presenter.show(for: controller)
        }), let panel = app.windows.first(where: { $0.identifier == RecoveryPresentation.identifier }) else {
            throw previewError("The external preview did not open its recovery window.")
        }
        defer { withExtendedLifetime(presenter) { controller.revertChanges() } }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard panel.isVisible, panel.canBecomeKey, panel.firstResponder != nil,
              controller.pendingChange?.title.contains(controller.displayTitle(original)) == true else {
            throw previewError("The recovery window did not present the named target with keyboard access.")
        }
        let buttons = panel.contentView.map(nativeButtons(in:)) ?? []
        let target = controller.displayTitle(original)
        guard let revert = buttons.first(where: { $0.title == "Revert" }), let keep = buttons.first(where: { $0.title == "Keep changes" }),
              [revert, keep].allSatisfy({ $0.isAccessibilityElement() && $0.accessibilityRole() == .button && $0.accessibilityLabel()?.contains(target) == true }),
              panel.firstResponder === revert, revert.nextValidKeyView === keep || revert.nextKeyView === keep else {
            let details = buttons.map { "\($0.title) [element=\($0.isAccessibilityElement()), role=\($0.accessibilityRole()?.rawValue ?? "?"), label=\($0.accessibilityLabel() ?? "?"), focused=\(panel.firstResponder === $0), next=\(($0.nextKeyView as? NSButton)?.title ?? "?")]" }
            throw previewError("The recovery panel's keyboard or accessibility controls are incomplete. " + details.joined(separator: " "))
        }
        try captureOwnWindow(windowNumber: panel.windowNumber, path: path)
        guard let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                            timestamp: 0, windowNumber: panel.windowNumber,
                                            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                            isARepeat: false, keyCode: 53),
              panel.performKeyEquivalent(with: escape), controller.pendingChange == nil, !panel.isVisible,
              controller.displays.first(where: { $0.uuid == original.uuid })?.currentModeID == original.currentModeID else {
            throw previewError("Escape did not restore the sample mode and dismiss its recovery window.")
        }
        guard DisplayCommandRouter.execute(url, controller: controller, automationEnabled: true, presentRecovery: {
            presenter.show(for: controller)
        }), let second = app.windows.first(where: { $0.identifier == RecoveryPresentation.identifier && $0.isVisible }),
              let content = second.contentView,
              let confirm = nativeButtons(in: content).first(where: { $0.title == "Keep changes" }),
              confirm.accessibilityPerformPress(), controller.pendingChange == nil, !second.isVisible,
              controller.displays.first(where: { $0.uuid == original.uuid })?.currentModeID == mode.id else {
            throw previewError("Pressing the native accessibility Keep action did not confirm the named preview.")
        }
        print("External recovery verified: target-named AX buttons, initial Revert focus, tab order, Escape rollback, accessibility Keep and dismissal.")
    }

    private static func nativeButtons(in view: NSView) -> [NSButton] {
        if let button = view as? NSButton { return [button] }
        return view.subviews.flatMap { nativeButtons(in: $0) }
    }

    private static func captureOwnWindow(windowNumber: Int, path: String) throws {
        guard #available(macOS 14.4, *) else {
            throw previewError("Composited previews require macOS 14.4 or later.")
        }
        // This public API returns only the current process's available content.
        // It does not request TCC permission or expose other apps' windows.
        let result = PreviewCaptureResult()
        SCShareableContent.getCurrentProcessShareableContent { content, error in
            guard let ownWindow = content?.windows.first(where: { $0.windowID == CGWindowID(windowNumber) }) else {
                result.finish(.failure(error ?? NSError(domain: "BetterDisplayBro", code: 4,
                    userInfo: [NSLocalizedDescriptionKey: "The app's preview window is not available to its compositor."])))
                return
            }
            let filter = SCContentFilter(desktopIndependentWindow: ownWindow)
            let configuration = SCStreamConfiguration()
            configuration.width = max(2, Int(filter.contentRect.width * CGFloat(filter.pointPixelScale)))
            configuration.height = max(2, Int(filter.contentRect.height * CGFloat(filter.pointPixelScale)))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, error in
                if let image { result.finish(.success(image)) }
                else { result.finish(.failure(error ?? NSError(domain: "BetterDisplayBro", code: 5,
                    userInfo: [NSLocalizedDescriptionKey: "The compositor did not return a preview image."]))) }
            }
        }
        let deadline = Date().addingTimeInterval(8)
        while result.value == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        guard let captured = result.value else { throw previewError("The preview compositor timed out.") }
        let image = try captured.get()
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw previewError("The composited preview could not be encoded.")
        }
        try png.write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    private static func previewError(_ message: String) -> NSError {
        NSError(domain: "BetterDisplayBro", code: 3, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private final class PreviewCaptureResult: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Result<CGImage, Error>?
    var value: Result<CGImage, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
    func finish(_ value: Result<CGImage, Error>) {
        lock.lock()
        defer { lock.unlock() }
        if stored == nil { stored = value }
    }
}
