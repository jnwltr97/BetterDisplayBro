import BetterDisplayBroCore
import SwiftUI

/// Uses the actual desktop coordinates. Clicking a screen only selects it;
/// changes continue through the existing preview/rollback controller.
struct WorkspaceMapView: View {
    @ObservedObject var controller: DisplayController
    let selectedDisplay: DisplayInfo

    private var screens: [DisplayInfo] { controller.displays.filter { controller.mirrorSourceID($0.id) == nil } }
    private var desktop: CGRect {
        screens.compactMap { controller.desktopBounds(for: $0.id) }.reduce(CGRect.null) { $0.union($1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Label("Your desktop", systemImage: "rectangle.3.group")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                CraftTag(controller.displays.contains(where: \.isMirrored) ? "Mirroring active" : "Extended desktop")
            }
            Text("Select a screen, then use the controls below to change its position.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            GeometryReader { geometry in
                let bounds = desktop
                let scale = bounds.isNull || bounds.width <= 0 || bounds.height <= 0 ? 0
                    : min((geometry.size.width - 40) / bounds.width, (geometry.size.height - 36) / bounds.height)
                ZStack {
                    ForEach(screens) { screen in
                        if let rect = controller.desktopBounds(for: screen.id), scale > 0 {
                            screenTile(screen, width: rect.width * scale, height: rect.height * scale)
                                .position(x: (rect.midX - bounds.midX) * scale + geometry.size.width / 2,
                                          y: (rect.midY - bounds.midY) * scale + geometry.size.height / 2)
                        }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(height: 190)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.04), lineWidth: 1))

            ForEach(Array(controller.displays.enumerated()), id: \.element.id) { index, screen in
                Button { controller.selectedDisplayID = screen.id } label: {
                    HStack(spacing: 9) {
                        Text("\(index + 1)").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(screen.id == selectedDisplay.id ? CraftTheme.accent : Color.secondary)
                            .frame(width: 21, height: 21)
                            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
                        Text(controller.displayTitle(screen)).font(.system(size: 11, weight: .medium)).lineLimit(2)
                        Spacer(minLength: 4)
                        Text(role(for: screen)).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(screen.id == selectedDisplay.id ? .isSelected : [])
            }
        }
        .padding(22)
        .craftCard()
        .disabled(controller.pendingChange != nil)
    }

    private func screenTile(_ screen: DisplayInfo, width: CGFloat, height: CGFloat) -> some View {
        let selected = screen.id == selectedDisplay.id || controller.mirrorSourceID(selectedDisplay.id) == screen.id
        return Button { controller.selectedDisplayID = screen.id } label: {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 9)
                    .fill(LinearGradient(colors: [CraftTheme.lilac.opacity(selected ? 0.32 : 0.12),
                                                  CraftTheme.midnightGlow.opacity(selected ? 0.30 : 0.10)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                if screen.isMain {
                    Capsule().fill(.primary.opacity(0.45)).frame(width: max(12, width * 0.70), height: 3).padding(.top, 6)
                }
                VStack(spacing: 5) {
                    Image(systemName: screen.isBuiltIn ? "laptopcomputer" : "display")
                        .font(.system(size: 19, weight: .light))
                    Text("\((controller.displays.firstIndex { $0.id == screen.id } ?? 0) + 1)")
                        .font(.system(size: 15, weight: .semibold))
                    if width > 120 && height > 85 {
                        Text("\(screen.pointWidth) × \(screen.pointHeight)")
                            .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(selected ? CraftTheme.accent : Color.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: max(1, width - 3), height: max(1, height - 3))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? CraftTheme.accent : Color.primary.opacity(0.25), lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(controller.displayTitle(screen)), \(role(for: screen)), \(screen.pointWidth) by \(screen.pointHeight)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func role(for screen: DisplayInfo) -> String {
        if let sourceID = controller.mirrorSourceID(screen.id),
           let source = controller.displays.first(where: { $0.id == sourceID }) {
            return "Mirrors \(controller.displayTitle(source))"
        }
        if screen.isMain { return "Main display" }
        return screen.isMirrored ? "Mirror source" : "Extended"
    }
}
