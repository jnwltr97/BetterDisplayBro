import ColorSync
import CoreGraphics
import Foundation

/// Gamma-table changes can interact with custom ColorSync profiles across
/// displays. Inspect every connected display before any table write; an
/// unverified profile is not evidence that it is safe to alter the table.
enum DisplayColorSafety: Equatable {
    enum Profile: Equatable { case factory, custom, unknown }

    case available
    case customProfile
    case unverifiedProfile

    var explanation: String? {
        switch self {
        case .available: return nil
        case .customProfile:
            return "Software brightness and warmth are paused for all displays because a custom color profile is selected. Choose the default color profile for every display in macOS Displays settings, then refresh. Hardware DDC controls remain available."
        case .unverifiedProfile:
            return "Software brightness and warmth are paused because macOS could not verify every connected display’s color profile. Choose the default color profiles in macOS Displays settings, then refresh. Hardware DDC controls remain available."
        }
    }

    static func evaluate(displayUUIDs: [String], profiles: [String: Profile]) -> Self {
        guard !displayUUIDs.isEmpty, !displayUUIDs.contains(where: \.isEmpty),
              Set(displayUUIDs).count == displayUUIDs.count else { return .unverifiedProfile }
        if displayUUIDs.contains(where: { profiles[$0] == .custom }) { return .customProfile }
        guard displayUUIDs.allSatisfy({ profiles[$0] == .factory }) else { return .unverifiedProfile }
        return .available
    }

    static func inspect(displayIDs: [UInt32]) -> Self {
        let inventory = DisplayProfileInventory()
        ColorSyncIterateDeviceProfiles({ info, context in
            guard let info, let context else { return true }
            let values = info as NSDictionary
            guard values[kColorSyncDeviceClass.takeUnretainedValue() as String] as? String
                    == kColorSyncDisplayDeviceClass.takeUnretainedValue() as String,
                  (values[kColorSyncDeviceProfileIsCurrent.takeUnretainedValue() as String] as? NSNumber)?.boolValue == true,
                  let rawUUID = CFDictionaryGetValue(info, Unmanaged.passUnretained(kColorSyncDeviceID.takeUnretainedValue()).toOpaque()) else { return true }
            let object = Unmanaged<AnyObject>.fromOpaque(rawUUID).takeUnretainedValue()
            guard CFGetTypeID(object) == CFUUIDGetTypeID() else { return true }
            let uuid = CFUUIDCreateString(nil, unsafeBitCast(object, to: CFUUID.self)) as String
            let factory = (values[kColorSyncDeviceProfileIsFactory.takeUnretainedValue() as String] as? NSNumber)?.boolValue
            let profile: Profile = factory.map { $0 ? .factory : .custom } ?? .unknown
            let inventory = Unmanaged<DisplayProfileInventory>.fromOpaque(context).takeUnretainedValue()
            // Multiple active entries must never let a factory entry hide a
            // custom or malformed entry for the same device.
            let previous = inventory.profiles[uuid]
            inventory.profiles[uuid] = previous == .custom || profile == .custom ? .custom
                : previous == .unknown || profile == .unknown ? .unknown : .factory
            return true
        }, Unmanaged.passUnretained(inventory).toOpaque())
        let identities = displayIDs.map { id -> String in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
            return CFUUIDCreateString(nil, uuid) as String
        }
        return evaluate(displayUUIDs: identities, profiles: inventory.profiles)
    }

    static func inspectConnectedDisplays() -> Self {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return .unverifiedProfile }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return .unverifiedProfile }
        return inspect(displayIDs: Array(ids.prefix(Int(count))))
    }
}

private final class DisplayProfileInventory {
    var profiles: [String: DisplayColorSafety.Profile] = [:]
}
