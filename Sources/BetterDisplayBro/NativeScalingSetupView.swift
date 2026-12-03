import AppKit
import BetterDisplayBroCore
import BetterDisplayBroVirtual
import CryptoKit
import MachO
import SwiftUI

struct PhysicalDisplayModel: Equatable {
    let vendor: UInt32
    let product: UInt32
    let nativeWidth: UInt32
    let nativeHeight: UInt32

    static func inspect(_ display: DisplayInfo, demo: Bool) -> Self? {
        guard !display.isBuiltIn else { return nil }
        if demo {
            let is1440p = display.uuid == "demo-1440p"
            return Self(vendor: 0x1234, product: is1440p ? 0x1440 : 0x5678,
                        nativeWidth: is1440p ? 2560 : 5120, nativeHeight: is1440p ? 1440 : 2880)
        }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(display.id)?.takeRetainedValue(),
              CFUUIDCreateString(nil, uuid) as String == display.uuid else { return nil }
        var vendor: UInt32 = 0, product: UInt32 = 0, width: UInt32 = 0, height: UInt32 = 0
        guard DCReadPhysicalDisplayModel(display.id, &vendor, &product, &width, &height),
              let finalUUID = CGDisplayCreateUUIDFromDisplayID(display.id)?.takeRetainedValue(),
              CFEqual(uuid, finalUUID) else { return nil }
        return Self(vendor: vendor, product: product, nativeWidth: width, nativeHeight: height)
    }

    var restoreRequest: NativeScalingRequest { NativeScalingRequest(action: .restore, vendorID: vendor, productID: product) }
    var overrideURL: URL { URL(fileURLWithPath: "/Library").appendingPathComponent(restoreRequest.relativePath) }
}

