import BetterDisplayBroCore
import SwiftUI

/// Resolution and timing are separate choices, backed by one exact advertised
/// mode ID. Browsing is local; only Preview changes invokes the controller.
struct ResolutionControlsView: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var preferences: DisplayPreferences
    let display: DisplayInfo
    @State private var selectedModeID: Int32?
    @State private var showingResolutions = false
    @State private var showingRefreshRates = false
    @State private var showingScalingSetup = false
    @State private var pendingInstall: ScaledResolution?
    @State private var ladder: [ScalingLadderEntry] = []
    @State private var includeStandardDensity = false

    init(controller: DisplayController, display: DisplayInfo) {
        self.controller = controller
        self.preferences = controller.preferences
        self.display = display
        let active = display.modes.first { $0.id == display.currentModeID }
        let previewSelection = controller.isDemo && ProcessInfo.processInfo.arguments.contains("--preview-mode-selection")
            ? display.hiDPIModes.first { $0.width == display.pointWidth && $0.height == display.pointHeight && $0.refreshRate > display.refreshRate }
            : nil
        _selectedModeID = State(initialValue: previewSelection?.id ?? active?.id)
        _includeStandardDensity = State(initialValue: active?.isHiDPI == false)
    }

    private var groups: [DisplayResolutionGroup] {
        DisplayModeCatalog.resolutions(in: display.modes, currentModeID: display.currentModeID, includeStandardDensity: includeStandardDensity)
    }
    private var selectedGroup: DisplayResolutionGroup? { groups.first { $0.modes.contains { $0.id == selectedModeID } } }
    private var selectedMode: DisplayMode? { selectedGroup?.modes.first { $0.id == selectedModeID } }
    private var hasChanges: Bool { selectedMode != nil && selectedModeID != display.currentModeID }
    private var currentRate: String {
        display.modes.first { $0.id == display.currentModeID }?.refreshRateLabel
            ?? DisplayMode(id: 0, width: 0, height: 0, pixelWidth: 0, pixelHeight: 0, refreshRate: display.refreshRate).refreshRateLabel
    }
    private var currentSummary: String {
        "\(display.pointWidth) × \(display.pointHeight) · \(currentRate)\(display.modes.first { $0.id == display.currentModeID }?.isHiDPI == true ? "" : " · Standard density")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .foregroundStyle(CraftTheme.accent)
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 34, height: 34)
                    .background(CraftTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Resolution & refresh rate")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Choose your workspace. Then choose how smoothly it moves.")
                        .font(.system(size: 11)).foregroundStyle(CraftTheme.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                CraftTag(groups.isEmpty ? "Unavailable" : includeStandardDensity ? "All modes" : "HiDPI", symbol: groups.isEmpty ? "info.circle" : "sparkles")
            }

            Toggle("Include standard-density resolutions (1×)", isOn: $includeStandardDensity)
                .font(.system(size: 11))
            ResolutionScaleSlider(groups: groups, selectedModeID: $selectedModeID,
                                  currentMode: selectedMode ?? display.modes.first { $0.id == display.currentModeID })
            if groups.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("No HiDPI resolutions available", systemImage: "info.circle")
                        .font(.system(size: 13, weight: .semibold))
                    Text("macOS isn’t offering a HiDPI mode for this display. Add a custom resolution below to request your own workspace size.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open macOS display settings", systemImage: "arrow.up.right") { openSystemDisplaySettings() }
                        .craftButton()
                        .disabled(controller.isDemo)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        fieldLabel("Resolution", detail: "Workspace size")
                        Button { showingResolutions.toggle() } label: {
                            SelectionField(value: selectedGroup?.label ?? "Choose a resolution",
                                           detail: selectedMode?.isHiDPI == true ? "Looks like · HiDPI" : "Looks like · Standard density", symbol: "display")
                        }
                        .buttonStyle(CraftFieldButtonStyle())
                        .accessibilityLabel("Resolution")
                        .accessibilityValue(selectedGroup?.label ?? "Not selected")
                        .accessibilityHint("Opens searchable resolutions. Refresh rates are grouped within each size.")
                        .popover(isPresented: $showingResolutions, arrowEdge: .bottom) {
                            ResolutionOptionsView(groups: groups, selectedModeID: selectedModeID,
                                                  currentModeID: display.currentModeID,
                                                  favoriteIDs: favoriteIDs,
                                                  ladder: ladder,
                                                  prepareInstall: { size in
                                                      pendingInstall = size
                                                      showingResolutions = false
                                                  }) { group in
                                selectedModeID = group.preferredMode(preserving: selectedMode ?? display.modes.first { $0.id == display.currentModeID })?.id
                                showingResolutions = false
                            }
                            .background { CraftBackdrop() }
                            .onExitCommand { showingResolutions = false }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 7) {
                        fieldLabel("Refresh rate", detail: "Motion")
                        Button { showingRefreshRates.toggle() } label: {
                            SelectionField(value: selectedMode?.refreshRateLabel ?? "Choose resolution first",
                                           detail: refreshDetail, symbol: "waveform.path")
                        }
                        .buttonStyle(CraftFieldButtonStyle())
                        .accessibilityLabel("Refresh rate")
                        .accessibilityValue(selectedMode?.refreshRateLabel ?? "Not selected")
                        .disabled(selectedGroup == nil)
                        .popover(isPresented: $showingRefreshRates, arrowEdge: .bottom) {
                            RefreshRateOptionsView(modes: selectedGroup?.modes ?? [], selectedModeID: selectedModeID,
                                                   currentModeID: display.currentModeID, favoriteIDs: favoriteIDs,
                                                   choose: { mode in
                                selectedModeID = mode.id
                                showingRefreshRates = false
                            }, favorite: { preferences.toggleFavorite($0, for: display) })
                            .background { CraftBackdrop() }
                            .onExitCommand { showingRefreshRates = false }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                if let mode = selectedMode {
                    HStack(alignment: .center, spacing: 7) {
                        Image(systemName: "square.dashed")
                        Text("\(mode.backingLabel) render pixels · \(String(format: "%.2g", Double(mode.pixelWidth) / Double(max(1, mode.width))))× backing")
                        Spacer(minLength: 4)
                        Button {
                            preferences.toggleFavorite(mode, for: display)
                        } label: {
                            Label(preferences.isFavorite(mode, for: display) ? "Favorited" : "Favorite this mode",
                                  systemImage: preferences.isFavorite(mode, for: display) ? "star.fill" : "star")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(CraftTheme.accent)
                        .accessibilityLabel(preferences.isFavorite(mode, for: display) ? "Remove selected mode from favorites" : "Favorite selected mode")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(CraftTheme.detail)
                }
            }

            Divider().overlay(.primary.opacity(0.02))
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(hasChanges ? "From \(currentSummary)" : "Current setup")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(hasChanges ? CraftTheme.accent : Color.secondary)
                    Text(hasChanges ? "\(selectedMode?.label ?? "") · \(selectedMode?.refreshRateLabel ?? "")" : currentSummary)
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if hasChanges {
                    Button("Reset", action: resetSelection)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                Button {
                    guard let mode = selectedMode else { return }
                    controller.applyMode(display.id, modeID: mode.id, expectedDisplayUUID: display.uuid, expectedMode: mode)
                } label: {
                    Label("Preview changes", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .craftButton(prominent: true)
                .controlSize(.large)
                .fixedSize()
                .disabled(!hasChanges)
            }
            HStack(alignment: .top, spacing: 12) {
                Label("15 seconds to keep it. Your previous setup returns automatically.", systemImage: "arrow.uturn.backward.circle")
                    .font(.system(size: 10)).foregroundStyle(CraftTheme.detail)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Add custom resolution…", systemImage: "plus.circle") { showingScalingSetup = true }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CraftTheme.accent).fixedSize()
                    .help("Prepare extra HiDPI sizes. Installing requires administrator approval and a restart.")
            }
        }
        .padding(22)
        .craftCard()
        .disabled(controller.pendingChange != nil || controller.scalingSetupInProgress)
        .sheet(isPresented: $showingScalingSetup) { NativeScalingSetupView(controller: controller, originalDisplay: display) }
        .sheet(item: $pendingInstall) { size in
            NativeScalingSetupView(controller: controller, originalDisplay: display, initialResolution: size)
        }
        .task(id: ladderIdentity) { reloadLadder() }
        .onChange(of: includeStandardDensity) { _, _ in
            if !groups.contains(where: { $0.modes.contains { $0.id == selectedModeID } }) {
                selectedModeID = groups.first?.preferredMode(preserving: selectedMode)?.id
            }
        }
        .onChange(of: display.currentModeID) { _, _ in resetSelection() }
        .onChange(of: display.modes) { before, after in
            if !DisplayEditorIdentity.selectionIsCurrent(selectedModeID, before: before, after: after) {
                resetSelection()
                showingResolutions = false
                showingRefreshRates = false
            }
        }
        .onChange(of: controller.pendingChange != nil) { _, locked in
            if locked { showingResolutions = false; showingRefreshRates = false }
        }
    }

    private var favoriteIDs: Set<Int32> { Set(display.modes.filter { preferences.isFavorite($0, for: display) }.map(\.id)) }

    /// Native panel pixels are read from the display itself. A built-in,
    /// virtual, or unverifiable connection reports none, so the ladder stays
    /// empty rather than proposing sizes it cannot authorize. Reading costs a
    /// full mode enumeration, so it is cached per display and mode list instead
    /// of running on every redraw.
    private var ladderIdentity: String { "\(display.uuid)|\(display.modes.count)" }

    private func reloadLadder() {
        guard let panel = PhysicalDisplayModel.inspect(display, demo: controller.isDemo) else {
            ladder = []
            return
        }
        ladder = ScalingLadder.entries(nativeWidth: Int(panel.nativeWidth), nativeHeight: Int(panel.nativeHeight),
                                       advertised: ScalingLadder.advertisedSizes(in: display.hiDPIModes))
    }
    private var refreshDetail: String {
        let count = selectedGroup?.refreshRateCount ?? 0
        return count == 1 ? "1 available rate" : "\(count) available rates"
    }
    private func resetSelection() {
        let current = display.modes.first { $0.id == display.currentModeID }
        if current?.isHiDPI == false { includeStandardDensity = true }
        selectedModeID = current?.id
    }
    private func fieldLabel(_ title: String, detail: String) -> some View {
        HStack {
            Text(title).font(.system(size: 11, weight: .semibold))
            Spacer(minLength: 0)
            Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
}

private struct SelectionField: View {
    let value: String
    let detail: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17, weight: .regular))
                .foregroundStyle(CraftTheme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 5) {
                Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct ResolutionOptionsView: View {
    let groups: [DisplayResolutionGroup]
    let selectedModeID: Int32?
    let currentModeID: Int32
    let favoriteIDs: Set<Int32>
    /// Workspace sizes the panel supports but macOS does not advertise. They are
    /// requests only: nothing here changes a mode, and each one must be prepared
    /// through the administrator-reviewed installer before it can be chosen.
    var ladder: [ScalingLadderEntry] = []
    var prepareInstall: ((ScaledResolution) -> Void)? = nil
    let choose: (DisplayResolutionGroup) -> Void
    @State private var showingLadder = false
    @State private var search = ""
    @State private var favoritesOnly = false
    @State private var highlightedID: String?
    @FocusState private var searchFocused: Bool

    private var filtered: [DisplayResolutionGroup] {
        groups.filter { $0.matches(search) && (!favoritesOnly || isFavorite($0)) }
            .sorted {
                if isFavorite($0) != isFavorite($1) { return isFavorite($0) }
                if $0.width != $1.width { return $0.width < $1.width }
                return $0.height < $1.height
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Choose a resolution").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text("Resolutions").font(.system(size: 10, weight: .semibold)).foregroundStyle(CraftTheme.accent)
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search size or refresh rate", text: $search)
                        .textFieldStyle(.plain).font(.system(size: 12))
                        .focused($searchFocused)
                        .onSubmit { if let group = filtered.first(where: { $0.id == highlightedID }) ?? filtered.first { choose(group) } }
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear resolution search")
                    }
                }
                .padding(11)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                HStack {
                    Text("\(filtered.count) workspace sizes").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Toggle(isOn: $favoritesOnly) { Label("Favorites", systemImage: "star") }
                        .toggleStyle(.button).buttonStyle(.borderless)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(favoritesOnly ? CraftTheme.accent : Color.secondary)
                        .accessibilityLabel("Show favorite resolutions only")
                }
            }
            .padding(16)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        if filtered.isEmpty {
                            VStack(spacing: 9) {
                                Image(systemName: favoritesOnly ? "star" : "magnifyingglass")
                                    .font(.system(size: 24, weight: .light))
                                Text(favoritesOnly ? "No matching favorites" : "No matching resolutions")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(favoritesOnly ? "Star a refresh rate to save its resolution here." : "Try a workspace width, such as 2560.")
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 32)
                        }
                        ForEach(filtered) { group in
                            resolutionRow(group).id(group.id)
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: mainListMaxHeight)
                .onChange(of: highlightedID) { _, id in if let id { proxy.scrollTo(id) } }
            }
            if let prepareInstall, !installableLadder.isEmpty {
                Divider()
                DisclosureGroup(isExpanded: $showingLadder) {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(installableLadder) { entry in
                                ladderRow(entry, prepare: prepareInstall)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .frame(maxHeight: 168)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sizes macOS is not offering yet")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(installableLadder.count) more workspaces this panel can show. Preparing one asks macOS to install it, then it appears above after a restart.")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
            }
            Divider()
            Label("One size, all its refresh rates. Choose motion next.", systemImage: "info.circle")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .padding(14)
        }
        .frame(width: 390)
        .onAppear { searchFocused = true }
        .onChange(of: search) { _, _ in highlightedID = filtered.first?.id }
        .onChange(of: favoritesOnly) { _, _ in highlightedID = filtered.first?.id }
        .onKeyPress(.downArrow) { moveHighlight(1); return .handled }
        .onKeyPress(.upArrow) { moveHighlight(-1); return .handled }
    }

    private func resolutionRow(_ group: DisplayResolutionGroup) -> some View {
        let selected = group.modes.contains { $0.id == selectedModeID }
        let current = group.modes.contains { $0.id == currentModeID }
        let density = group.modes.allSatisfy(\.isHiDPI) ? "HiDPI" : group.modes.contains(where: \.isHiDPI) ? "Standard / HiDPI" : "Standard"
        return Button { choose(group) } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(selected ? CraftTheme.accent : Color.secondary.opacity(0.45), lineWidth: 1.5)
                    .frame(width: 32, height: max(14, min(28, 32 * CGFloat(group.height) / CGFloat(max(1, group.width)))))
                    .frame(width: 34, height: 30)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(group.label).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                        if isFavorite(group) { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(CraftTheme.accent) }
                    }
                    Text("\(group.refreshRateCount) refresh \(group.refreshRateCount == 1 ? "rate" : "rates") · \(density)")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                if current { Text("Current").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary) }
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15)).foregroundStyle(selected ? CraftTheme.accent : Color.secondary.opacity(0.25))
            }
            .padding(.horizontal, 12).padding(.vertical, 12)
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .background(selected || highlightedID == group.id ? CraftTheme.accent.opacity(0.09) : .clear,
                        in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.label), \(group.refreshRateCount) refresh rates\(current ? ", current resolution" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { if $0 { highlightedID = group.id } }
    }

    /// The advertised list gives way when the ladder is open, so the popover
    /// never grows past the screen or draws one list over the other.
    private var mainListMaxHeight: CGFloat { showingLadder && prepareInstall != nil ? 186 : 310 }

    private var installableLadder: [ScalingLadderEntry] {
        ladder.filter { !$0.isAdvertised && $0.resolution.isValid }
    }

    private func ladderRow(_ entry: ScalingLadderEntry, prepare: @escaping (ScaledResolution) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(entry.label)
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
            Text("\(entry.scalePercent)%")
                .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
            Spacer(minLength: 2)
            Button("Prepare", systemImage: "plus.circle") { prepare(entry.resolution) }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CraftTheme.accent)
                .help("Open the administrator-reviewed installer with \(entry.label) ready to add.")
                .accessibilityLabel("Prepare \(entry.label) workspace")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func isFavorite(_ group: DisplayResolutionGroup) -> Bool { group.modes.contains { favoriteIDs.contains($0.id) } }
    private func moveHighlight(_ delta: Int) {
        guard !filtered.isEmpty else { return }
        let index = highlightedID.flatMap { id in filtered.firstIndex { $0.id == id } } ?? (delta > 0 ? -1 : filtered.count)
        highlightedID = filtered[min(filtered.count - 1, max(0, index + delta))].id
    }
}

