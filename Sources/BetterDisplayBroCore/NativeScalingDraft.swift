import Foundation

/// A resolution request stays attached to the display that opened the editor,
/// even when the app's selection changes. Recycled or ambiguous IDs fail closed.
public struct NativeScalingTarget: Sendable {
    public let displayID: UInt32
    public let displayUUID: String
    public let vendorID: UInt32
    public let productID: UInt32

    public init(display: DisplayInfo, vendorID: UInt32, productID: UInt32) {
        displayID = display.id; displayUUID = display.uuid
        self.vendorID = vendorID; self.productID = productID
    }

    public func resolve(in displays: [DisplayInfo]) throws -> DisplayInfo {
        let matches = displays.filter { $0.uuid == displayUUID }
        guard !displayUUID.isEmpty, displayID != 0, matches.count == 1,
              let display = matches.first, display.id == displayID,
              displays.filter({ $0.id == displayID }).count == 1 else {
            throw NativeScalingError.invalidIdentity
        }
        return display
    }

    public func request(action: NativeScalingRequest.Action, sizes: [ScaledResolution]) throws -> NativeScalingRequest {
        let request = NativeScalingRequest(action: action, vendorID: vendorID, productID: productID,
                                          resolutions: action == .install ? sizes : [])
        try request.validate()
        return request
    }
}

/// Installed custom sizes survive reopening and adding generated suggestions.
/// Selection is explicit; generation never silently replaces the user's list.
public struct NativeScalingDraft: Equatable, Sendable {
    public private(set) var candidates: [ScaledResolution] = []
    public var selected: Set<ScaledResolution> = []
    public var requested: [ScaledResolution] { candidates.filter { selected.contains($0) } }

    public init(installed: [ScaledResolution] = []) {
        for size in installed where size.isValid && !candidates.contains(size) && candidates.count < 32 {
            candidates.append(size)
            selected.insert(size)
        }
    }

    public mutating func add(_ size: ScaledResolution) throws {
        guard size.isValid, candidates.contains(size) || candidates.count < 32 else {
            throw NativeScalingError.invalidResolution
        }
        if !candidates.contains(size) { candidates.append(size) }
        selected.insert(size)
    }

    public mutating func addSuggestions(_ sizes: [ScaledResolution], available: Set<ScaledResolution>) {
        for size in sizes where size.isValid && !candidates.contains(size) && candidates.count < 32 {
            candidates.append(size)
            if !available.contains(size) { selected.insert(size) }
        }
    }

    public mutating func remove(_ size: ScaledResolution) {
        candidates.removeAll { $0 == size }
        selected.remove(size)
    }
}
