import Foundation
import BetterDisplayBroCore

@MainActor
enum CommandRouterSelfTest {
    static func run() throws {
        let controller = DisplayController(demo: true)
        defer { controller.shutdown() }
        var checks = 0
        var recoveryRequests = 0
        func check(_ result: Bool, _ message: String) throws {
            guard result else { throw DisplayCommand.CommandError("Command router self-test: \(message)") }
            checks += 1
        }
        func execute(_ text: String, enabled: Bool = true) -> Bool {
            guard let url = URL(string: "betterdisplaybro://\(text)") else { return false }
            return DisplayCommandRouter.execute(url, controller: controller, automationEnabled: enabled) {
                recoveryRequests += 1
            }
        }
        let releaseHash = try VerifiedLaunchCommand.codeHash(at: URL(fileURLWithPath: CommandLine.arguments[0]))
        let commandURL = URL(string: "betterdisplaybro://brightness?display=main&value=0.7")!
        let addressed = try VerifiedLaunchCommand.wrap(commandURL, hash: releaseHash)
        try check(try DisplayCommand(url: addressed) == .brightness(.main, 0.7), "the selected release rejected its own addressed URL")
        try check(!DisplayCommandRouter.execute(addressed, controller: controller, automationEnabled: false),
                  "addressed commands bypassed automation settings")
        let stale = try VerifiedLaunchCommand.wrap(commandURL, hash: String(repeating: "0", count: 40))
        try check((try? DisplayCommand(url: stale)) == nil, "another release could execute an addressed command")
        let nested = try VerifiedLaunchCommand.wrap(addressed, hash: releaseHash)
        try check((try? DisplayCommand(url: nested)) == nil, "a nested addressed URL was accepted")
        let before = controller.displays.map(\.brightness)
        try check(!execute("brightness?display=main&value=0.6", enabled: false), "a disabled URL command ran")
        try check(controller.displays.map(\.brightness) == before, "disabled automation changed brightness")
        try check(execute("refresh", enabled: false), "read-only refresh requires automation access")
        try check(execute("brightness?display=main&value=0.6"), "brightness command failed")
        try check(controller.displays.first(where: \.isMain)?.brightness == 0.6, "brightness did not reach the controller")
        try check(!execute("brightness?display=missing&value=0.5"), "missing identity was accepted")
        let initial = controller.displays
        try check(!execute("brightness?display=main&value=0.2&value=0.9"), "ambiguous command was accepted")
        try check(controller.displays.map(\.brightness) == initial.map(\.brightness), "invalid command changed colors")
        guard let main = controller.displays.first(where: \.isMain),
              let differentMode = main.modes.first(where: { $0.id != main.currentModeID }) else {
            throw DisplayCommand.CommandError("Command router demo fixture needs a second mode.")
        }
        try check(execute("mode?display=main&id=\(differentMode.id)"), "mode command failed")
        try check(controller.pendingChange != nil, "automation bypassed preview confirmation")
        try check(recoveryRequests == 1, "a new external preview should present its recovery controls exactly once")
        try check(!execute("warmth?display=main&value=0.4"), "color command bypassed the pending preview lock")
        try check(!execute("keep") && controller.pendingChange != nil, "a URL confirmed an unchecked preview")
        try check(execute("revert", enabled: false), "recovery requires automation access")
        try check(recoveryRequests == 1, "a rejected command or successful revert reopened recovery")
        try check(controller.displays.first(where: \.isMain)?.currentModeID == main.currentModeID, "automation revert lost original mode")
        try check(execute("reset"), "reset command failed")
        try check(controller.displays.allSatisfy { $0.brightness == 1 && $0.warmth == 0 }, "reset did not restore colors")
        for display in controller.displays { controller.preferences.setLinked(display, true) }
        try check(execute("warmth?display=main&value=0.3"), "linked warmth command failed")
        try check(controller.displays.allSatisfy { $0.warmth == 0.3 }, "automation ignored the linked adjustment group")
        try check(execute("reset"), "linked recovery failed")
        try check(!execute("viewer?display=main"), "demo attempted desktop capture")
        try check(!execute("keep"), "keep without a pending preview was accepted")
        var replacement = main
        replacement.uuid += "-replacement"
        try check(DisplayEditorIdentity(replacement) != DisplayEditorIdentity(main), "a recycled display ID preserved the editor draft")
        var reconnected = main
        reconnected.id += 100
        try check(DisplayEditorIdentity(reconnected) != DisplayEditorIdentity(main), "a new display connection preserved the editor draft")
        var reusedMode = differentMode
        reusedMode.refreshRate += 1
        try check(!DisplayEditorIdentity.selectionIsCurrent(differentMode.id, before: main.modes, after: [reusedMode]), "reusing a mode ID for another timing preserved the staged choice")
        try check(GlobalShortcuts.registerBindings(.standard) { _, _ in true } == .active, "successful shortcut registrations were reported as unavailable")
        let partial = GlobalShortcuts.registerBindings(.standard) { action, _ in action != .brighter && action != .restore }
        try check(partial == .conflicts(["⌃⌥⌘↑ (brighter)", "⌃⌥⌘0 (restore colors)"]), "the warning did not identify the unavailable shortcuts")
        var customized = ShortcutBindings.standard
        customized.set(ShortcutBinding(keyCode: 8, label: "C"), for: .cooler)
        let customizedConflicts = GlobalShortcuts.registerBindings(customized) { action, _ in action != .cooler }
        try check(customizedConflicts == .conflicts(["⌃⌥⌘C (cooler)"]), "a customized shortcut was not named in the warning")
        print("Automation self-test passed: \(checks) checks; no hardware changed.")
    }
}
