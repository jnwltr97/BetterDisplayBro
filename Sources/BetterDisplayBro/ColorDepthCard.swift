import BetterDisplayBroCore
import SwiftUI

/// AppKit's screen-depth report describes macOS's screen representation. It is
/// deliberately separate from unverified HDMI/DisplayPort link or panel depth.
struct ColorDepthCard: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var connectionColors: ConnectionColorController
    let display: DisplayInfo
    @State private var chosenModeID: String?

    init(controller: DisplayController, display: DisplayInfo) {
        self.controller = controller
        self.connectionColors = controller.connectionColors
        self.display = display
    }

    private var isDemo: Bool { controller.isDemo }
    private var state: ConnectionColorModeState? { connectionColors.state(for: display.uuid) }
    private var choices: [ConnectionColorMode] { state?.selectableModes ?? [] }
    private var locked: Bool { !controller.canModifyDisplayConfiguration }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 11) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 18)).foregroundStyle(CraftTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(CraftTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Color output").font(.system(size: 15, weight: .semibold))
                    Text("Precision for gradients, photographs, and everyday color.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let mode = state?.currentMode { CraftTag(mode.eotf.label) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(state?.currentMode.map { "\($0.bitDepth)-bit" } ?? "Unavailable")
                    .font(.system(size: 28, weight: .semibold)).tracking(-0.8)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Active connection format").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    if let mode = state?.currentMode {
                        Text("\(mode.encoding.label) · \(mode.range.label) · \(mode.eotf.label)")
                            .font(.system(size: 12))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let reason = state?.unavailableReason {
                Label(reason, systemImage: "info.circle")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if choices.isEmpty {
                Text("No verified 8-bit or 10-bit alternatives are available at this signal timing and SDR/HDR state.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Output format").font(.system(size: 11, weight: .semibold))
                    Picker("Supported output format", selection: $chosenModeID) {
                        ForEach(choices) { mode in Text(mode.label).tag(Optional(mode.id)) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.large)
                    .disabled(locked)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 10) {
                    Button(isDemo ? "Preview sample output" : "Preview output format", systemImage: "play.fill") {
                        guard let chosenModeID, DisplayEditorIdentity(display).validate(in: controller) else { return }
                        controller.applyConnectionColorMode(display.id, modeID: chosenModeID)
                    }
                    .craftButton(prominent: true)
                    .controlSize(.large)
                    .disabled(locked || chosenModeID == nil || chosenModeID == state?.currentMode?.id)
                    Text("15 seconds to keep or revert")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Refresh formats", systemImage: "arrow.clockwise") { controller.refreshConnectionColorModes() }
                    .craftButton().disabled(locked)
                Spacer(minLength: 0)
                if isDemo { Label("Sample values", systemImage: "sparkles").font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            Text("Output choices preserve the current SDR/HDR state, signal resolution, and refresh rate.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            DisclosureGroup("Understand color depth & technical details") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("8-bit offers 256 levels per channel. 10-bit offers 1,024, which can make gradients smoother. Neither adds display pixels.")
                    LabeledContent("macOS screen depth", value: display.colorDepth.sampleLabel)
                    LabeledContent("Screen pixel storage", value: display.colorDepth.pixelLabel)
                    Text("Screen-memory depth, connection output, and the panel’s native precision are different. These readouts do not measure the panel or its dithering.")
                    Text("Available formats depend on your display, connection, signal timing, and HDR settings. Only complete formats advertised by macOS for this configuration appear. The previous complete format is preserved for rollback, including when it has another bit depth.")
                    Text("A lower output refresh rate or signal resolution can leave more bandwidth for color precision. HiDPI workspace scaling may keep the physical signal unchanged. Check the monitor’s input-information menu for received signal depth when available.")
                    Button("Open macOS display settings", systemImage: "arrow.up.right") { openSystemDisplaySettings() }
                        .craftButton().disabled(isDemo)
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            }
            .font(.system(size: 12, weight: .medium))
        }
        .padding(22)
        .craftCard()
        .onAppear { updateSelection() }
        .onChange(of: state) { _, _ in updateSelection() }
    }

    private func updateSelection() {
        if let current = state?.currentMode, choices.contains(where: { $0.id == current.id }) {
            chosenModeID = current.id
        } else if !choices.contains(where: { $0.id == chosenModeID }) {
            chosenModeID = choices.first?.id
        }
    }
}
