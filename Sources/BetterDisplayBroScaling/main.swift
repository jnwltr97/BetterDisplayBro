import BetterDisplayBroCore
import Darwin
import Foundation

// One operation per explicit macOS administrator authorization. There is no
// daemon, IPC listener, arbitrary destination, or generic command execution.
do {
    let arguments = CommandLine.arguments
    guard arguments.count == 3, arguments[1] == "--request", arguments[2].count <= 45_000,
          let data = Data(base64Encoded: arguments[2]), data.count <= 32_768 else {
        throw NativeScalingError.invalidResolution
    }
    let request = try JSONDecoder().decode(NativeScalingRequest.self, from: data)
    try request.validate()
    guard geteuid() == 0 else {
        fputs("Use Custom resolutions in BetterDisplayBro to authorize this operation through macOS.\n", stderr)
        exit(77)
    }
    umask(0o022)
    try NativeScalingStore().apply(request)
    print(request.action == .install ? "Display scaling requests saved and additional HiDPI modes enabled. Restart the Mac, then recheck availability on this display." : "Original display model configuration restored. The shared activation setting is restored after the last configured model is removed. Restart the Mac to activate it.")
} catch {
    fputs("\(error.localizedDescription)\n", stderr)
    exit(1)
}
