import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import PresentationDataUtils
import GGCore

// W1-3's own rows: «Настройки Ghostgram» (language, export / import with a diff / reset) and
// «О приложении» (version, links, license). Data operations are GGCore's (W1-1); this is the UI.

private let ggSourceCodeUrl = "https://github.com/wadawdaedawd/spygram"
private let ggPrivacyPolicyUrl = "https://gconnect.cc/privacy"
private let ggImportMaximumFileSize = 4 * 1024 * 1024

func ggRegisterBuiltInRows() {
    // Language: "" follows Telegram, otherwise one of the languages that have Ghostgram strings.
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.language",
        section: .ghostgramSettingsLanguage,
        order: 100,
        title: { GGStrings.Menu.Settings.language },
        icon: .bundle("Chat/Context Menu/Translate"),
        kind: .choice(.global(GGLocalization.languageOverride), options: ggLanguageOptions())
    ))
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.telegramLanguage",
        section: .ghostgramSettingsLanguage,
        order: 200,
        title: { GGStrings.Menu.Settings.telegramLanguage },
        icon: .bundle("Chat/Context Menu/Globe"),
        kind: .action({ menuContext in
            if let controller = GGSettingsUIEnvironment.shared.makeTelegramLanguageController?(menuContext.context) {
                menuContext.push(controller)
            }
        }),
        isVisible: { _ in
            return GGSettingsUIEnvironment.shared.makeTelegramLanguageController != nil
        }
    ))

    GGMenuRegistry.register(GGMenuRow(
        id: "menu.export",
        section: .ghostgramSettingsData,
        order: 100,
        title: { GGStrings.Menu.Settings.exportSettings },
        subtitle: { GGStrings.Menu.Settings.exportInfo },
        icon: .bundle("Chat/Context Menu/Share"),
        kind: .action({ menuContext in
            ggExportSettings(menuContext: menuContext)
        })
    ))
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.import",
        section: .ghostgramSettingsData,
        order: 150,
        title: { GGStrings.Menu.Settings.importSettings },
        subtitle: { GGStrings.Menu.Settings.importInfo },
        icon: .bundle("Chat/Context Menu/Download"),
        kind: .action({ menuContext in
            ggPickSettingsFile(menuContext: menuContext)
        })
    ))
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.exportKeychain",
        section: .ghostgramSettingsData,
        order: 200,
        title: { GGStrings.Menu.Settings.keychainExportSettings },
        subtitle: { GGStrings.Menu.Settings.keychainExportInfo },
        icon: .bundle("Chat/Context Menu/Lock"),
        kind: .action({ menuContext in
            ggExportSettingsToKeychain(menuContext: menuContext)
        }),
        label: { _ in
            return ggKeychainSavedLabel()
        }
    ))
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.importKeychain",
        section: .ghostgramSettingsData,
        order: 250,
        title: { GGStrings.Menu.Settings.keychainImportSettings },
        subtitle: { GGStrings.Menu.Settings.keychainImportInfo },
        icon: .bundle("Chat/Context Menu/Lock"),
        kind: .action({ menuContext in
            ggImportSettingsFromKeychain(menuContext: menuContext)
        }),
        label: { _ in
            return ggKeychainSavedLabel()
        }
    ))
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.diag",
        section: .ghostgramSettingsData,
        order: 260,
        title: { GGStrings.Menu.Settings.diag },
        subtitle: { GGStrings.Menu.Settings.diagInfo },
        icon: .bundle("Chat/Context Menu/Info"),
        kind: .action({ menuContext in
            ggShowDiagMenu(menuContext: menuContext)
        }),
        label: { _ in
            let size = GGDiag.byteCount()
            return size > 0 ? "\(size) \(GGStrings.Menu.Settings.diagBytes)" : nil
        }
    ))
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.reset",
        section: .ghostgramSettingsData,
        order: 300,
        title: { GGStrings.Menu.Settings.reset },
        kind: .action({ menuContext in
            ggConfirmResetAll(menuContext: menuContext)
        }),
        isDestructive: true
    ))

    GGMenuRegistry.register(GGMenuRow(
        id: "menu.about.version",
        section: .aboutInfo,
        order: 100,
        title: { GGStrings.Menu.About.version },
        icon: .ghost,
        kind: .action({ menuContext in
            UIPasteboard.general.string = ggAppVersionString()
            menuContext.presentToast(GGStrings.Menu.About.versionCopied)
        }),
        label: { _ in
            return ggAppVersionString()
        }
    ))
    for (index, link) in ggMenuLinks.enumerated() {
        let id = link.id
        let url = link.url
        let username = link.username
        GGMenuRegistry.register(GGMenuRow(
            id: "menu.about.\(id)",
            section: .aboutLinks,
            order: (index + 1) * 100,
            title: {
                return ggMenuLinkTitle(id)
            },
            icon: link.icon,
            kind: .action({ menuContext in
                menuContext.openTelegramLink(url)
            }),
            label: { _ in
                return username
            }
        ))
    }
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.about.privacy",
        section: .aboutLinks,
        order: 900,
        title: { GGStrings.Menu.About.privacyPolicy },
        icon: .bundle("Chat/Context Menu/Info"),
        kind: .action({ menuContext in
            menuContext.context.sharedContext.applicationBindings.openUrl(ggPrivacyPolicyUrl)
        })
    ))
    GGMenuRegistry.register(GGMenuRow(
        id: "menu.about.source",
        section: .aboutLicense,
        order: 100,
        title: { GGStrings.Menu.About.sourceCode },
        icon: .bundle("Chat/Context Menu/Browser"),
        kind: .action({ menuContext in
            menuContext.context.sharedContext.applicationBindings.openUrl(ggSourceCodeUrl)
        })
    ))
}

