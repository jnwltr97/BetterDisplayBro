import AppKit
import Combine
import CoreGraphics
import BetterDisplayBroCore
import BetterDisplayBroVirtual
import SwiftUI

struct ManagedVirtualDisplay: Identifiable, Equatable {
    let id: UUID
    let displayID: UInt32
    var systemUUID: String?
    let serial: UInt32
    let definitionID: UUID?
    let name: String
    let logicalWidth: Int
    let logicalHeight: Int
    let hiDPI: Bool
    let refreshRate: Double

    var requestedDescription: String {
        "\(logicalWidth) × \(logicalHeight) logical · \(refreshRate.formatted(.number.precision(.fractionLength(0...2)))) Hz · \(hiDPI ? "HiDPI 2× requested" : "Standard density")"
    }
}

/// Keeps this session's virtual display objects alive. Creation is an explicit
/// user action; initialization only inspects runtime classes and selectors.
@MainActor
final class VirtualDisplayManager: ObservableObject {
    static let shared = VirtualDisplayManager()

    @Published private(set) var displays: [ManagedVirtualDisplay] = []
    @Published private(set) var awaitingSystemRemoval: [ManagedVirtualDisplay] = []
    @Published private(set) var isSupported: Bool
    @Published private(set) var savedDefinitions: [VirtualDisplayDefinition] = []
    @Published private(set) var definitionError: String?
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    private var handles: [UUID: OpaquePointer] = [:]
    private var reconciliationPermission: [UUID: () -> Bool] = [:]
    private var verificationTask: Task<Void, Never>?
    private let definitionStore: VirtualDisplayStore
    private var persistenceBlockReason: String?

    init(definitionStore: VirtualDisplayStore = VirtualDisplayStore()) {
        self.definitionStore = definitionStore
        isSupported = DCCanCreateVirtualDisplays()
    }

    func blockDefinitionPersistence(reason: String) {
        persistenceBlockReason = reason
        definitionError = reason
    }

    /// Recreates every saved definition once, for the opt-in launch setting.
    /// Failures are collected and reported; nothing is retried automatically.
    func restoreSavedScreens(canReconcile: @escaping () -> Bool) {
        checkCapability()
        loadDefinitions()
        guard isSupported, !savedDefinitions.isEmpty else { return }
        var failures: [String] = []
        var recreated = 0
        for definition in savedDefinitions {
            let created = create(name: definition.name, width: definition.width,
                                 height: definition.height, hiDPI: definition.hiDPI,
                                 refreshRate: definition.refreshRate,
                                 definitionID: definition.id, canReconcile: canReconcile)
            if created { recreated += 1 }
            else { failures.append("\(definition.name): \(errorMessage ?? "Unknown error.")") }
        }
        if !failures.isEmpty {
            errorMessage = "Saved virtual screens were not all recreated. " + failures.joined(separator: " ")
        } else {
            statusMessage = "Recreated \(recreated) saved virtual screen\(recreated == 1 ? "" : "s") at launch."
        }
    }

    func loadDefinitions() {
        guard persistenceBlockReason == nil else { definitionError = persistenceBlockReason; return }
        do {
            savedDefinitions = try definitionStore.load()
            definitionError = nil
        } catch { definitionError = "Saved screen definitions could not be read: \(error.localizedDescription) The file was left intact." }
    }

    func saveDefinition(_ request: VirtualDisplayDefinition) {
        guard persistenceBlockReason == nil else { definitionError = persistenceBlockReason; return }
        do {
            let definition = try request.validating()
            // Reload immediately before saving so another window's edits are
            // preserved and corrupt files cannot be silently overwritten.
            let previous = try definitionStore.load()
            var definitions = previous
            definitions.append(definition)
            try definitionStore.save(definitions, replacing: previous)
            savedDefinitions = definitions
            definitionError = nil
            statusMessage = "Saved “\(definition.name)”. Recreate it explicitly whenever you need it."
        } catch { definitionError = error.localizedDescription }
    }

    func deleteDefinition(_ definition: VirtualDisplayDefinition) {
        guard persistenceBlockReason == nil else { definitionError = persistenceBlockReason; return }
        do {
            let previous = try definitionStore.load()
            var definitions = previous
            definitions.removeAll { $0.id == definition.id }
            try definitionStore.save(definitions, replacing: previous)
            savedDefinitions = definitions
            definitionError = nil
        } catch { definitionError = error.localizedDescription }
    }

