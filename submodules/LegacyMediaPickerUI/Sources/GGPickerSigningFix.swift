import Foundation
import UIKit
import UniformTypeIdentifiers
import ObjectiveC
import Darwin

/// Workaround for the system Files picker in apps that were re-signed with somebody else's
/// provisioning profile while keeping their own bundle identifier (the same problem the
/// FilePickerFixer dylib solves on jailbroken/sideloaded setups).
///
/// When the signed `application-identifier` entitlement (`<TEAMID>.<appID>`) does not match the
/// bundle identifier, DocumentManager builds the picker host identity from the bundle identifier
/// and the system rejects it. Opening a file "in place" additionally relies on a File Provider
/// bookmark minted for the bundle identifier that `fileproviderd` then refuses to resolve for the
/// signed identity, so the picker calls back with nothing (`documentPickerWasCancelled`).
///
/// Nothing is patched when both identities are equal, which is the case for a regularly signed
/// build. Otherwise:
///  - host identity properties/initializers of DocumentManager(Core) classes get the signed app ID;
///  - "open in place" pickers become "import a copy" pickers (a copy needs no sandbox extension);
///  - UTType lookups fall back to the app's own exported/imported type declarations;
///  - `startAccessingSecurityScopedResource` succeeds for files already inside the app container.
public enum GGPickerSigningFix {
    private static var installed = false
    private static var bundleIdentifier = ""
    private static var signedApplicationID = ""

    public static func installIfNeeded() {
        guard !self.installed else {
            return
        }
        self.installed = true

        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else {
            GGPickerDiag.log("FIX", "bundle identifier missing, picker signing fix skipped")
            return
        }
        guard let rawIdentifier = self.copyApplicationIdentifier(), let signedID = self.signedAppID(fromApplicationIdentifier: rawIdentifier) else {
            GGPickerDiag.log("FIX", "no usable application-identifier entitlement, picker signing fix skipped bundle=\(bundleID)")
            return
        }
        guard signedID != bundleID else {
            GGPickerDiag.log("FIX", "signed app id matches bundle id=\(bundleID), picker signing fix not needed")
            return
        }
        self.bundleIdentifier = bundleID
        self.signedApplicationID = signedID

        let hostPatched = self.patchHostIdentity()
        let openPatched = self.patchOpenInPlace()
        let typePatched = self.patchTypeLookup()
        let scopePatched = self.patchSecurityScope()

        GGPickerDiag.log("FIX", "GGPickerIdentityFix hostIdentifier \(bundleID) -> \(signedID) patched host=\(hostPatched) open=\(openPatched) type=\(typePatched) scope=\(scopePatched)")
    }

    // MARK: - Signed identity

    private static func copyApplicationIdentifier() -> String? {
        typealias SecTaskCreateFromSelfFunction = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        typealias SecTaskCopyValueForEntitlementFunction = @convention(c) (CFTypeRef, CFString, UnsafeMutableRawPointer?) -> Unmanaged<CFTypeRef>?
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let createPointer = dlsym(rtldDefault, "SecTaskCreateFromSelf"),
              let copyPointer = dlsym(rtldDefault, "SecTaskCopyValueForEntitlement") else {
            return nil
        }
        let create = unsafeBitCast(createPointer, to: SecTaskCreateFromSelfFunction.self)
        let copy = unsafeBitCast(copyPointer, to: SecTaskCopyValueForEntitlementFunction.self)
        guard let task = create(kCFAllocatorDefault)?.takeRetainedValue() else {
            return nil
        }
        guard let value = copy(task, "application-identifier" as CFString, nil)?.takeRetainedValue() else {
            return nil
        }
        return value as? String
    }

    /// `TEAMID.app.id` -> `app.id`; nil for wildcards and malformed values.
    private static func signedAppID(fromApplicationIdentifier rawIdentifier: String) -> String? {
        guard !rawIdentifier.isEmpty, !rawIdentifier.contains("*") else {
            return nil
        }
        guard let dot = rawIdentifier.firstIndex(of: ".") else {
            return nil
        }
        let appID = rawIdentifier[rawIdentifier.index(after: dot)...]
        return appID.isEmpty ? nil : String(appID)
    }

    // MARK: - Mapping helpers

