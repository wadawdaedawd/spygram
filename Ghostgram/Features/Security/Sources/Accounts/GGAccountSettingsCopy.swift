import Foundation
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import LocalizedPeerData
import GGCore
import GGSettingsUI
import GGFeaturesShared

/// «Настройки по аккаунтам» on top of GGCore's scopes. Which settings follow the account is decided
/// once, where each setting is declared (ghost mode, exceptions, delayed sending, chat lists of
/// «Безопасность» … are per account; everything else is shared) — there is no mode that copies the
/// whole key-value store around on every switch any more. What the user can do here is take another account's
/// own settings into this one, in one write, through the same export → preview → apply path as
/// «Настройки Ghostgram» (secrets are never part of it).
///
/// Folder-bound settings are left out: folder ids belong to an account, and the same id in another
/// account is some other folder (the old client's secret-folder bug).
enum GGAccountSettingsCopy {
    /// Account-scoped keys of `source` written into `target`. Returns how many values changed.
    /// The logic lives in `GGSettingsStore` (the auto-copy on a fresh account uses the same path).
    static func copy(from source: GGAccountID, to target: GGAccountID) -> Int {
        return GGSettingsStore.shared.copyAccountSettings(from: source, to: target)
    }

    /// The menu action: pick the account to copy from, confirm, copy.
    static func present(_ menuContext: GGMenuContext) {
        let context = menuContext.context
        let target = context.account.id.gg
        let _ = (context.sharedContext.activeAccountsWithInfo
        |> take(1)
        |> deliverOnMainQueue).start(next: { _, accounts in
            let others = accounts.filter { $0.account.id != context.account.id }
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            if others.isEmpty {
                menuContext.presentToast(GGStrings.Security.AccountSettings.noOtherAccounts)
                return
            }
            let actionSheet = ActionSheetController(presentationData: presentationData)
            var items: [ActionSheetItem] = [ActionSheetTextItem(title: GGStrings.Security.AccountSettings.copyPickerTitle)]
            for info in others {
                let name = info.peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
                let source = info.account.id.gg
                items.append(ActionSheetButtonItem(title: name, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    let alert = textAlertController(context: context, title: GGStrings.Security.AccountSettings.copyConfirmTitle, text: GGStrings.Security.AccountSettings.copyConfirmText(name: name), actions: [
                        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                        TextAlertAction(type: .defaultAction, title: GGStrings.Security.AccountSettings.copyConfirmAction, action: {
                            let changed = GGAccountSettingsCopy.copy(from: source, to: target)
                            menuContext.presentToast(GGStrings.Security.AccountSettings.copied(count: changed))
                        })
                    ])
                    menuContext.present(alert)
                }))
            }
            actionSheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })])
            ])
            menuContext.present(actionSheet)
        })
    }
}