    func checkCapability() {
        isSupported = DCCanCreateVirtualDisplays()
        awaitingSystemRemoval.removeAll { hasBeenRemoved($0) }
        objectWillChange.send()
    }

    @discardableResult
    func create(name: String, width: Int, height: Int, hiDPI: Bool, refreshRate: Double = 60, definitionID: UUID? = nil,
                canReconcile: @escaping () -> Bool) -> Bool {
        errorMessage = nil
        statusMessage = nil
        guard canReconcile() else {
            errorMessage = "Finish the display preview or scaling setup before creating a virtual screen."
            return false
        }
        guard isSupported else {
            errorMessage = "This macOS build does not expose the expected private virtual display API."
            return false
        }
        let requestedSerial = definitionID.map(VirtualDisplayIdentity.serialNumber) ?? 0
        if let definitionID {
            guard !displays.contains(where: { $0.definitionID == definitionID }),
                  !awaitingSystemRemoval.contains(where: { $0.definitionID == definitionID && !hasBeenRemoved($0) }) else {
                errorMessage = "This saved screen is already active or is still being removed by macOS. Remove it completely before recreating it."
                return false
            }
            let registered: Set<UInt32>
            do { registered = try registeredVirtualSerials() }
            catch { errorMessage = error.localizedDescription; return false }
            guard !displays.contains(where: { $0.serial == requestedSerial }),
                  !awaitingSystemRemoval.contains(where: { $0.serial == requestedSerial && !hasBeenRemoved($0) }),
                  !registered.contains(requestedSerial) else {
                errorMessage = "This definition’s hardware identity conflicts with another active virtual screen. Save it as a new definition before creating both."
                return false
            }
        }
        let request: VirtualDisplayDefinition
        do {
            request = try VirtualDisplayDefinition(name: name, width: width, height: height,
                                                    hiDPI: hiDPI, refreshRate: refreshRate).validating()
        } catch { errorMessage = error.localizedDescription; return false }
        let cleanName = request.name
        var buffer = [CChar](repeating: 0, count: 1024)
        let handle = cleanName.withCString { namePointer in
            buffer.withUnsafeMutableBufferPointer { errorBuffer in
                DCCreateVirtualDisplayWithSerial(namePointer, UInt32(width), UInt32(height), refreshRate, hiDPI,
                                                 requestedSerial, errorBuffer.baseAddress, errorBuffer.count)
            }
        }
        guard let handle else {
            let detail = String(cString: buffer)
            errorMessage = detail.isEmpty ? "macOS did not create the requested virtual display." : detail
            return false
        }
        let displayID = DCVirtualDisplayID(handle)
        guard displayID != kCGNullDirectDisplay else {
            DCReleaseVirtualDisplay(handle)
            errorMessage = "The virtual display was created without a usable macOS display ID."
            return false
        }
        let serial = DCVirtualDisplaySerialNumber(handle)
        let isOnline = CGDisplayIsOnline(displayID) != 0
        let matchesDescriptor = CGDisplayVendorNumber(displayID) == 0x4463
            && CGDisplayModelNumber(displayID) == 0x1001 && CGDisplaySerialNumber(displayID) == serial
        guard !isOnline || matchesDescriptor else {
            DCReleaseVirtualDisplay(handle)
            errorMessage = "macOS returned a display identity that does not match this virtual screen’s descriptor. No mode change was made."
            return false
        }
        let display = ManagedVirtualDisplay(id: UUID(), displayID: displayID,
                                            systemUUID: isOnline && matchesDescriptor ? systemUUID(for: displayID) : nil,
                                            serial: serial, definitionID: definitionID, name: cleanName,
                                            logicalWidth: width, logicalHeight: height, hiDPI: hiDPI, refreshRate: refreshRate)
        handles[display.id] = handle
        reconciliationPermission[display.id] = canReconcile
        displays.append(display)
        statusMessage = "Created “\(cleanName)”. macOS will add it to the display arrangement."
        scheduleVerification()
        return true
    }

