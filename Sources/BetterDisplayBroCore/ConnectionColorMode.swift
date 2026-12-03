import Foundation

/// Identifies the physical backend endpoint as well as the persistent display.
/// A recycled CoreGraphics display ID is never sufficient authority for a write.
public struct ConnectionColorEndpoint: Hashable, Sendable {
    public let displayUUID: String
    public let endpointID: String

    public init(displayUUID: String, endpointID: String) {
        self.displayUUID = displayUUID
        self.endpointID = endpointID
    }

    public var isValid: Bool {
        !displayUUID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !endpointID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum ConnectionColorEncoding: Hashable, Sendable {
    case rgb, ycbcr444, ycbcr422, ycbcr420
    case unknown(String)

    public var label: String {
        switch self {
        case .rgb: return "RGB"
        case .ycbcr444: return "YCbCr 4:4:4"
        case .ycbcr422: return "YCbCr 4:2:2"
        case .ycbcr420: return "YCbCr 4:2:0"
        case .unknown: return "Unknown encoding"
        }
    }

    public var isKnown: Bool { if case .unknown = self { return false }; return true }
}

public enum ConnectionColorRange: Hashable, Sendable {
    case full, limited
    case unknown(String)

    public var label: String {
        switch self {
        case .full: return "Full range"
        case .limited: return "Limited range"
        case .unknown: return "Unknown range"
        }
    }

    public var isKnown: Bool { if case .unknown = self { return false }; return true }
}

/// Preserve the transfer function independently from bit depth. In particular,
/// selecting ten bits must never silently turn HDR on or off.
public enum ConnectionColorEOTF: Hashable, Sendable {
    case sdr, traditionalHDR, pq, hlg, dolbyVision
    case unknown(String)

    public var label: String {
        switch self {
        case .sdr: return "SDR"
        case .traditionalHDR: return "HDR"
        case .pq: return "HDR (PQ)"
        case .hlg: return "HDR (HLG)"
        case .dolbyVision: return "Dolby Vision"
        case .unknown: return "Unknown transfer function"
        }
    }

    public var isKnown: Bool { if case .unknown = self { return false }; return true }
}

/// One complete connection format explicitly advertised by a native backend.
/// `bitDepth` is the backend's bits per component, never framebuffer bpp / 3.
/// The backend retains the native object represented by the opaque `id`.
public struct ConnectionColorMode: Identifiable, Hashable, Sendable {
    public let id: String
    public let bitDepth: Int
    public let encoding: ConnectionColorEncoding
    public let range: ConnectionColorRange
    public let eotf: ConnectionColorEOTF

    public init(id: String, bitDepth: Int, encoding: ConnectionColorEncoding,
                range: ConnectionColorRange, eotf: ConnectionColorEOTF) {
        self.id = id
        self.bitDepth = bitDepth
        self.encoding = encoding
        self.range = range
        self.eotf = eotf
    }

    public var label: String { "\(bitDepth)-bit · \(encoding.label) · \(range.label) · \(eotf.label)" }

    public var isKnownFormat: Bool {
        !id.isEmpty && bitDepth > 0 && encoding.isKnown && range.isKnown && eotf.isKnown
    }

    public var isSelectable: Bool { isKnownFormat && (bitDepth == 8 || bitDepth == 10) }

    /// Native IDs may change after reconnecting the same verified endpoint.
    /// Restoration still requires this complete tuple, including SDR/HDR.
    public func hasSameFormat(as other: Self) -> Bool {
        bitDepth == other.bitDepth && encoding == other.encoding && range == other.range && eotf == other.eotf
    }
}

public enum ConnectionColorError: LocalizedError, Equatable {
    case unavailable(String)
    case invalidIdentity
    case contextChanged
    case currentModeChanged
    case unsupportedMode
    case ambiguousMode
    case noChange
    case readbackMismatch

    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason): return reason
        case .invalidIdentity: return "The display's stable identity or connection endpoint could not be verified."
        case .contextChanged: return "The display connection or supported output modes changed. Refresh and try again."
        case .currentModeChanged: return "The current output format changed before the selection could be applied. Refresh and try again."
        case .unsupportedMode: return "That complete output format is no longer advertised for this connection."
        case .ambiguousMode: return "The output format cannot be resolved to one unambiguous native mode."
        case .noChange: return "That output format is already active."
        case .readbackMismatch: return "macOS did not report the expected complete output format. Revert the preview."
        }
    }
}

/// The supported list must come from the connection backend for the current
/// signal configuration, not an EDID capability list or framebuffer modes.
/// `configurationID` binds timing, topology and catalog context without treating
/// scaled framebuffer dimensions as the physical signal's resolution.
public struct ConnectionColorModeState: Equatable, Sendable {
    public let endpoint: ConnectionColorEndpoint
    public let configurationID: String
    public let currentMode: ConnectionColorMode?
    public let supportedModes: [ConnectionColorMode]
    public let unavailableReason: String?

