import AppKit
import ApplicationServices
import SwiftUI
import ServiceManagement
import BetterDisplayBroCore
import Accessibility
import Combine

@main
struct BetterDisplayBroApp: App {
    @NSApplicationDelegateAdaptor(BetterDisplayBroDelegate.self) private var delegate
    @StateObject private var controller: DisplayController
    @AppStorage("craftAppearance") private var appearanceRaw = CraftAppearance.system.rawValue
    @AppStorage("menuBarShowsResolution") private var showsMenuBarResolution = false

    private var appearance: CraftAppearance {
        CraftAppearance(rawValue: appearanceRaw) ?? .system
    }

    /// The status item reports what the app is doing instead of one fixed glyph:
    /// no displays, an unread error, a pending confirmation, or normal operation.
    private var menuBarSymbol: String {
        if controller.displays.isEmpty { return "display.trianglebadge.exclamationmark" }
        if controller.errorMessage != nil { return "exclamationmark.triangle" }
        if controller.pendingChange != nil { return "timer" }
        return "display"
    }

    private var menuBarResolutionText: String? {
        guard let display = controller.displays.first(where: \.isMain) else { return nil }
        return "\(display.pointWidth)×\(display.pointHeight)"
    }

    private var menuBarAccessibilityLabel: String {
        if controller.displays.isEmpty { return "BetterDisplayBro, no displays detected" }
        if let error = controller.errorMessage { return "BetterDisplayBro, needs attention. \(error)" }
        if controller.pendingChange != nil { return "BetterDisplayBro display changes need review" }
        return "BetterDisplayBro display controls"
    }

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let preview = arguments.contains("--render-preview")
        let selfTest = arguments.contains("--self-test")
        let readOnly = preview || selfTest || arguments.contains("--demo")
            || arguments.contains("--render-live-preview") || arguments.contains("--diagnose")
            || arguments.contains("--diagnose-summary")
        let migrationError = readOnly ? nil : AppIdentity.migrateLegacyData()
        let model = DisplayController(demo: arguments.contains("--demo") || preview || selfTest)
        if let migrationError {
            let reason = [model.errorMessage, migrationError].compactMap { $0 }.joined(separator: "\n")
            model.blockScenePersistence(reason: reason)
            model.preferences.blockPersistence(reason: reason)
            VirtualDisplayManager.shared.blockDefinitionPersistence(reason: reason)
        }
        _controller = StateObject(wrappedValue: model)
        BetterDisplayBroDelegate.controller = model