    func remove(_ display: ManagedVirtualDisplay) {
        guard let handle = handles.removeValue(forKey: display.id) else { return }
        reconciliationPermission.removeValue(forKey: display.id)
        if let uuid = display.systemUUID { DisplayViewer.close(displayID: display.displayID, expectedUUID: uuid) }
        DCReleaseVirtualDisplay(handle)
        displays.removeAll { $0.id == display.id }
        if !awaitingSystemRemoval.contains(where: { $0.id == display.id }) {
            awaitingSystemRemoval.append(display)
        }
        errorMessage = nil
        statusMessage = "Released “\(display.name)”; checking that macOS removed it."
        scheduleVerification()
    }

    func removeAll() {
        let owned = displays
        for display in owned { remove(display) }
        if !owned.isEmpty { statusMessage = "Released all session virtual displays; checking macOS removal." }
    }

    /// App shutdown is also a guaranteed process-lifetime cleanup boundary.
    func shutdown() {
        verificationTask?.cancel()
        verificationTask = nil
        for handle in handles.values { DCReleaseVirtualDisplay(handle) }
        handles.removeAll()
        reconciliationPermission.removeAll()
        displays.removeAll()
        awaitingSystemRemoval.removeAll()
    }

    func actualDescription(for display: ManagedVirtualDisplay) -> String {
        guard display.systemUUID != nil else {
            return "macOS did not expose a stable identity; automatic mode selection is disabled."
        }
        guard isCurrent(display) else { return "This virtual display is no longer registered with its original identity." }
        guard let mode = CGDisplayCopyDisplayMode(display.displayID) else {
            return "Waiting for macOS display registration…"
        }
        let retina = mode.pixelWidth > mode.width || mode.pixelHeight > mode.height
        return "Current: \(mode.width) × \(mode.height) logical · \(mode.pixelWidth) × \(mode.pixelHeight) pixels\(retina ? " · HiDPI" : "")"
    }

    func isCurrent(_ display: ManagedVirtualDisplay) -> Bool {
        guard let expected = display.systemUUID, CGDisplayIsOnline(display.displayID) != 0 else { return false }
        return systemUUID(for: display.displayID) == expected
    }

