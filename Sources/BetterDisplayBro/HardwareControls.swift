import AppKit
import Combine
import Darwin
import BetterDisplayBroCore
import BetterDisplayBroVirtual
import Foundation
import IOKit
import SwiftUI

// Independently implemented DDC/CI client. API signatures and protocol facts
// were checked against these primary, publicly available implementations:
// https://github.com/MonitorControl/MonitorControl/blob/main/MonitorControl/Support/Arm64DDC.swift
// https://github.com/MonitorControl/MonitorControl/blob/main/MonitorControl/Support/Bridging-Header.h
// https://github.com/waydabber/m1ddc/blob/main/sources/i2c.m
// No source, binary, or asset from the supplied BetterDisplay bundle is used.

/// Opening the hardware panel automatically resolves its physical connection
/// and reads supported controls. Writes require a user adjustment.
struct HardwareControlsView: View {
    let display: DisplayInfo
    let isLocked: Bool
    let writeAllowed: @MainActor () -> Bool
    @StateObject private var model: HardwareControlsModel
    @State private var showsConnection = false
    @State private var inputValue: UInt16 = 0x11
    @State private var powerValue: UInt16 = 1
    @State private var pendingCommand: HardwareCommandRequest?

    init(display: DisplayInfo, writeGate: DisplayHardwareWriteGate, isLocked: Bool = false,
         writeAllowed: @escaping @MainActor () -> Bool = { true }) {
        _model = StateObject(wrappedValue: HardwareControlsModel(writeGate: writeGate))
        self.display = display
        self.isLocked = isLocked
        self.writeAllowed = writeAllowed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(CraftTheme.accent)
                    .frame(width: 46, height: 46)
                    .craftGlass(cornerRadius: 16, tinted: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Monitor hardware")
                        .font(.system(size: 17, weight: .semibold))
                    Text("A direct connection to your display.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                Text("Experimental")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .craftCard(cornerRadius: 12)
            }
            Text("Adjust your monitor’s brightness, contrast, RGB gains, speakers, input, and power. Support depends on your display, cable, and adapter.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if display.isBuiltIn {
                Label("Hardware controls are available for external monitors.", systemImage: "info.circle")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            } else if display.uuid.hasPrefix("demo-") {
                Label("Hardware communication is disabled in Demo mode.", systemImage: "info.circle")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            } else {
                DisclosureGroup(isExpanded: $showsConnection) {
                    connectionControls
                        .padding(.top, 14)
                } label: {
                    Label("Connect to monitor hardware", systemImage: "cable.connector")
                        .font(.system(size: 13, weight: .medium))
                }
                if let status = model.status {
                    Label(status, systemImage: "info.circle")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let error = model.error {
                    Label {
                        Text(error)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                        .font(.system(size: 12)).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(22)
        .craftCard()
        .tint(CraftTheme.accent)
        .onAppear {
            model.writeAllowed = writeAllowed
            model.isLocked = isLocked
            if showsConnection { model.detect(display) }
        }
        .onChange(of: isLocked) { _, locked in
            model.writeAllowed = writeAllowed
            model.isLocked = locked
        }
        .onChange(of: showsConnection) { _, expanded in
            pendingCommand = nil
            if expanded { model.detect(display) } else { model.reset() }
        }
        .onChange(of: HardwareDisplayConnection(display)) { _, _ in
            pendingCommand = nil
            if showsConnection { model.detect(display) } else { model.reset() }
        }
        .onChange(of: model.selectedEndpointID) { _, _ in pendingCommand = nil }
        .onChange(of: model.endpointConfirmed) { _, confirmed in if !confirmed { pendingCommand = nil } }
        .onDisappear { model.suspend() }
        .confirmationDialog(pendingCommand?.title ?? "Change monitor hardware?",
                            isPresented: Binding(get: { pendingCommand != nil },
                                                 set: { if !$0 { pendingCommand = nil } }),
                            titleVisibility: .visible) {
            if let command = pendingCommand {
                Button(command.title, role: .destructive) {
                    model.sendCommand(command)
                    pendingCommand = nil
                }
            }
            Button("Cancel", role: .cancel) { pendingCommand = nil }
        } message: {
            Text("This can make the monitor go dark or disconnect it. Use its physical buttons to recover. macOS cannot automatically revert monitor input or power changes.")
        }
    }

    private var connectionControls: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                Button("Detect monitor again") {
                    model.detect(display)
                }
                .craftButton()
                .disabled(model.isBusy)
                if model.isBusy { ProgressView().controlSize(.small) }
            }
            if !model.endpoints.isEmpty {
                if let endpoint = model.selectedEndpoint {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(endpoint.details)
                            .font(.system(size: 12))
                        Text(endpoint.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text("Matched automatically using the monitor’s physical framebuffer connection.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .craftCard(cornerRadius: 16)
                    Button("Read supported controls", systemImage: "arrow.down.circle") { model.readControls() }
                        .craftButton()
                        .disabled(model.isBusy || !model.endpointConfirmed)
                    ForEach(HardwareControl.allCases.filter(\.isContinuous)) { control in
                        hardwareRow(control)
                    }
                    DisclosureGroup("Input and power") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("These commands may disconnect the display. A successful send cannot guarantee that the monitor accepted it; recovery can require its physical buttons.")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                            Picker("Input source", selection: $inputValue) {
                                ForEach(HardwareCommand.inputs, id: \.value) { command in
                                    Text(command.title).tag(command.value)
                                }
                            }
                            Button("Switch input…") {
                                pendingCommand = model.prepareCommand(HardwareCommand(control: .input, value: inputValue,
                                                                                      title: "Switch to \(HardwareCommand.inputs.first { $0.value == inputValue }?.title ?? "selected input")"))
                            }
                            .craftButton()
                            .disabled(!model.canSend(.input))
                            discreteStatus(.input)
                            Picker("Monitor power", selection: $powerValue) {
                                ForEach(HardwareCommand.powerModes, id: \.value) { command in
                                    Text(command.title).tag(command.value)
                                }
                            }
                            Button("Send power command…") {
                                pendingCommand = model.prepareCommand(HardwareCommand(control: .power, value: powerValue,
                                                                                      title: HardwareCommand.powerModes.first { $0.value == powerValue }?.title ?? "Change power"))
                            }
                            .craftButton()
                            .disabled(!model.canSend(.power))
                            discreteStatus(.power)
                        }.padding(.top, 10)
                    }.font(.system(size: 13))
                }
            }
        }
    }

    @ViewBuilder private func discreteStatus(_ control: HardwareControl) -> some View {
        if let reading = model.readings[control] {
            Text("Current \(control.label.lowercased()): 0x\(String(reading.current, radix: 16).uppercased()). Options are standard MCCS codes; your monitor may support only some.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        } else {
            Text(model.controlErrors[control] ?? "Read this control before sending a command.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func hardwareRow(_ control: HardwareControl) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(control.label, systemImage: control.symbol)
                Spacer()
                if model.writing.contains(control) {
                    ProgressView().controlSize(.mini)
                }
                if let reading = model.readings[control] {
                    Text("\(Int(model.drafts[control] ?? Double(reading.current))) / \(reading.maximum)")
                        .monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Text("Read required").foregroundStyle(.secondary)
                }
            }.font(.system(size: 13))
            if let reading = model.readings[control] {
                Slider(value: Binding(
                    get: { model.drafts[control] ?? Double(reading.current) },
                    set: { model.scheduleWrite(control, value: $0) }
                ), in: 0...Double(reading.maximum), step: 1)
                .disabled(isLocked || !model.endpointConfirmed || model.isBusy || model.writing.contains(control))
                .accessibilityLabel("Monitor hardware \(control.label)")
            }
            if let failure = model.controlErrors[control] {
                Text(failure).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }
}

private enum HardwareControl: UInt8, CaseIterable, Identifiable, Sendable {
    case brightness = 0x10
    case contrast = 0x12
    case volume = 0x62
    case red = 0x16
    case green = 0x18
    case blue = 0x1a
    case input = 0x60
    case power = 0xd6
    var id: UInt8 { rawValue }
    var isContinuous: Bool { self != .input && self != .power }
    var label: String {
        switch self {
        case .brightness: return "Hardware brightness"
        case .contrast: return "Hardware contrast"
        case .volume: return "Monitor speakers"
        case .red: return "Red gain"
        case .green: return "Green gain"
        case .blue: return "Blue gain"
        case .input: return "Input source"
        case .power: return "Power mode"
        }
    }
    var symbol: String {
        switch self {
        case .brightness: return "sun.max"
        case .contrast: return "circle.lefthalf.filled"
        case .volume: return "speaker.wave.2"
        case .red, .green, .blue: return "slider.horizontal.3"
        case .input: return "cable.connector"
        case .power: return "power"
        }
    }
}

private struct HardwareCommand: Sendable {
    let control: HardwareControl
    let value: UInt16
    let title: String
    // Standard MCCS codes, verified against ddcutil's published feature table:
    // https://github.com/rockowitz/ddcutil/blob/master/src/vcp/vcp_feature_codes.c
    static let inputs: [Self] = [
        .init(control: .input, value: 0x01, title: "VGA 1"),
        .init(control: .input, value: 0x03, title: "DVI 1"),
        .init(control: .input, value: 0x0f, title: "DisplayPort 1 / USB-C"),
        .init(control: .input, value: 0x10, title: "DisplayPort 2 / USB-C"),
        .init(control: .input, value: 0x11, title: "HDMI 1"),
        .init(control: .input, value: 0x12, title: "HDMI 2")
    ]
    static let powerModes: [Self] = [
        .init(control: .power, value: 1, title: "Power on"),
        .init(control: .power, value: 2, title: "Standby"),
        .init(control: .power, value: 4, title: "Power off")
    ]
    var isAllowed: Bool {
        (Self.inputs + Self.powerModes).contains { $0.control == control && $0.value == value }
    }
}

private struct HardwareCommandRequest {
    let command: HardwareCommand
    let endpointID: UInt64
    let generation: UUID
    var title: String { command.title }
}

private struct HardwareDisplayConnection: Hashable, Sendable {
    let id: UInt32
    let uuid: String

    init(_ display: DisplayInfo) {
        id = display.id
        uuid = display.uuid
    }

    func location() throws -> String {
        guard let currentUUID = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              (CFUUIDCreateString(nil, currentUUID) as String).caseInsensitiveCompare(uuid) == .orderedSame else {
            throw HardwareDDCError.message("The display connection changed. Try again after macOS finishes reconnecting it.")
        }
        var path = [CChar](repeating: 0, count: 1024)
        guard DCReadPhysicalDisplayLocation(id, &path, path.count),
              let finalUUID = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              CFEqual(currentUUID, finalUUID) else {
            throw HardwareDDCError.message("macOS does not expose a physical monitor connection for this display.")
        }
        return String(cString: path)
    }
}

private struct HardwareEndpoint: Identifiable, Hashable, Sendable {
    let id: UInt64
    let path: String
    var product: String
    var serial: String
    var edid: String
    var framebufferPath: String = ""
    var connection: HardwareDisplayConnection?
    var label: String {
        "\(product.isEmpty ? "External endpoint" : product) · \(String(id, radix: 16).uppercased())"
    }
    var details: String {
        var parts = ["Registry ID \(id)"]
        if !serial.isEmpty { parts.append("Serial \(serial)") }
        if !edid.isEmpty { parts.append("EDID \(edid)") }
        return parts.joined(separator: " · ")
    }
}

private struct HardwareReading: Sendable {
    let current: UInt16
    let maximum: UInt16
}

@MainActor
private final class HardwareControlsModel: ObservableObject {
    @Published var endpoints: [HardwareEndpoint] = []
    @Published var selectedEndpointID: UInt64? {
        didSet {
            guard oldValue != selectedEndpointID, !installingDetectedEndpoint else { return }
            invalidateSelection()
        }
    }
    @Published var endpointConfirmed = false {
        didSet {
            if !endpointConfirmed {
                cancelPendingWrites()
                readings = [:]
                drafts = [:]
            }
        }
    }
    @Published var readings: [HardwareControl: HardwareReading] = [:]
    @Published var drafts: [HardwareControl: Double] = [:]
    @Published var controlErrors: [HardwareControl: String] = [:]
    @Published var writing: Set<HardwareControl> = []
    @Published var isBusy = false
    @Published var status: String?
    @Published var error: String?

    // The view mirrors its lock for cancellation, and this callback reads the
    // controller directly so a debounced write cannot outrun SwiftUI rendering.
    var writeAllowed: @MainActor () -> Bool = { true }
    var isLocked = false {
        didSet {
            if isLocked { cancelPendingWrites() }
        }
    }

    var selectedEndpoint: HardwareEndpoint? { endpoints.first { $0.id == selectedEndpointID } }
    private var installingDetectedEndpoint = false
    private var generation = UUID()
    private var jobs: [HardwareControl: Task<Void, Never>] = [:]
    private var readJob: Task<Void, Never>?
    private var commandJob: Task<Void, Never>?
    private var commandToken: UUID?
    private let transport = HardwareDDCTransport.shared

    private let writeGate: DisplayHardwareWriteGate

    init(writeGate: DisplayHardwareWriteGate) { self.writeGate = writeGate }

    func detect(_ display: DisplayInfo) {
        reset()
        guard !display.isBuiltIn, !display.uuid.hasPrefix("demo-") else { return }
        let request = generation
        isBusy = true
        status = "Detecting this monitor’s hardware connection…"
        readJob = Task { [weak self] in
            guard let self else { return }
            do {
                let endpoint = try await transport.endpoint(for: HardwareDisplayConnection(display))
                guard !Task.isCancelled, generation == request else { return }
                endpoints = [endpoint]
                installingDetectedEndpoint = true
                selectedEndpointID = endpoint.id
                installingDetectedEndpoint = false
                endpointConfirmed = true
                isBusy = false
                status = "Monitor detected. Reading supported hardware controls…"
                readControls()
            } catch {
                guard !Task.isCancelled, generation == request else { return }
                isBusy = false
                self.error = error.localizedDescription
                status = nil
            }
        }
    }

    func readControls() {
        guard endpointConfirmed, let endpoint = selectedEndpoint, !isBusy else { return }
        cancelPendingWrites()
        readings = [:]
        drafts = [:]
        controlErrors = [:]
        error = nil
        isBusy = true
        let request = generation
        readJob = Task { [weak self] in
            guard let self else { return }
            for control in HardwareControl.allCases {
                guard !Task.isCancelled, generation == request, endpointConfirmed else { break }
                do {
                    let reading = try await transport.read(endpoint: endpoint, control: control)
                    guard !Task.isCancelled, generation == request, endpointConfirmed else { break }
                    readings[control] = reading
                    drafts[control] = Double(reading.current)
                } catch {
                    guard !Task.isCancelled, generation == request else { break }
                    controlErrors[control] = error.localizedDescription
                }
            }
            if generation == request {
                isBusy = false
                status = readings.isEmpty
                    ? "This endpoint did not return a valid response for these controls. Sliders remain disabled."
                    : "\(readings.count) control(s) responded. Hardware changes are read back for verification."
            }
        }
    }

    func scheduleWrite(_ control: HardwareControl, value: Double) {
        guard control.isContinuous, !isLocked, writeAllowed(), value.isFinite, endpointConfirmed, !isBusy,
              let endpoint = selectedEndpoint, let reading = readings[control], let permit = writeGate.writePermit() else { return }
        let target = UInt16(min(Double(reading.maximum), max(0, value.rounded())))
        drafts[control] = Double(target)
        jobs[control]?.cancel()
        let request = generation
        jobs[control] = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) }
            catch { return }
            guard let self, !Task.isCancelled, generation == request,
                  !isLocked, writeAllowed(),
                  endpointConfirmed, selectedEndpointID == endpoint.id else { return }
            writing.insert(control)
            do {
                let verified = try await transport.write(endpoint: endpoint, control: control,
                                                         value: target, expectedMaximum: reading.maximum, permit: permit)
                guard !Task.isCancelled, generation == request else { return }
                readings[control] = verified
                drafts[control] = Double(verified.current)
                controlErrors[control] = nil
                status = "\(control.label) read back as \(verified.current) / \(verified.maximum)."
            } catch {
                guard !Task.isCancelled, generation == request else { return }
                readings[control] = nil
                drafts[control] = nil
                controlErrors[control] = error.localizedDescription
                self.error = "Hardware change was not verified. Read the controls again before retrying."
            }
            if generation == request { writing.remove(control) }
        }
    }

    func canSend(_ control: HardwareControl) -> Bool {
        !control.isContinuous && !isLocked && writeAllowed() && endpointConfirmed
            && !isBusy && writing.isEmpty && readings[control] != nil
    }

    func prepareCommand(_ command: HardwareCommand) -> HardwareCommandRequest? {
        guard command.isAllowed, canSend(command.control), let endpoint = selectedEndpoint else { return nil }
        return HardwareCommandRequest(command: command, endpointID: endpoint.id, generation: generation)
    }

    func sendCommand(_ request: HardwareCommandRequest) {
        let command = request.command
        guard command.isAllowed, canSend(command.control), request.generation == generation,
              let endpoint = selectedEndpoint, request.endpointID == endpoint.id, let permit = writeGate.writePermit() else { return }
        cancelPendingWrites()
        let token = generation
        let commandID = UUID()
        commandToken = commandID
        isBusy = true
        error = nil
        commandJob = Task { [weak self] in
            guard let self else { return }
            // A canceled command can finish after a newer job is queued.
            // Its cleanup must never clear the newer job's cancellation handle.
            defer {
                if commandToken == commandID { isBusy = false; commandJob = nil; commandToken = nil }
            }
            do {
                guard !Task.isCancelled, generation == token, commandToken == commandID, !isLocked, writeAllowed(),
                      endpointConfirmed, selectedEndpointID == request.endpointID else { return }
                try await transport.sendCommand(endpoint: endpoint, command: command, permit: permit)
                guard !Task.isCancelled, generation == token, commandToken == commandID else { return }
                // Switching input or power can legitimately terminate DDC.
                // Invalidate cached controls and never claim readback success.
                endpointConfirmed = false
                controlErrors = [:]
                status = "Sent \(command.title.lowercased()). Acceptance cannot be verified after input or power changes. Rescan and read before another command; use the monitor’s buttons if it disconnected."
            } catch {
                guard !Task.isCancelled, generation == token, commandToken == commandID else { return }
                self.error = error.localizedDescription
            }
        }
    }

    func suspend() {
        // A closed panel must not leave a queued command or read task alive.
        invalidateSelection()
    }

    func cancelPendingWrites() {
        if commandJob != nil { isBusy = false }
        commandToken = nil
        commandJob?.cancel()
        commandJob = nil
        for task in jobs.values { task.cancel() }
        jobs = [:]
        writing = []
    }

    func reset() {
        invalidateSelection()
        endpoints = []
        selectedEndpointID = nil
        status = nil
        error = nil
    }

    private func invalidateSelection() {
        generation = UUID()
        readJob?.cancel()
        readJob = nil
        cancelPendingWrites()
        endpointConfirmed = false
        readings = [:]
        drafts = [:]
        controlErrors = [:]
        error = nil
        isBusy = false
    }

    /// Runs synchronously on the main actor so every queued task is canceled
    /// before it can execute. No registry or DDC transport operation is called.
    static func runSafetyChecks() throws -> Int {
        var count = 0
        func check(_ condition: Bool, _ message: String) throws {
            guard condition else {
                throw NSError(domain: "BetterDisplayBroHardwareSelfTest", code: count + 1,
                              userInfo: [NSLocalizedDescriptionKey: message])
            }
            count += 1
        }
        let model = HardwareControlsModel(writeGate: DisplayHardwareWriteGate())
        let first = HardwareEndpoint(id: 1, path: "isolated-1", product: "Test", serial: "1", edid: "")
        let second = HardwareEndpoint(id: 2, path: "isolated-2", product: "Test", serial: "2", edid: "")
        model.endpoints = [first, second]
        model.selectedEndpointID = first.id
        model.endpointConfirmed = true
        try check(!model.canSend(.input), "A confirmed endpoint still requires a successful control read")
        model.readings[.input] = HardwareReading(current: 0x11, maximum: 0)
        let command = HardwareCommand.inputs.first!
        let request = model.prepareCommand(command)!
        model.selectedEndpointID = second.id
        model.endpointConfirmed = true
        model.readings[.input] = HardwareReading(current: 0x11, maximum: 0)
        model.sendCommand(request)
        try check(model.commandJob == nil && !model.isBusy, "A command confirmation cannot target a newly selected endpoint")
        let currentRequest = model.prepareCommand(command)!
        model.sendCommand(currentRequest)
        let queuedCommand = model.commandJob
        try check(queuedCommand != nil && model.isBusy, "An authorized command queues a cancellable job")
        model.isLocked = true
        try check(queuedCommand?.isCancelled == true && model.commandJob == nil && !model.isBusy,
                  "Starting a display preview cancels an input/power command before transport")
        model.isLocked = false
        model.readings[.brightness] = HardwareReading(current: 50, maximum: 100)
        model.scheduleWrite(.brightness, value: 60)
        let queuedSlider = model.jobs[.brightness]
        model.isLocked = true
        try check(queuedSlider?.isCancelled == true && model.jobs.isEmpty,
                  "Starting a preview cancels debounced continuous hardware writes")
        model.isLocked = false
        model.writeAllowed = { false }
        try check(model.prepareCommand(command) == nil, "The live controller permission gates command confirmation")
        model.suspend()
        try check(!model.endpointConfirmed && model.readings.isEmpty && model.commandJob == nil,
                  "Closing the hardware panel invalidates all hardware authorization")
        let display = DisplayInfo(id: 1, uuid: "screen-a", name: "Monitor A")
        let other = DisplayInfo(id: 2, uuid: "screen-b", name: "Monitor B")
        var presses = BrightnessKeyPresses()
        var adjusted: [String] = []
        func accept(_ target: DisplayInfo) -> Bool { adjusted.append(target.uuid); return true }
        try check(!presses.down(2, repeated: false, display: nil, adjust: accept),
                  "A missing pointer target must pass its brightness key to macOS")
        try check(!presses.down(2, repeated: false, display: display) { _ in false }
                    && !presses.down(2, repeated: true, display: display, adjust: accept)
                    && !presses.up(2) && adjusted.isEmpty,
                  "macOS retains the entire press when brightness support is unavailable at key-down")
        try check(presses.down(2, repeated: false, display: display, adjust: accept)
                    && presses.down(2, repeated: true, display: display, adjust: accept)
                    && presses.down(2, repeated: true, display: other, adjust: accept)
                    && presses.up(2) && !presses.up(2) && adjusted == [display.uuid, display.uuid],
                  "A held brightness key stays with its original display until release")
        return count
    }
}

@MainActor
enum HardwareControlsSelfTest {
    static func run() throws -> Int {
        try HardwareControlsModel.runSafetyChecks() + MonitorKeyboardBrightness.runSafetyChecks()
    }
}

/// Transactions for one endpoint run on its own serial background queue, so an
/// unresponsive monitor cannot block another monitor's controls. No service
/// object crosses threads or outlives an operation; registry identity is
/// revalidated before each transaction and never inferred from display order.
private final class HardwareDDCTransport: @unchecked Sendable {
    static let shared = HardwareDDCTransport()
    private let discoveryQueue = DispatchQueue(label: "BetterDisplayBro.DDC.discovery", qos: .userInitiated)
    private let endpointQueues = DDCOperationQueues()
    private let apiLock = NSLock()
    private var api: HardwareIOAVAPI?

    func discover() async throws -> [HardwareEndpoint] {
        try await perform { [self] cancellation in
            _ = try loadAPI()
            let root = IORegistryGetRootEntry(kIOMainPortDefault)
            guard root != IO_OBJECT_NULL else { throw HardwareDDCError.message("The I/O registry could not be opened.") }
            defer { IOObjectRelease(root) }
            var iterator: io_iterator_t = IO_OBJECT_NULL
            guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else {
                throw HardwareDDCError.message("The I/O registry could not be enumerated.")
            }
            defer { IOObjectRelease(iterator) }
            var endpoints: [HardwareEndpoint] = []
            var framebuffers: [(path: String, attributes: [String: Any], edid: String)] = []
            while true {
                try cancellation.check()
                let service = IOIteratorNext(iterator)
                if service == IO_OBJECT_NULL { break }
                defer { IOObjectRelease(service) }
                var name = [CChar](repeating: 0, count: 128)
                guard IORegistryEntryGetName(service, &name) == KERN_SUCCESS else { continue }
                let serviceName = String(cString: name)
                if serviceName.contains("AppleCLCD2") || serviceName.contains("IOMobileFramebufferShim") {
                    if let path = registryPath(service) {
                        framebuffers.append((path, directProperty(service, key: "DisplayAttributes") as? [String: Any] ?? [:],
                                             directProperty(service, key: "EDID UUID") as? String ?? ""))
                    }
                }
                guard serviceName.contains("DCPAVServiceProxy"),
                      directProperty(service, key: "Location") as? String == "External" else { continue }
                var registryID: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(service, &registryID) == KERN_SUCCESS,
                      let path = registryPath(service) else { continue }
                let attributes = ancestorProperty(service, key: "DisplayAttributes") as? [String: Any]
                let product = attributes?["ProductAttributes"] as? [String: Any]
                let serial = product?["AlphanumericSerialNumber"] as? String
                    ?? (product?["SerialNumber"] as? NSNumber)?.stringValue ?? ""
                endpoints.append(HardwareEndpoint(id: registryID, path: path,
                                                  product: product?["ProductName"] as? String ?? "",
                                                  serial: serial,
                                                  edid: ancestorProperty(service, key: "EDID UUID") as? String ?? ""))
            }
            // A proxy's epic-service component names the framebuffer connection
            // (for example dispext0:dcpav-service-epic:0). Resolve that exact
            // component, not traversal order, shared root ancestry, or monitor name.
            for index in endpoints.indices {
                let components = endpoints[index].path.split(separator: "/").map(String.init)
                let ports = components.filter { $0.contains(":dcpav-service") }
                    .compactMap { $0.split(separator: ":").first.map(String.init) }
                let matches = framebuffers.filter { framebuffer in
                    if endpoints[index].path.hasPrefix(framebuffer.path + "/") { return true }
                    let parts = framebuffer.path.split(separator: "/").map(String.init)
                    return ports.contains { port in parts.contains(port) }
                }
                if matches.count == 1, let framebuffer = matches.first {
                    endpoints[index].framebufferPath = framebuffer.path
                    let product = framebuffer.attributes["ProductAttributes"] as? [String: Any]
                    endpoints[index].product = product?["ProductName"] as? String ?? ""
                    endpoints[index].serial = product?["AlphanumericSerialNumber"] as? String
                        ?? (product?["SerialNumber"] as? NSNumber)?.stringValue ?? ""
                    endpoints[index].edid = framebuffer.edid
                }
            }
            return endpoints.sorted { $0.id < $1.id }
        }
    }

    func endpoint(for connection: HardwareDisplayConnection) async throws -> HardwareEndpoint {
        try Task.checkCancellation()
        let expectedPath = try connection.location()
        let endpoints = try await discover()
        try Task.checkCancellation()
        guard try connection.location() == expectedPath else {
            throw HardwareDDCError.message("The monitor connection changed during detection. Try again.")
        }
        let matches = endpoints.filter { $0.framebufferPath == expectedPath }
        guard matches.count == 1, var endpoint = matches.first else {
            throw HardwareDDCError.message(matches.isEmpty
                ? "No DDC/CI endpoint is exposed for this monitor connection. Enable DDC/CI on the monitor or use a compatible cable or adapter."
                : "macOS exposed multiple DDC endpoints for this connection; hardware brightness is unavailable until the connection resolves uniquely.")
        }
        endpoint.connection = connection
        return endpoint
    }

    func read(endpoint: HardwareEndpoint, control: HardwareControl) async throws -> HardwareReading {
        try await perform(endpointID: endpoint.id) { [self] cancellation in
            let api = try loadAPI()
            let service = try open(endpoint, api: api)
            return try readValue(service, api: api, control: control, cancellation: cancellation)
        }
    }

    func write(endpoint: HardwareEndpoint, control: HardwareControl, value: UInt16,
               expectedMaximum: UInt16, permit: DisplayHardwareWriteGate.WritePermit) async throws -> HardwareReading {
        try await perform(endpointID: endpoint.id) { [self] cancellation in
            let api = try loadAPI()
            let service = try open(endpoint, api: api)
            // Read again immediately before writing, so cached UI state cannot
            // enable writes to an endpoint that stopped responding.
            let current = try readValue(service, api: api, control: control, cancellation: cancellation)
            guard current.maximum == expectedMaximum, value <= current.maximum else {
                throw HardwareDDCError.message("The monitor’s range changed. Read its controls again.")
            }
            var packet = DDCProtocol.writeRequest(control: control.rawValue, value: value)
            var lastResult: IOReturn = kIOReturnError
            for _ in 0..<2 {
                usleep(20_000)
                try cancellation.check()
                lastResult = try permit.perform {
                    try cancellation.check()
                    return packet.withUnsafeMutableBytes { api.write(service, 0x37, 0x51, $0.baseAddress, UInt32($0.count)) }
                }
                if lastResult == KERN_SUCCESS { break }
            }
            guard lastResult == KERN_SUCCESS else {
                throw HardwareDDCError.message("The monitor rejected the write (I/O \(lastResult)).")
            }
            usleep(80_000)
            let actual = try readValue(service, api: api, control: control, cancellation: cancellation)
            let tolerance = max(1, Int(actual.maximum) / 50)
            guard abs(Int(actual.current) - Int(value)) <= tolerance else {
                throw HardwareDDCError.message("The monitor returned \(actual.current) after requesting \(value). Its picture mode may lock this control.")
            }
            return actual
        }
    }

    func sendCommand(endpoint: HardwareEndpoint, command: HardwareCommand, permit: DisplayHardwareWriteGate.WritePermit) async throws {
        guard command.isAllowed else { throw HardwareDDCError.message("This hardware command is not supported.") }
        try await perform(endpointID: endpoint.id) { [self] cancellation in
            let api = try loadAPI()
            let service = try open(endpoint, api: api)
            _ = try readValue(service, api: api, control: command.control, cancellation: cancellation)
            var packet = DDCProtocol.writeRequest(control: command.control.rawValue, value: command.value)
            usleep(20_000)
            try cancellation.check()
            let result = try permit.perform {
                try cancellation.check()
                return packet.withUnsafeMutableBytes { api.write(service, 0x37, 0x51, $0.baseAddress, UInt32($0.count)) }
            }
            guard result == KERN_SUCCESS else {
                throw HardwareDDCError.message("The input/power command could not be sent (I/O \(result)). The monitor may be unreachable; use its physical buttons to recover.")
            }
            // Do not retry or demand a reply: a successful command may have
            // just removed the selected endpoint from this connection.
        }
    }

    private func loadAPI() throws -> HardwareIOAVAPI {
        #if !arch(arm64)
        throw HardwareDDCError.message("This DDC transport requires an Apple Silicon Mac. Intel I2C support is not implemented.")
        #else
        apiLock.lock()
        defer { apiLock.unlock() }
        if let api { return api }
        let loaded = try HardwareIOAVAPI()
        api = loaded
        return loaded
        #endif
    }

    private func open(_ endpoint: HardwareEndpoint, api: HardwareIOAVAPI) throws -> CFTypeRef {
        guard let connection = endpoint.connection, try connection.location() == endpoint.framebufferPath else {
            throw HardwareDDCError.message("The monitor connection changed. Detect the monitor again before changing its controls.")
        }
        guard let matching = IORegistryEntryIDMatching(endpoint.id) else {
            throw HardwareDDCError.message("The selected endpoint is no longer present. Rescan endpoints.")
        }
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard entry != IO_OBJECT_NULL else {
            throw HardwareDDCError.message("The selected endpoint disconnected. Rescan endpoints.")
        }
        defer { IOObjectRelease(entry) }
        guard registryPath(entry) == endpoint.path,
              directProperty(entry, key: "Location") as? String == "External" else {
            throw HardwareDDCError.message("The endpoint identity changed. Rescan before continuing.")
        }
        guard let unmanaged = api.create(kCFAllocatorDefault, entry) else {
            throw HardwareDDCError.message("macOS did not open this DDC service. This port or adapter may not expose monitor control.")
        }
        return unmanaged.takeRetainedValue()
    }

    private func readValue(_ service: CFTypeRef, api: HardwareIOAVAPI, control: HardwareControl,
                           cancellation: HardwareCancellation) throws -> HardwareReading {
        var request = DDCProtocol.readRequest(control: control.rawValue)
        var lastFailure = "The monitor did not respond. Enable DDC/CI in its on-screen menu."
        for _ in 0..<3 {
            usleep(20_000)
            try cancellation.check()
            let sent = request.withUnsafeMutableBytes {
                api.write(service, 0x37, 0x51, $0.baseAddress, UInt32($0.count))
            }
            guard sent == KERN_SUCCESS else {
                lastFailure = "The DDC request could not be sent (I/O \(sent))."
                continue
            }
            usleep(60_000)
            try cancellation.check()
            var reply = [UInt8](repeating: 0, count: 11)
            let received = reply.withUnsafeMutableBytes {
                api.read(service, 0x37, 0, $0.baseAddress, UInt32($0.count))
            }
            guard received == KERN_SUCCESS else {
                lastFailure = "The DDC reply could not be read (I/O \(received))."
                continue
            }
            do {
                let reading = try DDCProtocol.parseReply(reply, control: control.rawValue, continuous: control.isContinuous)
                return HardwareReading(current: reading.current, maximum: reading.maximum)
            } catch let failure as DDCProtocol.ReplyError {
                if failure == .unsupported || failure == .momentaryControl { throw failure }
                lastFailure = failure.localizedDescription
            }
        }
        throw HardwareDDCError.message(lastFailure)
    }

    private func perform<T: Sendable>(endpointID: UInt64? = nil,
                                    _ work: @escaping @Sendable (HardwareCancellation) throws -> T) async throws -> T {
        try Task.checkCancellation()
        let cancellation = HardwareCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let operation: @Sendable () -> Void = {
                    do {
                        try cancellation.check()
                        continuation.resume(returning: try work(cancellation))
                    } catch { continuation.resume(throwing: error) }
                }
                if let endpointID { endpointQueues.enqueue(endpointID: endpointID, operation) }
                else { discoveryQueue.async(execute: operation) }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private func directProperty(_ entry: io_registry_entry_t, key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private func ancestorProperty(_ entry: io_registry_entry_t, key: String) -> Any? {
        IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                       IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }

    private func registryPath(_ entry: io_registry_entry_t) -> String? {
        var path = [CChar](repeating: 0, count: 512)
        guard IORegistryEntryGetPath(entry, kIOServicePlane, &path) == KERN_SUCCESS else { return nil }
        return String(cString: path)
    }
}

private final class HardwareIOAVAPI {
    typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer?, UInt32) -> IOReturn
    let create: Create
    let read: Transfer
    let write: Transfer
    private let handle: UnsafeMutableRawPointer

    init() throws {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW | RTLD_LOCAL) else {
            throw HardwareDDCError.message("IOKit could not be loaded on this macOS version.")
        }
        guard let create = dlsym(handle, "IOAVServiceCreateWithService"),
              let read = dlsym(handle, "IOAVServiceReadI2C"),
              let write = dlsym(handle, "IOAVServiceWriteI2C") else {
            dlclose(handle)
            throw HardwareDDCError.message("This macOS version does not expose the IOAVService DDC transport.")
        }
        self.handle = handle
        self.create = unsafeBitCast(create, to: Create.self)
        self.read = unsafeBitCast(read, to: Transfer.self)
        self.write = unsafeBitCast(write, to: Transfer.self)
    }

    deinit { dlclose(handle) }
}

private enum HardwareDDCError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case let .message(message) = self { return message }
        return nil
    }
}

