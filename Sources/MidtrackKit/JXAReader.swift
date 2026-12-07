import Foundation
import os

/// Persistent now-playing reader.
///
/// Runs `reader.js` under `osascript`, which is Apple-signed and therefore still
/// allowed to read the private MediaRemote now-playing info on macOS releases
/// that gate it to Apple processes.
public final class JXAReader: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case stopped
        case starting
        case running
        case restarting(attempt: Int)
        case missingScript

        public var label: String {
            switch self {
            case .stopped: return "Stopped"
            case .starting: return "Starting…"
            case .running: return "Running"
            case .restarting(let attempt): return "Restarting (attempt \(attempt))…"
            case .missingScript: return "reader.js missing"
            }
        }

        public var isHealthy: Bool {
            if case .running = self { return true }
            return false
        }
    }

    public struct Snapshot: Equatable, Sendable, Decodable {
        public let app: String?
        public let title: String?
        public let artist: String?
        public let duration: Double
        public let elapsed: Double
        public let rate: Double
        public let timestamp: Double

        public init(app: String?,
                    title: String?,
                    artist: String?,
                    duration: Double,
                    elapsed: Double,
                    rate: Double,
                    timestamp: Double) {
            self.app = app
            self.title = title
            self.artist = artist
            self.duration = duration
            self.elapsed = elapsed
            self.rate = rate
            self.timestamp = timestamp
        }

        private enum CodingKeys: String, CodingKey {
            case app
            case title = "t"
            case artist = "a"
            case duration = "d"
            case elapsed = "e"
            case rate = "r"
            case timestamp = "ts"
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            app = try container.decodeIfPresent(String.self, forKey: .app)
            title = try container.decodeIfPresent(String.self, forKey: .title)
            artist = try container.decodeIfPresent(String.self, forKey: .artist)
            duration = try container.decodeIfPresent(Double.self, forKey: .duration) ?? -1
            elapsed = try container.decodeIfPresent(Double.self, forKey: .elapsed) ?? -1
            rate = try container.decodeIfPresent(Double.self, forKey: .rate) ?? 0
            timestamp = try container.decodeIfPresent(Double.self, forKey: .timestamp) ?? -1
        }

        /// What makes two snapshots "the same track".
        public var identity: String? {
            guard let title, !title.isEmpty else { return nil }
            return "\(title)|\(artist ?? "")"
        }
    }

    /// Where `reader.js` lives: inside the app bundle when running as a bundled
    /// app, otherwise at the repository root (so `swift run` works while
    /// developing).
    public static func defaultScriptURL() -> URL {
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appendingPathComponent("reader.js")
            if FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        }
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("reader.js")
        if FileManager.default.fileExists(atPath: sourceRoot.path) { return sourceRoot }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("midtrack/reader.js")
    }

    /// Parses one JSON line from the reader. Exposed for `--check` and unit tests.
    public static func parse(_ line: Data) -> Snapshot? {
        guard !line.isEmpty else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: line)
    }

    private struct LockState {
        var isRunning = false
        var process: Process?
        var pipe: Pipe?
        var respawnAttempts = 0
        var readerState: State = .stopped
        var onSnapshot: (@Sendable (Snapshot) -> Void)?
        var onStateChange: (@Sendable (State) -> Void)?
    }

    private let scriptPath: String
    private let lock = OSAllocatedUnfairLock<LockState>(initialState: LockState())
    private let queue = DispatchQueue(label: "com.xaepudin.midtrack.jxareader", qos: .utility)

    /// Pushed on every parsed snapshot. Set before calling `start()`.
    public var onSnapshot: (@Sendable (Snapshot) -> Void)? {
        get { lock.withLock { $0.onSnapshot } }
        set { lock.withLock { $0.onSnapshot = newValue } }
    }

    /// Called whenever the reader lifecycle state changes.
    public var onStateChange: (@Sendable (State) -> Void)? {
        get { lock.withLock { $0.onStateChange } }
        set { lock.withLock { $0.onStateChange = newValue } }
    }

    public init(scriptPath: String) {
        self.scriptPath = scriptPath
    }

    deinit {
        stop()
    }

    public func start() {
        let shouldStart = lock.withLock { state -> Bool in
            guard !state.isRunning else { return false }
            state.isRunning = true
            state.respawnAttempts = 0
            return true
        }
        guard shouldStart else { return }

        transition(to: .starting)
        queue.async { [weak self] in
            self?.runLoop()
        }
    }

    public func stop() {
        let processToStop: Process? = lock.withLock { state in
            state.isRunning = false
            let active = state.process
            state.process = nil
            state.pipe = nil
            return active
        }
        if let processToStop, processToStop.isRunning {
            processToStop.terminate()
        }
        transition(to: .stopped)
    }

    private func runLoop() {
        var buffer = Data()

        while isActive {
            guard let (_, pipe) = spawnIfActive() else {
                let attempt = incrementAttempts()
                guard isActive else { break }
                transition(to: .restarting(attempt: attempt))
                sleepBackoff(attempt: attempt)
                continue
            }

            buffer.removeAll(keepingCapacity: true)
            let handle = pipe.fileHandleForReading

            while isActive {
                let data = handle.availableData
                if data.isEmpty {
                    break
                }
                buffer.append(data)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = Data(buffer[..<newline])
                    buffer.removeSubrange(...newline)
                    if let snapshot = JXAReader.parse(line) {
                        resetAttemptsAndMarkRunning()
                        let callback = lock.withLock { $0.onSnapshot }
                        callback?(snapshot)
                    }
                }
            }

            cleanupCurrentProcess()
            guard isActive else { break }
            let attempt = incrementAttempts()
            transition(to: .restarting(attempt: attempt))
            sleepBackoff(attempt: attempt)
        }
    }

    private var isActive: Bool {
        lock.withLock { $0.isRunning }
    }

    private func spawnIfActive() -> (Process, Pipe)? {
        guard isActive else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", scriptPath]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }

        let stillActive = lock.withLock { state -> Bool in
            guard state.isRunning else { return false }
            state.process = process
            state.pipe = pipe
            return true
        }
        if !stillActive {
            if process.isRunning { process.terminate() }
            return nil
        }
        return (process, pipe)
    }

    private func cleanupCurrentProcess() {
        let oldProcess: Process? = lock.withLock { state in
            let current = state.process
            state.process = nil
            state.pipe = nil
            return current
        }
        if let oldProcess, oldProcess.isRunning {
            oldProcess.terminate()
        }
    }

    private func incrementAttempts() -> Int {
        lock.withLock { state in
            state.respawnAttempts += 1
            return state.respawnAttempts
        }
    }

    private func resetAttemptsAndMarkRunning() {
        let changed = lock.withLock { state -> (@Sendable (State) -> Void)? in
            state.respawnAttempts = 0
            guard state.readerState != .running else { return nil }
            state.readerState = .running
            return state.onStateChange
        }
        changed?(.running)
    }

    private func transition(to newState: State) {
        let callback = lock.withLock { state -> (@Sendable (State) -> Void)? in
            guard state.readerState != newState else { return nil }
            state.readerState = newState
            return state.onStateChange
        }
        callback?(newState)
    }

    private func sleepBackoff(attempt: Int) {
        let seconds = min(10.0, pow(2.0, Double(max(0, attempt - 1))))
        let deadline = Date().addingTimeInterval(seconds)
        while isActive && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
    }
}
