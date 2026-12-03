import Foundation
import Security

/// LaunchServices addresses URL delivery by app path. The receiving process must
/// also be the selected signed build before a transported command can execute.
public enum VerifiedLaunchCommand {
    private static let host = "deliver-to-release"

    // Compare the kernel's running code identity with the CodeDirectory of the
    // verified release. Looking up the PID's pathname alone accepts a replaced app.
    public static func codeHash(at bundleURL: URL) throws -> String {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &code) == errSecSuccess,
              let code, SecCodeCopySigningInformation(code, [], &info) == errSecSuccess,
              let digest = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              !digest.isEmpty else { throw DisplayCommand.CommandError("Could not read the release signature.") }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func requirement(hash: String) throws -> SecRequirement {
        let bytes = hash.utf8
        guard bytes.count == 40, bytes.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw DisplayCommand.CommandError("Invalid release signature.")
        }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("cdhash H\"\(hash)\"" as CFString, [], &requirement) == errSecSuccess,
              let requirement else { throw DisplayCommand.CommandError("Could not identify the selected release.") }
        return requirement
    }

    public static func wrap(_ url: URL, hash: String) throws -> URL {
        var parts = URLComponents()
        parts.scheme = "betterdisplaybro"
        parts.host = host
        parts.queryItems = [.init(name: "build", value: hash), .init(name: "command", value: url.absoluteString)]
        guard let wrapped = parts.url else { throw DisplayCommand.CommandError("Invalid command URL.") }
        return wrapped
    }

    static func unwrap(_ url: URL) throws -> URL {
        guard url.host?.lowercased() == host else { return url }
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard url.absoluteString.utf8.count <= 16384, parts?.scheme?.lowercased() == "betterdisplaybro",
              parts?.path == "", parts?.user == nil, parts?.password == nil, parts?.port == nil, parts?.fragment == nil,
              let items = parts?.queryItems, items.count == 2,
              let hash = items.first(where: { $0.name == "build" })?.value,
              let command = items.first(where: { $0.name == "command" })?.value,
              let inner = URL(string: command), inner.host?.lowercased() != host else {
            throw DisplayCommand.CommandError("Invalid verified command URL.")
        }
        let expected = try requirement(hash: hash)
        var runningCode: SecCode?
        guard SecCodeCopySelf([], &runningCode) == errSecSuccess, let runningCode,
              SecCodeCheckValidity(runningCode, [], expected) == errSecSuccess else {
            throw DisplayCommand.CommandError("The command was sent to a different release. Quit the app and retry.")
        }
        return inner
    }
}
