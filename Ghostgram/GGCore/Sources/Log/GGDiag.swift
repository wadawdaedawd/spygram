import Foundation

/// Always-on diagnostics file (`<appGroup>/ghostgram/diag.log`).
///
/// Unlike `GGLog` this writes in every configuration, so a sideloaded build can record what
/// happened while a user reproduces a bug. The file is read and cleared only from the menu.
/// Never log user ids, phone numbers, peer ids or message text.
public enum GGDiag {
    private static let lock = NSLock()
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    public static var filePath: String {
        if let environment = GGCore.environment {
            return (environment.ghostgramPath as NSString).appendingPathComponent("diag.log")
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

    public static func log(_ category: String, _ message: String) {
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

    public static func byteCount() -> Int {
        if let attributes = try? FileManager.default.attributesOfItem(atPath: filePath) {
            if let size = attributes[.size] as? NSNumber {
                return size.intValue
            }
        }
        return 0
    }

    public static func readTail(maxBytes: Int = 400_000) -> String {
        guard let data = FileManager.default.contents(atPath: filePath) else {
            return ""
        }
        if data.count > maxBytes {
            return String(decoding: data.subdata(in: (data.count - maxBytes)..<data.count), as: UTF8.self)
        }
        return String(decoding: data, as: UTF8.self)
    }

    public static func clear() {
        lock.lock()
        defer {
            lock.unlock()
        }
        try? FileManager.default.removeItem(atPath: filePath)
    }
}