private final class HardwareCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var isCancelled = false

    func cancel() {
        lock.lock()
        isCancelled = true
        lock.unlock()
    }

    func check() throws {
        lock.lock()
        let cancelled = isCancelled
        lock.unlock()
        if cancelled { throw CancellationError() }
    }
}

/// The event tap only intercepts keys after an asynchronous brightness read
/// verifies a physical connection. All IOKit work stays off the event-tap thread.
@MainActor
final class MonitorKeyboardBrightness {
    private let transport = HardwareDDCTransport.shared
    private var observation: AnyCancellable?
    private var targets = Set<HardwareDisplayConnection>()
    private var endpoints: [HardwareDisplayConnection: HardwareEndpoint] = [:]
    private var workers: [HardwareDisplayConnection: Task<Void, Never>] = [:]
    private var deltas: [HardwareDisplayConnection: Double] = [:]
    private var retryAfter: [HardwareDisplayConnection: ContinuousClock.Instant] = [:]

    func observe(_ controller: DisplayController) {
        guard !controller.isDemo else { return }
        let displays = controller.$displays.map(Self.keyboardTargets).removeDuplicates()
        observation = Publishers.CombineLatest3(displays,
            controller.$pendingChange.map { $0 != nil }.removeDuplicates(),
            controller.$scalingSetupInProgress.removeDuplicates()
        ).map { displays, preview, scaling in
            preview || scaling ? [] : displays
        }.removeDuplicates().sink { [weak self] targets in
            self?.updateTargets(targets)
        }
    }

