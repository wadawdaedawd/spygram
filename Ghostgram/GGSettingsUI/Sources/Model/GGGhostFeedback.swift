import Foundation
import UIKit
import Display
import AccountContext
import UndoUI

/// Confirmation for the ghost-mode switch wherever it is flipped: a short toast at the bottom
/// (like every other Ghostgram toggle) and a light haptic.
public enum GGGhostFeedback {
    public static func toast(text: String, context: AccountContext) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in
            return false
        }), on: .root)
    }

    public static func haptic() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }
}
