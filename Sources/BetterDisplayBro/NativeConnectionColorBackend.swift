import AppKit
import BetterDisplayBroCore
import BetterDisplayBroVirtual
import CoreGraphics
import Foundation

/// Runtime native connection formats. A catalog is reread at every boundary;
/// neither a CoreGraphics mode's pixel storage nor a cached UI row authorizes a
/// transport change. Preview configuration belongs to this process until Keep.
@MainActor
final class NativeConnectionColorBackend: ConnectionColorBackend {
    private var catalogs: [String: DCConnectionColorCatalog] = [:]

    func read(displayUUID: String) throws -> ConnectionColorModeState {
        let displayID = try resolve(displayUUID)
        var catalog = DCConnectionColorCatalog()
        var error = [CChar](repeating: 0, count: 1024)
        guard DCReadConnectionColorCatalog(displayID, &catalog, &error, error.count) else {
            catalogs.removeValue(forKey: displayUUID)
            throw ConnectionColorError.unavailable(String(cString: error))
        }
        var modes: [ConnectionColorMode] = []
        for index in 0..<catalog.modeCount {
            var descriptor = DCConnectionColorDescriptor()
            guard DCConnectionColorDescriptorAt(&catalog, index, &descriptor) else {
                throw ConnectionColorError.unavailable("The native output catalog could not be decoded.")
            }
            modes.append(Self.mode(descriptor))
        }
        guard Int(catalog.currentIndex) < modes.count else { throw ConnectionColorError.readbackMismatch }
        catalogs[displayUUID] = catalog
        return ConnectionColorModeState(
            endpoint: ConnectionColorEndpoint(displayUUID: displayUUID,
                endpointID: "\(catalog.endpointID):\(catalog.displayIdentityFingerprint)"),
            configurationID: "\(catalog.nativeTimingMode):\(catalog.timingFingerprint)",
            currentMode: modes[Int(catalog.currentIndex)], supportedModes: modes)
    }

    func apply(mode: ConnectionColorMode, expected: ConnectionColorModeState, commit: Bool,
               authorizeCompletion: () throws -> Void) throws {
        let fresh = try read(displayUUID: expected.endpoint.displayUUID)
        guard fresh == expected else { throw ConnectionColorError.contextChanged }
        guard try fresh.advertisedMode(id: mode.id) == mode,
              var catalog = catalogs[expected.endpoint.displayUUID] else { throw ConnectionColorError.unsupportedMode }
        var matching: DCConnectionColorDescriptor?
        for index in 0..<catalog.modeCount {
            var descriptor = DCConnectionColorDescriptor()
            if DCConnectionColorDescriptorAt(&catalog, index, &descriptor), Self.mode(descriptor) == mode {
                matching = descriptor
                break
            }
        }
        guard let descriptor = matching else { throw ConnectionColorError.unsupportedMode }
        var configuration: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&configuration)
        guard begin == .success, let configuration else {
            throw ConnectionColorError.unavailable("macOS could not begin an output-format change (\(begin.rawValue)).")
        }
        var completed = false
        defer { if !completed { CGCancelDisplayConfiguration(configuration) } }
        var error = [CChar](repeating: 0, count: 1024)
        guard DCConfigureConnectionColorMode(configuration, &catalog, descriptor, &error, error.count) else {
            throw ConnectionColorError.unavailable(String(cString: error))
        }
        guard try read(displayUUID: expected.endpoint.displayUUID) == expected,
              catalogs[expected.endpoint.displayUUID]?.displayID == catalog.displayID else {
            throw ConnectionColorError.contextChanged
        }
        try authorizeCompletion()
        // Complete consumes the configuration even when macOS reports failure.
        completed = true
        let result = CGCompleteDisplayConfiguration(configuration, commit ? .forSession : .forAppOnly)
        guard result == .success else {
            throw ConnectionColorError.unavailable("macOS could not apply the output format (\(result.rawValue)). Recovery will restore the original format.")
        }
    }

    private func resolve(_ uuid: String) throws -> UInt32 {
        guard !uuid.isEmpty else { throw ConnectionColorError.invalidIdentity }
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0, count <= 1024 else {
            throw ConnectionColorError.unavailable("The connected displays could not be read.")
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else {
            throw ConnectionColorError.unavailable("The connected displays could not be read.")
        }
        let matches = ids.prefix(Int(count)).filter { id in
            guard let identity = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return false }
            return CFUUIDCreateString(nil, identity) as String == uuid
        }
        guard matches.count == 1, let id = matches.first else { throw ConnectionColorError.invalidIdentity }
        return id
    }

    private static func mode(_ descriptor: DCConnectionColorDescriptor) -> ConnectionColorMode {
        let encoding: ConnectionColorEncoding
        switch descriptor.pixelEncoding {
        case 0: encoding = .rgb
        case 1: encoding = .ycbcr444
        case 2: encoding = .ycbcr422
        case 3: encoding = .ycbcr420
        default: encoding = .unknown(String(descriptor.pixelEncoding))
        }
        let range: ConnectionColorRange = descriptor.range == 1 ? .full
            : descriptor.range == 0 ? .limited : .unknown(String(descriptor.range))
        let eotf: ConnectionColorEOTF = descriptor.dynamicRange == 0 ? .sdr
            : descriptor.dynamicRange == 2 ? .pq : .unknown(String(descriptor.dynamicRange))
        return ConnectionColorMode(
            id: "\(descriptor.bitsPerComponent):\(descriptor.range):\(descriptor.dynamicRange):\(descriptor.pixelEncoding)",
            bitDepth: Int(descriptor.bitsPerComponent), encoding: encoding, range: range, eotf: eotf)
    }
}

/// Explicit sample transport; preview/demo rendering cannot reach native writes.
@MainActor
final class DemoConnectionColorBackend: ConnectionColorBackend {
    private var current: [String: ConnectionColorMode] = [:]
    private static let modes = [8, 10].map {
        ConnectionColorMode(id: "demo-\($0)", bitDepth: $0, encoding: .rgb, range: .full, eotf: .sdr)
    }

    func read(displayUUID: String) throws -> ConnectionColorModeState {
        ConnectionColorModeState(
            endpoint: ConnectionColorEndpoint(displayUUID: displayUUID, endpointID: "demo-\(displayUUID)"),
            configurationID: "demo-signal-60Hz", currentMode: current[displayUUID] ?? Self.modes[0], supportedModes: Self.modes)
    }

    func apply(mode: ConnectionColorMode, expected: ConnectionColorModeState, commit: Bool,
               authorizeCompletion: () throws -> Void) throws {
        guard try read(displayUUID: expected.endpoint.displayUUID) == expected,
              Self.modes.contains(mode) else { throw ConnectionColorError.contextChanged }
        try authorizeCompletion()
        current[expected.endpoint.displayUUID] = mode
    }
}
