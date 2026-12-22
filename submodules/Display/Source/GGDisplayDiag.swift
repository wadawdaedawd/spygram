import Foundation
import UIKit

/// Self-contained copy of the diagnostics writer: Display does not link GGCore.
/// Writes the same `<appGroup>/ghostgram/diag.log` file as `GGCore.GGDiag`.
enum GGDisplayDiag {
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

    static var probeActive: Bool {
        lock.lock()
        defer {
            lock.unlock()
        }
        return CFAbsoluteTimeGetCurrent() < GGDisplayDiag.probeUntil
    }

    private static var probeUntil: Double = 0
    private static var probeInstalled = false
    private static var swizzlesInstalled = false

    static func installSwizzles() {
        if GGDisplayDiag.swizzlesInstalled {
            return
        }
        GGDisplayDiag.swizzlesInstalled = true
        if let original = class_getInstanceMethod(UIViewController.self, NSSelectorFromString("dismissViewControllerAnimated:completion:")),
           let replacement = class_getInstanceMethod(UIViewController.self, #selector(UIViewController.ggSwizDismissAnimated(_:completion:))) {
            method_exchangeImplementations(original, replacement)
            GGDisplayDiag.log("DISMISS", "swizzle dismissViewControllerAnimated installed")
        }
        if let original = class_getInstanceMethod(UIPresentationController.self, NSSelectorFromString("dismissalTransitionWillBegin")),
           let replacement = class_getInstanceMethod(UIPresentationController.self, #selector(UIPresentationController.ggSwizDismissalTransitionWillBegin)) {
            method_exchangeImplementations(original, replacement)
            GGDisplayDiag.log("DISMISS", "swizzle dismissalTransitionWillBegin installed")
        }
    }

    static func viewTree(_ view: UIView, depth: Int, maxDepth: Int) -> String {
        var line = "\(NSStringFromClass(type(of: view)))(f:\(Int(view.frame.origin.x)),\(Int(view.frame.origin.y)),\(Int(view.frame.width)),\(Int(view.frame.height)),h:\(view.isHidden ? 1 : 0),a:\(Int(view.alpha * 100)),ui:\(view.isUserInteractionEnabled ? 1 : 0),subs:\(view.subviews.count))"
        if depth < maxDepth {
            for sub in view.subviews.prefix(12) {
                line += " [" + GGDisplayDiag.viewTree(sub, depth: depth + 1, maxDepth: maxDepth) + "]"
            }
        }
        return line
    }

    static func installProbeIfNeeded() {
        if GGDisplayDiag.probeInstalled {
            return
        }
        GGDisplayDiag.probeInstalled = true
        GGDisplayDiag.installSwizzles()
        NotificationCenter.default.addObserver(forName: Notification.Name("GGPickerProbe"), object: nil, queue: .main, using: { note in
            let on = (note.userInfo?["on"] as? Bool) ?? false
            lock.lock()
            probeUntil = on ? CFAbsoluteTimeGetCurrent() + 90.0 : 0
            lock.unlock()
        })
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

extension UIViewController {
    @objc fileprivate func ggSwizDismissAnimated(_ flag: Bool, completion: (() -> Void)?) {
        GGDisplayDiag.log("DISMISS", "dismiss cls=\(NSStringFromClass(type(of: self))) animated=\(flag) presented=\(self.presentedViewController.map { NSStringFromClass(type(of: $0)) } ?? "nil") stack=\(Thread.callStackSymbols.dropFirst().prefix(18).joined(separator: " | "))")
        self.ggSwizDismissAnimated(flag, completion: completion)
    }
}

extension UIPresentationController {
    @objc fileprivate func ggSwizDismissalTransitionWillBegin() {
        GGDisplayDiag.log("DISMISS", "dismissalTransitionWillBegin cls=\(NSStringFromClass(type(of: self))) presented=\(NSStringFromClass(type(of: self.presentedViewController))) stack=\(Thread.callStackSymbols.dropFirst().prefix(18).joined(separator: " | "))")
        self.ggSwizDismissalTransitionWillBegin()
    }
}
