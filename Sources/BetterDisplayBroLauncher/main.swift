import AppKit
import BetterDisplayBroCore
import Security

func verify(_ instance: NSRunningApplication, against expected: SecRequirement) throws -> URL {
    guard !instance.isTerminated, let url = instance.bundleURL,
          runningCodeMatches(pid: instance.processIdentifier, expected: expected) else {
        throw LaunchFailure("Another version of BetterDisplayBro is running. Quit it normally, then retry.")
    }
    return url
}

@MainActor
func launch() async throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    var command: URL?
    if !arguments.isEmpty {
        guard arguments.count == 1, let url = URL(string: arguments[0]),
              ["betterdisplaybro", "displaycraft"].contains(url.scheme) else {
            throw LaunchFailure("Expected one BetterDisplayBro command URL.")
        }
        command = url
    }
    guard let executable = Bundle.main.executableURL else { throw LaunchFailure("Missing launcher path.") }
    let bundle = executable.resolvingSymlinksInPath().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let hash = try VerifiedLaunchCommand.codeHash(at: bundle)
    let expected = try VerifiedLaunchCommand.requirement(hash: hash)
    let instances = NSRunningApplication.runningApplications(withBundleIdentifier: "local.jordan.BetterDisplayBro")
    guard instances.count <= 1 else { throw LaunchFailure("Multiple copies of BetterDisplayBro are running. Quit the extra copies, then retry.") }
    let target = try instances.first.map { try verify($0, against: expected) } ?? bundle
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = command == nil
    configuration.allowsRunningApplicationSubstitution = false
    // Resolve the application first. A URL must never be the event that
    // discovers LaunchServices has selected an obsolete running application.
    let instance = try await NSWorkspace.shared.openApplication(at: target, configuration: configuration)
    let runningURL = try verify(instance, against: expected)
    if let command {
        let addressedCommand = try VerifiedLaunchCommand.wrap(command, hash: hash)
        let recipient = try await NSWorkspace.shared.open([addressedCommand], withApplicationAt: runningURL, configuration: configuration)
        _ = try verify(recipient, against: expected)
    }
}

do {
    try await launch()
} catch {
    FileHandle.standardError.write(Data("BetterDisplayBro: \(error.localizedDescription)\n".utf8))
    exit(1)
}