        if arguments.contains("--diagnose") || arguments.contains("--diagnose-summary") {
            DisplayDiagnostics.printJSON(controller: model, includeModes: !arguments.contains("--diagnose-summary"))
            model.shutdown()
            exit(0)
        }
        if selfTest {
            do {
                try ControllerSelfTest.run(model)
                try ConnectionColorControllerSelfTest.run()
                try ConnectionColorIntegrationSelfTest.run()
                try CommandRouterSelfTest.run()
                try DiagnosticPrivacySelfTest.run()
                try NativeScalingAuthorizationSelfTest.run()
                model.shutdown()
                exit(0)
            } catch {
                fputs("Controller self-test failed: \(error.localizedDescription)\n", stderr)
                model.shutdown()
                exit(1)
            }
        }
        if let flagIndex = arguments.firstIndex(of: "--render-preview") ?? arguments.firstIndex(of: "--render-live-preview"),
           arguments.indices.contains(flagIndex + 1) {
            do {
                try PreviewRenderer.render(controller: model, path: arguments[flagIndex + 1])
                model.shutdown()
                exit(0)
            } catch {
                fputs("Preview failed: \(error.localizedDescription)\n", stderr)
                model.shutdown()
                exit(1)
            }
        }
        if !model.isDemo {
            BetterDisplayBroDelegate.shortcuts = GlobalShortcuts(controller: model, registration: BetterDisplayBroDelegate.shortcutRegistration)
            BetterDisplayBroDelegate.brightnessKeys = NativeBrightnessKeys(controller: model)
            if UserDefaults.standard.bool(forKey: "recreateVirtualScreensAtLaunch") {
                VirtualDisplayManager.shared.restoreSavedScreens { [weak model] in
                    model?.canModifyDisplayConfiguration == true
                }
            }
        }
    }

    var body: some Scene {
        Window("BetterDisplayBro", id: "display-controls") {
            ContentView(controller: controller)
                .preferredColorScheme(appearance.colorScheme)
                .tint(CraftTheme.accent)
        }
        .defaultSize(width: 1150, height: 840)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                OpenControlsButton()
                    .keyboardShortcut("1", modifiers: [.command])
            }
            CommandMenu("Displays") {
                Button("Refresh Displays") { controller.refresh() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button(controller.pendingChange == nil ? "Restore Original Colors" : "Revert Preview and Restore All Colors") { controller.restoreColors() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button("Keep Display Changes") { controller.keepChanges() }
                    .disabled(controller.pendingChange?.isRestorationRequired != false)
                Button(controller.pendingChange?.isRestorationRequired == true ? "Retry Display Restoration" : "Revert Display Changes") { controller.revertChanges() }
                    .keyboardShortcut(.escape, modifiers: [])
                    .disabled(controller.pendingChange == nil)
                Divider()
                Button("Export Diagnostics…") { DisplayDiagnostics.export(controller: controller) }
                Button("Open macOS Display Settings") { openSystemDisplaySettings() }
            }
            CommandGroup(replacing: .appInfo) {
                Button("About BetterDisplayBro") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "BetterDisplayBro",
                        .applicationVersion: AppVersion.short,
                        .version: AppVersion.build,
                        .credits: NSAttributedString(string: "Your displays. Your controls.\nIndependently built. No account or subscription.\n\nSoftware dimming, display modes, arrangement, mirroring, and scenes.")
                    ])
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }

        MenuBarExtra {
            MenuBarContent(controller: controller)
                .preferredColorScheme(appearance.colorScheme)
                .tint(CraftTheme.accent)
        } label: {
            if showsMenuBarResolution, let resolution = menuBarResolutionText {
                Label(resolution, systemImage: menuBarSymbol)
                    .labelStyle(.titleAndIcon)
                    .accessibilityLabel(menuBarAccessibilityLabel)
            } else {
                Image(systemName: menuBarSymbol)
                    .accessibilityLabel(menuBarAccessibilityLabel)
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            BetterDisplayBroSettings(controller: controller)
                .preferredColorScheme(appearance.colorScheme)
                .tint(CraftTheme.accent)
        }
        .defaultSize(width: 580, height: 700)
    }
}

