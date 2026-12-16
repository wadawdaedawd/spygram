import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import PresentationDataUtils
import AlertUI
import LocalizedPeerData
import GGCore
import GGHooks
import GGFeaturesShared

/// «Следы»: what gives you away besides ghost mode itself.
///
/// - «Скрыть свой номер в Настройках» — the number is decided at every display (Settings header and
///   row, own profile), so the switch applies at once, without a restart, and has one place.
/// - «Подтверждать звонки» — a question before an outgoing call (point `GGCallHooks.outgoingCall`,
///   request R1).
/// - «Предупреждать перед историей» — before stories open, and only when the view would really be
///   sent (ghost mode does not keep it); the stories wait and nothing is marked as seen until the
///   answer (point `GGStoryHooks.openGate`, request R2).
enum GGGhostTraces {
    static func register() {
        // Ahead of a replaced (fake) number: hiding wins.
        GGPeerInfoHooks.displayedPhoneNumber.register({ request in
            if request.isAccountPeer && GGGhostSettings.hidePhoneInSettings.value {
                return .hidden
            }
            return nil
        }, order: -100)

        GGCallHooks.outgoingCall.register({ request, proceed in
            if !GGGhostSettings.confirmCalls.value {
                return false
            }
            GGGhostTraces.confirmCall(request, proceed: proceed)
            return true
        }, order: 100)

        GGStoryHooks.openGate.register({ request, completion in
            if !GGGhostSettings.warnBeforeStories.value {
                return false
            }
            if let peerId = request.peerId, GGGhostPolicy.hides(.storyViews, peerId: peerId, account: request.context.account.id.gg) {
                // Ghost mode keeps the view: nothing to warn about.
                return false
            }
            GGGhostTraces.warnBeforeStories(request, completion: completion)
            return true
        }, order: 100)
    }

    @discardableResult
    private static func confirmCall(_ request: GGOutgoingCallRequest, proceed: @escaping () -> Void) -> Bool {
        let context = request.context
        // Asked at once, synchronously, with no peer lookup in between: the lookup is asynchronous,
        // and a call that waits for it never reaches the call manager (the alert swallowed outgoing
        // calls, 2026-12-16). The dialog therefore names no peer: "Позвонить" / "Call".
        guard let window = context.sharedContext.mainWindow else {
            // Never swallow a call just because there is no window to ask in.
            proceed()
            return true
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        window.present(textAlertController(context: context, title: nil, text: GGStrings.GhostMode.Call.call, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: GGStrings.GhostMode.Call.call, action: {
                proceed()
            })
        ]), on: .root)
        return true
    }

    private static func warnBeforeStories(_ request: GGStoryOpenRequest, completion: @escaping (Bool) -> Void) {
        let context = request.context
        let alert = textAlertController(context: context, title: GGStrings.GhostMode.Stories.warnTitle, text: GGStrings.GhostMode.Stories.warnText, actions: [
            TextAlertAction(type: .genericAction, title: GGStrings.GhostMode.Stories.close, action: {
                completion(false)
            }),
            TextAlertAction(type: .defaultAction, title: GGStrings.GhostMode.Stories.watch, action: {
                completion(true)
            })
        ], dismissOnOutsideTap: false)
        if let controller = request.controller {
            controller.present(alert, in: .window(.root))
        } else {
            context.sharedContext.mainWindow?.present(alert, on: .root)
        }
    }
}
