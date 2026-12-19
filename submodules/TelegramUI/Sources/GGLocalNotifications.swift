import Foundation
import UIKit
import CoreText
import Intents
import UserNotifications
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import AccountContext
import GGFeaturesShared
import AvatarPlaceholderColors

// GHOST: local notifications for builds without APNs (e.g. re-signed / sideloaded IPAs).
// Such a build never receives `didRegisterForRemoteNotificationsWithDeviceToken`, so incoming
// messages are posted locally while the app is not active.
public enum GGLocalNotifications {
    public static let markerKey = "ggLocalNotification"

    /// GHOST: these builds are sideloaded and the server's pushes target the official bundle id,
    /// so local notifications are always the delivery path. Do not disable them just because
    /// APNs returned a device token: token registration can succeed while no push ever arrives.
    public static var isEnabled: Bool {
        return true
    }

    /// Posts a local notification for new incoming messages. Call on the main thread.
    public static func present(accountContext: AccountContext, presentationData: PresentationData, messages: [EngineRawMessage], threadData: EngineMessageHistoryThreadData?) {
        guard GGLocalNotifications.isEnabled, let firstMessage = messages.first else {
            return
        }
        guard let peer = messageMainPeer(EngineMessage(firstMessage)) else {
            return
        }
        let strings = presentationData.strings
        let nameDisplayOrder = presentationData.nameDisplayOrder
        let accountPeerId = accountContext.account.peerId
        let contentSettings = accountContext.currentContentSettings.with { $0 }

        // GHOST: chats whose content must not leave the chat screen get no notification at all.
        if GGContentPrivacyHooks.hidesContent(accountId: accountContext.account.id, peerId: firstMessage.id.peerId) {
            return
        }
        if firstMessage.restrictionReason(platform: "ios", contentSettings: contentSettings) != nil {
            return
        }
        if let chatPeer = firstMessage.peers[firstMessage.id.peerId] {
            if EnginePeer(chatPeer).restrictionText(platform: "ios", contentSettings: contentSettings) != nil {
                return
            }
        }
        if let forwardInfo = firstMessage.forwardInfo, forwardInfo.flags.contains(.isImported) {
            return
        }
        for media in firstMessage.media {
            if let action = media as? TelegramMediaAction {
                if case .messageAutoremoveTimeoutUpdated = action.action {
                    return
                } else if case .conferenceCall = action.action {
                    return
                }
            }
        }

        let peerTitle = peer.displayTitle(strings: strings, displayOrder: nameDisplayOrder)
        let title: String
        if case let .channel(channel) = peer, case .broadcast = channel.info {
            title = peerTitle
        } else if let author = firstMessage.author, author.id != peer.id {
            let authorTitle: String
            if author.id == accountPeerId {
                authorTitle = strings.DialogList_You
            } else {
                authorTitle = EnginePeer(author).displayTitle(strings: strings, displayOrder: nameDisplayOrder)
            }
            if case let .channel(channel) = peer, channel.isMonoForum, let linkedMonoforumId = channel.linkedMonoforumId, let mainChannel = firstMessage.peers[linkedMonoforumId] {
                if author.id == mainChannel.id {
                    title = EnginePeer(mainChannel).displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                } else {
                    title = authorTitle + "@" + EnginePeer(mainChannel).displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                }
            } else if let threadData = threadData {
                title = "\(authorTitle) → \(threadData.info.title)"
            } else {
                title = authorTitle + "@" + peerTitle
            }
        } else if let threadData = threadData {
            title = "\(threadData.info.title) (\(peerTitle))"
        } else {
            title = peerTitle
        }

        let body: String
        if firstMessage.id.peerId.namespace == Namespaces.Peer.SecretChat {
            body = strings.PUSH_ENCRYPTED_MESSAGE("").string
        } else if messages.count == 1 {
            let (textString, _, _) = descriptionStringForMessage(contentSettings: contentSettings, message: EngineMessage(firstMessage), strings: strings, nameDisplayOrder: nameDisplayOrder, dateTimeFormat: presentationData.dateTimeFormat, accountPeerId: accountPeerId)
            body = textString.string
        } else {
            body = strings.PUSH_MESSAGES_TEXT(Int32(messages.count))
        }

        var isMuted = firstMessage.attributes.contains(where: { attribute in
            if let attribute = attribute as? NotificationInfoMessageAttribute {
                return attribute.flags.contains(.muted)
            }
            return false
        })
        // GHOST: «Закреплённые» / «Упоминания» delivery modes apply to local notifications too.
        if let ggMode = GGNotificationFilter.inAppDecision(message: firstMessage, accountId: accountContext.account.id) {
            if ggMode == .disabled {
                return
            } else if ggMode == .silent {
                isMuted = true
            }
        }

        let identifier = "gg-\(accountContext.account.id.int64)-\(firstMessage.id.peerId.toInt64())-\(firstMessage.id.namespace)-\(firstMessage.id.id)"
        let conversationKey = "gg:\(accountContext.account.id.int64):\(firstMessage.id.peerId.toInt64())" + (firstMessage.threadId.map { ":\($0)" } ?? "")
        let sender: EnginePeer
        if case let .channel(channel) = peer, case .broadcast = channel.info {
            sender = peer
        } else if let author = firstMessage.author, author.id != peer.id {
            sender = EnginePeer(author)
        } else {
            sender = peer
        }
        var senderName = sender.displayTitle(strings: strings, displayOrder: nameDisplayOrder)
        if let threadData {
            senderName = "\(threadData.info.title) (\(senderName))"
        }

        let post: (String?) -> Void = { accountName in
            let content = UNMutableNotificationContent()
            content.title = GGLocalNotifications.decoratedName(title, accountName: accountName, silent: isMuted)
            content.body = body
            content.sound = isMuted ? nil : .default
            content.threadIdentifier = conversationKey
            // "c" makes the tap handler parse the message id and open the chat at that message.
            content.categoryIdentifier = "c"

            var notificationContent: UNMutableNotificationContent = content
            if #available(iOS 15.0, *), let image = GGLocalNotifications.peerAvatarImage(accountContext: accountContext, peer: sender) {
                let displayedSenderName = GGLocalNotifications.decoratedName(senderName, accountName: accountName, silent: isMuted)
                var nameComponents = PersonNameComponents()
                nameComponents.nickname = displayedSenderName
                let senderPerson = INPerson(
                    personHandle: INPersonHandle(value: "\(sender.id.toInt64())", type: .unknown),
                    nameComponents: nameComponents,
                    displayName: displayedSenderName,
                    image: image,
                    contactIdentifier: nil,
                    customIdentifier: "\(sender.id.toInt64())",
                    isMe: false,
                    suggestionType: .none
                )
                let mePerson = INPerson(
                    personHandle: INPersonHandle(value: "0", type: .unknown),
                    nameComponents: nil,
                    displayName: nil,
                    image: nil,
                    contactIdentifier: nil,
                    customIdentifier: nil,
                    isMe: true,
                    suggestionType: .none
                )
                let intent = INSendMessageIntent(
                    recipients: [mePerson],
                    outgoingMessageType: .outgoingMessageText,
                    content: body,
                    speakableGroupName: INSpeakableString(spokenPhrase: displayedSenderName),
                    conversationIdentifier: conversationKey,
                    serviceName: nil,
                    sender: senderPerson,
                    attachments: nil
                )
                intent.setImage(image, forParameterNamed: \.sender)
                let interaction = INInteraction(intent: intent, response: nil)
                interaction.direction = .incoming
                interaction.donate(completion: nil)
                do {
                    let updated = try content.updating(from: intent)
                    if let mutableContent = updated.mutableCopy() as? UNMutableNotificationContent {
                        notificationContent = mutableContent
                    }
                } catch {
                }
            }

            notificationContent.body = body
            notificationContent.sound = isMuted ? nil : .default
            notificationContent.threadIdentifier = conversationKey
            notificationContent.categoryIdentifier = "c"
            var userInfo: [AnyHashable: Any] = [
                "accountId": accountContext.account.id.int64,
                "peerId": firstMessage.id.peerId.toInt64(),
                "messageId.namespace": firstMessage.id.namespace,
                "messageId.id": firstMessage.id.id,
                GGLocalNotifications.markerKey: true
            ]
            if let threadId = firstMessage.threadId {
                userInfo["threadId"] = threadId
            }
            notificationContent.userInfo = userInfo

            let request = UNNotificationRequest(identifier: identifier, content: notificationContent, trigger: nil)
            UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
        }

