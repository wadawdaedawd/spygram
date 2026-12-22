import Foundation

/// Self-contained copy of the diagnostics writer: LegacyMediaPickerUI does not link GGCore.
/// Writes the same `<appGroup>/ghostgram/diag.log` file as `GGCore.GGDiag`.
enum GGPickerDiag {
    private static let lock = NSLock()
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    static var filePath: String {
        let groupId = "group." + (Bundle.main.bundleIdentifier ?? "org.spygram.app")
        if let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)?.path {
            return ((base as NSString).appendingPathComponent("ghostgram") as NSString).appendingPathComponent("diag.log")
        }
        // A re-signed build without the App Group entitlement stores its data in the app's own
        // sandbox (see AppDelegate), so the log has to land there too or the menu cannot see it.
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path {
            let dir = ((support as NSString).appendingPathComponent("GhostgramAppGroup") as NSString).appendingPathComponent("ghostgram")
            return (dir as NSString).appendingPathComponent("diag.log")
        }
        let fallback = NSTemporaryDirectory()
        return ((fallback as NSString).appendingPathComponent("ghostgram") as NSString).appendingPathComponent("diag.log")
    }

    static func log(_ category: String, _ message: String) {
        let line = "\(formatter.string(from: Date())) D[\(category)] \(message)\n"
        guard let data = line.data(using: .utf8) else {
            return
        }
        lock.lock()
        defer {
            lock.unlock()
        }
        let path = filePath
        let directory = (path as NSString).deletingLastPathComponent
        if !FileManager.default.fileExists(atPath: directory) {
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }
}
