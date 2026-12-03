import AppKit
import SwiftUI
import BetterDisplayBroCore

struct DisplayEditorIdentity: Hashable {
    let id: UInt32
    let uuid: String

    init(_ display: DisplayInfo) {
        id = display.id
        uuid = display.uuid
    }

    static func selectionIsCurrent(_ modeID: Int32?, before: [DisplayMode], after: [DisplayMode]) -> Bool {
        guard let modeID, let previous = before.first(where: { $0.id == modeID }) else { return false }
        return after.contains(previous)
    }

    @MainActor
    func validate(in controller: DisplayController) -> Bool {
        guard !uuid.isEmpty, controller.selectedDisplay.map(DisplayEditorIdentity.init) == self else {
            controller.errorMessage = "The selected display connection changed. Select the display again."
            return false
        }
        return true
    }
}

private enum StudioPage: String, CaseIterable {
    case display = "Display studio", scenes = "Saved scenes", virtual = "Virtual screens", resolutions = "Custom resolutions"
}

struct ContentView: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var preferences: DisplayPreferences
    @State private var page = StudioPage.display
    @State private var showingSaveScene = false
    @State private var sceneToDelete: DisplayScene?
    @State private var displaySection = DisplayDetailSection.display

    init(controller: DisplayController) {
        self.controller = controller
        self.preferences = controller.preferences
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--preview-hidpi") { _page = State(initialValue: .resolutions) }
        else if arguments.contains("--preview-virtual") { _page = State(initialValue: .virtual) }
        else if arguments.contains("--preview-scenes") { _page = State(initialValue: .scenes) }
        _displaySection = State(initialValue: arguments.contains("--preview-layout") ? .layout : arguments.contains("--preview-hardware") ? .hardware : .display)
    }

    private var isDemo: Bool { controller.isDemo }

    var body: some View {
        GeometryReader { bounds in studio(compact: bounds.size.width < 900, short: bounds.size.height < 600) }
            .frame(minWidth: 560, minHeight: 340)
    }

    private func studio(compact: Bool, short: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if !compact {
                sidebar
                    .frame(width: 222)
                    .padding(.leading, 16)
                    .padding(.vertical, 16)
            }
            VStack(spacing: 0) {
                if compact { compactNavigation } else { header }
                if let change = controller.pendingChange {
                    ConfirmationBanner(change: change, keep: controller.keepChanges, revert: controller.revertChanges)
                        .padding(.horizontal, compact ? 12 : 28)
                        .padding(.bottom, compact ? 6 : 16)
                }
                if let warning = preferences.persistenceError {
                    MessageStrip(message: warning, isError: true)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 16)
                }
                if let error = controller.errorMessage {
                    MessageStrip(message: error, isError: true)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 16)
                } else if let status = controller.statusMessage {
                    MessageStrip(message: status, isError: false)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 16)
                }
                ScrollView {
                    Group {
                        if page == .resolutions {
                            HiDPICalculatorView(controller: controller, openVirtualScreens: {
                                page = .virtual
                            }, openDisplayControls: {
                                page = .display
                            })
                        } else if page == .virtual {
                            VirtualDisplayControlsView(controller: controller)
                        } else if page == .scenes {
                            scenesPage
                        } else if let display = controller.selectedDisplay {
                            DisplayDetailView(controller: controller, display: display, section: $displaySection, short: short)
                                .id(DisplayEditorIdentity(display))
                        } else {
                            emptyState
                        }
                    }
                    .padding(.horizontal, compact ? 12 : 28)
                    .padding(.top, 3)
                    .padding(.bottom, 28)
                }
                .scrollContentBackground(.hidden)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { CraftBackdrop() }
        .foregroundStyle(.primary)
        .font(.system(size: 13))
        .tint(CraftTheme.accent)
        .sheet(isPresented: $showingSaveScene) {
            SaveSceneSheet { name in
                controller.saveScene(name: name) ? nil : (controller.errorMessage ?? "The scene could not be saved. Try again.")
            }
        }
        .alert("Delete saved scene?", isPresented: Binding(get: { sceneToDelete != nil }, set: { if !$0 { sceneToDelete = nil } }), presenting: sceneToDelete) { scene in
            Button("Delete scene", role: .destructive) { controller.deleteScene(scene); sceneToDelete = nil }
            Button("Cancel", role: .cancel) { sceneToDelete = nil }
        } message: { scene in
            Text("“\(scene.name)” will be removed from this Mac. Your current display settings stay as they are.")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                CraftMark(size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text("BetterDisplayBro")
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("A clearer kind of control.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 25)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    sidebarHeading("Your displays", count: controller.displays.count)
                        .padding(.bottom, 3)
                    ForEach(controller.displays, id: \.id) { display in
                        sidebarItem(
                            title: preferences.title(for: display),
                            subtitle: "\(display.pointWidth) × \(display.pointHeight) · \(refreshLabel(display.refreshRate))",
                            symbol: display.isBuiltIn ? "laptopcomputer" : "display",
                            selected: controller.selectedDisplayID == display.id && page == .display
                        ) {
                            controller.selectedDisplayID = display.id
                            page = .display
                        }
                        .disabled(controller.pendingChange != nil)
                    }
                    Divider()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 13)
                    sidebarHeading("Your workspace", count: nil)
                        .padding(.bottom, 3)
                    sidebarItem(title: "Saved scenes", subtitle: controller.scenes.isEmpty ? "Save a setup you love" : "\(controller.scenes.count) saved setups",
                                symbol: "square.stack.3d.up", selected: page == .scenes) {
                        page = .scenes
                    }
                    sidebarItem(title: "Virtual screens", subtitle: "Create an extra desktop",
                                symbol: "display.2", selected: page == .virtual) {
                        page = .virtual
                    }
                    sidebarItem(title: "Custom resolutions", subtitle: "Your display. Your sizes.",
                                symbol: "viewfinder", selected: page == .resolutions) {
                        page = .resolutions
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            Spacer(minLength: 12)
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 15).padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: isDemo ? "sparkles" : "checkmark.shield")
                        .foregroundStyle(isDemo ? CraftTheme.accent : CraftTheme.mint)
                    Text(isDemo ? "Preview mode" : "Local & private")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(isDemo ? "Sample displays. No system changes." : "Your workspace preferences stay on this Mac.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .padding(12)
        }
        .frame(maxHeight: .infinity)
        .craftGlass(cornerRadius: 26)
    }

    private func sidebarHeading(_ title: String, count: Int?) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
            Spacer()
            if let count {
                Text("\(count)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
    }

    private func sidebarItem(title: String, subtitle: String, symbol: String,
                             selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(selected ? CraftTheme.accent : Color.secondary)
                    .frame(width: 31, height: 34)
                    .background(selected ? CraftTheme.accent.opacity(0.10) : Color.primary.opacity(0.035),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(CraftTheme.detail)
                        .lineLimit(2)
                }
                Spacer(minLength: 2)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(CraftTheme.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .background {
                if selected {
                    Color.clear.craftGlass(cornerRadius: 17, interactive: true, tinted: true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(title)
    }

    private var compactNavigation: some View {
        HStack {
            Menu {
                Section("Displays") {
                    ForEach(controller.displays) { display in
                        Button(preferences.title(for: display)) { controller.selectedDisplayID = display.id; page = .display }
                            .disabled(controller.pendingChange != nil)
                    }
                }
                ForEach(StudioPage.allCases.filter { $0 != .display }, id: \.self) { destination in
                    Button(destination.rawValue) { page = destination }
                }
                Divider()
                SettingsLink { Label("Settings", systemImage: "gearshape") }
            } label: {
                Text(page == .display ? controller.selectedDisplay.map { preferences.title(for: $0) } ?? page.rawValue : page.rawValue)
                    .lineLimit(1)
            }
            .accessibilityLabel("Studio navigation")
            .accessibilityValue(page == .display ? controller.selectedDisplay.map { preferences.title(for: $0) } ?? "Choose a display" : page.rawValue)
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise", action: controller.refresh)
                .disabled(controller.pendingChange != nil)
            Button("Save scene", systemImage: "plus") { showingSaveScene = true }
                .disabled(controller.displays.isEmpty || controller.pendingChange != nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                Text(page.rawValue)
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            CraftGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button { controller.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 20, height: 22)
                    }
                    .craftButton()
                    .controlSize(.large)
                    .accessibilityLabel("Refresh connected displays")
                    .help("Refresh connected displays")
                    .disabled(controller.pendingChange != nil)
                    Button { showingSaveScene = true } label: {
                        Label("Save scene", systemImage: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .fixedSize()
                    }
                    .craftButton(prominent: true)
                    .controlSize(.large)
                    .disabled(controller.displays.isEmpty || controller.pendingChange != nil)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 22)
        .padding(.bottom, 20)
    }

    private var scenesPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            if controller.scenes.isEmpty {
                VStack(spacing: 17) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(CraftTheme.accent)
                        .frame(width: 82, height: 82)
                        .background(CraftTheme.peach.opacity(0.22), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    Text("Make this moment a keeper.")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("Save the modes, colors, and arrangement of your connected displays.\nPreview a saved setup, then keep it when it feels right.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(5)
                    Button("Save current setup") { showingSaveScene = true }
                        .craftButton(prominent: true)
                        .controlSize(.large)
                        .padding(.top, 6)
                        .disabled(controller.displays.isEmpty || controller.pendingChange != nil)
                }
                .padding(32)
                .frame(maxWidth: .infinity, minHeight: 380)
                .craftCard(cornerRadius: 28)
            } else {
                Label("Every preview gives you 15 seconds to Keep or Revert. Disconnected displays are skipped when the rest of the scene is ready.", systemImage: "arrow.uturn.backward.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(controller.scenes, id: \.id) { scene in
                    SceneCardView(controller: controller, scene: scene) { sceneToDelete = scene }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "display.trianglebadge.exclamationmark")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(CraftTheme.accent)
                .frame(width: 92, height: 92)
                .background(CraftTheme.peach.opacity(0.20), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            Text(controller.displays.isEmpty ? "No displays connected" : "Choose a display")
                .font(.system(size: 25, weight: .bold, design: .rounded))
            Text(controller.displays.isEmpty ? "Connect a display, then refresh." : "The previous display connection changed. Choose the display you want to adjust.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if controller.displays.isEmpty {
                Button("Refresh displays", action: controller.refresh).craftButton(prominent: true)
            } else {
                Menu("Choose a display") {
                    ForEach(controller.displays) { display in
                        Button(preferences.title(for: display)) { controller.selectedDisplayID = display.id }
                    }
                }
                .disabled(controller.pendingChange != nil)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, minHeight: 400)
        .craftCard(cornerRadius: 28)
    }
}

enum DisplayDetailSection: String, CaseIterable, Identifiable {
    case display, hardware, layout
    var id: String { rawValue }
    var title: String {
        switch self { case .display: return "Display"; case .hardware: return "Color & hardware"; case .layout: return "Arrangement" }
    }
    var symbol: String {
        switch self { case .display: return "display"; case .hardware: return "slider.horizontal.3"; case .layout: return "rectangle.3.group" }
    }
}

private struct DisplayDetailView: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var preferences: DisplayPreferences
    let display: DisplayInfo
    @Binding var section: DisplayDetailSection
    let short: Bool
    @State private var showingRenameDisplay = false

    init(controller: DisplayController, display: DisplayInfo, section: Binding<DisplayDetailSection>, short: Bool) {
        self.controller = controller
        self.preferences = controller.preferences
        self.display = display
        _section = section
        self.short = short
    }

    private var locked: Bool { !controller.canModifyDisplayConfiguration }
    private var brightness: Binding<Double> {
        Binding(get: { display.brightness }, set: { controller.setLinkedBrightness(display.id, value: $0) })
    }
    private var warmth: Binding<Double> {
        Binding(get: { display.warmth }, set: { controller.setLinkedWarmth(display.id, value: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if short {
                HStack {
                    Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    Text("\(display.pointWidth) × \(display.pointHeight) · \(refreshLabel(display.refreshRate))\(display.isMain ? " · Main display" : "")")
                        .font(.callout)
                    Spacer()
                    displayOptions
                }
                .foregroundStyle(CraftTheme.detail)
                .padding(.horizontal, 6)
            } else {
                hero
            }
            DisplaySectionPicker(selection: $section)
            switch section {
            case .display:
                ResolutionControlsView(controller: controller, display: display)
                HStack(alignment: .top, spacing: 16) {
                AdjustmentCard(title: "Software brightness", symbol: "sun.max.fill", value: brightness,
                               range: 0.15...1, valueText: "\(Int(display.brightness * 100))%",
                               leading: "Dimmer", trailing: "Brighter",
                               note: "Adjusts the image, not the monitor’s backlight.", color: CraftTheme.accent)
                AdjustmentCard(title: "Color warmth", symbol: "sun.haze.fill", value: warmth,
                               range: 0...1, valueText: display.warmth < 0.01 ? "Neutral" : "\(Int(display.warmth * 100))%",
                               leading: "Neutral", trailing: "Warmer",
                               note: "A gentler image for evening work.", color: CraftTheme.warmthControl)
                }
                .disabled(locked || !display.colorSupported)
                if !display.colorSupported {
                    MessageStrip(message: display.colorError ?? "Color adjustment is unavailable for this display.", isError: false, isInformation: true)
                }
                if controller.displays.count > 1 { linkedAdjustmentCard }
            case .hardware:
                ColorDepthCard(controller: controller, display: display)
                HardwareControlsView(display: display, writeGate: controller.hardwareWriteGate, isLocked: locked, writeAllowed: { [weak displayController = controller] in
                    guard let displayController else { return false }
                    return displayController.canModifyDisplayConfiguration
                })
                .disabled(locked)
            case .layout:
                WorkspaceMapView(controller: controller, selectedDisplay: display)
                arrangementCard
            }
            HStack(spacing: 12) {
                Button { controller.restoreColors(display.id) } label: {
                    Label(controller.pendingChange == nil ? "Restore original colors" : "Revert preview and restore this display’s colors", systemImage: "arrow.uturn.backward")
                }
                .disabled(!display.colorSupported)
                Spacer(minLength: 8)
                Button { openDisplaySettings() } label: {
                    Label("macOS display settings", systemImage: "arrow.up.right")
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 2)
        }
        .sheet(isPresented: $showingRenameDisplay) {
            RenameDisplaySheet(originalName: display.name, alias: preferences.alias(for: display)) { name in
                guard DisplayEditorIdentity(display).validate(in: controller) else { return }
                preferences.setAlias(name, for: display)
            }
        }
    }

    private var hero: some View {
        HStack(spacing: 20) {
            DisplayIllustration(isBuiltIn: display.isBuiltIn)
                .frame(width: 150, height: 108)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Circle().fill(CraftTheme.mint).frame(width: 5, height: 5)
                    Text(display.isBuiltIn ? "Built-in display" : "External display")
                    Text("·")
                    Text("Connected")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(CraftTheme.detail)
                Text(preferences.title(for: display))
                    .font(.system(size: 23, weight: .semibold))
                    .tracking(-0.6)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) {
                        CraftPill(text: "\(display.pointWidth) × \(display.pointHeight)")
                        CraftPill(text: refreshLabel(display.refreshRate))
                        if display.isMain { CraftPill(text: "Main display", accented: true) }
                    }
                    Text("\(display.pointWidth) × \(display.pointHeight) · \(refreshLabel(display.refreshRate))\(display.isMain ? " · Main" : "")")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            displayOptions
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [CraftTheme.lilac.opacity(0.12), .clear, CraftTheme.mint.opacity(0.05)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .craftCard()
    }

    private var displayOptions: some View {
        Menu {
            Button("Rename display…", systemImage: "pencil") { showingRenameDisplay = true }
                .disabled(locked)
            Button("Open live viewer", systemImage: "pip") {
                do { try DisplayViewer.open(displayID: display.id, expectedUUID: display.uuid, name: preferences.title(for: display)) }
                catch { controller.errorMessage = error.localizedDescription }
            }
            .disabled(controller.isDemo || locked)
            Divider()
            Button("macOS display settings", systemImage: "arrow.up.right") { openDisplaySettings() }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                .frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 32)
        .accessibilityLabel("Options for \(preferences.title(for: display))")
    }

    private var linkedAdjustmentCard: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 13) {
                Text("Move brightness and warmth together on the displays you choose.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                ForEach(controller.displays) { target in
                    Toggle(isOn: Binding(get: { preferences.isLinked(target) }, set: { preferences.setLinked(target, $0) })) {
                        HStack {
                            Text(preferences.title(for: target))
                            if !target.colorSupported { Text("Unavailable").foregroundStyle(.secondary) }
                        }
                    }
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .disabled(locked || !target.colorSupported)
                    .accessibilityLabel("Link software adjustments for \(preferences.title(for: target))")
                }
                Text("Changes start when you move a slider. Monitor appearance can vary; scenes and color recovery still apply to each display individually.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "link").foregroundStyle(CraftTheme.accent)
                Text("Adjust displays together").font(.system(size: 12, weight: .medium))
                Spacer()
                Text("\(controller.displays.filter { preferences.isLinked($0) }.count) linked")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .padding(17)
        .craftCard(cornerRadius: 18)
    }

    private var arrangementCard: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 11) {
                SectionSymbol(symbol: "rectangle.3.group", color: CraftTheme.mint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Arrange your displays")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text("Display arrangement & mirroring")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if display.isMain {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(CraftTheme.mint)
                        Text("Main display").foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11, weight: .medium))
                } else {
                    Button("Make main display") { controller.setMainDisplay(display.id) }
                        .craftButton()
                        .controlSize(.small)
                        .disabled(display.isMirrored)
                }
            }
            if !display.isMain && controller.displays.count > 1 {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Position beside the main display")
                            .font(.system(size: 13, weight: .medium))
                        Text("Choose the edge your pointer moves across.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    CraftGlassGroup(spacing: 7) {
                        HStack(spacing: 7) {
                            placementButton("Left", symbol: "arrow.left", placement: .left)
                            placementButton("Above", symbol: "arrow.up", placement: .above)
                            placementButton("Below", symbol: "arrow.down", placement: .below)
                            placementButton("Right", symbol: "arrow.right", placement: .right)
                        }
                    }
                }
                Divider()
                Toggle(isOn: Binding(get: {
                    controller.displays.first(where: \.isMain).map { controller.mirrorSourceID(display.id) == $0.id } ?? false
                }, set: { controller.setMirroring(display.id, enabled: $0) })) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Mirror main display").font(.system(size: 13, weight: .medium))
                        Text("Show the same content on both displays.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            } else {
                Text(controller.displays.count > 1 ? "Select another display to position it around this one or mirror its content." : "Connect another display to arrange your workspace or mirror your screen.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if controller.displays.count > 1 {
                HStack(spacing: 12) {
                    Text("Mirror any screen, including a virtual desktop")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Menu("Choose source") {
                        ForEach(controller.displays.filter { $0.id != display.id }) { source in
                            Button(preferences.title(for: source)) { controller.mirrorDisplay(display.id, to: source.id) }
                        }
                        if display.isMirrored {
                            Divider()
                            Button("Use extended desktop") { controller.mirrorDisplay(display.id, to: nil) }
                        }
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            if let sourceID = controller.mirrorSourceID(display.id), let source = controller.displays.first(where: { $0.id == sourceID }) {
                Label("Currently mirroring \(preferences.title(for: source))", systemImage: "rectangle.on.rectangle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(23)
        .craftCard()
        .disabled(locked)
    }

    private func placementButton(_ label: String, symbol: String, placement: DisplayPlacement) -> some View {
        Button { controller.moveDisplay(display.id, placement: placement) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 22, height: 25)
        }
        .craftButton()
        .help("Move \(label.lowercased()) of the main display")
        .accessibilityLabel("Move \(label.lowercased()) of the main display")
        .disabled(display.isMirrored)
    }
}

private struct DisplaySectionPicker: View {
    @Binding var selection: DisplayDetailSection

    var body: some View {
        HStack(spacing: 4) {
            ForEach(DisplayDetailSection.allCases) { section in
                Button { selection = section } label: {
                    Label(section.title, systemImage: section.symbol)
                        .font(.system(size: 12, weight: selection == section ? .semibold : .medium))
                        .foregroundStyle(selection == section ? CraftTheme.accent : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                        .background {
                            if selection == section {
                                Color.clear.craftGlass(cornerRadius: 12, tinted: true)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == section ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Display settings sections")
    }
}

struct QuickControlsView: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var preferences: DisplayPreferences
    let openWindow: () -> Void

    init(controller: DisplayController, openWindow: @escaping () -> Void) {
        self.controller = controller
        self.preferences = controller.preferences
        self.openWindow = openWindow
    }

    var body: some View {
        VStack(spacing: 0) {
            if let change = controller.pendingChange {
                ConfirmationBanner(change: change, keep: controller.keepChanges, revert: controller.revertChanges, compact: true)
                    .padding(10)
            }
            if let error = controller.errorMessage {
                MenuFeedback(message: error, isError: true)
            } else if let status = controller.statusMessage {
                MenuFeedback(message: status, isError: false)
            }
            ScrollView { controls }
        }
        .frame(width: MenuBarContent.width)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 11) {
                CraftMark(size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your displays, at a glance")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Text("BetterDisplayBro · \(controller.displays.count) connected")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if controller.isDemo {
                Label("Preview mode · sample displays", systemImage: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            if let warning = preferences.persistenceError {
                Text(warning)
                    .font(.system(size: 11))
                    .foregroundStyle(CraftTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Display preference warning: \(warning)")
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(controller.displays) { item in
                    MenuBarDisplayRow(controller: controller, preferences: preferences, display: item)
                }
            }
            if let display = controller.selectedDisplay {
                if preferences.isLinked(display) {
                    Label("Software adjustments are linked to your selected display group.", systemImage: "link")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !display.colorSupported {
                    Text(display.colorError ?? "Color controls are unavailable for this display.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                DisclosureGroup("More display controls") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Link brightness and warmth", isOn: Binding(
                            get: { preferences.isLinked(display) },
                            set: { preferences.setLinked(display, $0) }))
                        Button("Make main display") { controller.setMainDisplay(display.id) }
                            .disabled(display.isMain || display.isMirrored)
                        Menu("Arrange relative to main display") {
                            Button("Left") { controller.moveDisplay(display.id, placement: .left) }
                            Button("Right") { controller.moveDisplay(display.id, placement: .right) }
                            Button("Above") { controller.moveDisplay(display.id, placement: .above) }
                            Button("Below") { controller.moveDisplay(display.id, placement: .below) }
                        }
                        .disabled(display.isMain || display.isMirrored || controller.displays.count < 2)
                        Menu("Mirroring") {
                            Button("Stop mirroring") { controller.mirrorDisplay(display.id, to: nil) }
                                .disabled(!display.isMirrored)
                            ForEach(controller.displays.filter { $0.id != display.id }, id: \.id) { source in
                                Button("Mirror \(preferences.title(for: source))") {
                                    controller.mirrorDisplay(display.id, to: source.id)
                                }
                            }
                        }
                        Button("Reset brightness and warmth") {
                            controller.setLinkedBrightness(display.id, value: 1)
                            controller.setLinkedWarmth(display.id, value: 0)
                        }
                        .disabled(!display.colorSupported)
                    }
                    .font(.system(size: 12))
                    .padding(.top, 10)
                    .disabled(!controller.canModifyDisplayConfiguration)
                }
                if !display.isBuiltIn {
                    DisclosureGroup("Monitor hardware") {
                        HardwareControlsView(display: display, writeGate: controller.hardwareWriteGate, isLocked: !controller.canModifyDisplayConfiguration,
                                             writeAllowed: { controller.canModifyDisplayConfiguration })
                            .id(DisplayEditorIdentity(display))
                    }
                }
                HStack {
                    Button("Refresh displays", action: controller.refresh)
                    Spacer()
                    Button("macOS Settings", action: openSystemDisplaySettings)
                }
                .font(.system(size: 11))
                .disabled(controller.pendingChange != nil)
                if !controller.scenes.isEmpty {
                    Menu {
                        ForEach(controller.scenes, id: \.id) { scene in
                            Button(scene.name) { controller.applyScene(scene) }
                                .disabled(!controller.sceneReadiness(scene).canApply)
                        }
                    } label: { Label("Preview saved scene", systemImage: "square.stack.3d.up") }
                    .menuStyle(.borderlessButton)
                    .font(.system(size: 12))
                    .help("Review scene settings and readiness in the studio")
                    .disabled(controller.pendingChange != nil)
                }
            } else {
                Text(controller.displays.isEmpty ? "No displays detected." : "The previous display connection changed.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                if controller.displays.isEmpty {
                    Button("Refresh displays", action: controller.refresh).craftButton()
                } else {
                    Menu("Choose a display") {
                        ForEach(controller.displays) { display in
                            Button(preferences.title(for: display)) { controller.selectedDisplayID = display.id }
                        }
                    }
                    .disabled(controller.pendingChange != nil)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Button(controller.pendingChange == nil ? "Restore colors" : "Revert preview and restore all colors", action: controller.restoreColors)
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(action: openWindow) {
                    Label("Open studio", systemImage: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .craftButton(prominent: true)
            }
        }
        .padding(20)
        .background { CraftBackdrop() }
        .foregroundStyle(.primary)
        .tint(CraftTheme.accent)
    }
}

/// One connected display in the menu bar: its live workspace, its own brightness
/// and warmth, and a resolution menu built from the modes macOS already
/// advertises. Sizes that would need an administrator install are not offered
/// here; that review stays in the studio.
private struct MenuBarDisplayRow: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject var preferences: DisplayPreferences
    let display: DisplayInfo

    private var isSelected: Bool { controller.selectedDisplayID == display.id }
    private var currentRate: String {
        display.modes.first { $0.id == display.currentModeID }?.refreshRateLabel
            ?? DisplayMode(id: 0, width: 0, height: 0, pixelWidth: 0, pixelHeight: 0, refreshRate: display.refreshRate).refreshRateLabel
    }
    private var groups: [DisplayResolutionGroup] {
        DisplayModeCatalog.resolutions(in: display.modes, currentModeID: display.currentModeID)
    }
    private var locked: Bool { !display.colorSupported || !controller.canModifyDisplayConfiguration }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : display.isMain ? "display" : "display.2")
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? CraftTheme.accent : Color.secondary)
                Text(preferences.title(for: display))
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if display.isMain { CraftTag("Main", symbol: "star") }
                if display.isMirrored { CraftTag("Mirror", symbol: "rectangle.on.rectangle") }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { controller.selectedDisplayID = display.id }

            if groups.isEmpty {
                Text("\(display.pointWidth) × \(display.pointHeight) · \(currentRate)")
                    .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Menu {
                    ForEach(groups) { group in
                        Menu(group.label) {
                            ForEach(group.modes) { mode in
                                Button {
                                    controller.applyMode(display.id, modeID: mode.id,
                                                         expectedDisplayUUID: display.uuid, expectedMode: mode)
                                } label: {
                                    Label("\(mode.refreshRateLabel)\(mode.id == display.currentModeID ? " · Current" : "")",
                                          systemImage: mode.id == display.currentModeID ? "checkmark" : "waveform.path")
                                }
                                .disabled(mode.id == display.currentModeID)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(display.pointWidth) × \(display.pointHeight) · \(currentRate)")
                            .font(.system(size: 10)).monospacedDigit()
                        Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Preview another resolution for \(preferences.title(for: display))")
                .accessibilityLabel("Resolution for \(preferences.title(for: display)), \(display.pointWidth) by \(display.pointHeight) at \(currentRate)")
                .disabled(controller.pendingChange != nil)
            }

            adjustment(icon: "sun.max.fill", title: "Brightness", color: CraftTheme.accent,
                       value: display.brightness, range: DisplayAdjustments.minimumBrightness...1,
                       text: "\(Int(display.brightness * 100))%") {
                controller.setLinkedBrightness(display.id, value: $0)
            }
            .disabled(locked)
            adjustment(icon: "sun.haze.fill", title: "Warmth", color: CraftTheme.warmthControl,
                       value: display.warmth, range: 0...1,
                       text: display.warmth < 0.01 ? "Neutral" : "\(Int(display.warmth * 100))%") {
                controller.setLinkedWarmth(display.id, value: $0)
            }
            .disabled(locked)
            if !display.colorSupported {
                Text(display.colorError ?? "Color controls are unavailable for this display.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .craftCard(cornerRadius: 16)
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isSelected ? CraftTheme.accent.opacity(0.4) : .clear, lineWidth: 1)
        }
    }

    private func adjustment(icon: String, title: String, color: Color, value: Double,
                            range: ClosedRange<Double>, text: String,
                            change: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 10)).foregroundStyle(color).frame(width: 12)
            Slider(value: Binding(get: { value }, set: change), in: range)
                .controlSize(.small).tint(color)
            Text(text)
                .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) for \(preferences.title(for: display))")
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            let step = range.upperBound > 2 ? 0.05 : 0.1
            switch direction {
            case .increment: change(min(range.upperBound, value + step))
            case .decrement: change(max(range.lowerBound, value - step))
            @unknown default: break
            }
        }
    }
}

private struct MenuFeedback: View {
    let message: String
    let isError: Bool
    @State private var showDetails = false

    var body: some View {
        Button { showDetails = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle")
                    .foregroundStyle(isError ? Color.orange : CraftTheme.detail)
                Text(message).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption)
            }
            .contentShape(Rectangle())
        }
        .font(.callout)
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .accessibilityLabel("\(isError ? "Error" : "Status"). \(message)")
        .accessibilityHint("Show the full message.")
        .popover(isPresented: $showDetails) {
            ScrollView { Text(message).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }
                .frame(width: 290, height: 140)
        }
    }
}

private struct AdjustmentCard: View {
    let title: String
    let symbol: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let valueText: String
    let leading: String
    let trailing: String
    let note: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            Text(valueText)
                .font(.system(size: 28, weight: .semibold))
                .tracking(-0.9)
                .monospacedDigit()
                .contentTransition(.numericText())
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Slider(value: $value, in: range)
                    .tint(color)
                    .controlSize(.large)
                    .accessibilityLabel(title)
                    .accessibilityValue(valueText)
                HStack(spacing: 8) {
                    Text(leading)
                    Spacer(minLength: 0)
                    Text(trailing)
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }
            Text(note)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 24, alignment: .topLeading)
        }
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .craftCard()
    }
}

struct ConfirmationBanner: View {
    let change: PendingDisplayChange
    let keep: () -> Void
    let revert: () -> Void
    var compact = false
    @AccessibilityFocusState(for: .voiceOver) private var revertFocused: Bool
    @FocusState private var keyboardRevertFocused: Bool

    var body: some View {
        let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: change.isRestorationRequired ? "exclamationmark.triangle" : "timer")
                    .foregroundStyle(CraftTheme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(change.title).font(.headline)
                    if change.isRestorationRequired {
                        Text("Reconnect any missing display, then retry restoration.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text("Reverting in \(change.secondsRemaining) seconds.")
                            .monospacedDigit().font(.callout).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CraftGlassGroup(spacing: 9) {
                HStack(spacing: 9) {
                    Button(change.isRestorationRequired ? "Retry restore" : "Revert", action: revert)
                        .craftButton(prominent: change.isRestorationRequired)
                        .accessibilityLabel(change.isRestorationRequired ? "Retry restore. \(change.title)" : "Revert preview. \(change.title)")
                        .accessibilityHint(change.isRestorationRequired ? "Retries the previous restoration." : "Restores the previous setup. The preview also reverts automatically.")
                        .accessibilityFocused($revertFocused)
                        .focused($keyboardRevertFocused)
                        .accessibilityIdentifier("display-recovery-revert")
                    if !change.isRestorationRequired {
                        Button("Keep changes", action: keep).craftButton(prominent: true)
                            .accessibilityLabel("Keep changes. \(change.title)")
                            .accessibilityIdentifier("display-recovery-keep")
                    }
                }
            }
        }
        .padding(compact ? 12 : 17)
        .background(CraftTheme.peach.opacity(0.10), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .craftCard(cornerRadius: 22)
        .accessibilityElement(children: .contain)
        // Focus once on entry; countdown ticks must not interrupt navigation.
        .onAppear { focusRevert() }
        .onChange(of: change.isRestorationRequired) { _, required in if required { focusRevert() } }
    }

    private func focusRevert() {
        keyboardRevertFocused = true
        revertFocused = true
    }
}

private struct MessageStrip: View {
    let message: String
    let isError: Bool
    var isInformation = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(isError ? Color.orange : CraftTheme.detail)
                .font(.system(size: 15))
            Text(message)
                .font(.system(size: 12))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityLabel("\(isError ? "Error" : isInformation ? "Information" : "Status"): \(message)")
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .craftCard(cornerRadius: 18)
    }
}

private struct CraftPill: View {
    let text: String
    var accented = false

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(accented ? CraftTheme.accent : CraftTheme.detail)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accented ? CraftTheme.accent.opacity(0.10) : Color.primary.opacity(0.045), in: Capsule())
            .fixedSize()
    }
}

private struct SectionSymbol: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(color)
            .frame(width: 39, height: 39)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct CraftMark: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                .fill(LinearGradient(colors: [CraftTheme.lilac.opacity(0.45), CraftTheme.midnightGlow.opacity(0.12), CraftTheme.mint.opacity(0.18)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                .strokeBorder(.white.opacity(0.65), lineWidth: 0.7)
            Image(systemName: "display")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(CraftTheme.accent)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct DisplayIllustration: View {
    let isBuiltIn: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width * 0.92
            let height = width * 0.60
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(LinearGradient(colors: [Color(white: colorScheme == .dark ? 0.37 : 0.92), Color(white: colorScheme == .dark ? 0.18 : 0.71)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(.white.opacity(0.65), lineWidth: 0.8)
                    SunriseArtwork()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(6)
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(.black.opacity(0.09), lineWidth: 0.5)
                }
                .frame(width: width, height: height)
                if isBuiltIn {
                    UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5)
                        .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.61)], startPoint: .top, endPoint: .bottom))
                        .frame(width: min(geometry.size.width, width * 1.07), height: 8)
                        .overlay(alignment: .top) {
                            Capsule().fill(.black.opacity(0.12)).frame(width: 34, height: 2)
                        }
                } else {
                    Rectangle()
                        .fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.58)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 21, height: 19)
                    Capsule()
                        .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.65)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 78, height: 5)
                }
            }
            .shadow(color: CraftTheme.rose.opacity(0.20), radius: 15, x: 0, y: 9)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
    }
}

private struct SunriseArtwork: View {
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                LinearGradient(colors: isDark
                               ? [CraftTheme.midnight, Color(red: 0.20, green: 0.18, blue: 0.43), Color(red: 0.43, green: 0.31, blue: 0.60)]
                               : [Color(red: 0.57, green: 0.73, blue: 0.92),
                                        Color(red: 0.78, green: 0.74, blue: 0.95),
                                        Color(red: 0.96, green: 0.84, blue: 0.90)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(isDark ? Color(red: 0.83, green: 0.79, blue: 1.0) : Color(red: 1.0, green: 0.95, blue: 0.79))
                    .frame(width: height * 0.62, height: height * 0.62)
                    .blur(radius: 0.6)
                    .position(x: width * 0.68, y: height * 0.40)
                LandscapeWave(crest: 0.48, bend: 0.16)
                    .fill(LinearGradient(colors: isDark
                                         ? [Color(red: 0.41, green: 0.34, blue: 0.67), Color(red: 0.29, green: 0.27, blue: 0.55)]
                                         : [Color(red: 0.63, green: 0.66, blue: 0.86), Color(red: 0.52, green: 0.58, blue: 0.80)], startPoint: .top, endPoint: .bottom))
                LandscapeWave(crest: 0.70, bend: -0.24)
                    .fill(LinearGradient(colors: isDark
                                         ? [Color(red: 0.36, green: 0.26, blue: 0.56), Color(red: 0.25, green: 0.21, blue: 0.44)]
                                         : [Color(red: 0.62, green: 0.58, blue: 0.82), Color(red: 0.46, green: 0.49, blue: 0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                LandscapeWave(crest: 0.86, bend: 0.13)
                    .fill(LinearGradient(colors: isDark
                                         ? [Color(red: 0.18, green: 0.20, blue: 0.38), CraftTheme.midnight]
                                         : [Color(red: 0.39, green: 0.48, blue: 0.67), Color(red: 0.30, green: 0.38, blue: 0.60)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .frame(width: width, height: height)
            .clipped()
        }
    }
}

private struct LandscapeWave: Shape {
    let crest: CGFloat
    let bend: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.height * crest))
        path.addCurve(to: CGPoint(x: rect.width, y: rect.height * (crest + bend)),
                      control1: CGPoint(x: rect.width * 0.35, y: rect.height * (crest - 0.32)),
                      control2: CGPoint(x: rect.width * 0.65, y: rect.height * (crest + 0.25)))
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}

private struct SaveSceneSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = "My workspace"
    @State private var errorMessage: String?
    @FocusState private var nameIsFocused: Bool
    let save: (String) -> String?

    private var validName: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 80
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                CraftMark(size: 54)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Keep a little comfort.")
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                    Text("Save your scene and feel at home, anytime.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Text("Capture the modes, brightness, color warmth, arrangement, and mirroring of your connected displays.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(4)
            VStack(alignment: .leading, spacing: 9) {
                Text("Scene name").font(.system(size: 12, weight: .semibold))
                TextField("Scene name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .accessibilityLabel("Scene name")
                    .focused($nameIsFocused)
                    .onSubmit { commit() }
                Text("Use 1–80 characters.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(CraftTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") { dismiss() }
                    .craftButton()
                    .keyboardShortcut(.cancelAction)
                Button("Save scene") { commit() }
                    .craftButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!validName)
            }
            .controlSize(.large)
        }
        .padding(30)
        .frame(width: 480)
        .background { CraftBackdrop() }
        .foregroundStyle(.primary)
        .tint(CraftTheme.accent)
        .onAppear { nameIsFocused = true }
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validName else { return }
        errorMessage = save(trimmed)
        if errorMessage == nil { dismiss() }
    }
}

private struct RenameDisplaySheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameIsFocused: Bool
    @State private var name: String
    let originalName: String
    let save: (String) -> Void

    init(originalName: String, alias: String, save: @escaping (String) -> Void) {
        self.originalName = originalName
        self.save = save
        _name = State(initialValue: alias)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Name your display")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
            Text("Choose a name for \(originalName). It stays on this Mac and is used in the studio and menu bar. Leave the field empty to use its original name.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(originalName, text: $name)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .accessibilityLabel("Custom display name")
                .focused($nameIsFocused)
                .onSubmit { commit() }
            Text("Up to 80 characters.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.craftButton().keyboardShortcut(.cancelAction)
                Button("Save name", action: commit).craftButton(prominent: true).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).count > 80)
            }
        }
        .padding(28)
        .frame(width: 460)
        .background { CraftBackdrop() }
        .onAppear { nameIsFocused = true }
    }

    private func commit() {
        guard name.trimmingCharacters(in: .whitespacesAndNewlines).count <= 80 else { return }
        save(name)
        dismiss()
    }
}

private func refreshLabel(_ rate: Double) -> String {
    DisplayMode(id: 0, width: 0, height: 0, pixelWidth: 0, pixelHeight: 0, refreshRate: rate).refreshRateLabel
}

private func openDisplaySettings() {
    guard let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") else { return }
    NSWorkspace.shared.open(url)
}
