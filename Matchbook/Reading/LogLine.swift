//  One line of the Mac's log, and the two ways Matchbook gets them: the last day at once, then live.

import Foundation

nonisolated struct LogLine: Sendable, Equatable {
    var date: Date
    /// Lines that belong together come from the same thread.
    var thread: String
    var message: String

    private struct Raw: Decodable {
        let timestamp: String, eventMessage: String, processImagePath: String
        let userID: Int?, processID: Int?, threadID: Int?
    }

    private static let clock: DateFormatter = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        return clock
    }()

    #if DEBUG
    /// The line as a Mac without a logging profile writes it: numbers, no names.
    var hidden: LogLine { LogLine(date: date, thread: thread, message: message.replacing(/(issuer|issuerFromConfig)=\S+/) { "\($0.output.1)=<private>" }) }
    #endif

    private static func seen(_ message: String) -> String {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "hidden") { return LogLine(date: .now, message: message).hidden.message }
        #endif
        return message
    }

    init(date: Date, thread: String = "1", message: String) { self.date = date; self.thread = thread; self.message = message }

    /// Nil for anything that isn't a log line of this person: a Mac can have more than one user.
    init?(json: Data, user: Int = Int(getuid())) {
        guard let raw = try? JSONDecoder().decode(Raw.self, from: json), raw.userID == nil || raw.userID == user,
              let date = Self.clock.date(from: raw.timestamp) else { return nil }
        self.init(date: date, thread: "\(raw.processID ?? 0):\(raw.threadID ?? 0)", message: Self.seen(raw.eventMessage))
    }
}

nonisolated enum LogReader {
    /// Only the lines about limits and requests. Nothing else is read.
    static let predicate = """
    (process == "privatecloudcomputed" AND subsystem == "com.apple.privatecloudcompute" AND (category == "VaultConfiguration" \
    OR eventMessage CONTAINS "one time token issuer determined" OR eventMessage CONTAINS "updating rate limiter with attribution")) \
    OR (process == "networkserviceproxy" AND eventMessage CONTAINS " tokens from ")
    """

    /// A request was made. macOS hides for what.
    static func isRequest(_ message: String) -> Bool { message.contains("updating rate limiter with attribution") || message.contains("one time token issuer determined") }

    enum Problem: Error { case notAllowed }

    private static func process(_ arguments: [String]) -> (Process, Pipe) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = arguments + ["--style", "ndjson", "--predicate", predicate]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        return (process, pipe)
    }

    static func lastDay() async throws -> [LogLine] {
        try await Task.detached(priority: .userInitiated) {
            let (process, pipe) = process(["show", "--last", "1d"])
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw Problem.notAllowed }
            return data.split(separator: UInt8(ascii: "\n")).compactMap { LogLine(json: Data($0)) }
        }.value
    }

    /// New lines as they're written. Ends when the log tool does.
    static func live() -> AsyncStream<LogLine> {
        AsyncStream { continuation in
            let (process, pipe) = process(["stream"])
            let buffer = LineBuffer()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else { handle.readabilityHandler = nil; continuation.finish(); return }
                for line in buffer.add(data) { if let line = LogLine(json: line) { continuation.yield(line) } }
            }
            continuation.onTermination = { _ in if process.isRunning { process.terminate() } }
            do { try process.run() } catch { continuation.finish() }
        }
    }

    /// Asks macOS to fetch the limits again. It's what the system posts when an iCloud+ plan changes, and uses no request.
    static func askForLimits() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("com.apple.CloudSubscriptionFeature.Changed" as CFString), nil, nil, true)
    }
}

/// Puts lines back together that arrive in pieces. Only used from one file handle's own queue.
nonisolated final class LineBuffer: @unchecked Sendable {
    private var rest = Data()
    func add(_ data: Data) -> [Data] {
        rest.append(data)
        var lines: [Data] = []
        while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
            lines.append(Data(rest[rest.startIndex..<end]))
            rest = Data(rest[rest.index(after: end)...])
        }
        return lines
    }
}