struct RefreshRateOptionsView: View {
    let modes: [DisplayMode]
    let selectedModeID: Int32?
    let currentModeID: Int32
    let favoriteIDs: Set<Int32>
    let choose: (DisplayMode) -> Void
    let favorite: (DisplayMode) -> Void
    @State private var highlightedID: Int32?
    @FocusState private var keyboardFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Choose a refresh rate").font(.system(size: 15, weight: .semibold))
                Text(modes.first.map { "Available at \($0.label)" } ?? "Choose a resolution first")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(16)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(modes) { mode in rateRow(mode).id(mode.id) }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 310)
                .onChange(of: highlightedID) { _, id in if let id { proxy.scrollTo(id) } }
            }
            Divider()
            Text("Higher rates make movement smoother. Only rates offered by macOS appear here.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
        }
        .frame(width: 320)
        .focusable().focused($keyboardFocused).focusEffectDisabled()
        .onAppear { highlightedID = selectedModeID; keyboardFocused = true }
        .onKeyPress(.downArrow) { moveHighlight(1); return .handled }
        .onKeyPress(.upArrow) { moveHighlight(-1); return .handled }
        .onKeyPress(.return) {
            if let mode = modes.first(where: { $0.id == highlightedID }) { choose(mode) }
            return .handled
        }
    }

    private func rateRow(_ mode: DisplayMode) -> some View {
        let selected = mode.id == selectedModeID
        let duplicateRate = modes.filter { $0.refreshRateLabel == mode.refreshRateLabel }.count > 1
        return HStack(spacing: 4) {
            Button { choose(mode) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.path").foregroundStyle(CraftTheme.accent)
                        .font(.system(size: 17)).frame(width: 26)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(mode.refreshRateLabel) · \(mode.isHiDPI ? "HiDPI" : "1×")").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        Text(duplicateRate ? "\(mode.backingLabel) render pixels" : mode.id == currentModeID ? "Currently in use" : "Available for this resolution")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                    if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(CraftTheme.accent) }
                }
                .padding(.leading, 12).padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(mode.refreshRateLabel), \(mode.backingLabel) render pixels\(mode.id == currentModeID ? ", currently in use" : "")")
            .accessibilityAddTraits(selected ? .isSelected : [])
            Button { favorite(mode) } label: {
                Image(systemName: favoriteIDs.contains(mode.id) ? "star.fill" : "star")
                    .font(.system(size: 12)).frame(width: 30, height: 38)
                    .foregroundStyle(favoriteIDs.contains(mode.id) ? CraftTheme.accent : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(favoriteIDs.contains(mode.id) ? "Unfavorite" : "Favorite") \(mode.label), \(mode.refreshRateLabel), \(mode.backingLabel) render pixels")
            .padding(.trailing, 6)
        }
        .background(selected || highlightedID == mode.id ? CraftTheme.accent.opacity(0.09) : .clear,
                    in: RoundedRectangle(cornerRadius: 12))
        .onHover { if $0 { highlightedID = mode.id } }
    }

    private func moveHighlight(_ delta: Int) {
        guard !modes.isEmpty else { return }
        let index = highlightedID.flatMap { id in modes.firstIndex { $0.id == id } } ?? (delta > 0 ? -1 : modes.count)
        highlightedID = modes[min(modes.count - 1, max(0, index + delta))].id
    }
}

/// Renders the production dropdown contents side by side for visual checks.
/// All interactions stay in this local fixture, including favorite changes.
struct ModeOptionsPreview: View {
    let display: DisplayInfo
    @State private var selectedID: Int32?
    @State private var favoriteIDs: Set<Int32> = []

    init(display: DisplayInfo) {
        self.display = display
        _selectedID = State(initialValue: display.preferredHiDPIModeID)
    }

    private var groups: [DisplayResolutionGroup] { DisplayModeCatalog.resolutions(in: display.modes, currentModeID: display.currentModeID) }
    private var ladder: [ScalingLadderEntry] {
        guard let panel = PhysicalDisplayModel.inspect(display, demo: true) else { return [] }
        return ScalingLadder.entries(nativeWidth: Int(panel.nativeWidth), nativeHeight: Int(panel.nativeHeight),
                                     advertised: ScalingLadder.advertisedSizes(in: display.hiDPIModes))
    }
    private var selectedMode: DisplayMode? { display.hiDPIModes.first { $0.id == selectedID } }
    private var modes: [DisplayMode] { groups.first { $0.modes.contains { $0.id == selectedID } }?.modes ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                Text("A clearer choice.").font(.system(size: 24, weight: .semibold)).tracking(-0.6)
                Text("One resolution. Every available refresh rate. No repeated rows.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 18) {
                ResolutionOptionsView(groups: groups, selectedModeID: selectedID,
                                      currentModeID: display.currentModeID, favoriteIDs: favoriteIDs,
                                      ladder: ladder, prepareInstall: { _ in }) {
                    selectedID = $0.preferredMode(preserving: selectedMode)?.id
                }
                .craftCard(cornerRadius: 20)
                RefreshRateOptionsView(modes: modes, selectedModeID: selectedID,
                                       currentModeID: display.currentModeID, favoriteIDs: favoriteIDs,
                                       choose: { selectedID = $0.id }, favorite: {
                    if !favoriteIDs.insert($0.id).inserted { favoriteIDs.remove($0.id) }
                })
                .craftCard(cornerRadius: 20)
            }
            Spacer(minLength: 0)
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { CraftBackdrop() }
    }
}

/// Each stop is a real workspace size; refresh and backing variants stay attached.
struct ResolutionScaleSlider: View {
    let groups: [DisplayResolutionGroup]
    @Binding var selectedModeID: Int32?
    let currentMode: DisplayMode?

    private var index: Int {
        groups.firstIndex { $0.modes.contains { $0.id == selectedModeID } }
            ?? groups.firstIndex { $0.width == currentMode?.width && $0.height == currentMode?.height } ?? 0
    }

    var body: some View {
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Scaling").fontWeight(.medium)
                    Spacer()
                    Text(groups[index].label).monospacedDigit()
                }
                Slider(value: Binding(get: { Double(index) }, set: { value in
                    let stop = min(groups.count - 1, max(0, Int(value.rounded())))
                    selectedModeID = groups[stop].preferredMode(preserving: currentMode)?.id
                }), in: 0...Double(max(1, groups.count - 1)), step: 1)
                .disabled(groups.count < 2)
                .accessibilityLabel("Resolution scaling")
                .accessibilityValue(groups[index].label)
                HStack {
                    Text("Larger text")
                    Spacer()
                    Text("More space")
                }
                .foregroundStyle(.secondary)
            }
            .font(.system(size: 11))
        }
    }
}
