import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import ScreenCaptureKit
import SwiftUI

/// Opens an on-demand, local window for a physical or virtual display.
/// The app never requests capture permission or starts a stream at launch.
@MainActor
enum DisplayViewer {
    private static var windows: [String: DisplayViewerWindowController] = [:]

    static func open(displayID: UInt32, expectedUUID: String, name: String) throws {
        try DisplayViewerIdentity.verifyOnline(expected: expectedUUID, displayID: displayID)
        if let existing = windows[expectedUUID] {
            if existing.displayID == displayID {
                existing.showWindow(nil)
                existing.window?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                return
            }
            // A reconnect may give the same physical display a new runtime ID.
            // Replace the old session rather than reviving its stale ID.
            existing.close()
        }
        let sessionID = UUID()
        let controller = DisplayViewerWindowController(sessionID: sessionID, displayID: displayID, expectedUUID: expectedUUID, name: name) {
            // A delayed close notification from a replaced connection must
            // never detach the newer viewer from lifecycle management.
            if windows[expectedUUID]?.sessionID == sessionID { windows.removeValue(forKey: expectedUUID) }
        }
        windows[expectedUUID] = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        controller.startViewing()
    }

    static func closeAll() {
        for controller in Array(windows.values) { controller.close() }
    }

    static func close(displayID: UInt32, expectedUUID: String) {
        if let viewer = windows[expectedUUID], viewer.displayID == displayID { viewer.close() }
    }

    static func shutdown() { closeAll() }
}

@MainActor
private final class DisplayViewerWindowController: NSWindowController, NSWindowDelegate {
    let sessionID: UUID
    private let model: DisplayViewerModel
    private let onClose: () -> Void
    var displayID: UInt32 { model.displayID }

    init(sessionID: UUID, displayID: UInt32, expectedUUID: String, name: String, onClose: @escaping () -> Void) {
        self.sessionID = sessionID
        model = DisplayViewerModel(displayID: displayID, expectedUUID: expectedUUID, name: name)
        self.onClose = onClose
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = "\(name) — Local Viewer"
        window.minSize = NSSize(width: 560, height: 380)
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor.windowBackgroundColor
        window.contentView = NSHostingView(rootView: DisplayViewerContentView(model: model))
        window.center()
        super.init(window: window)
        window.delegate = self
        model.setFloating = { [weak window] floating in window?.level = floating ? .floating : .normal }
        model.toggleFullscreen = { [weak window] in window?.toggleFullScreen(nil) }
    }

    required init?(coder: NSCoder) { nil }

    func startViewing() { model.begin() }

    func windowWillClose(_ notification: Notification) {
        model.close()
        onClose()
    }
}

private enum ViewerState: Equatable {
    case starting
    case permission
    case live
    case stopped
    case failed(String)
}

@MainActor
private final class DisplayViewerModel: ObservableObject {
    @Published private(set) var state: ViewerState = .starting
    @Published private(set) var outputDescription = "Up to 30 fps · 1600 px maximum width"
    @Published var frameRate = 30 { didSet { if oldValue != frameRate { restartForOptions() } } }
    @Published var maximumWidth = 1600 { didSet { if oldValue != maximumWidth { restartForOptions() } } }
    @Published var showsCursor = true { didSet { if oldValue != showsCursor { restartForOptions() } } }
    @Published var flipHorizontal = false
    @Published var flipVertical = false
    @Published var zoom = 1.0
    @Published var isFloating = false { didSet { setFloating?(isFloating) } }
    var setFloating: ((Bool) -> Void)?
    var toggleFullscreen: (() -> Void)?
    let displayID: UInt32
    private let expectedUUID: String
    let name: String
    let displayLayer = AVSampleBufferDisplayLayer()

    private let sampleQueue = DispatchQueue(label: "local.betterdisplaybro.viewer.frames", qos: .userInteractive)
    private var stream: SCStream?
    private var output: DisplayViewerStreamOutput?
    private var startTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var firstFrameTask: Task<Void, Never>?
    private var screenObserver: NSObjectProtocol?
    private var generation = UUID()
    private var isClosed = false