    private static func mapID(_ value: AnyObject?) -> AnyObject? {
        if let string = value as? String, string == self.bundleIdentifier {
            return self.signedApplicationID as NSString
        }
        return value
    }

    // MARK: - Hook helpers

    private static func ownMethod(_ cls: AnyClass, _ selector: Selector) -> Method? {
        var methodCount: UInt32 = 0
        guard let methods = class_copyMethodList(cls, &methodCount) else {
            return nil
        }
        defer {
            free(methods)
        }
        for index in 0..<Int(methodCount) {
            let method = methods[index]
            if method_getName(method) == selector {
                return method
            }
        }
        return nil
    }

    /// Patches only methods implemented by the class itself (never an inherited implementation,
    /// which would otherwise hit the wrong class in the class hierarchy).
    @discardableResult
    private static func hook(_ cls: AnyClass, _ selector: Selector, isClassMethod: Bool, encoding: String?, install: (IMP) -> IMP?) -> Bool {
        let targetClass: AnyClass?
        if isClassMethod {
            targetClass = object_getClass(cls)
        } else {
            targetClass = cls
        }
        guard let targetClass, let method = self.ownMethod(targetClass, selector) else {
            return false
        }
        if let encoding {
            guard let rawEncoding = method_getTypeEncoding(method) else {
                return false
            }
            let actual = String(cString: rawEncoding)
            guard actual == encoding else {
                GGPickerDiag.log("FIX", "skip \(NSStringFromClass(cls)) \(NSStringFromSelector(selector)) encoding \(actual)")
                return false
            }
        }
        let original = method_getImplementation(method)
        guard let replacement = install(original) else {
            return false
        }
        method_setImplementation(method, replacement)
        return true
    }

    // MARK: - Host identity (DocumentManager / DocumentManagerCore)

    private static func patchHostIdentity() -> Int {
        let anchorNames = ["DOCConfiguration", "DOCManagedPermission", "DOCAppProtectionManager", "DOCEnumerationProperties", "UIDocumentBrowserViewController"]
        var anchors: [AnyClass] = []
        for name in anchorNames {
            if let cls = NSClassFromString(name) {
                anchors.append(cls)
            }
        }
        if anchors.isEmpty {
            _ = dlopen("/System/Library/PrivateFrameworks/DocumentManager.framework/DocumentManager", RTLD_LAZY)
            _ = dlopen("/System/Library/PrivateFrameworks/DocumentManagerCore.framework/DocumentManagerCore", RTLD_LAZY)
            for name in anchorNames {
                if let cls = NSClassFromString(name) {
                    anchors.append(cls)
                }
            }
        }
        var imageNames = Set<String>()
        for anchor in anchors {
            if let imageName = class_getImageName(anchor) {
                imageNames.insert(String(cString: imageName))
            }
        }
        var classNames = Set<String>()
        for imageName in imageNames {
            var classCount: UInt32 = 0
            if let names = objc_copyClassNamesForImage(imageName, &classCount) {
                for index in 0..<Int(classCount) {
                    classNames.insert(String(cString: names[index]))
                }
                free(names)
            }
        }
        var patched = 0
        for name in classNames {
            guard let cls = NSClassFromString(name) else {
                continue
            }
            patched += self.patchHostIdentityClass(cls)
        }
        if let finodeClass = NSClassFromString("FINode") {
            let selector = NSSelectorFromString("setCurrentHostAppIdentifier:")
            if self.hook(finodeClass, selector, isClassMethod: true, encoding: nil, install: { original in
                typealias Original = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
                let block: @convention(block) (AnyObject, AnyObject?) -> Void = { object, identifier in
                    unsafeBitCast(original, to: Original.self)(object, selector, self.mapID(identifier))
                }
                return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
            }) {
                patched += 1
            }
        }
        return patched
    }

