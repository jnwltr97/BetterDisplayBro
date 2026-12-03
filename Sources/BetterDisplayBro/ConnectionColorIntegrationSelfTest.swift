import BetterDisplayBroCore
import Foundation

/// Exercises the shared controller banner, locks and Keep/Revert routing with
/// the demo transport. Native output APIs are never invoked by this test.
@MainActor
enum ConnectionColorIntegrationSelfTest {
    static func run() throws {
        let controller = DisplayController(demo: true)
        defer { controller.shutdown() }
        var checks = 0
        func check(_ result: Bool, _ message: String) throws {
            guard result else { throw ConnectionColorError.unavailable("Output integration self-test: \(message)") }
            checks += 1
        }
        let display = controller.displays[0]
        guard let original = controller.connectionColors.state(for: display.uuid)?.currentMode,
              let target = controller.connectionColors.state(for: display.uuid)?.selectableModes.first(where: { $0.id != original.id }),
              let otherDesktopMode = display.modes.first(where: { $0.id != display.currentModeID }) else {
            throw ConnectionColorError.unavailable("The demo must provide two output and desktop modes.")
        }
        controller.applyConnectionColorMode(display.id, modeID: target.id)
        try check(controller.pendingChange?.secondsRemaining == 15 && controller.connectionColors.hasPending,
                  "Output preview did not arm the global countdown")
        controller.setBrightness(display.id, value: 0.2)
        controller.applyMode(display.id, modeID: otherDesktopMode.id)
        try check(controller.displays[0].brightness == display.brightness
                  && controller.displays[0].currentModeID == display.currentModeID,
                  "Competing gamma or resolution changes bypassed the output preview lock")
        controller.keepChanges()
        try check(controller.pendingChange == nil && !controller.connectionColors.hasPending
                  && controller.connectionColors.state(for: display.uuid)?.currentMode == target,
                  "The shared Keep action did not commit the output format")
        controller.applyConnectionColorMode(display.id, modeID: original.id)
        controller.revertChanges()
        try check(controller.pendingChange == nil
                  && controller.connectionColors.state(for: display.uuid)?.currentMode == target,
                  "The shared Revert action did not restore the previous output format")
        controller.applyMode(display.id, modeID: otherDesktopMode.id)
        controller.applyConnectionColorMode(display.id, modeID: original.id)
        try check(controller.pendingChange != nil && !controller.connectionColors.hasPending
                  && controller.connectionColors.state(for: display.uuid)?.currentMode == target,
                  "An output selection bypassed a pending desktop-mode preview")
        controller.revertChanges()
        print("Output controller integration self-test passed: \(checks) checks; no hardware changed.")
    }
}