    init(displayID: UInt32, expectedUUID: String, name: String) {
        self.displayID = displayID
        self.expectedUUID = expectedUUID
        self.name = name
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isClosed else { return }
                do { try self.verifyDisplayIdentity() }
                catch { self.receiveFailure(error, token: self.generation) }
            }
        }
    }

    func begin() {
        guard !isClosed, stream == nil, startTask == nil else { return }
        do { try verifyDisplayIdentity() }
        catch { state = .failed(error.localizedDescription); return }
        // A preflight check never displays a system permission prompt.
        guard CGPreflightScreenCaptureAccess() else {
            state = .permission
            return
        }
        let token = UUID()
        generation = token
        state = .starting
        startTask = Task { [weak self] in
            guard let self else { return }
            do {
                // A rapid Resume or options change must wait for the preceding
                // capture to stop before opening another stream.
                await self.stopTask?.value
                try Task.checkCancellation()
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                try Task.checkCancellation()
                guard !self.isClosed, self.generation == token else { return }
                guard let display = content.displays.first(where: { $0.displayID == self.displayID }) else {
                    throw DisplayViewerError(message: "This display is no longer available. Reconnect it, then try again.")
                }
                // Content enumeration is asynchronous. Check again so a runtime
                // ID reused during that await cannot select another monitor.
                try self.verifyDisplayIdentity()

                let frameRate = [15, 30, 60].contains(self.frameRate) ? self.frameRate : 30
                let maximumWidth = [1280, 1600, 2560, 3840].contains(self.maximumWidth) ? self.maximumWidth : 1600
                let scale = min(1, Double(maximumWidth) / Double(max(display.width, 1)))
                let width = max(2, Int(Double(display.width) * scale) / 2 * 2)
                let height = max(2, Int(Double(display.height) * scale) / 2 * 2)
                let configuration = SCStreamConfiguration()
                configuration.width = width
                configuration.height = height
                configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(frameRate))
                configuration.queueDepth = 3
                configuration.pixelFormat = kCVPixelFormatType_32BGRA
                configuration.showsCursor = self.showsCursor
                configuration.capturesAudio = false
                configuration.scalesToFit = true
                configuration.preservesAspectRatio = true
                self.outputDescription = "\(width) × \(height) · up to \(frameRate) fps · local only"

                let topology = DisplayViewerTopology.shared
                let frameIdentity = DisplayViewerFrameIdentity()
                let expectedUUID = self.expectedUUID, displayID = self.displayID
                let output = DisplayViewerStreamOutput(
                    validateFrame: {
                        try frameIdentity.validate(generation: topology.stableGeneration, canCache: topology.isObserving) {
                            try DisplayViewerIdentity.verifyOnline(expected: expectedUUID, displayID: displayID)
                        }
                    },
                    frame: { [weak self] sampleBuffer, topologyGeneration, delivered in
                        DispatchQueue.main.async {
                            defer { delivered() }
                            self?.receive(sampleBuffer, token: token, topologyGeneration: topologyGeneration)
                        }
                    },
                    failure: { [weak self] error in
                        DispatchQueue.main.async {
                            self?.receiveFailure(error, token: token)
                        }
                    }
                )
                let ownApplications = content.applications.filter {
                    $0.processID == ProcessInfo.processInfo.processIdentifier
                }
                guard !ownApplications.isEmpty else {
                    throw DisplayViewerError(message: "macOS could not exclude BetterDisplayBro’s viewer from this capture. Keep this window visible and try again.")
                }
                let filter = SCContentFilter(display: display,
                                             excludingApplications: ownApplications,
                                             exceptingWindows: [])
                let stream = SCStream(filter: filter, configuration: configuration, delegate: output)
                try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: self.sampleQueue)
                self.output = output
                self.stream = stream
                try await stream.startCapture()
                guard !self.isClosed, self.generation == token, !Task.isCancelled else {
                    try? await stream.stopCapture()
                    return
                }
                self.startTask = nil
                if self.state != .live {
                    self.firstFrameTask = Task { [weak self] in
                        do { try await Task.sleep(for: .seconds(15)) } catch { return }
                        guard let self, self.generation == token, self.state == .starting else { return }
                        self.receiveFailure(DisplayViewerError(message: "macOS started capture but did not deliver a frame. Try again, or reopen BetterDisplayBro after checking Screen Recording permission."), token: token)
                    }
                }
            } catch is CancellationError {
                // Closing the window invalidates the generation and stops any
                // stream that was already constructed.
            } catch {
                self.receiveFailure(error, token: token)
            }
        }
    }

    private func restartForOptions() {
        guard !isClosed, stream != nil || startTask != nil else { return }
        stop()
        begin()
    }

    /// This is called only from the clearly labeled permission button.
    func requestPermission() {
        guard !isClosed else { return }
        if CGRequestScreenCaptureAccess() {
            begin()
        } else {
            state = .permission
        }
    }

    func openPermissionSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    func stop() {
        generation = UUID()
        startTask?.cancel()
        startTask = nil
        firstFrameTask?.cancel()
        firstFrameTask = nil
        let activeStream = stream
        stream = nil
        output = nil
        displayLayer.flushAndRemoveImage()
        if !isClosed { state = .stopped }
        if let activeStream {
            // Stop immediately on close; no hidden capture continues afterward.
            stopTask = Task { try? await activeStream.stopCapture() }
        }
    }

    func close() {
        isClosed = true
        stop()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }

    private func receive(_ sampleBuffer: CMSampleBuffer, token: UUID, topologyGeneration: UInt64) {
        guard !isClosed, generation == token, stream != nil,
              DisplayViewerTopology.shared.stableGeneration == topologyGeneration else { return }
        do {
            if DisplayViewerTopology.shared.isObserving {
                try DisplayViewerIdentity.verify(expected: expectedUUID, observed: DisplayViewerIdentity.currentUUID(for: displayID))
            } else {
                try verifyDisplayIdentity()
            }
        } catch { receiveFailure(error, token: token); return }
        if displayLayer.status == .failed { displayLayer.flush() }
        guard displayLayer.isReadyForMoreMediaData else { return }
        // Screen capture is a live feed, so render the latest frame immediately
        // instead of scheduling against an unrelated media playback clock.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) as? [NSMutableDictionary],
           let first = attachments.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        displayLayer.enqueue(sampleBuffer)
        if state != .live {
            firstFrameTask?.cancel()
            firstFrameTask = nil
            state = .live
        }
    }

    private func receiveFailure(_ error: Error, token: UUID) {
        guard !isClosed, generation == token else { return }
        generation = UUID()
        startTask?.cancel()
        startTask = nil
        firstFrameTask?.cancel()
        firstFrameTask = nil
        let activeStream = stream
        stream = nil
        output = nil
        displayLayer.flushAndRemoveImage()
        state = error is DisplayViewerError || CGPreflightScreenCaptureAccess()
            ? .failed(error.localizedDescription) : .permission
        if let activeStream { stopTask = Task { try? await activeStream.stopCapture() } }
    }

    private func verifyDisplayIdentity() throws {
        try DisplayViewerIdentity.verifyOnline(expected: expectedUUID, displayID: displayID)
    }
}

