import AppKit
import BetterDisplayBroCore

@MainActor
enum DisplayCommandRouter {
    @discardableResult
    static func execute(_ url: URL, controller: DisplayController,
                        automationEnabled: Bool = UserDefaults.standard.bool(forKey: "allowDisplayAutomation"),
                        presentRecovery: () -> Void = {}) -> Bool {
        let previous = controller.pendingChange
        defer {
            if let current = controller.pendingChange,
               previous == nil || (current.isRestorationRequired && previous?.isRestorationRequired != true) {
                presentRecovery()
            }
        }
        do {
            let command = try DisplayCommand(url: url)
            controller.errorMessage = nil
            controller.statusMessage = nil
            switch command {
            case .keep:
                throw DisplayCommand.CommandError("Choose Keep in BetterDisplayBro after checking the display.")
            case .revert:
                guard controller.pendingChange != nil else { throw DisplayCommand.CommandError("There is no display preview to revert.") }
                controller.revertChanges()
                return controller.pendingChange == nil
            case .refresh: break
            default:
                guard automationEnabled else {
                    throw DisplayCommand.CommandError("Enable URL automation in BetterDisplayBro Settings to use this command.")
                }
            }
            controller.refresh()
            guard controller.errorMessage == nil else { return false }
            func display(_ target: DisplayCommand.Target) throws -> DisplayInfo {
                let matches: [DisplayInfo]
                switch target {
                case .main: matches = controller.displays.filter(\.isMain)
                case .uuid(let uuid): matches = controller.displays.filter { $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame }
                }
                guard matches.count == 1, let result = matches.first else {
                    throw DisplayCommand.CommandError("The requested display is disconnected or has an ambiguous identity.")
                }
                return result
            }
            switch command {
            case .brightness(let target, let value): controller.setLinkedBrightness(try display(target).id, value: value)
            case .warmth(let target, let value): controller.setLinkedWarmth(try display(target).id, value: value)
            case .reset(let target):
                if let target { controller.restoreColors(try display(target).id) }
                else { controller.restoreColors() }
            case .scene(let id):
                let matches = controller.scenes.filter { $0.id == id }
                guard matches.count == 1, let scene = matches.first else {
                    throw DisplayCommand.CommandError("That saved scene is unavailable or has an ambiguous identity.")
                }
                controller.applyScene(scene)
            case .mode(let target, let id):
                let selected = try display(target)
                guard let mode = selected.modes.first(where: { $0.id == id }) else {
                    throw DisplayCommand.CommandError("That mode is no longer advertised by the display. Refresh diagnostics.")
                }
                controller.applyMode(selected.id, modeID: id, expectedDisplayUUID: selected.uuid, expectedMode: mode)
            case .primary(let target): controller.setMainDisplay(try display(target).id)
            case .arrange(let target, let placement): controller.moveDisplay(try display(target).id, placement: placement)
            case .mirror(let target, let source):
                let selected = try display(target)
                switch source {
                case .off: controller.mirrorDisplay(selected.id, to: nil)
                case .display(let source): controller.mirrorDisplay(selected.id, to: try display(source).id)
                }
            case .viewer(let target):
                guard !controller.isDemo else { throw DisplayCommand.CommandError("Demo mode does not capture displays.") }
                let selected = try display(target)
                try DisplayViewer.open(displayID: selected.id, expectedUUID: selected.uuid, name: selected.name)
            case .refresh, .revert, .keep: break
            }
            if controller.errorMessage != nil { return false }
            if controller.statusMessage == nil { controller.statusMessage = "Automation command applied\(controller.isDemo ? " in demo mode" : "")." }
            return true
        } catch {
            controller.errorMessage = "Automation: \(error.localizedDescription)"
            return false
        }
    }
}
