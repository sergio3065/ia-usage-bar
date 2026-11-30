import AppKit
import SwiftUI
import UsageCore

if CommandLine.arguments.dropFirst().first == ClaudeStatusLine.marker {
    ClaudeStatusLine.receive()
} else if CommandLine.arguments.dropFirst().first == "--check-codex" {
    do {
        let reading = try CodexClient.read().reading.get()
        let windows = [reading.weekly.map { "semanal \($0.used)%" },
                       reading.short.map { "curta \($0.used)%" }].compactMap { $0 }
        print(windows.isEmpty ? "Nenhuma cota disponível para esta conta." : windows.joined(separator: " · "))
    } catch {
        FileHandle.standardError.write(Data("Não foi possível consultar a cota do Codex: \(error)\n".utf8))
        Darwin.exit(1)
    }
} else if CommandLine.arguments.dropFirst().first == "--check-claude" {
    do {
        let state = try ClaudeClient.refresh()
        let windows = [state.reading?.weekly.map { "semanal \($0.used)%" },
                       state.reading?.short.map { "curta \($0.used)%" }].compactMap { $0 }
        print(windows.joined(separator: " · "))
    } catch {
        FileHandle.standardError.write(Data("Não foi possível consultar a cota do Claude Code: \(error)\n".utf8))
        Darwin.exit(1)
    }
} else {
    let app = NSApplication.shared
    let delegate = UsageBarApp()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
