import Foundation
import UsageCore

enum ClaudeClient {
    enum Failure: Error {
        case missingExecutable, unsupportedVersion, unavailable
    }

    static func accountEmail() throws -> String? {
        guard let executable = findExecutable() else { throw Failure.missingExecutable }
        let process = try CLIProcess(executable: executable, arguments: ["auth", "status", "--json"],
                                     directory: FileManager.default.temporaryDirectory,
                                     environment: accountEnvironment(), timeout: 5)
        defer { process.close() }
        process.closeInput()

        var data = Data()
        while let line = try process.nextLine() {
            data.append(line)
            data.append(10)
            guard data.count < 128_000 else { throw Failure.unavailable }
        }
        let status = try JSONDecoder().decode(AccountStatus.self, from: data)
        return status.loggedIn ? status.email : nil
    }

    static func refresh() throws -> ProviderState {
        guard let executable = findExecutable() else { throw Failure.missingExecutable }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("IAUsageBar-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }

        let environment = accountEnvironment()

        try verifyVersion(of: executable, in: directory, environment: environment)

        let arguments = [
            "--print", "--output-format", "stream-json", "--verbose", "--no-session-persistence",
            "--setting-sources", "", "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#,
            "--tools", "", "--", "/usage"
        ]
        let process = try CLIProcess(executable: executable, arguments: arguments, directory: directory,
                                     environment: environment, timeout: 25)
        defer { process.close() }
        process.closeInput()
        let decoder = JSONDecoder()
        var reading: Reading?
        while let line = try process.nextLine() {
            guard let event = try? decoder.decode(Event.self, from: line) else { continue }
            switch event.type {
            case "assistant":
                if let report = event.usage_report ?? event.message?.usage_report {
                    reading = report.reading(at: Date())
                }
            case "result":
                guard event.subtype == "success", event.num_turns == 0,
                      let reading, reading.weekly != nil || reading.short != nil else {
                    throw Failure.unavailable
                }
                return try LocalData.updateClaude(reading)
            default:
                continue
            }
        }
        throw Failure.unavailable
    }

    private static func verifyVersion(of executable: URL, in directory: URL,
                                      environment: [String: String]) throws {
        let process = try CLIProcess(executable: executable, arguments: ["--version"], directory: directory,
                                     environment: environment, timeout: 5)
        defer { process.close() }
        process.closeInput()
        guard let line = try process.nextLine(),
              let version = String(decoding: line, as: UTF8.self).split(whereSeparator: \.isWhitespace).first,
              version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              version.compare("2.1.326", options: .numeric) != .orderedAscending else {
            throw Failure.unsupportedVersion
        }
    }

    private static func accountEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for key in ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN",
                    "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY"] {
            environment.removeValue(forKey: key)
        }
        return environment
    }

    private static func findExecutable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let candidates = [home.appendingPathComponent(".local/bin/claude").path,
                          "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            + path.split(separator: ":").filter { $0.hasPrefix("/") }.map { String($0) + "/claude" }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    private struct AccountStatus: Decodable {
        let loggedIn: Bool
        let email: String?
    }

    private struct Event: Decodable {
        struct Message: Decodable {
            let usage_report: ClaudeUsageReport?
        }

        let type: String
        let subtype: String?
        let num_turns: Int?
        let usage_report: ClaudeUsageReport?
        let message: Message?
    }
}
