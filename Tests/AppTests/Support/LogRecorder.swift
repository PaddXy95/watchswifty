import Foundation
import Logging

/// Records every message logged through ``logger``, so a test can check what reaches the server log.
final class LogRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(level: Logger.Level, message: String)] = []

    /// The recorded messages at `info`, in order.
    var infos: [String] {
        lock.withLock { entries.filter { $0.level == .info }.map(\.message) }
    }

    /// The recorded messages at `warning`, in order.
    var warnings: [String] {
        lock.withLock { entries.filter { $0.level == .warning }.map(\.message) }
    }

    /// A logger writing into this recorder.
    var logger: Logger {
        Logger(label: "log-recorder") { _ in Handler(recorder: self) }
    }

    fileprivate func record(_ level: Logger.Level, _ message: String) {
        lock.withLock { entries.append((level, message)) }
    }

    private struct Handler: LogHandler {
        let recorder: LogRecorder
        var metadata: Logger.Metadata = [:]
        var logLevel: Logger.Level = .info

        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }

        func log(event: LogEvent) {
            recorder.record(event.level, event.message.description)
        }
    }
}
