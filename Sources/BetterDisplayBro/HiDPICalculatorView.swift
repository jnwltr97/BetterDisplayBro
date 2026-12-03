import BetterDisplayBroCore
import SwiftUI

/// Custom sizes are prepared for one captured display. Physical mode changes
/// retain the reversible preview; installation has its own explicit review.
struct HiDPICalculatorView: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var manager = VirtualDisplayManager.shared
    @ObservedObject private var preferences: DisplayPreferences
    let openVirtualScreens: () -> Void
    let openDisplayControls: () -> Void
    @State private var panelWidth = "2560"
    @State private var panelHeight = "1440"
    @State private var diagonal = "27"
    @State private var logicalWidth = "1920"
    @State private var logicalHeight = "1080"
    @State private var scalePercent = "133.33"
    @State private var creationError: String?
    @State private var scalingDestination: ScalingDestination?
    @State private var displayDrafts: [String: InputDraft] = [:]

    private struct ScalingDestination: Identifiable {
        let id = UUID()
        let display: DisplayInfo
        let resolution: ScaledResolution
    }
    private struct InputDraft {
        let panelWidth: String
        let panelHeight: String
        let diagonal: String
        let logicalWidth: String
        let logicalHeight: String
        let scalePercent: String
    }

    init(controller: DisplayController, openVirtualScreens: @escaping () -> Void,
         openDisplayControls: @escaping () -> Void) {
        self.controller = controller
        self.preferences = controller.preferences
        self.openVirtualScreens = openVirtualScreens
        self.openDisplayControls = openDisplayControls
    }

    private var calculator: HiDPICalculator? {
        guard let width = Int(panelWidth.trimmingCharacters(in: .whitespacesAndNewlines)),
              let height = Int(panelHeight.trimmingCharacters(in: .whitespacesAndNewlines)),
              let inches = Double(diagonal.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")) else { return nil }
        return try? HiDPICalculator(width: width, height: height, diagonalInches: inches)
    }

    private var workspace: HiDPIWorkspace? {
        guard let calculator, let width = Int(logicalWidth.trimmingCharacters(in: .whitespacesAndNewlines)),
              let height = Int(logicalHeight.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return try? calculator.workspace(logicalWidth: width, logicalHeight: height)
    }

    private var customScaleWorkspace: HiDPIWorkspace? {
        guard let calculator,
              let percent = Double(scalePercent.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")) else { return nil }
        return try? calculator.workspace(scale: percent / 100)
    }

    private var offeredModes: [DisplayMode] {
        guard let requestedSize, let display = controller.selectedDisplay else { return [] }
        return display.modes.filter {
            $0.width == requestedSize.width && $0.height == requestedSize.height &&
            $0.pixelWidth == requestedSize.width * 2 && $0.pixelHeight == requestedSize.height * 2 && $0.isHiDPI
        }
    }

    private var requestedSize: ScaledResolution? {
        guard let width = Int(logicalWidth.trimmingCharacters(in: .whitespacesAndNewlines)),
              let height = Int(logicalHeight.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let size = ScaledResolution(width: width, height: height)
        return size.isValid ? size : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            targetCard
            workspaceCard
            availabilityCard
            DisclosureGroup("Panel measurements & sharpness") { panelCard.padding(.top, 12) }
                .font(.callout.weight(.medium))
            practicalGuide
        }
        .onAppear(perform: loadDisplayInputs)
        .onChange(of: controller.selectedDisplay?.uuid) { previous, _ in
            if let previous {
                displayDrafts[previous] = InputDraft(panelWidth: panelWidth, panelHeight: panelHeight, diagonal: diagonal,
                    logicalWidth: logicalWidth, logicalHeight: logicalHeight, scalePercent: scalePercent)
            }
            loadDisplayInputs()
        }
        .sheet(item: $scalingDestination) { destination in
            NativeScalingSetupView(controller: controller, originalDisplay: destination.display,
                                   initialResolution: destination.resolution)
        }
        .onChange(of: panelWidth) { _, _ in creationError = nil }
        .onChange(of: panelHeight) { _, _ in creationError = nil }
        .onChange(of: logicalWidth) { _, _ in creationError = nil }
        .onChange(of: logicalHeight) { _, _ in creationError = nil }
    }

    private var targetCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Choose the display to customize", systemImage: "display")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            if !controller.displays.isEmpty {
                Picker("Display", selection: $controller.selectedDisplayID) {
                    if controller.selectedDisplay == nil { Text("Choose a display").tag(nil as UInt32?) }
                    ForEach(controller.displays) { display in
                        Text(preferences.title(for: display)).tag(Optional(display.id))
                    }
                }
                .controlSize(.large)
                .disabled(controller.pendingChange != nil || controller.scalingSetupInProgress)
            }
            if let display = controller.selectedDisplay {
                Text("Current workspace: \(display.pointWidth) × \(display.pointHeight) · New requests apply to \(preferences.title(for: display)).")
                    .font(.callout).foregroundStyle(.secondary)
                if panelWidth.isEmpty || panelHeight.isEmpty {
                    validationMessage("macOS hasn’t reported this panel’s native size. Enter it under Panel measurements to calculate scale percentages. You can still add a custom width and height.")
                }
            } else {
                Text(controller.displays.isEmpty ? "Connect a display to add custom resolutions. You can still calculate workspace sizes here." : "Choose a connected display to add custom resolutions.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(23).craftCard()
    }

    private var panelCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label("Start with your panel", systemImage: "display")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            Text("Native pixel dimensions are filled from the selected display when available. Check them and the diagonal against your monitor’s specifications.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                numberField("Panel width", text: $panelWidth, suffix: "pixels")
                numberField("Panel height", text: $panelHeight, suffix: "pixels")
                numberField("Diagonal", text: $diagonal, suffix: "inches")
            }
            HStack(spacing: 12) {
                Button("Use 1440p · 27-inch") {
                    panelWidth = "2560"; panelHeight = "1440"; diagonal = "27"
                }
                .craftButton()
            }
            if let calculator {
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(calculator.pixelsPerInch.formatted(.number.precision(.fractionLength(1))))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("physical pixels per inch")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(calculator.aspectRatio)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Text("Calculated from the panel dimensions and diagonal you entered. HiDPI changes rendering density; the panel keeps the same physical pixels.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                validationMessage("Use whole panel dimensions from 240–32768 pixels and a diagonal from 1–200 inches.")
            }
        }
        .padding(23)
        .craftCard()
    }

    private var workspaceCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label("Add your own resolution", systemImage: "plus.circle")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            Text("Enter the desktop size you want. HiDPI renders at twice this width and height for sharper text.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                numberField("Width", text: $logicalWidth, suffix: "logical points")
                numberField("Height", text: $logicalHeight, suffix: "logical points")
            }
            Button {
                guard let display = controller.selectedDisplay, let requestedSize else { return }
                scalingDestination = ScalingDestination(display: display, resolution: requestedSize)
            } label: {
                Label("Add to \(controller.selectedDisplay.map { preferences.title(for: $0) } ?? "display")…", systemImage: "plus")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .craftButton(prominent: true)
            .disabled(requestedSize == nil || controller.selectedDisplay == nil || controller.pendingChange != nil || controller.scalingSetupInProgress)
            Text("Review the resolution before installation. New native modes require administrator approval and a restart.")
                .font(.caption).foregroundStyle(.secondary)
            if requestedSize == nil {
                validationMessage("Custom resolutions support widths from 640–4096 and heights from 480–2160 logical points.")
            }
            if let calculator {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 10)], spacing: 10) {
                    ForEach(calculator.presets) { preset in
                        Button {
                            selectWorkspace(preset)
                        } label: {
                            VStack(spacing: 5) {
                                Text("\(preset.logicalWidth) × \(preset.logicalHeight)")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(preset.isNativeInteger2x ? "Larger text" : preset.logicalWidth == calculator.width ? "Native workspace" : "Scaled workspace")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                        }
                        .craftButton(prominent: workspace?.id == preset.id)
                        .accessibilityLabel("\(preset.logicalWidth) by \(preset.logicalHeight) logical workspace")
                        .accessibilityAddTraits(workspace?.id == preset.id ? .isSelected : [])
                    }
                }
                Menu("More interface scales") {
                    ForEach(calculator.workspaces) { scaled in
                        Button("\(scaled.scale.formatted(.number.precision(.fractionLength(0...2))))× UI · \(scaled.logicalWidth) × \(scaled.logicalHeight)") {
                            selectWorkspace(scaled)
                        }
                    }
                }
                .help("Calculate interface sizes from 1× through 4× in 0.25× steps relative to a native 1× desktop. Every choice uses 2× HiDPI render backing.")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Custom interface scale")
                        .font(.caption.weight(.semibold))
                    HStack(spacing: 12) {
                        TextField("100–400", text: $scalePercent)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.large)
                            .frame(maxWidth: 100)
                            .accessibilityLabel("Custom interface scale, percent, 100 through 400")
                            .onSubmit(applyCustomScale)
                        Text("%")
                            .foregroundStyle(.secondary)
                        Button("Calculate workspace", action: applyCustomScale)
                            .craftButton()
                            .disabled(customScaleWorkspace == nil)
                    }
                }
                Text("Or choose an interface scale from 100–400%. Calculate workspace fills in the width and height above.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if customScaleWorkspace == nil {
                    validationMessage("Enter an interface scale from 100–400%, such as 175 or 233.33.")
                }
            }
            if let workspace {
                Divider()
                HStack(alignment: .top, spacing: 24) {
                    result("Looks like", "\(workspace.logicalWidth) × \(workspace.logicalHeight)", "logical points")
                    result("2× render backing", "\(workspace.backingWidth) × \(workspace.backingHeight)", "rendered pixels")
                }
                Text(scalingGuidance(workspace))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !workspace.matchesNativeAspect {
                    validationMessage("This workspace and panel have different aspect ratios. Mirroring may add borders; choose matching proportions for a full-screen image.")
                }
                if !workspace.canCreateVirtualScreen {
                    validationMessage("Virtual screens support logical sizes from 640 × 480 through 4096 × 2160. This calculation is outside that creation range.")
                }
            } else {
                if let requestedSize {
                    Text("2× HiDPI render: \(requestedSize.backingLabel) pixels. Add panel measurements to compare scaling and sharpness.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(23)
        .craftCard()
    }

    private var availabilityCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label("Availability on this display", systemImage: "checkmark.circle")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            if let display = controller.selectedDisplay {
                if offeredModes.isEmpty {
                    Text("This size isn’t available as a 2× HiDPI mode on \(preferences.title(for: display)) yet. Use Add to \(preferences.title(for: display)) above to request it, then restart and refresh. Availability is checked for this display only.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(controller.isDemo ? "Sample advertised modes for the demo display" : "Available on this screen")
                        .font(.caption.weight(.semibold))
                    ForEach(offeredModes) { mode in
                        HStack(spacing: 12) {
                            Text("\(mode.label) · \(mode.detail)")
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button(mode.id == display.currentModeID ? "Current mode" : "Preview mode") {
                                guard controller.pendingChange == nil else { return }
                                controller.applyMode(display.id, modeID: mode.id, expectedDisplayUUID: display.uuid, expectedMode: mode)
                            }
                            .craftButton(prominent: true)
                            .disabled(controller.pendingChange != nil || mode.id == display.currentModeID)
                            .accessibilityLabel("Preview \(mode.label), \(mode.detail) on \(preferences.title(for: display))")
                        }
                    }
                }
            } else {
                Text("Connect a display to check its advertised modes. The calculator works without one.")
                    .foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { refreshButton; studioButton }
                VStack(alignment: .leading, spacing: 12) { refreshButton; studioButton }
            }
            Text("A calculated backing size is a plan. Only the modes listed above have been reported by macOS, and every mode change uses the Keep/Revert preview.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(23)
        .craftCard()
    }

    private var practicalGuide: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label("Try a virtual HiDPI workspace", systemImage: "display.2")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            Text("Create a separate desktop at your chosen logical size with 2× backing pixels. Then open Virtual screens to view it locally or preview a mirror relationship from the studio. Mirroring and the destination mode determine the final image.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Create virtual HiDPI workspace", systemImage: "plus.rectangle.on.rectangle", action: createWorkspace)
                .craftButton(prominent: true)
                .disabled(controller.isDemo || !controller.canModifyDisplayConfiguration || !manager.isSupported || workspace?.canCreateVirtualScreen != true)
            Text("Requests a 60 Hz desktop for this app session. No physical monitor mode is changed by this button.")
                .font(.caption).foregroundStyle(.secondary)
            if controller.isDemo {
                Text("Preview mode: calculations and sample mode previews work; virtual creation and saved preferences stay disabled.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !manager.isSupported {
                validationMessage("This macOS build does not expose the virtual-display API. You can still use the calculator and advertised display modes.")
            } else if controller.pendingChange != nil {
                Text("Keep or revert the pending display preview before creating a virtual screen.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let creationError { validationMessage(creationError) }
            Button("Open Virtual screens", action: openVirtualScreens).craftButton()
            Text("Virtual creation adds a desktop to your arrangement. It does not install custom physical-monitor modes or increase your panel’s physical pixel density. Results depend on macOS, your connection, and the final output resolution; scaled rendering can use more graphics resources.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(23)
        .craftCard()
    }

    private var displaySettingsButton: some View {
        Button("Open macOS Displays settings", action: openSystemDisplaySettings).craftButton()
    }

    private var refreshButton: some View {
        Button("Refresh availability", systemImage: "arrow.clockwise", action: controller.refresh).craftButton()
            .disabled(controller.pendingChange != nil || controller.scalingSetupInProgress)
    }

    private var studioButton: some View {
        Button("Open selected display in studio", action: openDisplayControls).craftButton()
            .disabled(controller.selectedDisplay == nil)
    }

    private func numberField(_ title: String, text: Binding<String>, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold))
            TextField(title, text: text).textFieldStyle(.roundedBorder).controlSize(.large)
                .accessibilityLabel("\(title), \(suffix)")
            Text(suffix).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func result(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 23, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func validationMessage(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.callout)
            .foregroundStyle(CraftTheme.accent)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func scalingGuidance(_ workspace: HiDPIWorkspace) -> String {
        if workspace.isNativeInteger2x {
            return "Clean integer 2×: the render backing matches your panel pixels exactly. Each logical point maps to a 2 × 2 block of panel pixels, giving larger text and less workspace than native 1×."
        }
        if workspace.requiresDownsampling {
            let base = "This 2× render is larger than your panel’s \(workspace.physicalWidth) × \(workspace.physicalHeight) pixels. Displaying it at native output requires downsampling."
            if workspace.physicalWidth == 2560 && workspace.physicalHeight == 1440 && workspace.logicalWidth == 1920 && workspace.logicalHeight == 1080 {
                return base + " This 1080p workspace makes text larger than native 1440p while retaining more room than 1280 × 720."
            }
            return base
        }
        return "This backing size is smaller than your panel. Scaling it to fill the panel requires upsampling and may soften the image."
    }

    private func selectWorkspace(_ workspace: HiDPIWorkspace) {
        logicalWidth = String(workspace.logicalWidth)
        logicalHeight = String(workspace.logicalHeight)
        scalePercent = (workspace.scale * 100).formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }

    private func applyCustomScale() {
        guard let customScaleWorkspace else { return }
        logicalWidth = String(customScaleWorkspace.logicalWidth)
        logicalHeight = String(customScaleWorkspace.logicalHeight)
    }

    private func loadDisplayInputs() {
        creationError = nil
        guard let display = controller.selectedDisplay else { return }
        if let draft = displayDrafts[display.uuid] {
            panelWidth = draft.panelWidth; panelHeight = draft.panelHeight; diagonal = draft.diagonal
            logicalWidth = draft.logicalWidth; logicalHeight = draft.logicalHeight; scalePercent = draft.scalePercent
            return
        }
        let model = PhysicalDisplayModel.inspect(display, demo: controller.isDemo)
        panelWidth = model.flatMap { $0.nativeWidth > 0 ? String($0.nativeWidth) : nil } ?? ""
        panelHeight = model.flatMap { $0.nativeHeight > 0 ? String($0.nativeHeight) : nil } ?? ""
        logicalWidth = String(display.pointWidth)
        logicalHeight = String(display.pointHeight)
        diagonal = "27"
        if let nativeWidth = model?.nativeWidth, nativeWidth > 0, display.pointWidth > 0 {
            scalePercent = (Double(nativeWidth) / Double(display.pointWidth) * 100)
                .formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
        }
        if controller.isDemo && ProcessInfo.processInfo.arguments.contains("--preview-custom-resolution") {
            logicalWidth = "1896"; logicalHeight = "1067"; scalePercent = "135"
        }
    }

    private func createWorkspace() {
        guard !controller.isDemo, controller.canModifyDisplayConfiguration,
              let workspace, workspace.canCreateVirtualScreen, manager.isSupported else { return }
        creationError = nil
        let created = manager.create(name: "HiDPI \(workspace.logicalWidth) × \(workspace.logicalHeight)",
                                     width: workspace.logicalWidth, height: workspace.logicalHeight, hiDPI: true,
                                     canReconcile: { [weak controller] in
                                         guard let controller else { return false }
                                         return !controller.isDemo && controller.canModifyDisplayConfiguration
                                     })
        if created { controller.refresh(); openVirtualScreens() }
        else { creationError = manager.errorMessage ?? "macOS did not create the requested virtual workspace." }
    }
}