@MainActor
final class BetterDisplayBroDelegate: NSObject, NSApplicationDelegate {
    static weak var controller: DisplayController?
    static var shortcuts: GlobalShortcuts?
    static var brightnessKeys: NativeBrightnessKeys?
    static let shortcutRegistration = ShortcutRegistration()
    private let recovery = RecoveryPresentation()
    private var messageObservation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        if let controller = Self.controller {
            messageObservation = controller.$errorMessage.combineLatest(controller.$statusMessage)
                .map { error, status in error.map { "Error. " + $0 } ?? status }
                .removeDuplicates()
                .compactMap { $0 }
                .sink { message in
                    if NSApp.isActive { AccessibilityNotification.Announcement(message).post() }
                }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let controller = Self.controller, !controller.prepareForTermination() else { return .terminateNow }
        if controller.pendingChange != nil {
            recovery.show(for: controller)
        } else {
            let alert = NSAlert()
            alert.messageText = "BetterDisplayBro needs to finish before quitting"
            alert.informativeText = controller.errorMessage ?? "Review the display controls, then try quitting again."
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            if controller.scalingSetupInProgress {
                NSApp.windows.first(where: { $0.attachedSheet != nil })?.makeKeyAndOrderFront(nil)
            }
        }
        return .terminateCancel
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let controller = Self.controller else { return }
        for url in urls {
            DisplayCommandRouter.execute(url, controller: controller) { self.recovery.show(for: controller) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.brightnessKeys?.stop()
        Self.shortcuts?.setEnabled(false)
        Self.controller?.shutdown()
        DisplayViewer.shutdown()
        VirtualDisplayManager.shared.shutdown()
    }
}

private struct OpenControlsButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Open Display Controls") {
            openWindow(id: "display-controls")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

struct MenuBarContent: View {
    static let width: CGFloat = 380
    static let maximumControlsHeight: CGFloat = 650
    @ObservedObject var controller: DisplayController
    @Environment(\.openWindow) private var openWindow

    private var escapeAction: (() -> Void)? {
        guard controller.pendingChange != nil else { return nil }
        return { controller.revertChanges() }
    }

    var body: some View {
        VStack(spacing: 0) {
            QuickControlsView(controller: controller) {
                openWindow(id: "display-controls")
                NSApp.activate(ignoringOtherApps: true)
            }
            .frame(maxHeight: Self.maximumControlsHeight)
            Divider()
            HStack {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .craftButton()
            .controlSize(.small)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .frame(width: Self.width)
        .onExitCommand(perform: escapeAction)
        .background { CraftBackdrop() }
    }
}

struct BetterDisplayBroSettings: View {
    @ObservedObject var controller: DisplayController
    @State private var loginEnabled = Self.loginIsRegistered
    @State private var loginError: String?
    @State private var colorRestoreResult: String?
    @State private var colorRestoreFailed = false
    @State private var recordingAction: ShortcutAction?
    @State private var shortcutCustomizationError: String?
    @ObservedObject private var shortcutRegistration = BetterDisplayBroDelegate.shortcutRegistration
    @AppStorage("globalShortcutsEnabled") private var shortcutsEnabled = true
    @AppStorage("nativeBrightnessKeysEnabled") private var brightnessKeysEnabled = false
    @State private var brightnessKeysActive = false
    @State private var brightnessAccessGranted = false
    @AppStorage("allowDisplayAutomation") private var allowDisplayAutomation = false
    @AppStorage("craftAppearance") private var appearanceRaw = CraftAppearance.system.rawValue
    @AppStorage("menuBarShowsResolution") private var showsMenuBarResolution = false
    @AppStorage("recreateVirtualScreensAtLaunch") private var recreateVirtualScreensAtLaunch = false
    @StateObject private var selfTest = InAppSelfTest()

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $appearanceRaw) {
                    ForEach(CraftAppearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(controller.isDemo)
                Toggle("Show the main display’s resolution in the menu bar", isOn: $showsMenuBarResolution)
                Text("Off shows only the status icon. The icon already reports detached displays, errors, and pending previews.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Startup") {
                LabeledContent("BetterDisplayBro", value: "\(AppVersion.short) · local build")
                Toggle("Open at login", isOn: Binding(get: { loginEnabled }, set: updateLoginSetting))
                    .disabled(controller.isDemo)
                if !controller.isDemo && SMAppService.mainApp.status == .requiresApproval {
                    Label("Login launch is registered and awaiting your approval in macOS Settings.", systemImage: "info.circle")
                        .font(.caption)
                    Button("Open Login Items settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError {
                    Label {
                        Text(loginError).foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.caption)
                }
                Text("Keep the app in one location before enabling login launch. If macOS asks, allow it in System Settings → General → Login Items.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Recreate saved virtual screens when the app opens", isOn: $recreateVirtualScreensAtLaunch)
                    .disabled(controller.isDemo)
                Text("Off by default. Saved definitions are created once at launch, in the order they were saved, and never retried automatically. Recreate and Remove continue to work as before.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Keyboard shortcuts") {
                Toggle("Use keyboard brightness keys for external displays", isOn: $brightnessKeysEnabled)
                    .onChange(of: brightnessKeysEnabled) { _, enabled in
                        guard !controller.isDemo else { return }
                        BetterDisplayBroDelegate.brightnessKeys?.setEnabled(enabled)
                        refreshBrightnessAccess()
                    }
                    .disabled(controller.isDemo)
                Text("Brightness keys follow the pointer on external monitors with verified DDC/CI brightness support. Hold Shift for finer steps. macOS handles the keys elsewhere.")
                    .font(.caption).foregroundStyle(.secondary)
                if brightnessKeysEnabled && !controller.isDemo {
                    if brightnessKeysActive {
                        Label("Keyboard brightness access is active", systemImage: "checkmark.circle")
                    } else {
                        Text(brightnessAccessGranted ? "Keyboard brightness is inactive." : "Allow BetterDisplayBro in System Settings → Privacy & Security → Accessibility.")
                            .font(.callout)
                        Button(brightnessAccessGranted ? "Retry keyboard brightness" : "Request Accessibility access") {
                            BetterDisplayBroDelegate.brightnessKeys?.setEnabled(true, requestPermission: !brightnessAccessGranted)
                            refreshBrightnessAccess()
                        }
                    }
                }
                Toggle("Enable global display shortcuts", isOn: $shortcutsEnabled)
                    .onChange(of: shortcutsEnabled) { _, enabled in BetterDisplayBroDelegate.shortcuts?.setEnabled(enabled) }
                    .disabled(controller.isDemo)
                if shortcutsEnabled && !controller.isDemo {
                    if let warning = shortcutRegistration.state.warning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .accessibilityLabel("Shortcut warning. " + warning)
                        Button("Retry shortcut registration") { BetterDisplayBroDelegate.shortcuts?.setEnabled(true) }
                    } else if shortcutRegistration.state == .active {
                        Label("All five display shortcuts are active", systemImage: "checkmark.circle")
                            .font(.callout)
                    }
                }
                if controller.isDemo {
                    Text("Login launch and global shortcut changes are unavailable in preview mode.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Control + Option + Command: ↑ / ↓ for brightness, ← / → for warmth, and 0 to restore colors. Adjustments follow the display under your pointer.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Customize shortcuts") {
                    ForEach(ShortcutAction.allCases) { action in
                        LabeledContent(action.title) {
                            HStack(spacing: 10) {
                                Text(shortcutRegistration.bindings.binding(for: action).chordLabel)
                                    .monospaced()
                                Button("Change…") { recordingAction = action }
                                    .craftButton()
                                    .accessibilityLabel("Change the shortcut for \(action.title)")
                            }
                        }
                    }
                    Button("Restore default shortcuts") {
                        do {
                            try BetterDisplayBroDelegate.shortcuts?.resetBindings()
                            shortcutCustomizationError = nil
                        } catch {
                            shortcutCustomizationError = error.localizedDescription
                        }
                    }
                    if let shortcutCustomizationError {
                        Text(shortcutCustomizationError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Each shortcut needs Control, Option, or Command, and no two actions may share a combination. Shortcuts are registered with macOS, so they need no Accessibility permission.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .disabled(controller.isDemo)
                Button(controller.pendingChange == nil ? "Restore original display colors" : "Revert preview and restore all display colors") {
                    controller.restoreColors()
                    colorRestoreFailed = controller.errorMessage != nil
                    colorRestoreResult = controller.errorMessage ?? controller.statusMessage
                }
                if let colorRestoreResult {
                    Label(colorRestoreResult, systemImage: colorRestoreFailed ? "exclamationmark.triangle.fill" : "checkmark.circle")
                        .font(.callout)
                }
                Text("⌘⇧R and ⌃⌥⌘0 revert any pending display preview before restoring the colors of all displays.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Automation") {
                Toggle("Allow display changes from URL commands", isOn: $allowDisplayAutomation)
                    .disabled(controller.isDemo)
                Text("Enabling this lets apps and links change display settings. Confirm previews in BetterDisplayBro.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Troubleshooting") {
                Button("Export diagnostics for sharing…") { DisplayDiagnostics.export(controller: controller) }
                Text("Uses generic display and scene labels. Omits names, device identifiers, and detailed error text. The report still includes display sizes, modes, and macOS version; review it before sharing.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Copy shared diagnostics") { DisplayDiagnostics.copy(controller: controller) }
                Text("The same shared report, placed on the clipboard for a bug report. Stored settings, shortcut combinations, and virtual screen counts are included; names and identifiers are not. Nothing is uploaded.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Detailed diagnostics") {
                    Button("Export with names and identifiers…") {
                        DisplayDiagnostics.export(controller: controller, includeIdentifiers: true)
                    }
                    Text("Includes display and scene names, identifiers, and detailed errors for troubleshooting.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button(selfTest.isRunning ? "Running self-test…" : "Run self-test") { selfTest.run() }
                    .disabled(selfTest.isRunning)
                Text("Runs the same checks as scripts/verify.sh in a separate process with sample displays. Display settings and hardware are not touched.")
                    .font(.caption).foregroundStyle(.secondary)
                if let summary = selfTest.summary {
                    Label(summary, systemImage: selfTest.state == .failed ? "exclamationmark.triangle.fill" : selfTest.state == .passed ? "checkmark.circle" : "hourglass")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !selfTest.output.isEmpty {
                    ScrollView {
                        Text(selfTest.output)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 180)
                    .padding(8)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    Button("Copy self-test results") {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(selfTest.output, forType: .string)
                    }
                }
                Button("Open macOS Display Settings") { openSystemDisplaySettings() }
                Text("Both exports create a local JSON file. Nothing is uploaded.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Stored on this Mac") {
                LabeledContent("Scenes") {
                    Button("Show in Finder") {
                        let location = SceneStore.defaultURL
                        NSWorkspace.shared.selectFile(location.path, inFileViewerRootedAtPath: location.deletingLastPathComponent().path)
                    }
                    .disabled(controller.isDemo || !FileManager.default.fileExists(atPath: SceneStore.defaultURL.path))
                }
                Text(controller.isDemo ? "Preview scenes stay in memory and do not replace your saved scenes." : "The scenes file becomes available after you save your first scene.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("No account, analytics, network service, or recurring license checks. BetterDisplayBro uses its own code and artwork.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $recordingAction) { action in
            ShortcutRecorderSheet(action: action) { binding in
                guard let shortcuts = BetterDisplayBroDelegate.shortcuts else { return }
                var updated = shortcutRegistration.bindings
                updated.set(binding, for: action)
                try shortcuts.apply(updated)
                shortcutCustomizationError = nil
            }
        }
        .onChange(of: shortcutRegistration.state) { _, state in
            if let warning = state.warning { AccessibilityNotification.Announcement("Shortcut warning. " + warning).post() }
            else if state == .active { AccessibilityNotification.Announcement("All five display shortcuts are active.").post() }
        }
        .scrollContentBackground(.hidden)
        .background { CraftBackdrop() }
        .frame(minWidth: 520, idealWidth: 580, minHeight: 340, idealHeight: 700)
        .onAppear {
            loginEnabled = Self.loginIsRegistered
            refreshBrightnessAccess()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginEnabled = Self.loginIsRegistered
            guard !controller.isDemo else { return }
            if brightnessKeysEnabled, AXIsProcessTrusted(), BetterDisplayBroDelegate.brightnessKeys?.isActive == false {
                BetterDisplayBroDelegate.brightnessKeys?.setEnabled(true, requestPermission: false)
            }
            refreshBrightnessAccess()
        }
    }

    private func refreshBrightnessAccess() {
        guard !controller.isDemo else { return }
        brightnessAccessGranted = AXIsProcessTrusted()
        brightnessKeysActive = brightnessAccessGranted && BetterDisplayBroDelegate.brightnessKeys?.isActive == true
    }

    private static var loginIsRegistered: Bool {
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    /// A setter avoids onChange re-entering registration when error recovery
    /// restores the toggle's value from ServiceManagement.
    private func updateLoginSetting(_ enabled: Bool) {
        guard !controller.isDemo else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginEnabled = Self.loginIsRegistered
    }
}

@MainActor
func openSystemDisplaySettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
        NSWorkspace.shared.open(url)
    }
}
