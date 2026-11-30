import Foundation
import UsageCore

enum CodexClient {
    enum Failure: Error {
        case missingExecutable, unavailable
    }

    static func read() throws -> (reading: Result<Reading, Error>, email: String?) {
        guard let executable = findExecutable() else { throw Failure.missingExecutable }
        var environment = ProcessInfo.processInfo.environment
        environment.removeValue(forKey: "OPENAI_API_KEY")
        environment.removeValue(forKey: "CODEX_API_KEY")
        let connection = try CLIProcess(executable: executable, arguments: ["app-server", "--listen", "stdio://"],
                                        directory: FileManager.default.homeDirectoryForCurrentUser,
                                        environment: environment)
        defer { connection.close() }
        try connection.send([
            "id": 1,
            "method": "initialize",
            "params": ["clientInfo": ["name": "ia_usage_bar", "title": "IA Usage Bar", "version": "1.0"]]
        ])
        _ = try response(from: connection, id: 1)
        try connection.send(["method": "initialized"])
        let email = try? accountEmail(from: connection)
        let reading = Result {
            try connection.send(["id": 3, "method": "account/rateLimits/read"])
            return try ProviderData.codex(response(from: connection, id: 3), at: Date())
        }
        return (reading, email)
    }

    static func findExecutable() -> URL? {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let candidates = path.split(separator: ":")
            .filter { $0.hasPrefix("/") }
            .map { String($0) + "/codex" }
            + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex",
               home.appendingPathComponent(".local/bin/codex").path]
        if let match = candidates.first(where: { files.isExecutableFile(atPath: $0) }) {
            return URL(fileURLWithPath: match)
        }

        #if arch(arm64)
        let cpu = "macos-aarch64"
        #else
        let cpu = "macos-x86_64"
        #endif

        for extensions in [".vscode/extensions", ".vscode-insiders/extensions"] {
            let root = home.appendingPathComponent(extensions)
            let entries = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            let versions = entries.filter { $0.lastPathComponent.hasPrefix("openai.chatgpt-") }
                .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
            for version in versions {
                let binary = version.appendingPathComponent("bin/\(cpu)/codex")
                if files.isExecutableFile(atPath: binary.path) { return binary }
            }
        }
        let bundled = [
            "/Applications/Codex.app/Contents/Resources/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"
        ]
        return bundled.first { files.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    private struct AccountInfo: Decodable {
        struct Account: Decodable {
            let email: String?
        }

        let account: Account?
    }

    private static func accountEmail(from connection: CLIProcess) throws -> String? {
        try connection.send(["id": 2, "method": "account/read", "params": ["refreshToken": false]])
        let data = try response(from: connection, id: 2)
        return try JSONDecoder().decode(AccountInfo.self, from: data).account?.email
    }

    private static func response(from connection: CLIProcess, id: Int) throws -> Data {
        while let line = try connection.nextLine() {
            guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  message["id"] as? Int == id else { continue }
            guard let result = message["result"], JSONSerialization.isValidJSONObject(result) else {
                throw Failure.unavailable
            }
            return try JSONSerialization.data(withJSONObject: result)
        }
        throw Failure.unavailable
    }
}
