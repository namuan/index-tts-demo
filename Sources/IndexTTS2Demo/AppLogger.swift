import Foundation
import os

/// Rolling file-based logger for IndexTTS2Demo.
///
/// Writes to `~/Library/Logs/IndexTTS2Demo/app.log` and rotates through
/// `app.1.log`, `app.2.log`, … up to `maxLogFiles`. Each file is capped at
/// `maxFileSize` bytes before rotation.
///
/// Also forwards to `os_log` so messages appear in Console.app and Xcode
/// during development.
final class AppLogger {
    static let shared = AppLogger()

    // ── Configuration ──────────────────────────────────────────────
    let maxFileSize: Int = 512_000     // 500 KB per file
    let maxLogFiles: Int = 5           // keep .log + .1.log … .4.log
    let subsystem = "com.indextts2demo"

    // ── State ──────────────────────────────────────────────────────
    private let queue = DispatchQueue(label: "com.indextts2demo.logger", qos: .utility)
    private let logDir: URL
    private let currentURL: URL
    private var fileHandle: FileHandle?
    private var currentSize: Int = 0
    private let df: ISO8601DateFormatter

    // ── Levels ─────────────────────────────────────────────────────
    enum Level: String, Sendable {
        case debug   = "DEBUG"
        case info    = "INFO"
        case warning = "WARN"
        case error   = "ERROR"

        var osLogType: OSLogType {
            switch self {
            case .debug:   return .debug
            case .info:    return .info
            case .warning: return .default
            case .error:   return .error
            }
        }
    }

    // ── Init ───────────────────────────────────────────────────────
    private init() {
        df = ISO8601DateFormatter()
        df.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
        logDir = lib.appendingPathComponent("Logs/IndexTTS2Demo", isDirectory: true)
        try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true,
                                                  attributes: nil)