/// Ghostgram's languages (owner's decision: en, ru, uk, ar). Names are resolved at display time,
/// so registering the row at launch does not parse every string table.
private let ggMenuLanguageCodes = ["en", "ru", "uk", "ar"]

private func ggLanguageOptions() -> [GGMenuChoiceOption] {
    var options: [GGMenuChoiceOption] = [GGMenuChoiceOption(value: "", title: { GGStrings.Core.Language.followTelegram })]
    for code in ggMenuLanguageCodes {
        options.append(GGMenuChoiceOption(value: code, title: {
            return GGLocalization.shared.availableLanguages.first(where: { $0.code == code })?.nativeName ?? code
        }))
    }
    return options
}

// MARK: - Export

/// The export goes to a temporary file that is removed when the share sheet closes; the file is
/// written off the main thread.
private func ggExportSettings(menuContext: GGMenuContext) {
    let store = GGSettingsStore.shared
    let data = store.exportData(accounts: store.registeredAccounts)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd-HHmm"
    let fileName = "spygram-settings-\(formatter.string(from: Date())).json"

    Queue.concurrentDefaultQueue().async {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ghostgram-export", isDirectory: true)
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: directory)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(fileName)
        let written = (try? data.write(to: url, options: .atomic)) != nil
        Queue.mainQueue().async {
            guard written else {
                menuContext.presentToast(GGStrings.Menu.Settings.exportFailed)
                return
            }
            let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            activityController.completionWithItemsHandler = { _, _, _, _ in
                Queue.concurrentDefaultQueue().async {
                    try? FileManager.default.removeItem(at: directory)
                }
            }
            menuContext.presentNative(activityController)
        }
    }
}

/// The Keychain backup is the same export document as the file export. It lives on the device
/// across app reinstalls, so the import row can feed it through the normal diff screen.
private func ggExportSettingsToKeychain(menuContext: GGMenuContext) {
    let presentationData = menuContext.presentationData
    menuContext.present(textAlertController(context: menuContext.context, title: GGStrings.Menu.Settings.keychainExportConfirmTitle, text: GGStrings.Menu.Settings.keychainExportConfirmText, actions: [
        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
        TextAlertAction(type: .genericAction, title: GGStrings.Menu.Settings.keychainExportSettings, action: {
            let store = GGSettingsStore.shared
            let data = store.exportData(accounts: store.registeredAccounts)
            Queue.concurrentDefaultQueue().async {
                let saved = GGSettingsKeychain.save(data)
                Queue.mainQueue().async {
                    menuContext.presentToast(saved ? GGStrings.Menu.Settings.keychainExportDone : GGStrings.Menu.Settings.keychainExportFailed)
                    if saved {
                        menuContext.refresh()
                    }
                }
            }
        })
    ]))
}