/// Credentials belong to macOS. The app passes only a bounded, validated model
/// request to its bundled one-shot executable, and never handles a password.
enum NativeScalingAuthorization {
    static func run(_ request: NativeScalingRequest) async throws -> String {
        try request.validate()
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/BetterDisplayBroScaling")
        let digest = try verifiedHelperDigest(at: helper)
        let payload = try JSONEncoder().encode(request).base64EncodedString()
        let script = authorizationScript(helperPath: helper.path, digest: digest, payload: payload, action: request.action)
        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = output
            process.standardError = output
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let message = String(decoding: data, as: UTF8.self).replacingOccurrences(of: payload, with: "<configuration>")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard process.terminationStatus == 0 else {
                if message.contains("(-128)") { throw failure("Administrator approval was canceled. Check the installed status before trying again.") }
                throw failure("macOS could not complete the scaling setup. \(String(message.prefix(900)))")
            }
            return String(message.prefix(900))
        }.value
    }

    // POSIX single-quote escaping, then AppleScript string escaping. Neither
    // display labels nor arbitrary paths are accepted by the privileged tool.
    static func shellQuote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'" }
    static func appleScriptQuote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    /// The packager seals the signed helper's SHA-256 in the running main
    /// executable. A digest read from a neighboring writable file would not
    /// authenticate a helper replaced between launch and authorization.
    static func verifiedHelperDigest(at helper: URL) throws -> String {
        var size: UInt = 0
        let header = #dsohandle.assumingMemoryBound(to: mach_header_64.self)
        let invalid = failure("The scaling installer could not be verified. Rebuild the app with scripts/build-app.sh.")
        guard let bytes = getsectiondata(header, "__TEXT", "__bdb_helper", &size), size == 32 else { throw invalid }
        let fd = open(helper.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw invalid }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        defer { try? file.close() }
        var info = stat()
        let limit = 32 * 1024 * 1024
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= limit else { throw invalid }
        var hash = SHA256()
        var count = 0
        while let chunk = try file.read(upToCount: 65536), !chunk.isEmpty {
            count += chunk.count
            guard count <= limit else { throw invalid }
            hash.update(data: chunk)
        }
        guard hash.finalize().elementsEqual(UnsafeBufferPointer(start: bytes, count: 32)) else { throw invalid }
        return UnsafeBufferPointer(start: bytes, count: 32).map { String(format: "%02x", $0) }.joined()
    }

    /// Execute only the verified copy inside a newly created private directory.
    /// The elevated shell never executes the user-writable bundle path.
    static func installerCommand(helperPath: String, digest: String, payload: String) -> String {
        """
        set -eu
        umask 077
        stage=$(/usr/bin/mktemp -d /private/tmp/BetterDisplayBroScaling.XXXXXXXX)
        trap '/bin/rm -f "$stage/helper"; /bin/rmdir "$stage"' EXIT
        cd "$stage"
        /bin/dd if=\(shellQuote(helperPath)) of=helper bs=65536 count=513 2>/dev/null
        actual=$(/usr/bin/env -i /usr/bin/openssl dgst -sha256 -r helper)
        if [ "${actual%% *}" != \(shellQuote(digest)) ]; then
            echo 'The scaling installer changed. Rebuild the app and try again.' >&2
            exit 1
        fi
        /bin/chmod 0500 helper
        /usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin "$stage/helper" --request \(shellQuote(payload))
        """
    }
    static func authorizationScript(helperPath: String, digest: String, payload: String, action: NativeScalingRequest.Action) -> String {
        let command = installerCommand(helperPath: helperPath, digest: digest, payload: payload)
        let prompt = action == .install
            ? "BetterDisplayBro needs permission to add the reviewed display resolutions and enable macOS’s additional HiDPI modes."
            : "BetterDisplayBro needs permission to restore the original display configuration and its HiDPI activation setting when no configured models remain."
        return "do shell script \(appleScriptQuote(command)) with administrator privileges with prompt \(appleScriptQuote(prompt))"
    }
    private static func failure(_ message: String) -> NSError {
        NSError(domain: "BetterDisplayBroScaling", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

@MainActor
private final class NativeScalingSetupModel: ObservableObject {
    @Published private(set) var identity: PhysicalDisplayModel?
    @Published private(set) var target: NativeScalingTarget?
    @Published private(set) var installed: NativeScalingRequest?
    @Published private(set) var hasRecoveryBackup = false
    @Published private(set) var isBusy = false
    @Published var message: String?
    @Published var error: String?

    func inspect(_ display: DisplayInfo, demo: Bool) {
        identity = PhysicalDisplayModel.inspect(display, demo: demo)
        target = identity.map { NativeScalingTarget(display: display, vendorID: $0.vendor, productID: $0.product) }
        if demo { installed = nil; hasRecoveryBackup = false; return }
        reloadInstalled()
    }

    func apply(_ action: NativeScalingRequest.Action, sizes: [ScaledResolution], display: DisplayInfo,
               controller: DisplayController) async {
        guard !controller.isDemo, !isBusy, let expected = identity, let target,
              let live = try? target.resolve(in: controller.displays),
              PhysicalDisplayModel.inspect(live, demo: false) == expected else {
            error = "The physical display identity changed or could not be verified. Reconnect it and reopen setup."
            return
        }
        let request: NativeScalingRequest
        do { request = try target.request(action: action, sizes: sizes) }
        catch { self.error = error.localizedDescription; return }
        guard controller.beginScalingSetup() else { error = controller.errorMessage; return }
        isBusy = true; error = nil; message = nil
        defer { isBusy = false; controller.endScalingSetup(); reloadInstalled() }
        do {
            message = try await NativeScalingAuthorization.run(request)
            controller.refresh()
        } catch { self.error = error.localizedDescription }
    }

    private func reloadInstalled() {
        installed = nil
        hasRecoveryBackup = identity.map {
            FileManager.default.fileExists(atPath: "/Library/Application Support/BetterDisplayBro/DisplayOverrides/\($0.restoreRequest.recordFile)")
        } ?? false
        guard let identity, let data = try? Data(contentsOf: identity.overrideURL), data.count <= 1_048_576,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let metadata = plist[NativeScalingRequest.metadataKey] as? Data,
              let request = try? JSONDecoder().decode(NativeScalingRequest.self, from: metadata),
              request.vendorID == identity.vendor, request.productID == identity.product,
              request.action == .install, (try? request.validate()) != nil else { return }
        installed = request
    }
}

struct NativeScalingSetupView: View {
    @ObservedObject var controller: DisplayController
    let originalDisplay: DisplayInfo
    var initialResolution: ScaledResolution? = nil
    @StateObject private var model = NativeScalingSetupModel()
    @Environment(\.dismiss) private var dismiss
    @State private var panelWidth = ""
    @State private var panelHeight = ""
    @State private var customWidth = ""
    @State private var customHeight = ""
    @State private var draft = NativeScalingDraft()

    private var display: DisplayInfo { controller.displays.first { $0.uuid == originalDisplay.uuid && $0.id == originalDisplay.id } ?? originalDisplay }
    private var requested: [ScaledResolution] { draft.requested }
    private var customSize: ScaledResolution? {
        guard let width = Int(customWidth.trimmingCharacters(in: .whitespacesAndNewlines)),
              let height = Int(customHeight.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let size = ScaledResolution(width: width, height: height)
        return size.isValid && (draft.candidates.contains(size) || draft.candidates.count < 32) ? size : nil
    }
    private var canGenerate: Bool { !ScaledResolution.suggested(panelWidth: Int(panelWidth) ?? 0, panelHeight: Int(panelHeight) ?? 0).isEmpty }
    private var targetConnected: Bool { model.target.flatMap { try? $0.resolve(in: controller.displays) } != nil }
    private var locked: Bool { model.isBusy || controller.pendingChange != nil || !targetConnected }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "display.and.arrow.down")
                    .font(.system(size: 22)).foregroundStyle(CraftTheme.accent)
                    .frame(width: 48, height: 48).craftGlass(cornerRadius: 16, tinted: true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Custom resolutions").font(.system(size: 22, weight: .semibold)).tracking(-0.5)
                    Text(controller.displayTitle(display)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                CraftTag("Experimental", symbol: "lock")
            }
            .padding(24)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    introduction
                    if model.identity != nil {
                        customResolution
                        resolutionList
                        DisclosureGroup("Suggested sizes from your panel") { generator.padding(.top, 10) }
                            .font(.system(size: 12, weight: .medium))
                        installationStatus
                    } else {
                        Label("Native scaling setup currently requires a verified physical external display on Apple silicon. Built-in, virtual, AirPlay, and unverified connections use the existing mode picker or virtual HiDPI screens.", systemImage: "info.circle")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if model.identity != nil && !targetConnected {
                        Label("This display disconnected or its identity changed. Reconnect it and reopen this editor to continue.", systemImage: "display.trianglebadge.exclamationmark")
                            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    }
                    if let error = model.error {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(.system(size: 12)).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            .accessibilityLabel("Scaling setup error: \(error)")
                    }
                    if let message = model.message {
                        Label(message, systemImage: "checkmark.circle")
                            .font(.system(size: 12)).foregroundStyle(CraftTheme.accent)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
                .padding(24)
            }
            Divider()
            HStack(spacing: 12) {
                Button("Done") { dismiss() }.craftButton().disabled(model.isBusy).keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                if model.isBusy {
                    ProgressView().controlSize(.small)
                    Text("Waiting for macOS…").font(.system(size: 11)).foregroundStyle(.secondary)
                } else if controller.isDemo {
                    Label("Preview only", systemImage: "sparkles").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Button {
                    Task { await model.apply(.install, sizes: requested, display: display, controller: controller) }
                } label: {
                    Label("Install \(requested.count) \(requested.count == 1 ? "resolution" : "resolutions")…", systemImage: "lock.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .craftButton(prominent: true).controlSize(.large)
                .disabled(locked || requested.isEmpty || model.identity == nil || controller.isDemo)
            }
            .padding(20)
        }
        .frame(width: min(650, (NSScreen.main?.visibleFrame.width ?? 690) - 40),
               height: min(730, (NSScreen.main?.visibleFrame.height ?? 830) - 64))
        .background { CraftBackdrop() }
        .tint(CraftTheme.accent)
        .interactiveDismissDisabled(model.isBusy)
        .onAppear {
            model.inspect(display, demo: controller.isDemo)
            draft = NativeScalingDraft(installed: model.installed?.resolutions ?? [])
            if let initialResolution {
                do { try draft.add(initialResolution) }
                catch {
                    customWidth = String(initialResolution.width); customHeight = String(initialResolution.height)
                    model.error = "This display already has 32 sizes. Remove a size below, then add \(initialResolution.label)."
                }
            }
            if let identity = model.identity, identity.nativeWidth > 0, identity.nativeHeight > 0 {
                panelWidth = String(identity.nativeWidth); panelHeight = String(identity.nativeHeight)
            }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("For \(controller.displayTitle(display))").font(.system(size: 16, weight: .semibold))
            Text("Enter a desktop width and height. Installation needs macOS administrator approval and a restart.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Label("Also enables macOS’s shared HiDPI setting. Original settings are backed up for restoration.", systemImage: "info.circle")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if model.identity != nil {
                Text("This editor stays on this display. Identical monitors share its resolution settings.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var generator: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Start with your panel’s native pixel size").font(.system(size: 12, weight: .semibold))
            HStack(spacing: 9) {
                dimensionField("Panel width", text: $panelWidth)
                Text("×").foregroundStyle(.secondary)
                dimensionField("Panel height", text: $panelHeight)
                Spacer(minLength: 0)
                Button("Add suggestions", action: generateSizes).craftButton().disabled(!canGenerate || locked)
            }
            Text("Use the monitor’s native specification. Suggestions are added to your list and preserve custom sizes and selections.")
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).craftCard(cornerRadius: 16)
    }

    private var resolutionList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Requested workspace sizes").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(requested.count) selected").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            HStack {
                Text("Looks like").frame(maxWidth: .infinity, alignment: .leading)
                Text("2× render pixels").frame(width: 155, alignment: .leading)
                Text("Availability").frame(width: 112, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            Divider()
            if draft.candidates.isEmpty {
                Text("Enter your own width and height above, or add suggested sizes below.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.vertical, 10)
            }
            ForEach(draft.candidates) { size in
                HStack(spacing: 10) {
                    Toggle(isOn: Binding(get: { draft.selected.contains(size) }, set: {
                        if $0 { draft.selected.insert(size) } else { draft.selected.remove(size) }
                    })) { Text(size.label).font(.system(size: 12, weight: .medium)).monospacedDigit() }
                    .toggleStyle(.checkbox).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Request \(size.label) HiDPI with \(size.backingLabel) render pixels")
                    Text(size.backingLabel).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 155, alignment: .leading)
                    Text(isAvailable(size) ? "Available now" : "Not yet available")
                        .font(.system(size: 10)).foregroundStyle(isAvailable(size) ? CraftTheme.accent : Color.secondary)
                        .frame(width: 112, alignment: .trailing)
                    Button { draft.remove(size) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("Remove \(size.label) from the request list")
                }
                .padding(.vertical, 4)
                .disabled(locked)
            }
        }
    }

    private var customResolution: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Your resolution · looks like").font(.system(size: 12, weight: .semibold))
            HStack(spacing: 9) {
                dimensionField("Width", text: $customWidth)
                Text("×").foregroundStyle(.secondary)
                dimensionField("Height", text: $customHeight)
                Spacer(minLength: 0)
                Button("Add resolution", systemImage: "plus", action: addCustomSize)
                .craftButton().disabled(customSize == nil || locked)
            }
            Text("640 × 480 through 4096 × 2160 logical points. Up to 32 distinct requests. Refresh rates are discovered after activation; this does not request new signal timings.")
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !customWidth.isEmpty || !customHeight.isEmpty {
                Text(customSize.map { "Renders at \($0.backingLabel) pixels (2× HiDPI)." }
                     ?? (draft.candidates.count >= 32 ? "Remove a size from the list before adding another." : "Enter whole dimensions: width 640–4096, height 480–2160."))
                    .font(.system(size: 11)).foregroundStyle(CraftTheme.accent)
            }
        }
        .padding(16).craftCard(cornerRadius: 16)
        .onSubmit(addCustomSize)
    }

    private var installationStatus: some View {
        VStack(alignment: .leading, spacing: 11) {
            if model.installed != nil || model.hasRecoveryBackup {
                if let installed = model.installed {
                    Label("Configuration saved · \(installed.resolutions.filter(isAvailable).count) of \(installed.resolutions.count) sizes available on this display", systemImage: "doc.badge.clock")
                        .font(.system(size: 12, weight: .medium))
                } else {
                    Label("Original configuration backup available", systemImage: "arrow.uturn.backward.circle")
                        .font(.system(size: 12, weight: .medium))
                }
                Text("Restart after installing or removing a configuration, then recheck. Only actual advertised modes appear in the normal picker; newer display drivers can ignore these requests.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("Recheck availability", systemImage: "arrow.clockwise") {
                        controller.refresh(); model.inspect(display, demo: controller.isDemo)
                    }.craftButton().disabled(locked)
                    Spacer(minLength: 0)
                    Button("Restore original configuration…") {
                        Task { await model.apply(.restore, sizes: [], display: display, controller: controller) }
                    }.craftButton().disabled(locked || controller.isDemo)
                }
            } else {
                Label("Installation needs macOS administrator approval", systemImage: "lock.shield")
                    .font(.system(size: 12, weight: .medium))
                Text("The installer saves this display model’s sizes and enables the shared macOS additional-resolution setting. Restore original configuration reverses the model changes and restores that setting after the last configured model is removed.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16).craftCard(cornerRadius: 16)
    }

    private func dimensionField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text).textFieldStyle(.roundedBorder)
            .font(.system(size: 12, design: .monospaced)).frame(width: 120)
            .accessibilityLabel(title).disabled(locked)
    }
    private func isAvailable(_ size: ScaledResolution) -> Bool {
        display.hiDPIModes.contains { $0.width == size.width && $0.height == size.height
            && $0.pixelWidth == size.width * 2 && $0.pixelHeight == size.height * 2 }
    }
    private func generateSizes() {
        let suggestions = ScaledResolution.suggested(panelWidth: Int(panelWidth) ?? 0, panelHeight: Int(panelHeight) ?? 0)
        draft.addSuggestions(suggestions, available: Set(suggestions.filter(isAvailable)))
    }
    private func addCustomSize() {
        guard !locked, let size = customSize else { return }
        do {
            try draft.add(size)
            customWidth = ""; customHeight = ""
            model.error = nil
        } catch { model.error = error.localizedDescription }
    }
}
