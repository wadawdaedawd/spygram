import Foundation
import UIKit
import Display
import AsyncDisplayKit
import AppBundle
import SwiftSignalKit
import TelegramPresentationData
import AccountContext
import ItemListUI
import AnimatedStickerNode
import TelegramAnimatedStickerNode

/// Header of a sub-screen: a quiet centered line glyph (or a bundled image / animated sticker when
/// the tab has one) over a short text. Emoji are not drawn (owner, 2026-10-27: no emoji at the top
/// of tabs): the tab's own glyph is the anchor instead. No block background, no tile, no glow.
final class GGTopViewItem: ListViewItem, ItemListItem {
    let context: AccountContext
    let theme: PresentationTheme
    let content: GGMenuTopView.Content
    let text: String
    let sectionId: ItemListSectionId
    let isAlwaysPlain: Bool = true

    init(context: AccountContext, theme: PresentationTheme, content: GGMenuTopView.Content, text: String, sectionId: ItemListSectionId) {
        self.context = context
        self.theme = theme
        self.content = content
        self.text = text
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = GGTopViewItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))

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
            guard let nodeValue = node() as? GGTopViewItemNode else {
                return
            }
            let makeLayout = nodeValue.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                Queue.mainQueue().async {
                    completion(layout, { _ in
                        apply()
                    })
                }
            }
        }
    }
}

private final class GGTopViewItemNode: ListViewItemNode {
    private let textNode: TextNode
    private let animationNode: DefaultAnimatedStickerNodeImpl
    private let imageNode: ASImageNode

    private var item: GGTopViewItem?
    private var setupAnimationName: String?

    init() {
        self.textNode = TextNode()
        self.textNode.isUserInteractionEnabled = false
        self.textNode.displaysAsynchronously = false

        self.animationNode = DefaultAnimatedStickerNodeImpl()

        self.imageNode = ASImageNode()
        self.imageNode.isUserInteractionEnabled = false
        self.imageNode.contentMode = .scaleAspectFit

        super.init(layerBacked: false)

        self.addSubnode(self.textNode)
        self.addSubnode(self.animationNode)
        self.addSubnode(self.imageNode)
    }

    override func didLoad() {
        super.didLoad()

        self.animationNode.view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.animationTapGesture(_:))))
    }

    @objc private func animationTapGesture(_ recognizer: UITapGestureRecognizer) {
        if case .ended = recognizer.state, !self.animationNode.isPlaying {
            self.animationNode.play(firstFrame: false, fromIndex: nil)
        }
    }

    func asyncLayout() -> (_ item: GGTopViewItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        let makeTextLayout = TextNode.asyncLayout(self.textNode)

        return { [weak self] item, params, neighbors in
            var iconBox: CGFloat = 0.0
            var iconSide: CGFloat = 0.0
            var topInset: CGFloat = 9.0
            var bottomInset: CGFloat = 17.0
            var iconSpacing: CGFloat = 0.0
            switch item.content {
            case .emoji:
                break
            case .icon:
                // The tab's own line glyph: 24 pt on the same 26 pt zone as a menu row, plain,
                // centered over the text.
                iconBox = 26.0
                iconSide = 24.0
                topInset = 14.0
                bottomInset = 16.0
                iconSpacing = 8.0
            case .animation, .image:
                iconBox = 90.0
                iconSide = 90.0
                iconSpacing = 10.0
            }

            let textInset: CGFloat = 48.0 + params.leftInset
            // A readable measure on iPad: the hint never runs wider than a phone's text block.
            let textWidth = min(max(1.0, params.width - params.rightInset - textInset * 2.0), 420.0)
            let (textLayout, textApply) = makeTextLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.text, font: Font.regular(14.0), textColor: item.theme.list.freeTextColor), backgroundColor: nil, maximumNumberOfLines: 0, truncationType: .end, constrainedSize: CGSize(width: textWidth, height: CGFloat.greatestFiniteMagnitude), alignment: .center, cutout: nil, insets: UIEdgeInsets()))

            let height = topInset + iconBox + iconSpacing + textLayout.size.height + bottomInset
            var insets = itemListNeighborsGroupedInsets(neighbors, params)
            insets.top = 0.0
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: insets)

            return (layout, {
                guard let strongSelf = self else {
                    return
                }
                strongSelf.item = item
                let _ = textApply()

                let boxFrame = CGRect(origin: CGPoint(x: floor((params.width - iconBox) / 2.0), y: topInset), size: CGSize(width: iconBox, height: iconBox))
                let glyphFrame = CGRect(origin: CGPoint(x: boxFrame.minX + floor((iconBox - iconSide) / 2.0), y: boxFrame.minY + floor((iconBox - iconSide) / 2.0)), size: CGSize(width: iconSide, height: iconSide))

                switch item.content {
                case .emoji:
                    strongSelf.animationNode.isHidden = true
                    strongSelf.imageNode.isHidden = true
                case let .icon(icon):
                    strongSelf.animationNode.isHidden = true
                    strongSelf.imageNode.isHidden = false
                    // The icon cache hands back the very same UIImage for the same glyph and tint,
                    // so re-applying a rebuilt screen does not re-set the node's contents.
                    strongSelf.imageNode.image = ggMenuIcon(icon, theme: item.theme)
                    strongSelf.imageNode.frame = glyphFrame
                case let .image(name):
                    strongSelf.animationNode.isHidden = true
                    strongSelf.imageNode.isHidden = false
                    strongSelf.imageNode.image = UIImage(bundleImageName: name)?.withRenderingMode(.alwaysOriginal)
                    strongSelf.imageNode.frame = boxFrame
                case let .animation(name):
                    strongSelf.imageNode.isHidden = true
                    strongSelf.animationNode.isHidden = false
                    if strongSelf.setupAnimationName != name {
                        strongSelf.setupAnimationName = name
                        strongSelf.animationNode.setup(source: AnimatedStickerNodeLocalFileSource(name: name), width: 192, height: 192, playbackMode: .once, mode: .direct(cachePathPrefix: nil))
                        strongSelf.animationNode.visibility = true
                    }
                    strongSelf.animationNode.frame = boxFrame
                    strongSelf.animationNode.updateLayout(size: boxFrame.size)
                }

                strongSelf.textNode.frame = CGRect(origin: CGPoint(x: floor((params.width - textLayout.size.width) / 2.0), y: boxFrame.maxY + iconSpacing), size: textLayout.size)
            })
        }
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }
}