private func ggImportSettingsFromKeychain(menuContext: GGMenuContext) {
    Queue.concurrentDefaultQueue().async {
        let data = GGSettingsKeychain.load()
        Queue.mainQueue().async {
            guard let data else {
                menuContext.presentToast(GGStrings.Menu.Settings.keychainImportMissing)
                return
            }
            let presentationData = menuContext.presentationData
            menuContext.present(textAlertController(context: menuContext.context, title: GGStrings.Menu.Settings.keychainImportConfirmTitle, text: GGStrings.Menu.Settings.keychainImportConfirmText, actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .genericAction, title: GGStrings.Menu.Settings.keychainImportSettings, action: {
                    ggPreviewImport(data: data, menuContext: menuContext)
                })
            ]))
        }
    }
}

func ggKeychainDateText(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: GGLocalization.shared.languageCode)
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter.string(from: date)
}

/// The trailing label of the Keychain rows: the date of the last backup, so the pair reads
/// as a single state instead of two actions.
private func ggKeychainSavedLabel() -> String? {
    guard let savedAt = GGSettingsKeychain.savedAt() else {
        return nil
    }
    return ggKeychainDateText(savedAt)
}

func ggKeychainSizeText(_ count: Int) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useKB, .useMB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: Int64(count))
}

// MARK: - Import

/// `UIDocumentPickerViewController` holds its delegate weakly; this one keeps itself alive until a callback.
private final class GGDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
    private let completion: (URL?) -> Void
    private var lifetime: GGDocumentPickerDelegate?

    init(completion: @escaping (URL?) -> Void) {
        self.completion = completion
        super.init()
        self.lifetime = self
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        self.completion(urls.first)
        self.lifetime = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        self.completion(nil)
        self.lifetime = nil
    }
}

private func ggPickSettingsFile(menuContext: GGMenuContext) {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.json, UTType.data], asCopy: true)
    picker.allowsMultipleSelection = false
    let delegate = GGDocumentPickerDelegate(completion: { url in
        guard let url else {
            return
        }
        // The picked copy lives in our tmp/Inbox: read it off the main thread and delete it right away.
        Queue.concurrentDefaultQueue().async {
            var data: Data?
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
            if size > 0 && size <= ggImportMaximumFileSize {
                data = try? Data(contentsOf: url)
            }
            try? FileManager.default.removeItem(at: url)
            Queue.mainQueue().async {
                ggPreviewImport(data: data, menuContext: menuContext)
            }
        }
    })
    picker.delegate = delegate
    menuContext.presentNative(picker)
}

private func ggPreviewImport(data: Data?, menuContext: GGMenuContext) {
    guard let data else {
        menuContext.presentToast(GGSettingsImportError.invalidFormat.localizedText)
        return
    }
    let diff: GGSettingsImportDiff
    do {
        diff = try GGSettingsStore.shared.importPreview(data)
    } catch let error as GGSettingsImportError {
        menuContext.presentToast(error.localizedText)
        return
    } catch {
        menuContext.presentToast(GGSettingsImportError.invalidFormat.localizedText)
        return
    }
    if diff.isEmpty {
        menuContext.presentToast(GGStrings.Menu.Settings.importNoChanges)
        return
    }
    menuContext.push(ggMakeImportDiffController(diff: diff, menuContext: menuContext))
}

/// Compact JSON of a value → what a person reads.
private func ggImportValueText(_ json: String) -> String {
    switch json {
    case "true":
        return GGStrings.Menu.Settings.valueOn
    case "false":
        return GGStrings.Menu.Settings.valueOff
    case "null", "":
        return "—"
    default:
        break
    }
    var text = json
    if text.count >= 2 && text.hasPrefix("\"") && text.hasSuffix("\"") {
        text = String(text.dropFirst().dropLast())
    }
    if text.count > 48 {
        text = String(text.prefix(47)) + "…"
    }
    return text
}

