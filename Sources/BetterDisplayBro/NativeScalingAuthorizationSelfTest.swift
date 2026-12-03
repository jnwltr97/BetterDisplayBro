import BetterDisplayBroCore
import CryptoKit
import Foundation

/// Tests quoting and compiles (never runs) the exact administrator script.
/// No helper, authorization prompt, or system configuration is invoked.
enum NativeScalingAuthorizationSelfTest {
    static func run() throws {
        let literal = #"A path with spaces, 'single quotes', "double quotes", $HOME, $(printf literal), `printf literal`, and ; punctuation."#
        let shell = Process()
        let output = Pipe()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "/usr/bin/printf '%s' " + NativeScalingAuthorization.shellQuote(literal)]
        shell.standardOutput = output
        try shell.run()
        let returned = output.fileHandleForReading.readDataToEndOfFile()
        shell.waitUntilExit()
        guard shell.terminationStatus == 0, String(decoding: returned, as: UTF8.self) == literal else {
            throw NativeScalingError.unsafeFile
        }

        // Exercise the staging and digest gate as this user, using a harmless
        // system executable. Never submit a request to the scaling installer.
        let fixture = URL(fileURLWithPath: "/usr/bin/true")
        let digest = SHA256.hash(data: try Data(contentsOf: fixture)).map { String(format: "%02x", $0) }.joined()
        for (expected, shouldPass) in [(digest, true), (String(repeating: "0", count: 64), false)] {
            let staging = Process()
            let diagnostics = Pipe()
            staging.standardError = diagnostics
            staging.executableURL = URL(fileURLWithPath: "/bin/sh")
            staging.arguments = ["-c", NativeScalingAuthorization.installerCommand(
                helperPath: fixture.path, digest: expected, payload: "fixture")]
            try staging.run()
            let output = diagnostics.fileHandleForReading.readDataToEndOfFile()
            staging.waitUntilExit()
            guard (staging.terminationStatus == 0) == shouldPass,
                  shouldPass || String(decoding: output, as: UTF8.self).contains("installer changed") else {
                throw NativeScalingError.unsafeFile
            }
        }
        if Bundle.main.bundleURL.pathExtension == "app" {
            let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/BetterDisplayBroScaling")
            _ = try NativeScalingAuthorization.verifiedHelperDigest(at: helper)
        }
        print("Scaling installer integrity checks passed.")
        let compiled = FileManager.default.temporaryDirectory.appendingPathComponent("bdb-authorization-\(UUID().uuidString).scpt")
        defer { try? FileManager.default.removeItem(at: compiled) }
        let control = try compile("do shell script \"true\"", to: compiled)
        guard control.status == 0 else {
            // Restricted terminals can lose the standard scripting-addition
            // dictionary. The valid positive control distinguishes that from
            // a syntax error in this app's script. Native verification reruns
            // this self-test outside the restricted terminal.
            print("Scaling authorization shell-quoting test passed; script compilation unavailable in this terminal (standard scripting dictionary positive control failed).")
            return
        }
        for action in [NativeScalingRequest.Action.install, .restore] {
            let source = NativeScalingAuthorization.authorizationScript(
                helperPath: "/tmp/Display Studio’s 'quoted' folder/Contents/Helpers/BetterDisplayBroScaling",
                digest: digest, payload: "eyJmb3JtYXQiOiJ0ZXN0In0=", action: action)
            let result = try compile(source, to: compiled)
            guard result.status == 0 else {
                throw NSError(domain: "NativeScalingAuthorizationSelfTest", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Administrator script did not compile: \(result.output)"])
            }
        }
        print("Scaling authorization self-test passed: shell quoting and both administrator scripts; no administrator prompt or system changes.")
    }

    private static func compile(_ source: String, to url: URL) throws -> (status: Int32, output: String) {
        let compiler = Process()
        let input = Pipe(), errors = Pipe()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
        compiler.arguments = ["-o", url.path, "-"]
        compiler.standardInput = input
        compiler.standardOutput = errors
        compiler.standardError = errors
        try compiler.run()
        input.fileHandleForWriting.write(Data(source.utf8))
        try input.fileHandleForWriting.close()
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        compiler.waitUntilExit()
        return (compiler.terminationStatus, String(decoding: errorData, as: UTF8.self))
    }
}
