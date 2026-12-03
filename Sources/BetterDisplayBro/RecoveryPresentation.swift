import AppKit
import Combine
import BetterDisplayBroCore

/// A URL can arrive while Studio is closed or has a sheet attached. Give the
/// transaction its own key window so recovery does not depend on either scene.
@MainActor
final class RecoveryPresentation {
    static let identifier = NSUserInterfaceItemIdentifier("BetterDisplayBro.Recovery")
    private var panel: NSPanel?
    private var observation: AnyCancellable?
    private weak var previousWindow: NSWindow?
    private var previousApp: NSRunningApplication?

    func show(for controller: DisplayController) {
        guard controller.pendingChange != nil else { return }
        if let panel {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        previousWindow = NSApp.keyWindow
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 640, height: 420)
        let width = min(460, max(260, visible.width - 24))
        let panel = DisplayRecoveryPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 150),
                                         styleMask: [.titled, .utilityWindow], backing: .buffered, defer: false)
        panel.configure(controller: controller, width: width)
        panel.title = "Review display changes"
        if !controller.isDemo, let choice = UserDefaults.standard.string(forKey: "craftAppearance") {
            if choice == CraftAppearance.dark.rawValue { panel.appearance = NSAppearance(named: .darkAqua) }
            if choice == CraftAppearance.light.rawValue { panel.appearance = NSAppearance(named: .aqua) }
        }
        panel.identifier = Self.identifier
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2,
                                     y: visible.midY - panel.frame.height / 2))
        self.panel = panel
        observation = controller.$pendingChange.sink { [weak self] pending in
            guard let pending else { self?.dismiss(); return }
            (self?.panel as? DisplayRecoveryPanel)?.update(pending)
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.focusRevert()
    }

    private func dismiss() {
        let returnFocus = panel?.isKeyWindow == true && NSApp.isActive
        observation = nil
        panel?.close()
        panel = nil
        if returnFocus {
            if let app = previousApp, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                app.activate(options: [])
            } else if previousWindow?.isVisible == true {
                previousWindow?.makeKeyAndOrderFront(nil)
            }
        }
        previousApp = nil
        previousWindow = nil
    }
}

private final class DisplayRecoveryPanel: NSPanel {
    private let heading = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let revertButton = RecoveryActionButton(title: "Revert", target: nil, action: nil)
    private let keepButton = RecoveryActionButton(title: "Keep changes", target: nil, action: nil)
    private let stack = NSStackView()
    private weak var controller: DisplayController?
    private var lastTitle: String?
    private var lastRestorationRequired: Bool?
    private var layoutWidth: CGFloat = 460

    func configure(controller: DisplayController, width: CGFloat) {
        self.controller = controller
        layoutWidth = width
        let buttonRow = NSStackView(views: [revertButton, keepButton])
        buttonRow.spacing = 10
        heading.font = .boldSystemFont(ofSize: 16)
        detail.font = .systemFont(ofSize: 13)
        heading.preferredMaxLayoutWidth = width - 40
        detail.preferredMaxLayoutWidth = width - 40
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        for view in [heading, detail, buttonRow] { stack.addArrangedSubview(view) }
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        contentView = stack
        for button in [revertButton, keepButton] {
            button.target = self
            button.bezelStyle = .rounded
            button.controlSize = .large
            button.setAccessibilityElement(true)
            button.setAccessibilityRole(.button)
        }
        revertButton.action = #selector(revert)
        keepButton.action = #selector(keep)
        revertButton.keyEquivalent = "\r"
        revertButton.nextKeyView = keepButton
        keepButton.nextKeyView = revertButton
        initialFirstResponder = revertButton
        if let pending = controller.pendingChange { update(pending) }
    }

    func update(_ pending: PendingDisplayChange) {
        let changed = lastTitle != pending.title || lastRestorationRequired != pending.isRestorationRequired
        detail.stringValue = pending.isRestorationRequired
            ? "Reconnect any missing display, then retry restoration."
            : "Reverting in \(pending.secondsRemaining) seconds."
        guard changed else { return }
        let needsFocus = lastRestorationRequired == false && pending.isRestorationRequired
        lastTitle = pending.title
        lastRestorationRequired = pending.isRestorationRequired
        heading.stringValue = pending.title
        revertButton.title = pending.isRestorationRequired ? "Retry restore" : "Revert"
        revertButton.setAccessibilityLabel(revertButton.title + ". " + pending.title)
        keepButton.setAccessibilityLabel("Keep changes. " + pending.title)
        keepButton.isHidden = pending.isRestorationRequired
        stack.layoutSubtreeIfNeeded()
        setContentSize(NSSize(width: layoutWidth, height: ceil(stack.fittingSize.height)))
        if needsFocus { focusRevert() }
    }

    func focusRevert() {
        makeFirstResponder(revertButton)
        revertButton.setAccessibilityFocused(true)
        NSAccessibility.post(element: revertButton, notification: .focusedUIElementChanged)
    }

    @objc private func revert() { controller?.revertChanges() }
    @objc private func keep() { controller?.keepChanges() }
    override func cancelOperation(_ sender: Any?) { revert() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty {
            revert()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// The panel exposes its NSButton views directly so keyboard and accessibility
/// activate the same target/action even when AppKit also supplies a cell proxy.
private final class RecoveryActionButton: NSButton {
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, !isHidden, let action else { return false }
        return sendAction(action, to: target)
    }
}
