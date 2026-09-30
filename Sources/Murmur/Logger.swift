import Foundation

/// Minimal file logger so we can diagnose the live pipeline.
/// Writes to ~/Library/Logs/Murmur/murmur.log
enum Log {
    private static let fileURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Murmur", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("murmur.log")
    }()

    private static let queue = DispatchQueue(label: "murmur.log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func write(_ message: String) {
        // write() is called from many different queues (audio capture, async
        // Tasks, main-thread UI code). DateFormatter isn't documented as
        // thread-safe for concurrent access, so do the formatting inside the
        // serial log queue too, not just the file I/O.
        let now = Date()
        NSLog("Murmur: \(message)")
        queue.async {
            let line = "[\(formatter.string(from: now))] \(message)\n"
            if let data = line.data(using: .utf8) {
                if let handle = try? FileHandle(forWritingTo: fileURL) {
                    handle.seekToEndOfFile()
                    handle.write(data)
                    try? handle.close()
                } else {
                    try? data.write(to: fileURL)
                }
            }
        }
    }
}
