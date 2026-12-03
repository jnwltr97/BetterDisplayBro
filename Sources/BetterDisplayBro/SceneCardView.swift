import SwiftUI
import BetterDisplayBroCore

/// Read-only assessment stays separate from the live checks made on Preview.
struct SceneCardView: View {
    @ObservedObject var controller: DisplayController
    let scene: DisplayScene
    let delete: () -> Void

    var body: some View {
        let readiness = controller.sceneReadiness(scene)
        VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(scene.name)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(scene.displays.count) \(scene.displays.count == 1 ? "display" : "displays") · Saved \(scene.createdAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button("Preview scene") { controller.applyScene(scene) }
                    .craftButton(prominent: true)
                    .fixedSize()
                    .accessibilityLabel("Preview scene \(scene.name)")
                    .help("Choose Keep within 15 seconds, or the previous setup returns automatically")
                    .disabled(controller.pendingChange != nil || !readiness.canApply)
                Menu {
                    Button("Delete scene", role: .destructive, action: delete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .accessibilityLabel("Options for \(scene.name)")
                .help("Scene options")
                .fixedSize()
                .disabled(controller.pendingChange != nil)
            }

            VStack(alignment: .leading, spacing: 7) {
                Label(readiness.canApply
                      ? (readiness.skippedDisplayCount > 0 ? "Ready for connected displays" : "Ready to preview")
                      : "Needs attention before preview",
                      systemImage: readiness.canApply
                      ? (readiness.skippedDisplayCount > 0 ? "info.circle" : "checkmark.circle")
                      : "exclamationmark.triangle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(readiness.canApply ? Color.primary : CraftTheme.accent)
                ForEach(readiness.blockers, id: \.self) { reason in
                    Text(reason)
                        .foregroundStyle(.primary)
                }
                ForEach(readiness.warnings, id: \.self) { warning in
                    Text(warning)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 11))
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))

            ForEach(Array(readiness.displays.enumerated()), id: \.offset) { index, entry in
                if index > 0 { Divider() }
                savedDisplayRow(entry)
            }
        }
        .padding(24)
        .craftCard()
    }

    private func savedDisplayRow(_ entry: SceneDisplayReadiness) -> some View {
        let saved = entry.savedDisplay
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(displayName(for: entry), systemImage: "display")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Label(connectionLabel(entry), systemImage: entry.connectedDisplayID == nil ? "circle.dashed" : "cable.connector")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            Text(saved.mode.map { "\($0.label) · \($0.detail)" } ?? "Keep current resolution and refresh rate")
            Text("Software brightness \(percentage(saved.brightness))% · Warmth \(percentage(saved.warmth))%")
            Text(layoutDescription(saved))
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func displayName(for entry: SceneDisplayReadiness) -> String {
        if let id = entry.connectedDisplayID, let display = controller.displays.first(where: { $0.id == id }) {
            return controller.displayTitle(display)
        }
        return entry.savedDisplay.name
    }

    private func connectionLabel(_ entry: SceneDisplayReadiness) -> String {
        switch entry.status {
        case .ready: return "Connected"
        case .disconnected: return "Skipped · disconnected"
        case .blocked: return "Needs attention"
        }
    }

    private func layoutDescription(_ display: SceneDisplay) -> String {
        guard let layout = display.layout else { return "Keep current arrangement" }
        if let sourceUUID = layout.mirrorSourceUUID {
            let matches = controller.displays.filter { $0.uuid == sourceUUID }
            let sourceName = matches.count == 1 ? controller.displayTitle(matches[0])
                : scene.displays.first(where: { $0.uuid == sourceUUID })?.name ?? "saved source display"
            return "Mirror: \(sourceName)"
        }
        return "Extended desktop · Position (\(layout.x), \(layout.y))"
    }

    private func percentage(_ value: Double) -> Int {
        Int((value.isFinite ? min(1, max(0, value)) * 100 : 0).rounded())
    }
}