    private static func keyboardTargets(_ displays: [DisplayInfo]) -> Set<HardwareDisplayConnection> {
        let groups = Dictionary(grouping: displays, by: \.uuid)
        return Set(displays.compactMap { display in
            guard !display.isBuiltIn, !display.isMirrored, !display.uuid.isEmpty,
                  groups[display.uuid]?.count == 1 else { return nil }
            return HardwareDisplayConnection(display)
        })
    }

    private func updateTargets(_ next: Set<HardwareDisplayConnection>) {
        for target in targets.subtracting(next) {
            workers.removeValue(forKey: target)?.cancel()
            endpoints[target] = nil
            deltas[target] = nil
            retryAfter[target] = nil
        }
        let added = next.subtracting(targets)
        targets = next
        for target in added { probe(target) }
    }

    private func probe(_ target: HardwareDisplayConnection) {
        guard workers[target] == nil, retryAfter[target].map({ $0 <= .now }) ?? true else { return }
        workers[target] = Task {
            do {
                let endpoint = try await transport.endpoint(for: target)
                let reading = try await transport.read(endpoint: endpoint, control: .brightness)
                guard !Task.isCancelled else { return }
                if reading.maximum > 0 { endpoints[target] = endpoint }
            } catch {
                guard !Task.isCancelled else { return }
                retryAfter[target] = ContinuousClock.now.advanced(by: .seconds(5))
            }
            workers[target] = nil
        }
    }