enum DisplayViewerIdentity {
    static func verify(expected: String, observed: String?) throws {
        guard let observed, !observed.isEmpty else {
            throw DisplayViewerError(message: "macOS cannot identify this display. Reconnect it and select it again.")
        }
        guard expected == observed else {
            throw DisplayViewerError(message: "The selected display connection changed. Refresh displays and select the screen to view.")
        }
    }

    static func verifyUnique(expected: String, displayID: UInt32, online: [(id: UInt32, uuid: String?)]) throws {
        guard let selected = online.first(where: { $0.id == displayID }) else {
            throw DisplayViewerError(message: "The selected display disconnected. Reconnect it and select it again.")
        }
        try verify(expected: expected, observed: selected.uuid)
        guard online.allSatisfy({ $0.uuid?.isEmpty == false }) else {
            throw DisplayViewerError(message: "macOS cannot identify another connected display. Wait for all screens to reconnect, then resume the viewer.")
        }
        guard online.filter({ $0.uuid == expected }).count == 1 else {
            throw DisplayViewerError(message: "Multiple displays report this screen’s identity. Disconnect the duplicate screen, then resume the viewer.")
        }
    }

    static func verifyOnline(expected: String, displayID: UInt32) throws {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0, count <= 1024 else {
            throw DisplayViewerError(message: "The connected displays could not be verified.")
        }
        // An extra slot detects a hot-plug between the size and fill calls.
        let capacity = count + 1
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(capacity))
        guard CGGetOnlineDisplayList(capacity, &ids, &count) == .success, count < capacity else {
            throw DisplayViewerError(message: "The connected displays changed. Select the screen again.")
        }
        let online = ids.prefix(Int(count)).map { (id: $0, uuid: currentUUID(for: $0)) }
        try verifyUnique(expected: expected, displayID: displayID, online: online)
        try verify(expected: expected, observed: currentUUID(for: displayID))
    }

    static func currentUUID(for displayID: UInt32) -> String? {
        guard CGDisplayIsOnline(displayID) != 0,
              let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

// CoreGraphics sends a begin callback before a topology change and a completion
// callback after all reported display state is current. Invalidate even for an
// ID-preserving reconnect. If registration fails, validate every frame instead.
private final class DisplayViewerTopology: @unchecked Sendable {
    static let shared = DisplayViewerTopology()
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var generation: UInt64 = 0
        var transitioning = false
    }
    private let state = State()
    let isObserving: Bool

    private init() {
        isObserving = CGDisplayRegisterReconfigurationCallback({ _, flags, context in
            guard let context else { return }
            let state = Unmanaged<State>.fromOpaque(context).takeUnretainedValue()
            state.lock.withLock {
                state.generation &+= 1
                state.transitioning = flags.contains(.beginConfigurationFlag)
            }
        }, Unmanaged.passUnretained(state).toOpaque()) == .success
    }

    var stableGeneration: UInt64? {
        state.lock.withLock { state.transitioning ? nil : state.generation }
    }
}

