import Foundation
import UIKit
import Display
import SwiftSignalKit
import ComponentFlow
import AppBundle
import TelegramPresentationData
import ChatListUI
import NavigationBarComponent
import GGCore
import GGHooks
import GGFeaturesShared
import GGSettingsUI

/// The ghost switch in the Chats header, beside the compose and add-story buttons.
/// The bar owns the tap; the component only draws the icon and follows the setting.
enum GGGhostHeaderButton {
    static func register() {
        GGChatListHooks.headerRightButtons.register({ buttons, header in
            guard case .chatList = header.location else {
                return buttons
            }
            if buttons.contains(where: { $0.id == AnyHashable("gg.ghost") }) {
                return buttons
            }
            let context = header.context
            let account = context.account.id.gg
            let theme = context.sharedContext.currentPresentationData.with { $0 }.theme
            let button = NavigationBarComponent.Button(
                id: "gg.ghost",
                content: .custom(AnyComponent(GGGhostHeaderButtonComponent(account: account, theme: theme))),
                action: { _ in
                    let enabled = !GGGhostPolicy.isEnabled(account)
                    GGGhostPolicy.setGlobalEnabled(enabled, account: account)
                    GGGhostFeedback.haptic()
                    GGGhostFeedback.toast(text: enabled ? GGStrings.GhostMode.Toast.enabled : GGStrings.GhostMode.Toast.disabled, context: context)
                },
                accessibilityLabel: "Ghost Mode"
            )
            var result = buttons
            if let storyIndex = result.firstIndex(where: { $0.id == AnyHashable("story") }) {
                result.insert(button, at: storyIndex)
            } else if let composeIndex = result.firstIndex(where: { $0.id == AnyHashable("compose") }) {
                result.insert(button, at: result.index(after: composeIndex))
            } else {
                result.insert(button, at: 0)
            }
            return result
        })
    }
}

final class GGGhostHeaderButtonComponent: Component {
    typealias EnvironmentType = NavigationButtonEnvironment

    let account: GGAccountID
    let theme: PresentationTheme

    init(account: GGAccountID, theme: PresentationTheme) {
        self.account = account
        self.theme = theme
    }

    static func ==(lhs: GGGhostHeaderButtonComponent, rhs: GGGhostHeaderButtonComponent) -> Bool {
        return lhs.account == rhs.account && lhs.theme === rhs.theme
    }

    final class View: UIView {
        private let imageView = UIImageView()
        private var account: GGAccountID?
        private var theme: PresentationTheme?
        private var isOn = false
        private var didApplyInitialState = false
        private var usesFilledImage: Bool?
        private var disposable: Disposable?

        override init(frame: CGRect) {
            super.init(frame: frame)
            self.imageView.contentMode = .scaleAspectFit
            self.imageView.isUserInteractionEnabled = false
            self.addSubview(self.imageView)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        deinit {
            self.disposable?.dispose()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let side = min(30.0, min(self.bounds.width, self.bounds.height) - 8.0)
            self.imageView.frame = CGRect(
                x: floor((self.bounds.width - side) / 2.0),
                y: floor((self.bounds.height - side) / 2.0),
                width: side,
                height: side
            )
        }

        func update(component: GGGhostHeaderButtonComponent, availableSize: CGSize) -> CGSize {
            if self.account != component.account {
                self.account = component.account
                self.disposable?.dispose()
                self.disposable = (GGGhostSettings.isEnabled.signal(for: component.account) |> deliverOnMainQueue).start(next: { [weak self] value in
                    self?.setIsOn(value, animated: true)
                })
            }
            if self.theme !== component.theme || self.imageView.image == nil {
                self.theme = component.theme
                self.usesFilledImage = nil
                self.updateImage()
            }
            self.setIsOn(GGGhostPolicy.isEnabled(component.account), animated: true)
            return CGSize(width: 44.0, height: availableSize.height)
        }

        private func setIsOn(_ value: Bool, animated: Bool) {
            let changed = self.didApplyInitialState && self.isOn != value
            self.isOn = value
            self.didApplyInitialState = true
            self.updateImage()
            self.applyTint(animated: animated && changed)
            if changed {
                self.animateToggle()
            }
        }

        private func updateImage() {
            let filled = self.isOn
            if self.usesFilledImage == filled {
                return
            }
            self.usesFilledImage = filled
            let name = filled ? "GGSettingsUI/HeaderGhostFilled" : "GGSettingsUI/HeaderGhost"
            let image = UIImage(bundleImageName: name)
                ?? UIImage(bundleImageName: "GGSettingsUI/HeaderGhost")
                ?? UIImage(bundleImageName: "GGSettingsUI/Ghost")
            self.imageView.image = image?.withRenderingMode(.alwaysTemplate)
        }

        private func applyTint(animated: Bool) {
            guard let theme = self.theme else {
                return
            }
            let navigationBar = theme.rootController.navigationBar
            let color = self.isOn ? navigationBar.primaryTextColor : navigationBar.primaryTextColor.withAlphaComponent(0.35)
            if animated {
                UIView.transition(with: self.imageView, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction], animations: {
                    self.imageView.tintColor = color
                })
            } else {
                self.imageView.tintColor = color
            }
        }

        private func animateToggle() {
            let layer = self.imageView.layer
            layer.removeAnimation(forKey: "gg.ghost.bounce")
            let animation = CAKeyframeAnimation(keyPath: "transform.scale")
            animation.values = [1.0, 1.18, 0.94, 1.03, 1.0]
            animation.keyTimes = [0.0, 0.28, 0.58, 0.8, 1.0]
            animation.duration = 0.34
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(animation, forKey: "gg.ghost.bounce")
        }
    }

    func makeView() -> View {
        return View()
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<NavigationButtonEnvironment>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize)
    }
}