private enum GGImportDiffEntry: ItemListNodeEntry {
    case header(text: String, section: ItemListSectionId, order: Int)
    case change(title: String, detail: String, section: ItemListSectionId, order: Int)
    case notes(text: String, section: ItemListSectionId, order: Int)
    case apply(title: String, section: ItemListSectionId, order: Int)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .change(_, _, section, _), let .notes(_, section, _), let .apply(_, section, _):
            return section
        }
    }

    var stableId: Int {
        switch self {
        case let .header(_, _, order), let .change(_, _, _, order), let .notes(_, _, order), let .apply(_, _, order):
            return order
        }
    }

    static func <(lhs: GGImportDiffEntry, rhs: GGImportDiffEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let apply = arguments as! () -> Void
        switch self {
        case let .header(text, _, _):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text.uppercased(), sectionId: self.section)
        case let .change(title, detail, _, _):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", labelStyle: .text, additionalDetailLabel: detail, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case let .notes(text, _, _):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .apply(title, _, _):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .center, sectionId: self.section, style: .blocks, action: {
                apply()
            })
        }
    }
}

private func ggMakeImportDiffController(diff: GGSettingsImportDiff, menuContext: GGMenuContext) -> ViewController {
    let context = menuContext.context
    var dismissImpl: (() -> Void)?
    let apply: () -> Void = {
        GGSettingsStore.shared.applyImport(diff)
        dismissImpl?()
        menuContext.presentToast(GGStrings.Menu.Settings.importDone)
    }

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, GGLocalization.shared.languageCodeSignal)
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, () -> Void)) in
        let storage = GGMenuStorage.shared
        let changeTitle: (String) -> String = { key in
            var title = key
            if let row = storage.row(forSettingKey: key) {
                title = row.title()
                // A child of «Скрыть в сообщениях» is «Время» on its own: name its group too.
                if let groupId = storage.groupByChildId[row.id], let group = storage.rowsById[groupId] {
                    title = group.title() + " › " + title
                }
            }
            return title
        }
        let accountChanges = diff.changes.filter { $0.scope == .account }
        let generalChanges = diff.changes.filter { $0.scope != .account }
        var entries: [GGImportDiffEntry] = []
        var order = 0
        var section: ItemListSectionId = 0
        if !accountChanges.isEmpty {
            entries.append(.header(text: "\(GGStrings.Menu.Settings.scopeAccount) · \(accountChanges.count)", section: section, order: order))
            order += 1
            for change in accountChanges {
                entries.append(.change(title: changeTitle(change.key), detail: "\(ggImportValueText(change.oldValue)) → \(ggImportValueText(change.newValue))", section: section, order: order))
                order += 1
            }
            section += 1
        }
        if !generalChanges.isEmpty {
            entries.append(.header(text: "\(GGStrings.Menu.Settings.importGeneral) · \(generalChanges.count)", section: section, order: order))
            order += 1
            for change in generalChanges {
                entries.append(.change(title: changeTitle(change.key), detail: "\(ggImportValueText(change.oldValue)) → \(ggImportValueText(change.newValue))", section: section, order: order))
                order += 1
            }
            section += 1
        }
        var notes: [String] = []
        if !diff.skippedKeys.isEmpty {
            notes.append(GGStrings.Menu.Settings.importSkipped(count: diff.skippedKeys.count))
        }
        if !diff.unknownKeys.isEmpty {
            notes.append(GGStrings.Menu.Settings.importUnknown(count: diff.unknownKeys.count))
        }
        if !diff.unmatchedAccounts.isEmpty {
            notes.append(GGStrings.Menu.Settings.importUnmatchedAccounts(count: diff.unmatchedAccounts.count))
        }
        if !notes.isEmpty {
            entries.append(.notes(text: notes.joined(separator: "\n"), section: section, order: order))
            order += 1
            section += 1
        }
        entries.append(.apply(title: GGStrings.Menu.Settings.importApply, section: section, order: order))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(GGStrings.Menu.Settings.importTitle), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back), animateChanges: false)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, apply))
    }

    let controller = ItemListController(context: context, state: signal)
    dismissImpl = { [weak controller] in
        if let navigationController = controller?.navigationController as? NavigationController {
            let _ = navigationController.popViewController(animated: true)
        }
    }
    return controller
}

