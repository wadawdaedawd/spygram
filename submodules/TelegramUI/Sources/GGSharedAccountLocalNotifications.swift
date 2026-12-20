import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext

private struct GGNotificationChannel: Hashable {
    let peerId: EnginePeer.Id
    let threadId: Int64?
}

typealias GGNotificationBatch<Group> = [([EngineRawMessage], Group, Bool, EngineMessageHistoryThreadData?)]

// Process every batch in order. A newer event must not cancel a pending chat lookup.
func ggCheckedNotificationBatch<Group>(_ batch: GGNotificationBatch<Group>, engine: TelegramEngine, forLocalDelivery: Bool) -> Signal<GGNotificationBatch<Group>, NoError> {
    guard !batch.isEmpty else {
        return .complete()
    }
    let candidates: GGNotificationBatch<Group>
    if forLocalDelivery {
        // Keep the last eligible group in each chat/topic, preserving delivery order.
        var seen = Set<GGNotificationChannel>()
        candidates = batch.reversed().filter { item in
            guard item.2, let message = item.0.first else {
                return false
            }
            return seen.insert(GGNotificationChannel(peerId: message.id.peerId, threadId: message.threadId)).inserted
        }.reversed()
    } else {
        // In-app sound and banner handling also needs the notify flag on the last item.
        candidates = batch
    }
    if forLocalDelivery {
        // Service chats (including 777000 login codes), archived chats and chats that are not
        // in the root chat list have a nil ChatListIndex. They must still produce local
        // notifications, so do not gate local delivery on the chat list index.
        return .single(candidates)
    }
    var peerIds = Set<EnginePeer.Id>()
    let indices = candidates.compactMap { item -> TelegramEngine.EngineData.Item.Messages.ChatListIndex? in
        guard let peerId = item.0.first?.id.peerId, peerIds.insert(peerId).inserted else {
            return nil
        }
        return TelegramEngine.EngineData.Item.Messages.ChatListIndex(id: peerId)
    }
    guard !indices.isEmpty else {
        return .complete()
    }
    return engine.data.get(EngineDataMap(indices))
    |> map { chatListIndexMap in
        return candidates.filter { item in
            guard let message = item.0.first, let index = chatListIndexMap[message.id.peerId] else {
                return false
            }
            return index != nil
        }
    }
}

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
        |> mapToQueue { messageList in
            return ggCheckedNotificationBatch(messageList, engine: engine, forLocalDelivery: true)
        }
        |> deliverOn(Queue.mainQueue())).start(next: { [weak self] messageList in
            guard let self, GGLocalNotifications.isEnabled else {
                return
            }
            guard !messageList.isEmpty else {
                return
            }
            if UIApplication.shared.applicationState == .active {
                guard let primaryAccountId = self.primaryAccountId, primaryAccountId != context.account.id else {
                    return
                }
            }
            let presentationData = self.sharedContext.currentPresentationData.with { $0 }
            for (messages, _, _, threadData) in messageList {
                GGLocalNotifications.present(accountContext: context, presentationData: presentationData, messages: messages, threadData: threadData)
            }
        })
    }
}
