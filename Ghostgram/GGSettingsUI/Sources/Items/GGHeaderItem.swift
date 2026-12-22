import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import GGCore

/// Root header: a compact neutral card with the Spygram ghost, name, version and a short status line.
/// Kept non-interactive so it never competes with the list's scrolling.
final class GGHeaderItem: ListViewItem, ItemListItem {
    let theme: PresentationTheme
    let fontSize: PresentationFontSize
    let title: String
    let version: String
    let detail: String?
    let sectionId: ItemListSectionId
    let isAlwaysPlain: Bool = true

    init(theme: PresentationTheme, fontSize: PresentationFontSize, title: String, version: String, detail: String?, sectionId: ItemListSectionId) {
        self.theme = theme
        self.fontSize = fontSize
        self.title = title
        self.version = version
        self.detail = detail
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = GGHeaderItemNode()
            let (layout, apply) = node.asyncLayout()(self, params)

            node.contentSize = layout.contentSize
            node.insets = layout.insets

            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? GGHeaderItemNode else {
                return
            }
            let makeLayout = nodeValue.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params)
                Queue.mainQueue().async {
                    completion(layout, { _ in
                        apply()
                    })
                }
            }
        }
    }
}

private final class GGHeaderItemNode: ListViewItemNode {
    private let cardView = UIView()
    private let tileView = UIView()
    private let markView = UIImageView()
    private let titleLabel = UILabel()
    private let versionLabel = UILabel()
    private let detailLabel = UILabel()
    private var item: GGHeaderItem?

    init() {
        super.init(layerBacked: false)
        self.cardView.clipsToBounds = true
        self.tileView.clipsToBounds = true
        self.markView.contentMode = .scaleAspectFit
        self.titleLabel.numberOfLines = 1
        self.versionLabel.numberOfLines = 1
        self.detailLabel.numberOfLines = 1
        self.detailLabel.adjustsFontSizeToFitWidth = true
        self.detailLabel.minimumScaleFactor = 0.8
        self.titleLabel.adjustsFontSizeToFitWidth = true
        self.titleLabel.minimumScaleFactor = 0.85
    }

    func asyncLayout() -> (_ item: GGHeaderItem, _ params: ListViewItemLayoutParams) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params in
            let base = item.fontSize.itemListBaseFontSize
            let titleFont = Font.semibold(floor(base * 22.0 / 17.0))
            let versionFont = Font.regular(floor(base * 13.0 / 17.0))
            let detailFont = Font.regular(floor(base * 12.0 / 17.0))
            let titleLine = ceil(titleFont.lineHeight)
            let versionLine = ceil(versionFont.lineHeight)
            let detailLine = item.detail == nil ? 0.0 : ceil(detailFont.lineHeight)
            let textHeight = titleLine + 2.0 + versionLine + (item.detail == nil ? 0.0 : 2.0 + detailLine)
            let rowHeight = max(46.0, textHeight)
            let cardHeight = 14.0 + rowHeight + 14.0
            let height = 8.0 + cardHeight + 8.0
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: UIEdgeInsets())

            return (layout, {
                guard let strongSelf = self else {
                    return
                }
                strongSelf.item = item
                if strongSelf.cardView.superview == nil {
                    strongSelf.view.addSubview(strongSelf.cardView)
                    strongSelf.cardView.addSubview(strongSelf.tileView)
                    strongSelf.tileView.addSubview(strongSelf.markView)
                    strongSelf.cardView.addSubview(strongSelf.titleLabel)
                    strongSelf.cardView.addSubview(strongSelf.versionLabel)
                    strongSelf.cardView.addSubview(strongSelf.detailLabel)
                }
                strongSelf.cardView.backgroundColor = item.theme.list.itemBlocksBackgroundColor
                strongSelf.cardView.layer.cornerRadius = 18.0
                strongSelf.cardView.layer.borderWidth = 0.5
                strongSelf.cardView.layer.borderColor = item.theme.list.itemBlocksSeparatorColor.withAlphaComponent(item.theme.overallDarkAppearance ? 0.55 : 0.7).cgColor
                strongSelf.tileView.backgroundColor = item.theme.list.itemPrimaryTextColor.withAlphaComponent(item.theme.overallDarkAppearance ? 0.10 : 0.06)
                strongSelf.tileView.layer.cornerRadius = 13.0
                strongSelf.markView.image = ggSettingsHeaderMark(theme: item.theme)

                let cardRect = CGRect(x: params.leftInset + 16.0, y: 8.0, width: max(1.0, params.width - params.leftInset - params.rightInset - 32.0), height: cardHeight)
                strongSelf.cardView.frame = cardRect
                let tileSide: CGFloat = 46.0
                let tileX = cardRect.minX + 14.0
                strongSelf.tileView.frame = CGRect(x: tileX, y: cardRect.minY + 14.0 + floor((rowHeight - tileSide) / 2.0), width: tileSide, height: tileSide)
                let markSide: CGFloat = 27.0
                strongSelf.markView.frame = CGRect(x: floor((tileSide - markSide) / 2.0), y: floor((tileSide - markSide) / 2.0), width: markSide, height: markSide)

                let textX = tileX + tileSide + 12.0
                let textWidth = max(1.0, cardRect.maxX - 14.0 - textX)
                let textTop = cardRect.minY + 14.0 + floor((rowHeight - textHeight) / 2.0)
                strongSelf.titleLabel.font = titleFont
                strongSelf.titleLabel.textColor = item.theme.list.itemPrimaryTextColor
                strongSelf.titleLabel.text = item.title
                strongSelf.titleLabel.frame = CGRect(x: textX, y: textTop, width: textWidth, height: titleLine)
                strongSelf.versionLabel.font = versionFont
                strongSelf.versionLabel.textColor = item.theme.list.itemSecondaryTextColor
                strongSelf.versionLabel.text = item.version
                strongSelf.versionLabel.frame = CGRect(x: textX, y: strongSelf.titleLabel.frame.maxY + 2.0, width: textWidth, height: versionLine)
                strongSelf.detailLabel.font = detailFont
                strongSelf.detailLabel.textColor = item.theme.list.itemSecondaryTextColor
                strongSelf.detailLabel.text = item.detail
                strongSelf.detailLabel.isHidden = item.detail == nil
                strongSelf.detailLabel.frame = CGRect(x: textX, y: strongSelf.versionLabel.frame.maxY + 2.0, width: textWidth, height: detailLine)
            })
        }
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.3)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }
}
