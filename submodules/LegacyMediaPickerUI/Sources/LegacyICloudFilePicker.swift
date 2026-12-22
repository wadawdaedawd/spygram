import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import TelegramPresentationData
import LegacyUI
import TelegramCore

private class DocumentPickerViewController: UIDocumentPickerViewController, UIGestureRecognizerDelegate {
    var forceDarkTheme = false
    var didDisappear: (() -> Void)?
    /// `delegate` is weak: keep the host alive for as long as this picker is on screen, so a pick that arrives
    /// after the host gave the picker up still reaches it instead of vanishing.
    var retainedDelegate: UIDocumentPickerDelegate?
    private var ggDiagTapInstalled = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        GGPickerDiag.log("PICKER", "viewDidLoad")
        if #available(iOS 13.0, *), self.forceDarkTheme {
            self.overrideUserInterfaceStyle = .dark
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        GGPickerDiag.log("PICKER", "viewWillAppear")
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        GGPickerDiag.log("PICKER", "viewDidAppear win=\(self.viewIfLoaded?.window != nil) presenting=\(self.presentingViewController != nil) frame=\(self.view.frame)")
        NotificationCenter.default.post(name: Notification.Name("GGPickerProbe"), object: nil, userInfo: ["on": true])
        self.ggDiagDumpState()
        if !self.ggDiagTapInstalled {
            self.ggDiagTapInstalled = true
            let tap = UITapGestureRecognizer(target: self, action: #selector(self.ggDiagHandleTap(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            self.view.addGestureRecognizer(tap)
            GGPickerDiag.log("PICKER", "diag tap installed")
        }
    }
    
    @objc private func ggDiagHandleTap(_ recognizer: UITapGestureRecognizer) {
        GGPickerDiag.log("GESTURE", "tap state=\(recognizer.state.rawValue) loc=\(Int(recognizer.location(in: self.view).x)),\(Int(recognizer.location(in: self.view).y))")
    }
    
    @objc func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let stack = Thread.callStackSymbols.prefix(26).joined(separator: " | ")
        GGPickerDiag.log("PICKER", "viewWillDisappear animated=\(animated) beingDismissed=\(self.isBeingDismissed) stack=\(stack)")
    }
    
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        let stack = Thread.callStackSymbols.prefix(26).joined(separator: " | ")
        GGPickerDiag.log("PICKER", "dismiss(animated:\(flag)) called stack=\(stack)")
        super.dismiss(animated: flag, completion: completion)
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        NotificationCenter.default.post(name: Notification.Name("GGPickerProbe"), object: nil, userInfo: ["on": false])
        let stack = Thread.callStackSymbols.prefix(22).joined(separator: " | ")
        GGPickerDiag.log("PICKER", "viewDidDisappear stack=\(stack)")
        self.didDisappear?()
    }
    
    private func ggDiagDumpState() {
        let app = UIApplication.shared
        let ownWindow = self.view.window ?? self.viewIfLoaded?.window
        GGPickerDiag.log("STATE", "appState=\(app.applicationState.rawValue) scenes=\(app.connectedScenes.count) pickerWindow=\(ownWindow.map { NSStringFromClass(type(of: $0)) } ?? "nil") isKey=\(ownWindow?.isKeyWindow ?? false) modalStyle=\(self.modalPresentationStyle.rawValue)")
        for scene in app.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else {
                GGPickerDiag.log("STATE", "scene \(type(of: scene)) state=\(scene.activationState.rawValue)")
                continue
            }
            GGPickerDiag.log("STATE", "windowScene state=\(windowScene.activationState.rawValue) windows=\(windowScene.windows.count)")
            for window in windowScene.windows {
                var chain = window.rootViewController.map { NSStringFromClass(type(of: $0)) } ?? "nil"
                var current = window.rootViewController?.presentedViewController
                var depth = 0
                while let controller = current, depth < 5 {
                    chain += ">" + NSStringFromClass(type(of: controller))
                    current = controller.presentedViewController
                    depth += 1
                }
                var subviews = ""
                for (index, subview) in window.subviews.enumerated() where index < 8 {
                    subviews += (index == 0 ? "" : ",") + "\(NSStringFromClass(type(of: subview)))(h:\(subview.isHidden ? 1 : 0),a:\(Int(subview.alpha * 100)),f:\(Int(subview.frame.origin.x)),\(Int(subview.frame.origin.y)),\(Int(subview.frame.width)),\(Int(subview.frame.height)))"
                }
                GGPickerDiag.log("STATE", "win=\(NSStringFromClass(type(of: window))) key=\(window.isKeyWindow ? 1 : 0) lvl=\(window.windowLevel.rawValue) alpha=\(Int(window.alpha * 100)) hidden=\(window.isHidden ? 1 : 0) frame=\(Int(window.frame.width))x\(Int(window.frame.height)) vcs=\(chain) subs=[\(subviews)]")
            }
        }
        var viewChain = ""
        var superview: UIView? = self.view
        var steps = 0
        while let current = superview, steps < 12 {
            viewChain += (steps == 0 ? "" : " < ") + "\(NSStringFromClass(type(of: current)))(f:\(Int(current.frame.origin.x)),\(Int(current.frame.origin.y)),\(Int(current.frame.width)),\(Int(current.frame.height)),h:\(current.isHidden ? 1 : 0),a:\(Int(current.alpha * 100)))"
            superview = current.superview
            steps += 1
        }
        GGPickerDiag.log("STATE", "superchain=\(viewChain)")
        var presenting = ""
        var presenter: UIViewController? = self.presentingViewController
        var pdepth = 0
        while let current = presenter, pdepth < 6 {
            presenting += (pdepth == 0 ? "" : " <- ") + NSStringFromClass(type(of: current))
            presenter = current.presentingViewController
            pdepth += 1
        }
        GGPickerDiag.log("STATE", "presenter=\(presenting.isEmpty ? "nil" : presenting)")
    }
}

