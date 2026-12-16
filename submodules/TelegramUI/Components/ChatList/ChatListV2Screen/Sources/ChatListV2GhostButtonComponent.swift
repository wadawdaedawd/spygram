import Foundation
import UIKit
import Display
import SwiftSignalKit
import ComponentFlow
import AppBundle
import TelegramPresentationData
import NavigationBarComponent
import GGCore
import GGFeaturesShared

/// The chat list's ghost switch. It follows the global setting itself (so the header need not be
/// rebuilt on every toggle) and bounces briefly when the mode changes.
final class ChatListV2GhostButtonComponent: Component {
    typealias EnvironmentType = NavigationButtonEnvironment

    let account: GGAccountID
    let theme: PresentationTheme

    init(account: GGAccountID, theme: PresentationTheme) {
        self.account = account
        self.theme = theme
    }

    static func == (lhs: ChatListV2GhostButtonComponent, rhs: ChatListV2GhostButtonComponent) -> Bool {
        return lhs.account == rhs.account && lhs.theme === rhs.theme
    }

    final class View: UIView {
        private let imageView = UIImageView()
        private var account: GGAccountID?
        private var theme: PresentationTheme?
        private var disposable: Disposable?
        private var isOn = false
        private var didApplyInitialState = false
        private var usesFilledImage: Bool?

        override init(frame: CGRect) {
            super.init(frame: frame)
            self.imageView.contentMode = .scaleAspectFit
            self.updateImage()
            self.addSubview(self.imageView)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            self.imageView.frame = CGRect(x: (self.bounds.width - 30.0) / 2.0, y: (self.bounds.height - 30.0) / 2.0, width: 30.0, height: 30.0)
        }

        func update(component: ChatListV2GhostButtonComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<NavigationButtonEnvironment>, transition: ComponentTransition) -> CGSize {
            if self.account != component.account {
                self.account = component.account
                self.disposable?.dispose()
                self.disposable = (GGGhostSettings.isEnabled.signal(for: component.account) |> deliverOnMainQueue).start(next: { [weak self] value in
                    self?.setIsOn(value, animated: true)
                })
            }
            self.theme = component.theme
            self.setIsOn(GGGhostPolicy.isEnabled(component.account), animated: true)

            self.setNeedsLayout()
            return CGSize(width: 44.0, height: availableSize.height)
        }

        private func setIsOn(_ value: Bool, animated: Bool) {
            let changed = self.didApplyInitialState && self.isOn != value
            self.isOn = value
            self.didApplyInitialState = true
            self.updateImage()
            if let theme = self.theme {
                let navigationBar = theme.rootController.navigationBar
                let color = self.isOn ? navigationBar.primaryTextColor : navigationBar.primaryTextColor.withAlphaComponent(0.35)
                if animated && changed {
                    UIView.transition(with: self.imageView, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction], animations: {
                        self.imageView.tintColor = color
                    })
                } else {
                    self.imageView.tintColor = color
                }
            }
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
            let name = filled ? "GGSettingsUI/GhostFilled" : "GGSettingsUI/Ghost"
            let image = UIImage(bundleImageName: name) ?? UIImage(bundleImageName: "GGSettingsUI/Ghost")
            self.imageView.image = image?.withRenderingMode(.alwaysTemplate)
        }

        private func animateToggle() {
            self.imageView.layer.removeAnimation(forKey: "gg.ghost.bounce")
            let animation = CAKeyframeAnimation(keyPath: "transform.scale")
            animation.values = [1.0, 1.18, 0.94, 1.03, 1.0]
            animation.keyTimes = [0.0, 0.28, 0.58, 0.8, 1.0]
            animation.duration = 0.34
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.imageView.layer.add(animation, forKey: "gg.ghost.bounce")
        }
    }

    func makeView() -> View {
        return View()
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<NavigationButtonEnvironment>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}