// MARK: - Diagnostics

/// Diagnostic log (GGDiag): copy it to the clipboard, read it on screen or clear it.
private func ggShowDiagMenu(menuContext: GGMenuContext) {
    GGDiag.log("PICK", "menu.diag tapped")
    let size = GGDiag.byteCount()
    let alert = UIAlertController(
        title: GGStrings.Menu.Settings.diagShowTitle,
        message: size > 0 ? "\(size) \(GGStrings.Menu.Settings.diagBytes)" : GGStrings.Menu.Settings.diagEmpty,
        preferredStyle: .actionSheet
    )
    if size > 0 {
        alert.addAction(UIAlertAction(title: GGStrings.Menu.Settings.diagCopy, style: .default, handler: { _ in
            let text = GGDiag.readTail(maxBytes: 400_000)
            UIPasteboard.general.string = text
            GGDiag.log("PICK", "diag copied \(text.utf8.count) bytes")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: {
                menuContext.presentToast(GGStrings.Menu.Settings.diagCopied)
            })
        }))
        alert.addAction(UIAlertAction(title: GGStrings.Menu.Settings.diagShow, style: .default, handler: { _ in
            let text = GGDiag.readTail(maxBytes: 400_000)
            let controller = GGDiagLogViewController(text: text, closeTitle: menuContext.presentationData.strings.Common_Done)
            menuContext.presentNative(UINavigationController(rootViewController: controller))
        }))
        alert.addAction(UIAlertAction(title: GGStrings.Menu.Settings.diagClear, style: .destructive, handler: { _ in
            GGDiag.clear()
            GGDiag.log("PICK", "diag cleared")
            menuContext.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: {
                menuContext.presentToast(GGStrings.Menu.Settings.diagCleared)
            })
        }))
    }
    alert.addAction(UIAlertAction(title: menuContext.presentationData.strings.Common_Cancel, style: .cancel, handler: nil))
    menuContext.presentNative(alert)
}

private final class GGDiagLogViewController: UIViewController {
    private let text: String
    private let closeTitle: String

    init(text: String, closeTitle: String) {
        self.text = text
        self.closeTitle = closeTitle
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = GGStrings.Menu.Settings.diagShowTitle
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.closeTitle, style: .done, target: self, action: #selector(self.ggClose))
        self.view.backgroundColor = UIColor { traits in
            return traits.userInterfaceStyle == .dark ? UIColor(white: 0.08, alpha: 1.0) : UIColor(white: 0.97, alpha: 1.0)
        }
        let textView = UITextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.alwaysBounceVertical = true
        textView.font = UIFont.monospacedSystemFont(ofSize: 11.0, weight: .regular)
        textView.textColor = UIColor { traits in
            return traits.userInterfaceStyle == .dark ? UIColor(white: 0.9, alpha: 1.0) : UIColor(white: 0.1, alpha: 1.0)
        }
        textView.backgroundColor = .clear
        textView.text = self.text
        textView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.leadingAnchor, constant: 12.0),
            textView.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor, constant: -12.0),
            textView.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 8.0),
            textView.bottomAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.bottomAnchor)
        ])
    }

    @objc private func ggClose() {
        self.dismiss(animated: true, completion: nil)
    }
}

// MARK: - Reset

private func ggConfirmResetAll(menuContext: GGMenuContext) {
    let presentationData = menuContext.presentationData
    menuContext.present(textAlertController(context: menuContext.context, title: GGStrings.Menu.Settings.resetTitle, text: GGStrings.Menu.Settings.resetText, actions: [
        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
        TextAlertAction(type: .destructiveAction, title: GGStrings.Menu.Settings.resetConfirm, action: {
            let store = GGSettingsStore.shared
            store.resetAll(accounts: store.registeredAccounts)
            menuContext.presentToast(GGStrings.Menu.Settings.resetDone)
        })
    ]))
}