/// The host's own content: it draws nothing, so a touch that reaches it means the picker is not on top.
private final class DocumentPickerHostView: UIView {
    var passesTouchesThrough: (() -> Bool)?
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let result = super.hitTest(point, with: event)
        if result === self, let passesTouchesThrough = self.passesTouchesThrough {
            let passes = passesTouchesThrough()
            GGPickerDiag.log("HOST", "hitTest self p=\(point) passes=\(passes)")
            if passes {
                return nil
            }
        }
        return result
    }
}

private final class DocumentPickerHostViewController: UIViewController {
    let hostView = DocumentPickerHostView()
    
    override func loadView() {
        self.view = self.hostView
        GGPickerDiag.log("HOST", "loadView frame=\(UIScreen.main.bounds)")
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        GGPickerDiag.log("HOST", "viewDidAppear win=\(self.viewIfLoaded?.window != nil) presented=\(self.presentedViewController.map { String(describing: type(of: $0)) } ?? "nil") presenting=\(self.presentingViewController.map { String(describing: type(of: $0)) } ?? "nil")")
    }
}

private final class LegacyICloudFileController: LegacyController, UIDocumentPickerDelegate {
    let completion: ([URL]) -> Void
    private let pickerPresentation = DocumentPickerPresentation()
    private var sceneActivationObserver: NSObjectProtocol?
    private var deliveredPick = false
    private var ggDiagLifeObservers: [NSObjectProtocol] = []
    