        if GGLocalNotifications.shouldNameRecipientAccount(accountContext: accountContext) {
            let _ = (accountContext.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: accountContext.account.peerId))
            |> deliverOnMainQueue).start(next: { accountPeer in
                guard let accountPeer else {
                    post(nil)
                    return
                }
                let addressName = accountPeer.addressName
                if let addressName, !addressName.isEmpty {
                    post(addressName)
                } else {
                    let accountTitle = accountPeer.debugDisplayTitle
                    post(accountTitle.isEmpty ? nil : accountTitle)
                }
            })
        } else {
            post(nil)
        }
    }

    private static func shouldNameRecipientAccount(accountContext: AccountContext) -> Bool {
        if GGExtrasPolicy.hidesRecipientAccountInNotifications {
            return false
        }
        let records = accountContext.sharedContext.accountManager._internalAccountRecordsSync().records
        let accountCount = records.filter { record in
            return !record.attributes.contains(where: { attribute in
                if case .loggedOut = attribute {
                    return true
                }
                return false
            })
        }.count
        return accountCount > 1
    }

    private static func decoratedName(_ name: String, accountName: String?, silent: Bool) -> String {
        var result = name
        if let accountName {
            let isRightToLeft = firstLetterIsRightToLeft(name) ?? firstLetterIsRightToLeft(accountName) ?? false
            result += isRightToLeft ? " ← \(accountName)" : " → \(accountName)"
        }
        if silent {
            result += " 🔕"
        }
        return result
    }

    private static func firstLetterIsRightToLeft(_ string: String) -> Bool? {
        for scalar in string.unicodeScalars {
            switch scalar.value {
            case 0x200F, 0x061C:
                return true
            case 0x200E:
                return false
            default:
                break
            }
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
                switch scalar.value {
                case 0x0590 ... 0x08FF, 0xFB1D ... 0xFDFF, 0xFE70 ... 0xFEFF, 0x10800 ... 0x10FFF, 0x1E800 ... 0x1EFFF:
                    return true
                default:
                    return false
                }
            default:
                continue
            }
        }
        return nil
    }

    private static func peerAvatarImage(accountContext: AccountContext, peer: EnginePeer) -> INImage? {
        let size = CGSize(width: 50.0, height: 50.0)
        if let representation = smallestImageRepresentation(peer.profileImageRepresentations),
           let path = accountContext.engine.resources.completedResourcePath(id: EngineMediaResource(representation.resource).id),
           let image = UIImage(contentsOfFile: path),
           let rounded = roundAvatarImage(image, size: size),
           let data = rounded.pngData() {
            return INImage(imageData: data)
        }
        if let letters = lettersAvatarImage(peer: peer, size: size), let data = letters.pngData() {
            return INImage(imageData: data)
        }
        return nil
    }

    private static func roundAvatarImage(_ image: UIImage, size: CGSize) -> UIImage? {
        UIGraphicsBeginImageContextWithOptions(size, false, 0.0)
        guard let context = UIGraphicsGetCurrentContext() else {
            return nil
        }
        context.beginPath()
        context.addEllipse(in: CGRect(origin: CGPoint(), size: size))
        context.clip()
        image.draw(in: CGRect(origin: CGPoint(), size: size))
        let result = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return result
    }

    private static func lettersAvatarImage(peer: EnginePeer, size: CGSize) -> UIImage? {
        UIGraphicsBeginImageContextWithOptions(size, false, 2.0)
        guard let context = UIGraphicsGetCurrentContext() else {
            return nil
        }
        context.beginPath()
        context.addEllipse(in: CGRect(origin: CGPoint(), size: size))
        context.clip()

        let gradientIndex = avatarPlaceholderGradientIndex(peerId: peer.id, nameColor: peer.nameColor, presetMainColor: nil)
        let colors = avatarPlaceholderColors(gradientIndex: gradientIndex).map(\.cgColor) as NSArray
        var locations: [CGFloat] = [1.0, 0.0]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: &locations) {
            context.drawLinearGradient(gradient, start: CGPoint(), end: CGPoint(x: 0.0, y: size.height), options: CGGradientDrawingOptions())
        }

        let letters = peer.displayLetters
        let string = letters.count == 0 ? "" : (letters[0] + (letters.count == 1 ? "" : letters[1]))
        let attributedString = NSAttributedString(string: string, attributes: [
            NSAttributedString.Key.font: UIFont.systemFont(ofSize: 20.0),
            NSAttributedString.Key.foregroundColor: UIColor.white
        ])
        let line = CTLineCreateWithAttributedString(attributedString)
        let lineBounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let lineOrigin = CGPoint(
            x: floor(-lineBounds.origin.x + (size.width - lineBounds.size.width) / 2.0),
            y: floor(-lineBounds.origin.y + (size.height - lineBounds.size.height) / 2.0)
        )
        context.translateBy(x: size.width / 2.0, y: size.height / 2.0)
        context.scaleBy(x: 1.0, y: -1.0)
        context.translateBy(x: -size.width / 2.0, y: -size.height / 2.0)
        context.translateBy(x: lineOrigin.x, y: lineOrigin.y)
        CTLineDraw(line, context)
        context.translateBy(x: -lineOrigin.x, y: -lineOrigin.y)

        let image = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return image
    }
}
