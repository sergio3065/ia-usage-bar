import Foundation
import UsageCore

enum LocalData {
    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/IAUsageBar", isDirectory: true)
    static let claudeReading = directory.appendingPathComponent("claude.json")
    static let codexReading = directory.appendingPathComponent("codex.json")

    static func write<T: Encodable>(_ value: T, to destination: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: destination, options: .atomic)
    }

    static func updateClaude(_ reading: Reading) throws -> ProviderState {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let lockPath = directory.appendingPathComponent("claude.lock").path
        let lock = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }

        var state = (try? read(ProviderState.self, from: claudeReading)) ?? ProviderState()
        state.accept(reading, calendar: .current)
        try write(state, to: claudeReading)
        return state
    }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}

enum ClaudeStatusLine {
    static let settings = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/settings.json")
    static let marker = "--claude-statusline"

    enum Configuration: Equatable {
        case absent, active, existing
    }

    static var command: String {
        let executable = Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
        return "'" + executable.replacingOccurrences(of: "'", with: "'\"'\"'") + "' " + marker
    }

    static func configuration() throws -> Configuration {
        guard let line = try readSettings()["statusLine"] else { return .absent }
        let configuredCommand = (line as? [String: Any])?["command"] as? String
        return configuredCommand == command ? .active : .existing
    }

    static func configure() throws -> Configuration {
        var settingsJSON = try readSettings()
        guard settingsJSON["statusLine"] == nil else { return try configuration() }

        settingsJSON["statusLine"] = ["type": "command", "command": command]
        let encoded = try JSONSerialization.data(withJSONObject: settingsJSON,
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let folder = settings.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let backup = folder.appendingPathComponent("settings.json.iausagebar-" + UUID().uuidString + ".bak")
        if FileManager.default.fileExists(atPath: settings.path) {
            try FileManager.default.copyItem(at: settings, to: backup)
        }
        try (encoded + Data([10])).write(to: settings, options: .atomic)
        return .active
    }

    private static func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settings.path) else { return [:] }
        let data = try Data(contentsOf: settings)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return object
    }

    static func receive() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let now = Date()
        guard let reading = try? ProviderData.claude(input, at: now),
              reading.weekly != nil || reading.short != nil else { return }
        do {
            _ = try LocalData.updateClaude(reading)
        } catch {
            FileHandle.standardError.write(Data("IA Usage Bar: não foi possível salvar a leitura.\n".utf8))
        }
    }
}
