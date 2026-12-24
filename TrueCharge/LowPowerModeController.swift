import Foundation

/// Toggles macOS Low Power Mode. macOS exposes no public setter, so this shells out to
/// `pmset`. When not running as root it escalates through a single administrator prompt.
enum LowPowerModeController {
    static let pmsetPath = "/usr/bin/pmset"
    static let osascriptPath = "/usr/bin/osascript"

    static func pmsetArguments(enabled: Bool) -> [String] {
        ["-a", "lowpowermode", enabled ? "1" : "0"]
    }

    static func shellCommand(enabled: Bool) -> String {
        ([pmsetPath] + pmsetArguments(enabled: enabled)).joined(separator: " ")
    }

    static func appleScript(enabled: Bool) -> String {
        "do shell script \"\(shellCommand(enabled: enabled))\" with administrator privileges"
    }

    /// Runs asynchronously; completion is delivered on the main queue.
    static func setLowPowerMode(enabled: Bool, completion: @escaping (Result<Void, LowPowerModeError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<Void, LowPowerModeError>
            if geteuid() == 0 {
                result = run(executable: pmsetPath, arguments: pmsetArguments(enabled: enabled))
            } else {
                result = run(
                    executable: osascriptPath,
                    arguments: ["-e", appleScript(enabled: enabled)]
                )
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func run(executable: String, arguments: [String]) -> Result<Void, LowPowerModeError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let stderr = Pipe()
        process.standardOutput = Pipe()
        process.standardError = stderr
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return .failure(LowPowerModeError(message: error.localizedDescription))
        }
        guard process.terminationStatus == 0 else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let message, !message.isEmpty {
                return .failure(LowPowerModeError(message: message))
            }
            return .failure(LowPowerModeError(message: "pmset exited with status \(process.terminationStatus)"))
        }
        return .success(())
    }
}

struct LowPowerModeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
