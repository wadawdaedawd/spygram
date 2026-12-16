import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext

/// GHOST: posts local notifications for every logged-in account, not only the one on screen.
/// The primary account still owns the in-app banners while the app is active; this observer
/// posts a system notification only for the other accounts in that state, and for every
/// account while the app is in the background.
final class GGSharedAccountLocalNotifications {
    private let sharedContext: SharedAccountContext
    private var primaryAccountId: AccountRecordId?
    private var subscriptions: [AccountRecordId: Disposable] = [:]
    private var subscribedContexts: [AccountRecordId: AccountContext] = [:]
    private let accountsDisposable = MetaDisposable()
    
    init(sharedContext: SharedAccountContext) {
        self.sharedContext = sharedContext
        self.accountsDisposable.set((sharedContext.activeAccountContexts
        |> deliverOnMainQueue).start(next: { [weak self] primary, accounts, _ in
            guard let self else {
                return
            }
            self.primaryAccountId = primary?.account.id
            self.updateSubscriptions(accounts: accounts)
        }))
    }
    
    deinit {
        self.accountsDisposable.dispose()
        for disposable in self.subscriptions.values {
            disposable.dispose()
        }
    }
    
    private func updateSubscriptions(accounts: [(AccountRecordId, AccountContext, Int32)]) {
        let currentIds = Set(accounts.map { $0.0 })
        let removedIds = self.subscriptions.keys.filter { !currentIds.contains($0) }
        for id in removedIds {
            self.subscriptions.removeValue(forKey: id)?.dispose()
            self.subscribedContexts.removeValue(forKey: id)
        }
        for (id, context, _) in accounts {
            if let existing = self.subscribedContexts[id], (existing as AnyObject) === (context as AnyObject) {
                continue
            }
            self.subscriptions[id]?.dispose()
            self.subscriptions[id] = self.subscribe(context: context)
            self.subscribedContexts[id] = context
        }
    }
    
    private func subscribe(context: AccountContext) -> Disposable {
        let engine = context.engine
        return (context.account.stateManager.notificationMessages
        |> mapToSignal { messageList in
            return engine.data.get(EngineDataMap(
                messageList.compactMap { item -> TelegramEngine.EngineData.Item.Messages.ChatListIndex? in
                    if let message = item.0.first {
                        return TelegramEngine.EngineData.Item.Messages.ChatListIndex(id: message.id.peerId)
                    } else {
                        return nil
                    }
                }
            ))
            |> map { chatListIndexMap in
                return messageList.filter { item in
                    guard let message = item.0.first else {
                        return false
                    }
                    if let maybeChatListIndex = chatListIndexMap[message.id.peerId], maybeChatListIndex != nil {
                        return true
                    } else {
                        return false
                    }
                }
            }
        }
        |> deliverOn(Queue.mainQueue())).start(next: { [weak self] messageList in
            guard let self, GGLocalNotifications.isEnabled else {
                return
            }
            if messageList.isEmpty {
                return
            }
            guard let (messages, _, notify, threadData) = messageList.last else {
                return
            }
            if !notify {
                return
            }
            if UIApplication.shared.applicationState == .active {
                guard let primaryAccountId = self.primaryAccountId, primaryAccountId != context.account.id else {
                    return
                }
            }
            let presentationData = self.sharedContext.currentPresentationData.with { $0 }
            GGLocalNotifications.present(accountContext: context, presentationData: presentationData, messages: messages, threadData: threadData)
        })
    }
}
