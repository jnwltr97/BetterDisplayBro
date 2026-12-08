import Foundation
import Combine

/// Runs the app's own `--self-test` path as a separate process.
///
/// The child starts with a demo controller, changes no hardware, prints its
/// checks, and exits. Running it separately keeps the live controller and the
/// user's display state out of the test's reach, and it means the output matches
/// exactly what `scripts/verify.sh` runs.
@MainActor
final class InAppSelfTest: ObservableObject {
    enum State: Equatable {
        case idle
        case running
        case passed
        case failed
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var output = ""

    private var process: Process?
    private var logURL: URL?
    private var timeoutTask: Task<Void, Never>?

    var isRunning: Bool { state == .running }

    var summary: String? {
        switch state {
        case .idle: return nil
        case .running: return "Running the display controller, color, automation, privacy, and scaling checks…"
        case .passed: return "All checks passed. Hardware was not changed."
        case .failed: return "At least one check failed. Copy the output into an issue report."
        }
    }

    func run() {
        guard !isRunning else { return }
        guard let executable = Bundle.main.executableURL else {
            output = "The running app could not locate its own executable."
            state = .failed
            return
        }
        let log = FileManager.default.temporaryDirectory
            .appendingPathComponent("BetterDisplayBro-self-test-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: log.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: log) else {
            output = "A temporary log file could not be created."
            state = .failed
            return
        }

        let child = Process()
        child.executableURL = executable
        child.arguments = ["--self-test"]
        child.standardOutput = handle
        child.standardError = handle
        output = ""
        logURL = log
        state = .running

        child.terminationHandler = { [weak self] finished in
            try? handle.close()
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let status = finished.terminationStatus
            Task { @MainActor [weak self] in
                self?.finish(status: status, text: text)
            }
        }

        do {
            try child.run()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: log)
            logURL = nil
            output = "The self-test could not start: \(error.localizedDescription)"
            state = .failed
            return
        }

        process = child
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(180))
            guard !Task.isCancelled else { return }
            self?.stopForTimeout()
        }
    }

    private func stopForTimeout() {
        guard isRunning, let process else { return }
        process.terminate()
    }

    private func finish(status: Int32, text: String) {
        timeoutTask?.cancel()
        timeoutTask = nil
        process = nil
        if let logURL {
            try? FileManager.default.removeItem(at: logURL)
            self.logURL = nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if status == 0 {
            output = trimmed
            state = .passed
        } else {
            let header = status == 15
                ? "The self-test did not finish within three minutes and was stopped."
                : "The self-test exited with status \(status)."
            output = trimmed.isEmpty ? header : header + "\n\n" + trimmed
            state = .failed
        }
    }
}