    init(presentation: LegacyControllerPresentation, theme: PresentationTheme?, completion: @escaping ([URL]) -> Void) {
        self.completion = completion
        
        super.init(presentation: presentation, theme: theme)
        
        // Touches the host view lets through go on to the controllers below.
        self.hasSparseContainerView = true
        GGPickerDiag.log("HOST", "controller init")
        let lifeNames: [(Notification.Name, String)] = [
            (UIApplication.willResignActiveNotification, "app willResignActive"),
            (UIApplication.didBecomeActiveNotification, "app didBecomeActive"),
            (UIApplication.didEnterBackgroundNotification, "app didEnterBackground"),
            (UIWindow.didResignKeyNotification, "window didResignKey"),
            (UIWindow.didBecomeKeyNotification, "window didBecomeKey"),
            (UIWindow.didBecomeVisibleNotification, "window didBecomeVisible"),
            (UIWindow.didBecomeHiddenNotification, "window didBecomeHidden"),
            (UIScene.willDeactivateNotification, "scene willDeactivate"),
            (UIScene.didActivateNotification, "scene didActivate"),
            (UIScene.willEnterForegroundNotification, "scene willEnterForeground"),
            (UIApplication.willTerminateNotification, "app willTerminate")
        ]
        for (name, label) in lifeNames {
            let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { note in
                GGPickerDiag.log("LIFE", "\(label) obj=\(note.object.map { String(describing: type(of: $0)) } ?? "nil")")
            })
            self.ggDiagLifeObservers.append(observer)
        }
    }
    
    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        if let sceneActivationObserver = self.sceneActivationObserver {
            NotificationCenter.default.removeObserver(sceneActivationObserver)
        }
        for observer in self.ggDiagLifeObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    
    func bindHost(_ hostController: DocumentPickerHostViewController) {
        hostController.hostView.passesTouchesThrough = { [weak self] in
            // Hit-testing can also come from a hover; giving up on a lost picker is idempotent, so that is harmless.
            guard let self, self.pickerPresentation.isLost else {
                if let self {
                    GGPickerDiag.log("HOST", "passCheck \(self.pickerPresentation.ggDebugState())")
                } else {
                    GGPickerDiag.log("HOST", "passCheck self=nil")
                }
                return false
            }
            GGPickerDiag.log("HOST", "passCheck TRUE \(self.pickerPresentation.ggDebugState())")
            DispatchQueue.main.async { [weak self] in
                self?.cancelIfPickerLost(reason: "touch")
            }
            return true
        }
        self.bind(controller: hostController)
        GGPickerDiag.log("HOST", "bound host controller")
    }
    
    func pickerPresentationRequested(_ picker: UIViewController) {
        self.pickerPresentation.presentationRequested(picker: picker)
        GGPickerDiag.log("HOST", "pickerPresentationRequested cls=\(type(of: picker)) win=\(picker.viewIfLoaded?.window != nil) presenting=\(picker.presentingViewController.map { String(describing: type(of: $0)) } ?? "nil")")
        
        // The picker's presentation can be cancelled while UIKit holds it back (a Files app locked with Face ID
        // makes the app inactive then, and with passcode auto-lock on the app lock dismisses what the root presents). The host checks once
        // UIKit can no longer be holding it, and again shortly after the scene is active again, when UIKit has
        // settled its presentations; a touch on the host checks too.
        DispatchQueue.main.asyncAfter(deadline: .now() + DocumentPickerPresentation.presentationDelayLimit + 0.1, execute: { [weak self] in
            self?.cancelIfPickerLost(reason: "presentation limit")
        })
        if self.sceneActivationObserver == nil {
            self.sceneActivationObserver = NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main, using: { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: { [weak self] in
                    self?.cancelIfPickerLost(reason: "scene activation")
                })
            })
        }
    }
    
    func pickerDidDisappear() {
        GGPickerDiag.log("HOST", "pickerDidDisappear")
        self.pickerPresentation.pickerDidDisappear()
    }
    
    private func cancelIfPickerLost(reason: String) {
        GGPickerDiag.log("HOST", "cancelIfPickerLost(\(reason)) \(self.pickerPresentation.ggDebugState())")
        if self.pickerPresentation.isLost {
            Logger.shared.log("LegacyICloudFilePicker", "the document picker is gone without a result, cancelling (\(reason))")
            self.finish(urls: [])
        }
    }
    
    private func finish(urls: [URL]) {
        GGPickerDiag.log("HOST", "finish urls=\(urls.count) \(self.pickerPresentation.ggDebugState())")
        if self.pickerPresentation.finish() {
            if !urls.isEmpty {
                self.deliveredPick = true
            }
            self.completion(urls)
        } else if !urls.isEmpty && !self.deliveredPick {
            // The host had already given the picker up as lost before it appeared, so the outcome was
            // recorded as empty. Files the user did pick still win: deliver them instead of dropping the
            // pick, but only once. Dismissing the already-dismissed host again is harmless.
            self.deliveredPick = true
            self.completion(urls)
        }
    }
    
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        GGPickerDiag.log("DELEGATE", "documentPickerWasCancelled")
        self.finish(urls: [])
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        GGPickerDiag.log("DELEGATE", "didPickDocumentsAt count=\(urls.count) \(urls.map { $0.lastPathComponent }))")
        self.finish(urls: urls)
        controller.dismiss(animated: true)
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentAt url: URL) {
        GGPickerDiag.log("DELEGATE", "didPickDocumentAt \(url.lastPathComponent)")
        self.finish(urls: [url])
    }
}

public enum LegacyICloudFilePickerMode {
    case `default`
    case `import`
    case `export`
    
