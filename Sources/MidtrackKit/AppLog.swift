import Foundation

/// Thread-safe, asynchronous append-only log with size-based rotation.
///
/// Writes to `~/Library/Logs/Midtrack/app.log` on a dedicated utility queue so
/// disk I/O never stalls the main actor. Rotates to `app.log.1` once the log
/// exceeds `maxFileSizeBytes` (1 MB).
public enum AppLog {
    public static let maxFileSizeBytes: UInt64 = 1_048_576

    public static let url: URL = {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        let directory = base.appendingPathComponent("Logs/Midtrack")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("app.log")
    }()

    private static let sink = LogSink(url: url, maxBytes: maxFileSizeBytes)

    public static func write(_ message: String) {
        sink.write(message)
    }

    public static func clear() {
        sink.clear()
    }

    /// Waits for pending writes to reach disk (useful in tests or right before exit).
    public static func flush() {
        sink.flush()
    }
}

/// Queue-confined file writer shared by `AppLog` and unit tests.
final class LogSink: @unchecked Sendable {
    let url: URL
    let backupURL: URL
    let maxBytes: UInt64

    private let queue = DispatchQueue(label: "com.xaepudin.midtrack.applog", qos: .utility)
    private let formatter: ISO8601DateFormatter

    init(url: URL, maxBytes: UInt64 = AppLog.maxFileSizeBytes) {
        self.url = url
        self.backupURL = url.deletingLastPathComponent()
            .appendingPathComponent(url.lastPathComponent + ".1")
        self.maxBytes = maxBytes
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = .current
        self.formatter = formatter
    }

    func write(_ message: String) {
        let timestamp = Date()
        queue.async { [self] in
            ensureDirectory()
            rotateIfNeeded()
            let line = "[\(formatter.string(from: timestamp))] \(message)\n"
            let data = Data(line.utf8)
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                handle.write(data)
            } else {
                try? data.write(to: url)
            }
        }
    }

    func clear() {
        queue.async { [self] in
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: backupURL)
        }
    }

    func flush() {
        queue.sync {}
    }

    private func ensureDirectory() {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    private func rotateIfNeeded() {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? UInt64,
              size >= maxBytes else { return }
        try? FileManager.default.removeItem(at: backupURL)
        try? FileManager.default.moveItem(at: url, to: backupURL)
    }
}