/// Each stream has one serial sample queue, and only that queue accesses this
/// cache. The main actor checks the generation and target again at delivery.
final class DisplayViewerFrameIdentity {
    private var checked: UInt64?

    func validate(generation: @autoclosure () -> UInt64?, canCache: Bool, scan: () throws -> Void) rethrows -> UInt64? {
        guard let current = generation() else { return nil }
        if !canCache || checked != current {
            do { try scan() }
            catch {
                guard generation() == current else { return nil }
                throw error
            }
            guard generation() == current else { return nil }
            checked = current
        }
        return current
    }
}

private struct DisplayViewerError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// ScreenCaptureKit calls this object on the dedicated sample queue. Only
/// complete video frames are forwarded; audio is neither captured nor handled.
private final class DisplayViewerStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    private let validateFrame: () throws -> UInt64?
    private let frame: (CMSampleBuffer, UInt64, @escaping () -> Void) -> Void
    private let failure: (Error) -> Void
    private let deliveryLock = NSLock()
    private var deliveryPending = false

    init(validateFrame: @escaping () throws -> UInt64?, frame: @escaping (CMSampleBuffer, UInt64, @escaping () -> Void) -> Void,
         failure: @escaping (Error) -> Void) {
        self.validateFrame = validateFrame
        self.frame = frame
        self.failure = failure
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              CMSampleBufferGetImageBuffer(sampleBuffer) != nil,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let metadata = attachments.first,
              let rawStatus = metadata[.status] as? Int,
              SCFrameStatus(rawValue: rawStatus) == .complete else { return }
        // Keep at most one frame queued for the main actor. Window resizing or
        // a busy UI must not retain an unbounded queue of stale video buffers.
        deliveryLock.lock()
        guard !deliveryPending else { deliveryLock.unlock(); return }
        deliveryPending = true
        deliveryLock.unlock()
        let delivered = { [weak self] in
            guard let self else { return }
            self.deliveryLock.withLock { self.deliveryPending = false }
        }
        do {
            guard let topology = try validateFrame() else { delivered(); return }
            frame(sampleBuffer, topology, delivered)
        } catch {
            delivered()
            failure(error)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        failure(error)
    }
}

@MainActor
private struct DisplayViewerContentView: View {
    @ObservedObject var model: DisplayViewerModel
    @AppStorage("craftAppearance") private var appearance = CraftAppearance.system.rawValue