    private static func patchHostIdentityClass(_ cls: AnyClass) -> Int {
        var patched = 0

        let setSelector = NSSelectorFromString("setHostIdentifier:")
        if self.hook(cls, setSelector, isClassMethod: false, encoding: nil, install: { original in
            typealias Original = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
            let block: @convention(block) (AnyObject, AnyObject?) -> Void = { object, identifier in
                unsafeBitCast(original, to: Original.self)(object, setSelector, self.mapID(identifier))
                self.fixHostIdentifierIvar(object)
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            patched += 1
        }

        let getSelector = NSSelectorFromString("hostIdentifier")
        if self.hook(cls, getSelector, isClassMethod: false, encoding: nil, install: { original in
            typealias Original = @convention(c) (AnyObject, Selector) -> AnyObject?
            let block: @convention(block) (AnyObject) -> AnyObject? = { object in
                return self.mapID(unsafeBitCast(original, to: Original.self)(object, getSelector))
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            patched += 1
        }

        if class_getInstanceVariable(cls, "_hostIdentifier") != nil {
            let coderSelector = NSSelectorFromString("encodeWithCoder:")
            if self.hook(cls, coderSelector, isClassMethod: false, encoding: "v24@0:8@16", install: { original in
                typealias Original = @convention(c) (AnyObject, Selector, AnyObject) -> Void
                let block: @convention(block) (AnyObject, AnyObject) -> Void = { object, coder in
                    self.fixHostIdentifierIvar(object)
                    unsafeBitCast(original, to: Original.self)(object, coderSelector, coder)
                }
                return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
            }) {
                patched += 1
            }
        }

        let initSelector = NSSelectorFromString("initWithHostIdentifier:maximumNumberOfItems:allowedContentTypes:excludedContentTypes:tags:")
        if self.hook(cls, initSelector, isClassMethod: false, encoding: "@56@0:8@16q24@32@40@48", install: { original in
            typealias Original = @convention(c) (AnyObject, Selector, AnyObject?, Int, AnyObject?, AnyObject?, AnyObject?) -> AnyObject?
            let block: @convention(block) (AnyObject, AnyObject?, Int, AnyObject?, AnyObject?, AnyObject?) -> AnyObject? = { object, hostIdentifier, maximumNumberOfItems, allowedContentTypes, excludedContentTypes, tags in
                return unsafeBitCast(original, to: Original.self)(object, initSelector, self.mapID(hostIdentifier), maximumNumberOfItems, allowedContentTypes, excludedContentTypes, tags)
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            patched += 1
        }

        let configurationSelector = NSSelectorFromString("configurationForOpeningDocumentsOfApplicationWithBundleIdentifier:")
        if self.hook(cls, configurationSelector, isClassMethod: true, encoding: nil, install: { original in
            typealias Original = @convention(c) (AnyObject, Selector, AnyObject?) -> AnyObject?
            let block: @convention(block) (AnyObject, AnyObject?) -> AnyObject? = { object, identifier in
                return unsafeBitCast(original, to: Original.self)(object, configurationSelector, self.mapID(identifier))
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            patched += 1
        }

        return patched
    }

    private static func fixHostIdentifierIvar(_ object: AnyObject) {
        guard let cls: AnyClass = object_getClass(object) else {
            return
        }
        guard let ivar = class_getInstanceVariable(cls, "_hostIdentifier") else {
            return
        }
        guard let type = ivar_getTypeEncoding(ivar), type[0] == 0x40 else {
            return
        }
        if let value = object_getIvar(object, ivar) as? String, value == self.bundleIdentifier {
            object_setIvarWithStrongDefault(object, ivar, self.signedApplicationID as NSString)
        }
    }

    // MARK: - Open in place -> import a copy

    private static func canOpenAsCopy(_ contentTypes: [Any]) -> Bool {
        if contentTypes.isEmpty {
            return false
        }
        let directory = UTType("public.directory")
        for element in contentTypes {
            guard let type = element as? UTType else {
                return false
            }
            if let directory, type.conforms(to: directory) {
                return false
            }
        }
        return true
    }

    private static func patchOpenInPlace() -> Int {
        var patched = 0
        guard let pickerClass: AnyClass = NSClassFromString("UIDocumentPickerViewController") else {
            return 0
        }

        let copySelector = NSSelectorFromString("initForOpeningContentTypes:asCopy:")
        if self.hook(pickerClass, copySelector, isClassMethod: false, encoding: "@28@0:8@16B24", install: { original in
            typealias Original = @convention(c) (AnyObject, Selector, NSArray, Bool) -> AnyObject?
            let block: @convention(block) (AnyObject, NSArray, Bool) -> AnyObject? = { object, contentTypes, asCopy in
                var makeCopy = asCopy
                if !makeCopy, self.canOpenAsCopy(contentTypes.map { $0 }) {
                    makeCopy = true
                    GGPickerDiag.log("FIX", "GGPickerIdentityFix opening as a copy instead of in place types=\(contentTypes)")
                }
                return unsafeBitCast(original, to: Original.self)(object, copySelector, contentTypes, makeCopy)
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            patched += 1
        }

        let legacySelector = NSSelectorFromString("initWithDocumentTypes:inMode:")
        if self.hook(pickerClass, legacySelector, isClassMethod: false, encoding: "@32@0:8@16Q24", install: { original in
            typealias Original = @convention(c) (AnyObject, Selector, NSArray, UInt) -> AnyObject?
            let block: @convention(block) (AnyObject, NSArray, UInt) -> AnyObject? = { object, documentTypes, mode in
                var newMode = mode
                if mode == 1 {
                    let types = documentTypes.map { $0 }.compactMap { $0 as? UTType }
                    if types.count == documentTypes.count, self.canOpenAsCopy(types) {
                        newMode = 0
                        GGPickerDiag.log("FIX", "GGPickerIdentityFix legacy open-in-place -> import")
                    }
                }
                return unsafeBitCast(original, to: Original.self)(object, legacySelector, documentTypes, newMode)
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            patched += 1
        }

        return patched
    }

    // MARK: - UTType lookup fallback

    private static func sendObject(_ object: AnyObject, _ selector: Selector, _ argument: AnyObject?) -> AnyObject? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend") else {
            return nil
        }
        typealias Function = @convention(c) (AnyObject, Selector, AnyObject?) -> AnyObject?
        return unsafeBitCast(symbol, to: Function.self)(object, selector, argument)
    }

    private static func patchTypeLookup() -> Int {
        guard let utTypeClass: AnyClass = NSClassFromString("UTType") else {
            return 0
        }
        let selector = NSSelectorFromString("typeWithIdentifier:")
        if self.hook(utTypeClass, selector, isClassMethod: true, encoding: nil, install: { original in
            typealias Original = @convention(c) (AnyObject, Selector, AnyObject?) -> AnyObject?
            let block: @convention(block) (AnyObject, AnyObject?) -> AnyObject? = { object, identifier in
                if let result = unsafeBitCast(original, to: Original.self)(object, selector, identifier) {
                    return result
                }
                guard let identifier = identifier as? String else {
                    return nil
                }
                if let exported = self.sendObject(utTypeClass, NSSelectorFromString("exportedTypeWithIdentifier:"), identifier as NSString) {
                    return exported
                }
                return self.sendObject(utTypeClass, NSSelectorFromString("importedTypeWithIdentifier:"), identifier as NSString)
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            return 1
        }
        return 0
    }

    // MARK: - Security scope for files in the app's own container

    private static func containerRoots() -> [String] {
        var roots: [String] = []
        for path in [NSHomeDirectory(), NSTemporaryDirectory()] {
            let resolved = (path as NSString).resolvingSymlinksInPath
            var standardized = URL(fileURLWithPath: resolved).standardized.path
            while standardized.count > 1 && standardized.hasSuffix("/") {
                standardized.removeLast()
            }
            if !standardized.isEmpty && !roots.contains(standardized) {
                roots.append(standardized)
            }
        }
        return roots
    }

    private static func pathIsInsideOwnContainer(_ url: URL, roots: [String]) -> Bool {
        let path = url.standardizedFileURL.path
        for root in roots {
            if path == root || path.hasPrefix(root + "/") {
                return true
            }
        }
        return false
    }

    private static func patchSecurityScope() -> Int {
        guard let urlClass: AnyClass = NSClassFromString("NSURL") else {
            return 0
        }
        let roots = self.containerRoots()
        let selector = NSSelectorFromString("startAccessingSecurityScopedResource")
        if self.hook(urlClass, selector, isClassMethod: false, encoding: nil, install: { original in
            typealias Original = @convention(c) (AnyObject, Selector) -> Bool
            let block: @convention(block) (AnyObject) -> Bool = { object in
                if unsafeBitCast(original, to: Original.self)(object, selector) {
                    return true
                }
                guard let url = object as? URL else {
                    return false
                }
                return self.pathIsInsideOwnContainer(url, roots: roots)
            }
            return imp_implementationWithBlock(unsafeBitCast(block, to: AnyObject.self))
        }) {
            return 1
        }
        return 0
    }
}
