import Darwin
import Foundation
import UnswapCore

/// Fallback process snapshot adapter using `/bin/ps` scoped strictly to `getuid()`.
/// Fallback snapshots omit arguments and start times (`startMicros = 0`), so they are visibility-only
/// and can never satisfy cleanup rules or termination revalidation.
public struct PSFallback: ProcessSource, Sendable {
    public init() {}

    public func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] {
        try Task.checkCancellation()
        let process = Process()
        let stdout = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-u", "\(getuid())", "-o", "pid=,ppid=,rss=,comm="]
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        try process.run()
        // Drain stdout before waitUntilExit() to prevent pipe buffer deadlocks.
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw POSIXError(.EIO)
        }
        guard let output = String(bytes: data, encoding: .utf8) else {
            return []
        }
        return Self.parse(output)
    }

    static func parse(_ output: String) -> [ProcessSnapshot] {
        output.split(whereSeparator: \.isNewline).compactMap { parseLine(String($0)) }
    }

    private static func parseLine(_ line: String) -> ProcessSnapshot? {
        var remaining: Substring = line[...]
        guard let pidText = takeToken(from: &remaining),
              let pid = PID(pidText), pid > 0,
              let ppidText = takeToken(from: &remaining),
              let ppid = PID(ppidText), ppid >= 0,
              let rssText = takeToken(from: &remaining),
              let rssKiB = UInt64(rssText) else {
            return nil
        }

        let path = remaining
            .drop(while: \.isWhitespace)
            .reversed()
            .drop(while: \.isWhitespace)
            .reversed()
        let executablePath = String(path)
        guard !executablePath.isEmpty else { return nil }

        return ProcessSnapshot(
            id: ProcessIdentity(pid: pid, startMicros: 0),
            parentPID: ppid,
            executablePath: executablePath,
            arguments: [],
            cpuTime: .zero,
            diskIOBytes: 0,
            physFootprint: rssKiB &* 1024,
            listeningPorts: [],
            establishedConnections: 0,
            inboundConnections: 0,
            argumentsUnreadable: true,
            socketsUnreadable: true
        )
    }

    private static func takeToken(from remaining: inout Substring) -> String? {
        remaining = remaining.drop(while: \.isWhitespace)
        guard !remaining.isEmpty else { return nil }
        let end = remaining.firstIndex(where: \.isWhitespace) ?? remaining.endIndex
        let token = String(remaining[..<end])
        remaining = remaining[end...]
        return token
    }
}

/// Primary `ProcessSource` wrapper that falls back to `PSFallback` on non-cancellation errors.
public struct FallbackProcessSource: ProcessSource, Sendable {
    public let primary: any ProcessSource
    public let fallback: any ProcessSource

    public init(primary: any ProcessSource = LibprocSource(), fallback: any ProcessSource = PSFallback()) {
        self.primary = primary
        self.fallback = fallback
    }

    public func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] {
        do {
            return try await primary.snapshot(argvFor: selector)
        } catch {
            if error is CancellationError { throw error }
            return try await fallback.snapshot(argvFor: selector)
        }
    }
}
