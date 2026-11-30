import Foundation

final class CLIProcess {
    enum Failure: Error {
        case timedOut, invalidResponse, readFailed
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let deadline: TimeInterval
    private var pending = Data()

    init(executable: URL, arguments: [String], directory: URL,
         environment: [String: String], timeout: TimeInterval = 15) throws {
        deadline = ProcessInfo.processInfo.systemUptime + timeout
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.environment = environment
        try process.run()
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    func closeInput() {
        try? input.fileHandleForWriting.close()
    }

    func close() {
        closeInput()
        if process.isRunning { process.terminate() }
        try? output.fileHandleForReading.close()
    }

    func send(_ request: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: request)
        try input.fileHandleForWriting.write(contentsOf: data + Data([10]))
    }

    func nextLine() throws -> Data? {
        let fd = output.fileHandleForReading.fileDescriptor
        while true {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw Failure.timedOut }
            if let end = pending.firstIndex(of: 10) {
                let line = Data(pending[..<end])
                pending.removeSubrange(...end)
                return line
            }

            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32((remaining * 1000).rounded(.up)))
            if ready == 0 { throw Failure.timedOut }
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { throw Failure.readFailed }

            var bytes = [UInt8](repeating: 0, count: 4096)
            let count = Darwin.read(fd, &bytes, bytes.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw Failure.readFailed }
            if count == 0 {
                let lastLine = pending.isEmpty ? nil : pending
                pending.removeAll()
                return lastLine
            }
            pending.append(contentsOf: bytes.prefix(count))
            guard pending.count < 2_000_000 else { throw Failure.invalidResponse }
        }
    }
}