    /// iOS 14 replaced `UIDocumentPickerMode` with an `asCopy` flag on the opening/exporting
    /// initializers: the old `.open` is `asCopy: false`, while `.import` and `.exportToService`
    /// are both `asCopy: true`.
    var asCopy: Bool {
        switch self {
        case .default:
            return false
        case .import, .export:
            return true
        }
    }
}

public func legacyICloudFilePicker(theme: PresentationTheme, mode: LegacyICloudFilePickerMode = .default, hasMultiselection: Bool = false, url: URL? = nil, documentTypes: [String] = ["public.item"], forceDarkTheme: Bool = false, dismissed: @escaping () -> Void = {}, completion: @escaping ([URL]) -> Void) -> ViewController {
    // A build re-signed with somebody else's provisioning profile keeps its bundle identifier but
    // not its signed application-identifier: the system Files picker then returns nothing. Install
    // the identity workaround (no-op when the identities match) before the picker exists.
    GGPickerSigningFix.installIfNeeded()
    var dismissImpl: (() -> Void)?
    let legacyController = LegacyICloudFileController(presentation: .modal(animateIn: true), theme: theme, completion: { urls in
        dismissImpl?()
        completion(urls)
    })
    legacyController.statusBar.statusBarStyle = .Black
    
    let controller: DocumentPickerViewController
    if case .export = mode, let url {
        controller = DocumentPickerViewController(forExporting: [url], asCopy: true)
    } else {
        // The old `documentTypes:` initializer took raw UTI strings, so identifiers the system does
        // not know (e.g. "org.xiph.flac", which the app does not declare) must not be dropped --
        // dropping them would silently make those files unselectable, and dropping all of them would
        // silently widen the picker to every file.
        let contentTypes = documentTypes.map { UTType($0) ?? UTType(importedAs: $0) }
        controller = DocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: mode.asCopy)
    }
    controller.forceDarkTheme = forceDarkTheme || theme.overallDarkAppearance
    controller.didDisappear = { [weak legacyController] in
        legacyController?.pickerDidDisappear()
        dismissImpl?()
    }
    controller.delegate = legacyController
    controller.retainedDelegate = legacyController
    if #available(iOSApplicationExtension 11.0, iOS 11.0, *), hasMultiselection {
        controller.allowsMultipleSelection = true
    }
    
    legacyController.presentationCompleted = { [weak legacyController] in
        if let legacyController = legacyController {
            if let window = legacyController.view.window {
                controller.popoverPresentationController?.sourceView = window
                controller.popoverPresentationController?.sourceRect = CGRect(origin: CGPoint(x: window.bounds.width / 2.0, y: window.bounds.size.height - 1.0), size: CGSize(width: 1.0, height: 1.0))
                GGPickerDiag.log("HOST", "presenting picker on root=\(String(describing: type(of: window.rootViewController!))) rootPresented=\(window.rootViewController?.presentedViewController.map { String(describing: type(of: $0)) } ?? "nil") win=\(String(describing: type(of: window)))")
                // GGPickerFullScreenNav: UIDocumentPickerViewController forces its own modal style back
                // to a sheet (log shows modalStyle=2 / .formSheet) at present time, so assigning .fullScreen
                // directly never sticks — on regular width the card gets a UIDimmingView whose tap-to-dismiss
                // gesture eats row taps and cancels the pick (urls=0). Present a plain UINavigationController
                // with .fullScreen instead: the picker is pushed inside it, so only the wrapper's style governs
                // and there is no dimming view at all.
                let wrapper = UINavigationController(rootViewController: controller)
                wrapper.modalPresentationStyle = .fullScreen
                GGPickerDiag.log("HOST", "GGPickerFullScreenNav presenting wrapper=\(wrapper.modalPresentationStyle.rawValue) pickerStyle=\(controller.modalPresentationStyle.rawValue)")
                window.rootViewController?.present(wrapper, animated: true)
                legacyController.presentationCompleted = nil
                legacyController.pickerPresentationRequested(controller)
            } else {
                GGPickerDiag.log("HOST", "presentationCompleted but window=nil")
            }
        }
    }
    
    dismissImpl = { [weak legacyController] in
        GGPickerDiag.log("HOST", "dismissImpl host=\(legacyController != nil)")
        if let legacyController = legacyController {
            legacyController.dismiss()
        }
        dismissed()
    }
    legacyController.bindHost(DocumentPickerHostViewController())
    return legacyController
}