        currentURL = logDir.appendingPathComponent("app.log")
        openOrCreateCurrent()
        writeLine("=== Logger started ===", level: .info)
    }

    deinit {
        writeLine("=== Logger shutting down ===", level: .info)
        fileHandle?.closeFile()
    }

    // ── Public API ─────────────────────────────────────────────────

    /// Write a log entry (async‑safe, returns immediately).
    func log(_ level: Level, _ message: @autoclosure @escaping () -> String,
             file: String = #file, function: String = #function, line: Int = #line) {
        let msg = message()   // evaluate now, on caller's thread
        let source = URL(fileURLWithPath: file).lastPathComponent
        let timestamp = df.string(from: Date())
        let formatted = "\(timestamp) [\(level.rawValue)] [\(source):\(line) \(function)] \(msg)"

        // Console (os_log) with privacy‑safe public formatting
        os_log("%{public}@", log: .default, type: level.osLogType, formatted as NSString)

        // File I/O on background queue
        queue.async { [weak self] in
            self?.writeLine(formatted, level: level)
        }
    }

    /// Convenience for download‑progress messages.
    func progress(_ message: String, _ fraction: Double) {
        let pct = Int(fraction * 100)
        log(.info, "PROGRESS [\(pct)%] \(message)")
    }

    /// Synchronous log — writes and fsyncs to disk immediately.
    /// Use ONLY at critical diagnostic points where the process may crash.
    /// This is slow (blocks the calling thread) so do NOT use in hot loops.
    func syncLog(_ level: Level, _ message: @autoclosure () -> String,
                 file: String = #file, function: String = #function, line: Int = #line) {
        let msg = message()
        let source = URL(fileURLWithPath: file).lastPathComponent
        let timestamp = df.string(from: Date())
        let formatted = "\(timestamp) [\(level.rawValue)] [\(source):\(line) \(function)] \(msg)"

        os_log("%{public}@", log: .default, type: level.osLogType, formatted as NSString)

        // Write and fsync synchronously — no queue
        queue.sync { [weak self] in
            self?.writeLine(formatted, level: level)
            self?.fileHandle?.synchronizeFile()
        }
    }

    /// Flush the async log queue and sync to disk. Call before any
    /// operation that might crash, to ensure prior logs are persisted.
    func flush() {
        queue.sync {
            fileHandle?.synchronizeFile()
        }
    }

    /// Report current process memory usage (resident set size via Mach).
    /// Returns `nil` on non-Darwin platforms.
    func memoryResidentMegabytes() -> Int? {
#if canImport(Darwin)
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return Int(info.resident_size) / (1024 * 1024)
#else
        return nil
#endif
    }

    // ── Internal ───────────────────────────────────────────────────

    private func writeLine(_ line: String, level: Level = .info) {
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if currentSize + data.count > maxFileSize {
            rotate()
        }
        fileHandle?.seekToEndOfFile()
        fileHandle?.write(data)
        currentSize += data.count
    }

    private func openOrCreateCurrent() {
        if FileManager.default.fileExists(atPath: currentURL.path) {
            fileHandle = try? FileHandle(forWritingTo: currentURL)
            currentSize = ((try? FileManager.default.attributesOfItem(atPath: currentURL.path))?[.size] as? Int) ?? 0
        } else {
            FileManager.default.createFile(atPath: currentURL.path, contents: nil)
            fileHandle = try? FileHandle(forWritingTo: currentURL)
            currentSize = 0
        }
    }

    private func rotate() {
        fileHandle?.closeFile()
        fileHandle = nil

        // Shift: app.3.log → app.4.log, app.2.log → app.3.log, app.1.log → app.2.log
        for i in (2..<maxLogFiles).reversed() {
            let src = logDir.appendingPathComponent("app.\(i - 1).log")
            let dst = logDir.appendingPathComponent("app.\(i).log")
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.moveItem(at: src, to: dst)
        }

        // Current → app.1.log
        let first = logDir.appendingPathComponent("app.1.log")
        try? FileManager.default.removeItem(at: first)
        try? FileManager.default.moveItem(at: currentURL, to: first)

        // Fresh file
        openOrCreateCurrent()
        let ts = df.string(from: Date())
        let header = "\(ts) [INFO] [--- LOG ROTATED ---]\n"
        if let hdrData = header.data(using: .utf8) {
            fileHandle?.write(hdrData)
            currentSize = hdrData.count
        }
    }

    // ── Reading logs (for in‑app viewer) ───────────────────────────

    /// Returns the most recent log lines across all rotated files.
    func recentLines(_ count: Int = 200) -> [String] {
        var allLines: [String] = []

        // Collect files newest‑first: app.log, app.1.log, …, app.N.log
        var urls = [currentURL]
        for i in 1..<maxLogFiles {
            let u = logDir.appendingPathComponent("app.\(i).log")
            if FileManager.default.fileExists(atPath: u.path) {
                urls.append(u)
            }
        }

        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let content = String(data: data, encoding: .utf8) else { continue }
            let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            allLines.append(contentsOf: lines.reversed())
            if allLines.count >= count { break }
        }

        return Array(allLines.prefix(count)).reversed()
    }
}

// ── Convenience top‑level functions ─────────────────────────────

func LogDebug(_ message: String, file: String = #file,
              function: String = #function, line: Int = #line) {
    AppLogger.shared.log(.debug, message, file: file, function: function, line: line)
}

func LogInfo(_ message: String, file: String = #file,
             function: String = #function, line: Int = #line) {
    AppLogger.shared.log(.info, message, file: file, function: function, line: line)
}

func LogWarn(_ message: String, file: String = #file,
             function: String = #function, line: Int = #line) {
    AppLogger.shared.log(.warning, message, file: file, function: function, line: line)
}

func LogError(_ message: String, file: String = #file,
              function: String = #function, line: Int = #line) {
    AppLogger.shared.log(.error, message, file: file, function: function, line: line)
}

/// Synchronous log — writes AND fsyncs immediately.
/// Use only at critical diagnostic points before operations that may crash.
func LogSync(_ message: String, file: String = #file,
             function: String = #function, line: Int = #line) {
    AppLogger.shared.syncLog(.info, message, file: file, function: function, line: line)
}

/// Flush all queued async log entries to disk.
func FlushLogs() {
    AppLogger.shared.flush()
}

/// Log current process RSS memory and return the MB value.
func MemoryLog(_ label: String, file: String = #file,
               function: String = #function, line: Int = #line) -> Int? {
    let mb = AppLogger.shared.memoryResidentMegabytes()
    let text = mb.map { "\(label) — RSS: \($0) MB" } ?? "\(label) — RSS: N/A"
    AppLogger.shared.syncLog(.debug, text, file: file, function: function, line: line)
    return mb
}