    public init(endpoint: ConnectionColorEndpoint, configurationID: String,
                currentMode: ConnectionColorMode?, supportedModes: [ConnectionColorMode],
                unavailableReason: String? = nil) {
        self.endpoint = endpoint
        self.configurationID = configurationID
        self.currentMode = currentMode
        self.supportedModes = supportedModes
        self.unavailableReason = unavailableReason
    }

    public var selectableModes: [ConnectionColorMode] {
        guard let current = try? verifiedCurrentMode() else { return [] }
        var seen = Set<ConnectionColorMode>()
        return supportedModes.filter { mode in
            guard mode.isSelectable, mode.eotf == current.eotf,
                  (try? advertisedMode(id: mode.id)) == mode else { return false }
            return seen.insert(mode).inserted
        }
    }

    public func verifiedCurrentMode() throws -> ConnectionColorMode {
        try validateBackendContext()
        guard let currentMode, currentMode.isKnownFormat else {
            throw ConnectionColorError.unavailable("The active connection format could not be verified.")
        }
        guard try advertisedMode(id: currentMode.id) == currentMode else { throw ConnectionColorError.unsupportedMode }
        return currentMode
    }

    public func advertisedMode(id: String) throws -> ConnectionColorMode {
        let matches = Set(supportedModes.filter { $0.id == id })
        guard !matches.isEmpty else { throw ConnectionColorError.unsupportedMode }
        guard matches.count == 1, let mode = matches.first else { throw ConnectionColorError.ambiguousMode }
        guard mode.isKnownFormat else { throw ConnectionColorError.unsupportedMode }
        return mode
    }

    func validateBackendContext() throws {
        if let unavailableReason { throw ConnectionColorError.unavailable(unavailableReason) }
        guard endpoint.isValid else { throw ConnectionColorError.invalidIdentity }
        guard !configurationID.isEmpty else {
            throw ConnectionColorError.unavailable("The current signal configuration could not be verified.")
        }
    }
}

/// Captures a reversible selection before any native write takes place.
public struct ConnectionColorSelection: Equatable, Sendable {
    public let endpoint: ConnectionColorEndpoint
    public let configurationID: String
    public let originalMode: ConnectionColorMode
    public let targetMode: ConnectionColorMode

    public init(state: ConnectionColorModeState, targetID: String) throws {
        let original = try state.verifiedCurrentMode()
        let target = try state.advertisedMode(id: targetID)
        guard target.isSelectable, target.eotf == original.eotf else { throw ConnectionColorError.unsupportedMode }
        guard !target.hasSameFormat(as: original) else { throw ConnectionColorError.noChange }
        endpoint = state.endpoint
        configurationID = state.configurationID
        originalMode = original
        targetMode = target
    }

    /// Requery immediately before the write; a stale UI selection is not enough.
    public func modeToApply(in state: ConnectionColorModeState) throws -> ConnectionColorMode {
        try validateEndpoint(in: state, requireSameConfiguration: true)
        guard try state.verifiedCurrentMode() == originalMode else { throw ConnectionColorError.currentModeChanged }
        guard try state.advertisedMode(id: targetMode.id) == targetMode else { throw ConnectionColorError.unsupportedMode }
        return targetMode
    }

    public func verifyTarget(in state: ConnectionColorModeState) throws {
        try validateEndpoint(in: state, requireSameConfiguration: true)
        guard try state.verifiedCurrentMode().hasSameFormat(as: targetMode) else { throw ConnectionColorError.readbackMismatch }
    }

    /// Re-resolves the original tuple; never substitutes a nearby bit depth,
    /// encoding, range, or transfer function if the original disappeared.
    public func modeToRestore(in state: ConnectionColorModeState) throws -> ConnectionColorMode {
        try validateEndpoint(in: state, requireSameConfiguration: false)
        let matches = Set(state.supportedModes.filter { $0.isKnownFormat && $0.hasSameFormat(as: originalMode) })
        if let exact = matches.first(where: { $0.id == originalMode.id }),
           (try? state.advertisedMode(id: exact.id)) == exact { return exact }
        let unambiguous = matches.filter { (try? state.advertisedMode(id: $0.id)) == $0 }
        guard !unambiguous.isEmpty else { throw ConnectionColorError.unsupportedMode }
        guard unambiguous.count == 1, let mode = unambiguous.first else { throw ConnectionColorError.ambiguousMode }
        return mode
    }

    public func verifyRestored(in state: ConnectionColorModeState) throws {
        try validateEndpoint(in: state, requireSameConfiguration: false)
        guard try state.verifiedCurrentMode().hasSameFormat(as: originalMode) else { throw ConnectionColorError.readbackMismatch }
    }

    private func validateEndpoint(in state: ConnectionColorModeState, requireSameConfiguration: Bool) throws {
        try state.validateBackendContext()
        guard state.endpoint == endpoint,
              !requireSameConfiguration || state.configurationID == configurationID else { throw ConnectionColorError.contextChanged }
    }
}
