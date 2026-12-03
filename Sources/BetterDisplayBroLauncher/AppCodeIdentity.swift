import Foundation
import Security

struct LaunchFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func runningCodeMatches(pid: pid_t, expected: SecRequirement) -> Bool {
    var code: SecCode?
    let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary
    guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code else {
        return false
    }
    return SecCodeCheckValidity(code, [], expected) == errSecSuccess
}