    func adjust(_ display: DisplayInfo, delta: Double, controller: DisplayController) -> Bool {
        let target = HardwareDisplayConnection(display)
        guard targets.contains(target), controller.pendingChange == nil, !controller.scalingSetupInProgress,
              let permit = controller.hardwareWriteGate.writePermit() else {
            return false
        }
        guard let endpoint = endpoints[target] else {
            probe(target)
            return false
        }
        deltas[target, default: 0] += delta
        guard workers[target] == nil else { return true }
        workers[target] = Task { [weak controller] in
            defer {
                if !Task.isCancelled {
                    workers[target] = nil
                    deltas[target] = nil
                }
            }
            guard let controller else { return }
            do {
                while deltas[target, default: 0] != 0 {
                    let current = try await transport.read(endpoint: endpoint, control: .brightness)
                    try Task.checkCancellation()
                    let change = deltas.removeValue(forKey: target) ?? 0
                    guard change != 0 else { continue }
                    let magnitude = max(1, (abs(change) * Double(current.maximum)).rounded())
                    let value = UInt16(min(Double(current.maximum), max(0,
                        Double(current.current) + (change > 0 ? magnitude : -magnitude))))
                    let verified = try await transport.write(endpoint: endpoint, control: .brightness,
                                                             value: value, expectedMaximum: current.maximum, permit: permit)
                    try Task.checkCancellation()
                    controller.statusMessage = "\(display.name) hardware brightness: \(Int((Double(verified.current) / Double(verified.maximum) * 100).rounded()))%."
                }
            } catch {
                guard !Task.isCancelled else { return }
                endpoints[target] = nil
                retryAfter[target] = ContinuousClock.now.advanced(by: .seconds(5))
                controller.errorMessage = "Hardware keyboard brightness: \(error.localizedDescription)"
            }
        }
        return true
    }