    private func systemUUID(for id: UInt32) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func registeredVirtualSerials() throws -> Set<UInt32> {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else {
            throw VirtualDisplayDefinition.ValidationError("macOS could not inspect existing virtual screen identities. Refresh displays before recreating this definition.")
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else {
            throw VirtualDisplayDefinition.ValidationError("The connected display list changed. Refresh displays before recreating this definition.")
        }
        return Set(ids.prefix(Int(count)).filter {
            CGDisplayVendorNumber($0) == 0x4463 && CGDisplayModelNumber($0) == 0x1001
        }.map(CGDisplaySerialNumber))
    }

    private func hasBeenRemoved(_ display: ManagedVirtualDisplay) -> Bool {
        if CGDisplayIsOnline(display.displayID) == 0 { return true }
        guard let expected = display.systemUUID else { return false }
        return systemUUID(for: display.displayID) != expected
    }

    private func scheduleVerification() {
        verificationTask?.cancel()
        verificationTask = Task { @MainActor [weak self] in
            var modeIssues: [String] = []
            var skippedIssues: [String] = []
            var removedCount = 0
            for attempt in 0..<5 {
                do { try await Task.sleep(for: .milliseconds(attempt == 0 ? 700 : 250)) }
                catch { return }
                guard let self, !Task.isCancelled else { return }
                removedCount = max(removedCount, self.awaitingSystemRemoval.count)
                self.awaitingSystemRemoval.removeAll { self.hasBeenRemoved($0) }
                modeIssues = []
                for index in self.displays.indices {
                    // Registration can complete after create returns. Bind a
                    // missing UUID only after matching our descriptor serial,
                    // vendor and product, never by recycled runtime ID alone.
                    let candidate = self.displays[index]
                    if candidate.systemUUID == nil, CGDisplayIsOnline(candidate.displayID) != 0,
                       CGDisplayVendorNumber(candidate.displayID) == 0x4463,
                       CGDisplayModelNumber(candidate.displayID) == 0x1001,
                       CGDisplaySerialNumber(candidate.displayID) == candidate.serial {
                        self.displays[index].systemUUID = self.systemUUID(for: candidate.displayID)
                    }
                    let display = self.displays[index]
                    guard let permitted = self.reconciliationPermission[display.id] else { continue }
                    guard permitted() else {
                        self.reconciliationPermission.removeValue(forKey: display.id)
                        skippedIssues.append("Automatic initial mode selection for “\(display.name)” was skipped while another display change was in progress.")
                        continue
                    }
                    if let issue = self.reconcileRequestedMode(for: display) {
                        modeIssues.append(issue)
                    } else {
                        // A settled display must never be reset by a later
                        // create/remove verification or overwrite a user choice.
                        self.reconciliationPermission.removeValue(forKey: display.id)
                    }
                }
                if self.reconciliationPermission.isEmpty && self.awaitingSystemRemoval.isEmpty { break }
            }
            guard let self, !Task.isCancelled else { return }
            self.reconciliationPermission.removeAll()
            modeIssues += skippedIssues
            if !self.awaitingSystemRemoval.isEmpty {
                self.statusMessage = "macOS is still holding \(self.awaitingSystemRemoval.count) released virtual screen(s). Quit and reopen BetterDisplayBro to finish removing them."
            } else if !modeIssues.isEmpty {
                self.statusMessage = modeIssues.joined(separator: " ")
            } else if removedCount > 0 {
                self.statusMessage = "Virtual display removal confirmed by macOS."
            }
            self.objectWillChange.send()
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        }
    }

    /// Settings advertise modes; WindowServer chooses one after registration.
    /// Select only an exact logical/backing match on a screen owned by this
    /// manager. Never substitute a half-size or low-density mode silently.
    private func reconcileRequestedMode(for display: ManagedVirtualDisplay) -> String? {
        guard let handle = handles[display.id], DCVirtualDisplayID(handle) == display.displayID else { return nil }
        guard display.systemUUID != nil else {
            return "Automatic mode selection for “\(display.name)” is disabled because macOS did not expose a stable display identity."
        }
        guard isCurrent(display) else {
            return "“\(display.name)” no longer has its original system display identity; no mode change was made."
        }
        let expectedPixelWidth = display.logicalWidth * (display.hiDPI ? 2 : 1)
        let expectedPixelHeight = display.logicalHeight * (display.hiDPI ? 2 : 1)
        let matches: (CGDisplayMode) -> Bool = { mode in
            mode.width == display.logicalWidth && mode.height == display.logicalHeight
                && mode.pixelWidth == expectedPixelWidth && mode.pixelHeight == expectedPixelHeight
                && (mode.refreshRate == 0 || abs(mode.refreshRate - display.refreshRate) < 0.1)
        }
        if let current = CGDisplayCopyDisplayMode(display.displayID), matches(current) { return nil }
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = CGDisplayCopyAllDisplayModes(display.displayID, options) as? [CGDisplayMode] ?? []
        guard let exact = modes.first(where: matches) else {
            return "“\(display.name)” exists, but macOS has not exposed its requested \(display.logicalWidth) × \(display.logicalHeight)\(display.hiDPI ? " HiDPI 2×" : "") mode. The current dimensions are shown below."
        }
        let result = CGDisplaySetDisplayMode(display.displayID, exact, nil)
        guard result == .success else {
            return "macOS could not select the requested mode for “\(display.name)” (display error \(result.rawValue))."
        }
        guard let current = CGDisplayCopyDisplayMode(display.displayID), matches(current) else {
            return "macOS accepted the mode request for “\(display.name)” but has not reported the requested dimensions yet."
        }
        return nil
    }
}

struct VirtualDisplayControlsView: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var manager = VirtualDisplayManager.shared
    @State private var displayName = "BetterDisplayBro Virtual Screen"
    @State private var preset = "1920x1080"
    @State private var customWidth = "1920"
    @State private var customHeight = "1080"
    @State private var hiDPI = true
    @State private var refreshRate = 60.0
    @State private var pendingDefinitionDeletion: VirtualDisplayDefinition?