    var body: some View {
        ZStack {
            CraftBackdrop()
            VStack(spacing: 12) {
                header
                ZStack {
                    Color.black
                    DisplayViewerSurface(displayLayer: model.displayLayer)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .scaleEffect(x: model.flipHorizontal ? -model.zoom : model.zoom,
                                     y: model.flipVertical ? -model.zoom : model.zoom)
                        .clipped()
                        .accessibilityLabel("Live view of \(model.name)")
                    if model.state != .live {
                        CraftBackdrop()
                        ScrollView {
                            stateOverlay
                                .padding(20)
                                .frame(maxWidth: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
                }
                footer
            }
            .padding(14)
        }
        .foregroundStyle(.primary)
        .preferredColorScheme((CraftAppearance(rawValue: appearance) ?? .system).colorScheme)
        .tint(CraftTheme.accent)
    }

    private var header: some View {
        HStack(spacing: 13) {
            Image(systemName: "display")
                .font(.system(size: 23, weight: .light))
                .foregroundStyle(CraftTheme.accent)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.name).font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                Text("Local display viewer")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Menu("Options", systemImage: "slider.horizontal.3") {
                Picker("Frame rate", selection: $model.frameRate) {
                    ForEach([15, 30, 60], id: \.self) { Text("\($0) fps").tag($0) }
                }
                Picker("Maximum width", selection: $model.maximumWidth) {
                    ForEach([1280, 1600, 2560, 3840], id: \.self) { Text("\($0) pixels").tag($0) }
                }
                Toggle("Show captured pointer", isOn: $model.showsCursor)
                Divider()
                Toggle("Flip horizontally", isOn: $model.flipHorizontal)
                Toggle("Flip vertically", isOn: $model.flipVertical)
                Picker("View crop", selection: $model.zoom) {
                    Text("Fit entire display").tag(1.0)
                    Text("Center crop 1.5×").tag(1.5)
                    Text("Center crop 2×").tag(2.0)
                    Text("Center crop 3×").tag(3.0)
                }
                Divider()
                Toggle("Float above other windows", isOn: $model.isFloating)
                Button("Toggle full screen") { model.toggleFullscreen?() }
            }.craftButton()
            if model.state == .live {
                Button("Stop viewing", systemImage: "pause", action: model.stop)
                    .craftButton()
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .craftGlass(cornerRadius: 20)
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                captureStatus
                Spacer(minLength: 8)
                privacyNote
            }
            VStack(alignment: .leading, spacing: 7) {
                captureStatus
                privacyNote
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .craftGlass(cornerRadius: 16)
    }

    private var captureStatus: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.state == .live ? CraftTheme.mint : Color.secondary)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(model.state == .live ? model.outputDescription : model.state == .stopped ? "Capture is stopped." : "Capture is not displaying frames.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private var privacyNote: some View {
        Label("No recording or network streaming", systemImage: "lock.shield")
            .font(.system(size: 11)).foregroundStyle(.secondary)
    }

    private var stateOverlay: some View {
        VStack(spacing: 16) {
            stateContent
        }
        .padding(28)
        .frame(maxWidth: 550)
        .craftCard()
    }

    @ViewBuilder
    private var stateContent: some View {
        switch model.state {
        case .starting:
            ProgressView().controlSize(.large)
            Text("Opening your display…").font(.system(size: 20, weight: .semibold))
            Text("Waiting for the first frame.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
        case .permission:
            Image(systemName: "lock.display")
                .font(.system(size: 40, weight: .light)).foregroundStyle(CraftTheme.accent)
            Text("A window into your display")
                .font(.system(size: 21, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("Allow Screen Recording in macOS to see your display here. The viewer doesn’t save video or transmit your screen.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineSpacing(4)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { permissionButtons }
                VStack(spacing: 10) { permissionButtons }
            }
            Button("I’ve allowed access — try again", action: model.begin)
                .craftButton()
            Text("After granting access, macOS may ask you to quit and reopen BetterDisplayBro.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        case .stopped:
            Image(systemName: "pause.circle")
                .font(.system(size: 43, weight: .light)).foregroundStyle(CraftTheme.accent)
            Text("Take a little pause").font(.system(size: 21, weight: .semibold))
            Text("Screen capture has stopped. Your display is ready when you are.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Resume viewing", systemImage: "play", action: model.begin)
                .craftButton(prominent: true)
        case .failed(let message):
            Image(systemName: "display.trianglebadge.exclamationmark")
                .font(.system(size: 40, weight: .light)).foregroundStyle(CraftTheme.accent)
            Text("Couldn’t open this display").font(.system(size: 21, weight: .semibold))
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).textSelection(.enabled)
            Text("If you just enabled permission, quit and reopen BetterDisplayBro, then try again.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { errorButtons }
                VStack(spacing: 10) { errorButtons }
            }
        case .live:
            EmptyView()
        }
    }

    @ViewBuilder
    private var permissionButtons: some View {
        Button("Privacy settings", action: model.openPermissionSettings)
            .craftButton()
        Button("Allow Screen Recording", action: model.requestPermission)
            .craftButton(prominent: true)
    }

    @ViewBuilder
    private var errorButtons: some View {
        Button("Screen Recording settings", action: model.openPermissionSettings)
            .craftButton()
        Button("Try again", action: model.begin)
            .craftButton(prominent: true)
    }
}

@MainActor
private struct DisplayViewerSurface: NSViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer
    func makeNSView(context: Context) -> DisplayViewerNSView {
        DisplayViewerNSView(displayLayer: displayLayer)
    }
    func updateNSView(_ nsView: DisplayViewerNSView, context: Context) {}
}

@MainActor
private final class DisplayViewerNSView: NSView {
    private let displayLayer: AVSampleBufferDisplayLayer
    init(displayLayer: AVSampleBufferDisplayLayer) {
        self.displayLayer = displayLayer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        CATransaction.commit()
    }
}