    func stop() {
        observation?.cancel()
        observation = nil
        updateTargets([])
    }

    /// Jobs cannot run until the main actor yields. Cancel every synthetic
    /// probe and adjustment before returning to keep the self-test hardware-free.
    static func runSafetyChecks() throws -> Int {
        let keys = MonitorKeyboardBrightness()
        let controller = DisplayController(demo: true)
        let display = DisplayInfo(id: 1, uuid: "monitor", name: "Monitor")
        let target = HardwareDisplayConnection(display)
        let builtIn = DisplayInfo(id: 2, uuid: "internal", name: "", isBuiltIn: true)
        let mirrored = DisplayInfo(id: 3, uuid: "mirror", name: "", isMirrored: true)
        let duplicate = DisplayInfo(id: 4, uuid: display.uuid, name: "")
        guard keyboardTargets([display, builtIn, mirrored]) == [target],
              keyboardTargets([display, duplicate]).isEmpty else { throw HardwareDDCError.message("Keyboard targets must be unique external unmirrored displays.") }
        keys.updateTargets([target])
        let probe = keys.workers[target]
        let beforeRead = keys.adjust(display, delta: 0.1, controller: controller)
        keys.stop()
        guard !beforeRead, probe?.isCancelled == true else { throw HardwareDDCError.message("Unknown brightness support must leave the key with macOS.") }

        keys.targets = [target]
        keys.endpoints[target] = HardwareEndpoint(id: 1, path: "fixture", product: "", serial: "", edid: "")
        let accepted = keys.adjust(display, delta: 0.1, controller: controller)
        let worker = keys.workers[target]
        keys.updateTargets([])
        guard accepted, worker?.isCancelled == true, keys.endpoints.isEmpty, keys.deltas.isEmpty,
              !keys.adjust(display, delta: 0.1, controller: controller) else {
            throw HardwareDDCError.message("Removing a verified keyboard target must cancel queued hardware changes.")
        }
        return 3
    }
}