    private var requestedSize: (width: Int, height: Int)? {
        if preset == "custom" {
            guard let width = Int(customWidth), let height = Int(customHeight),
                  (640...4096).contains(width), (480...2160).contains(height) else { return nil }
            return (width, height)
        }
        let values = preset.split(separator: "x").compactMap { Int($0) }
        guard values.count == 2 else { return nil }
        return (values[0], values[1])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 13) {
                Image(systemName: "display.2")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(CraftTheme.accent)
                    .frame(width: 48, height: 48)
                    .craftGlass(cornerRadius: 16, tinted: true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Virtual screens").font(.system(size: 18, weight: .semibold))
                    Text("A little more room for your desktop.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(manager.isSupported ? "Experimental" : "Unavailable")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .craftCard(cornerRadius: 12)
            }
            Text("Add an extra desktop for remote access or open it right here in the local viewer. Virtual screens stay with you for this app session.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if manager.isSupported {
                VStack(alignment: .leading, spacing: 15) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Screen name").font(.system(size: 13, weight: .medium))
                        TextField("Display name", text: $displayName)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Virtual display name")
                    }
                    Picker("Desktop size", selection: $preset) {
                        Text("1920 × 1080").tag("1920x1080")
                        Text("2560 × 1440").tag("2560x1440")
                        Text("3440 × 1440").tag("3440x1440")
                        Text("Custom…").tag("custom")
                    }
                    if preset == "custom" {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 10) {
                                TextField("Width", text: $customWidth)
                                    .textFieldStyle(.roundedBorder).frame(width: 100)
                                    .accessibilityLabel("Virtual display logical width")
                                Text("×").foregroundStyle(.secondary)
                                TextField("Height", text: $customHeight)
                                    .textFieldStyle(.roundedBorder).frame(width: 100)
                                    .accessibilityLabel("Virtual display logical height")
                            }
                            Text("640–4096 wide · 480–2160 high")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                    HStack(alignment: .center, spacing: 16) {
                        Toggle("HiDPI 2×", isOn: $hiDPI)
                            .toggleStyle(.switch).controlSize(.small)
                            .fixedSize()
                        Spacer(minLength: 8)
                        if let size = requestedSize {
                            Text("\(size.width * (hiDPI ? 2 : 1)) × \(size.height * (hiDPI ? 2 : 1)) pixels")
                                .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    if hiDPI {
                        Text("Includes smaller HiDPI workspaces at quarter-step scales through 4×, where size permits. Choose an available mode in display controls after creation.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Stepper(value: $refreshRate, in: 24...120, step: 1) {
                        Text("Refresh rate: \(Int(refreshRate)) Hz")
                            .monospacedDigit()
                    }
                    if controller.isDemo {
                        Text("Creation and saving are disabled while previewing sample displays.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    HStack {
                        Spacer()
                        Button("Save definition", systemImage: "square.and.arrow.down") {
                            guard !controller.isDemo, let size = requestedSize else { return }
                            manager.saveDefinition(VirtualDisplayDefinition(name: displayName, width: size.width,
                                                                            height: size.height, hiDPI: hiDPI,
                                                                            refreshRate: refreshRate))
                        }
                        .craftButton()
                        .disabled(controller.isDemo || requestedSize == nil)
                        Button("Create virtual screen", systemImage: "plus") {
                            guard !controller.isDemo, controller.canModifyDisplayConfiguration, let size = requestedSize else { return }
                            if manager.create(name: displayName, width: size.width, height: size.height, hiDPI: hiDPI, refreshRate: refreshRate,
                                              canReconcile: { [weak displayController = controller] in
                                                  guard let displayController else { return false }
                                                  return displayController.canModifyDisplayConfiguration
                                              }) {
                                controller.refresh()
                            }
                        }
                        .craftButton(prominent: true)
                        .disabled(controller.isDemo || !controller.canModifyDisplayConfiguration || requestedSize == nil)
                    }
                }
                .font(.system(size: 13))
            } else {
                HStack(spacing: 12) {
                    Label("Virtual screens aren’t available on this macOS build.", systemImage: "info.circle")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Check again", action: manager.checkCapability)
                        .craftButton()
                }
            }

            DisclosureGroup {
                Text("Uses macOS’s private CGVirtualDisplay API. An OS update may disable it, and some systems keep removed screens until this app quits. Active screens belong to this session. Saved definitions stay on this Mac and are recreated only when you choose Recreate or when the launch option in Settings is enabled. Open viewer shows a local preview; network streaming is not included.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            } label: {
                Label("About virtual screens", systemImage: "info.circle")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }

            if !controller.isDemo {
                if let issue = manager.definitionError {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if !manager.savedDefinitions.isEmpty {
                    Divider()
                    Text("Saved screen definitions").font(.system(size: 14, weight: .semibold))
                    ForEach(manager.savedDefinitions) { definition in
                        VStack(alignment: .leading, spacing: 9) {
                            Text(definition.name).font(.system(size: 13, weight: .medium))
                            Text("\(definition.width) × \(definition.height) · \(definition.refreshRate.formatted()) Hz · \(definition.hiDPI ? "HiDPI 2×" : "Standard")")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                            HStack {
                                Spacer()
                                Button("Recreate", systemImage: "plus") {
                                    guard !controller.isDemo, controller.canModifyDisplayConfiguration else { return }
                                    if manager.create(name: definition.name, width: definition.width,
                                                      height: definition.height, hiDPI: definition.hiDPI,
                                                      refreshRate: definition.refreshRate,
                                                      definitionID: definition.id,
                                                      canReconcile: { [weak displayController = controller] in
                                                          displayController?.canModifyDisplayConfiguration == true
                                                      }) { controller.refresh() }
                                }
                                .craftButton()
                                .disabled(!manager.isSupported || !controller.canModifyDisplayConfiguration
                                          || manager.displays.contains(where: { $0.definitionID == definition.id }))
                                .accessibilityLabel("Recreate \(definition.name)")
                                Button("Delete definition", role: .destructive) { pendingDefinitionDeletion = definition }
                                    .craftButton()
                                    .accessibilityLabel("Delete definition for \(definition.name)")
                            }
                        }.padding(14).craftCard(cornerRadius: 16)
                    }
                }
            }

            if let error = manager.errorMessage {
                Label {
                    Text(error)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                    .font(.system(size: 13)).foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else if let status = manager.statusMessage {
                Label(status, systemImage: "checkmark.circle")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            if !manager.displays.isEmpty {
                Divider()
                ForEach(manager.displays) { display in
                    VStack(alignment: .leading, spacing: 13) {
                        HStack(spacing: 12) {
                            Image(systemName: "display")
                                .font(.system(size: 20)).foregroundStyle(CraftTheme.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(display.name).font(.system(size: 14, weight: .medium))
                                Text(display.requestedDescription)
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                                Text(manager.actualDescription(for: display))
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                        }
                        HStack(spacing: 10) {
                            Spacer()
                            Button("Open viewer", systemImage: "arrow.up.right.square") {
                                guard let uuid = display.systemUUID else { return }
                                do { try DisplayViewer.open(displayID: display.displayID, expectedUUID: uuid, name: display.name) }
                                catch { manager.errorMessage = error.localizedDescription }
                            }
                            .craftButton()
                            .disabled(!manager.isCurrent(display))
                            Button("Remove", role: .destructive) {
                                guard !controller.isDemo, controller.canModifyDisplayConfiguration else { return }
                                manager.remove(display)
                                controller.refresh()
                            }
                            .craftButton()
                            .disabled(controller.isDemo || !controller.canModifyDisplayConfiguration)
                        }
                    }
                    .padding(16)
                    .craftCard(cornerRadius: 18)
                }
                HStack {
                    Text("\(manager.displays.count) session screen(s)")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Remove all", role: .destructive) {
                        guard !controller.isDemo, controller.canModifyDisplayConfiguration else { return }
                        manager.removeAll()
                        controller.refresh()
                    }
                    .craftButton()
                    .disabled(controller.isDemo || !controller.canModifyDisplayConfiguration)
                }
            }
            if !manager.awaitingSystemRemoval.isEmpty {
                Label("Still registered with macOS: \(manager.awaitingSystemRemoval.map(\.name).joined(separator: ", ")). Quit and reopen BetterDisplayBro to complete cleanup.", systemImage: "clock")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .craftCard()
        .tint(CraftTheme.accent)
        .onAppear {
            manager.checkCapability()
            if !controller.isDemo { manager.loadDefinitions() }
        }
        .onChange(of: manager.displays) { _, _ in controller.refresh() }
        .confirmationDialog("Delete saved screen definition?", isPresented: Binding(
            get: { pendingDefinitionDeletion != nil }, set: { if !$0 { pendingDefinitionDeletion = nil } }
        ), titleVisibility: .visible) {
            if let definition = pendingDefinitionDeletion {
                Button("Delete \(definition.name)", role: .destructive) {
                    manager.deleteDefinition(definition)
                    pendingDefinitionDeletion = nil
                }
            }
            Button("Cancel", role: .cancel) { pendingDefinitionDeletion = nil }
        } message: {
            Text("This removes the saved request. Any active virtual screen remains available until you remove it or quit BetterDisplayBro.")
        }
    }
}
