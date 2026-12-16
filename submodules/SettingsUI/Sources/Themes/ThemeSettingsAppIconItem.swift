import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AppBundle
import GGCore // GHOST: names of Ghostgram's app icons

private func generateBorderImage(theme: PresentationTheme, bordered: Bool, selected: Bool) -> UIImage? {
    return generateImage(CGSize(width: 63.0, height: 63.0), rotatedContext: { size, context in
        let bounds = CGRect(origin: CGPoint(), size: size)
        context.clear(bounds)
        
        let lineWidth: CGFloat
        if selected {
            var accentColor = theme.list.itemAccentColor
            if accentColor.rgb == 0xffffff {
                accentColor = UIColor(rgb: 0x999999)
            }
            context.setStrokeColor(accentColor.cgColor)
            lineWidth = 2.0 - UIScreenPixel
        } else {
            context.setStrokeColor(theme.list.disclosureArrowColor.withAlphaComponent(0.4).cgColor)
            lineWidth = 1.0 - UIScreenPixel
        }
        
        if bordered || selected {
            context.setLineWidth(lineWidth)
            let inset = lineWidth / 2.0
            context.addPath(CGPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerWidth: 15.0 - inset, cornerHeight: 15.0 - inset, transform: nil))
            context.strokePath()
        }
    })
}

private func appIconTitle(_ icon: PresentationAppIcon) -> String {
    let prefix: String
    if icon.name.hasPrefix("SpyWinter") {
        prefix = "SpyWinter"
    } else if icon.name.hasPrefix("SpyRegular") {
        prefix = "SpyRegular"
    } else {
        prefix = ""
    }
    let suffix = String(icon.name.dropFirst(prefix.count))
    switch suffix {
    case "Default":
        return GGStrings.Interface.AppIcon.labelDefault
    case "DefaultX":
        return GGStrings.Interface.AppIcon.labelDefaultX
    case "Classic":
        return GGStrings.Interface.AppIcon.labelClassic
    case "ClassicX":
        return GGStrings.Interface.AppIcon.labelClassicX
    case "Filled":
        return GGStrings.Interface.AppIcon.labelFilled
    case "FilledX":
        return GGStrings.Interface.AppIcon.labelFilledX
    case "Premium":
        return GGStrings.Interface.AppIcon.labelPremium
    case "Turbo":
        return GGStrings.Interface.AppIcon.labelTurbo
    case "Black":
        return GGStrings.Interface.AppIcon.labelBlack
    case "Ocean":
        return GGStrings.Interface.AppIcon.labelOcean
    case "Sunset":
        return GGStrings.Interface.AppIcon.labelSunset
    case "Snow":
        return GGStrings.Interface.AppIcon.labelSnow
    case "Neon":
        return GGStrings.Interface.AppIcon.labelNeon
    default:
        return icon.name
    }
}

class ThemeSettingsAppIconItem: ListViewItem, ItemListItem {
    var sectionId: ItemListSectionId
    
    let theme: PresentationTheme
    let strings: PresentationStrings
    let systemStyle: ItemListSystemStyle
    let icons: [PresentationAppIcon]
    let isPremium: Bool
    let currentIconName: String?
    let updated: (PresentationAppIcon) -> Void
    let tag: ItemListItemTag?
    
    init(theme: PresentationTheme, strings: PresentationStrings, systemStyle: ItemListSystemStyle, sectionId: ItemListSectionId, icons: [PresentationAppIcon], isPremium: Bool, currentIconName: String?, updated: @escaping (PresentationAppIcon) -> Void, tag: ItemListItemTag? = nil) {
        self.theme = theme
        self.strings = strings
        self.systemStyle = systemStyle
        self.icons = icons
        self.isPremium = isPremium
        self.currentIconName = currentIconName
        self.updated = updated
        self.tag = tag
        self.sectionId = sectionId
    }
    
    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = ThemeSettingsAppIconItemNode()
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
            if let nodeValue = node() as? ThemeSettingsAppIconItemNode {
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
}

private let badgeSize = CGSize(width: 24.0, height: 24.0)
private let badgeStrokeSize: CGFloat = 2.0

private final class ThemeSettingsAppIconNode : ASDisplayNode {
    private let iconNode: ASImageNode
    private let overlayNode: ASImageNode
    fileprivate let lockNode: ASImageNode
    private let textNode: ImmediateTextNode
    private var action: (() -> Void)?
    
    private let activateAreaNode: AccessibilityAreaNode
    
    private var locked = false
    
    override init() {
        self.iconNode = ASImageNode()
        self.iconNode.clipsToBounds = true
        self.iconNode.frame = CGRect(origin: CGPoint(), size: CGSize(width: 63.0, height: 63.0))
        self.iconNode.isLayerBacked = true
        self.iconNode.cornerRadius = 15.0
        
        self.overlayNode = ASImageNode()
        self.overlayNode.frame = CGRect(origin: CGPoint(), size: CGSize(width: 63.0, height: 63.0))
        self.overlayNode.isLayerBacked = true
        
        self.lockNode = ASImageNode()
        self.lockNode.contentMode = .scaleAspectFit
        self.lockNode.displaysAsynchronously = false
        self.lockNode.isUserInteractionEnabled = false
        
        self.textNode = ImmediateTextNode()
        self.textNode.isUserInteractionEnabled = false
        self.textNode.displaysAsynchronously = false
        
        self.activateAreaNode = AccessibilityAreaNode()
        self.activateAreaNode.accessibilityTraits = [.button]
        
        super.init()
        
        self.addSubnode(self.iconNode)
        self.addSubnode(self.overlayNode)
        self.addSubnode(self.textNode)
        self.addSubnode(self.lockNode)
        self.addSubnode(self.activateAreaNode)
    }
    
    func setup(theme: PresentationTheme, icon: UIImage, title: NSAttributedString, locked: Bool, color: UIColor, bordered: Bool, selected: Bool, action: @escaping () -> Void) {
        self.locked = locked
        self.iconNode.image = icon
        self.textNode.attributedText = title
        self.overlayNode.image = generateBorderImage(theme: theme, bordered: bordered, selected: selected)
        self.lockNode.isHidden = !locked
        self.action = {
            action()
        }
        
        self.activateAreaNode.accessibilityLabel = title.string
        var accessibilityTraits: UIAccessibilityTraits = [.button]
        if locked {
            accessibilityTraits.insert(.notEnabled)
        }
        if selected {
            // The current icon (the accent border and title on screen).
            accessibilityTraits.insert(.selected)
        }
        self.activateAreaNode.accessibilityTraits = accessibilityTraits
        
        self.setNeedsLayout()
    }
    
    override func didLoad() {
        super.didLoad()
        
        self.view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapGesture(_:))))
    }
    
    @objc func tapGesture(_ recognizer: UITapGestureRecognizer) {
        if case .ended = recognizer.state {
            self.action?()
        }
    }
    
    override func layout() {
        super.layout()
        
        let bounds = self.bounds
        let iconSize = CGSize(width: 63.0, height: 63.0)
        
        self.iconNode.frame = CGRect(origin: CGPoint(x: floorToScreenPixels((bounds.width - iconSize.width) / 2.0), y: 13.0), size: iconSize)
        self.overlayNode.frame = self.iconNode.frame
        
        let textSize = self.textNode.updateLayout(CGSize(width: bounds.size.width + 8.0, height: bounds.size.height))
        let textFrame = CGRect(origin: CGPoint(x: floorToScreenPixels((bounds.width - textSize.width) / 2.0), y: 81.0), size: textSize)
        self.textNode.frame = textFrame
        
        let badgeFinalSize = CGSize(width: badgeSize.width + badgeStrokeSize * 2.0, height: badgeSize.height + badgeStrokeSize * 2.0)
        self.lockNode.frame = CGRect(x: bounds.width - 24.0, y: 4.0, width: badgeFinalSize.width, height: badgeFinalSize.height)
        
        self.activateAreaNode.frame = bounds
    }
}


private let textFont = Font.regular(12.0)
private let selectedTextFont = Font.medium(12.0)

private final class ThemeSettingsAppIconCollectionNode: ASDisplayNode {
    private let backgroundNode: ASDisplayNode
    private let textNode: ImmediateTextNode
    private let activateAreaNode: AccessibilityAreaNode
    private var action: (() -> Void)?
    
    override init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        self.backgroundNode.cornerRadius = 10.0
        
        self.textNode = ImmediateTextNode()
        self.textNode.isUserInteractionEnabled = false
        self.textNode.displaysAsynchronously = false
        self.textNode.textAlignment = .center
        self.textNode.verticalAlignment = .middle
        self.textNode.maximumNumberOfLines = 1
        
        self.activateAreaNode = AccessibilityAreaNode()
        self.activateAreaNode.accessibilityTraits = [.button]
        
        super.init()
        
        self.addSubnode(self.backgroundNode)
        self.addSubnode(self.textNode)
        self.addSubnode(self.activateAreaNode)
    }
    
    func setup(title: String, selected: Bool, theme: PresentationTheme, action: @escaping () -> Void) {
        self.backgroundNode.backgroundColor = selected ? theme.list.itemAccentColor : theme.list.itemPrimaryTextColor.withAlphaComponent(0.07)
        self.textNode.attributedText = NSAttributedString(string: title, font: Font.medium(13.0), textColor: selected ? UIColor.white : theme.list.itemPrimaryTextColor, paragraphAlignment: .center)
        self.action = action
        self.activateAreaNode.accessibilityLabel = title
        var accessibilityTraits: UIAccessibilityTraits = [.button]
        if selected {
            accessibilityTraits.insert(.selected)
        }
        self.activateAreaNode.accessibilityTraits = accessibilityTraits
        self.setNeedsLayout()
    }
    
    override func didLoad() {
        super.didLoad()
        self.view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapGesture(_:))))
    }
    
    @objc func tapGesture(_ recognizer: UITapGestureRecognizer) {
        if case .ended = recognizer.state {
            self.action?()
        }
    }
    
    override func layout() {
        super.layout()
        self.backgroundNode.frame = self.bounds
        self.textNode.frame = self.bounds.insetBy(dx: 6.0, dy: 0.0)
        _ = self.textNode.updateLayout(self.textNode.frame.size)
        self.activateAreaNode.frame = self.bounds
    }
}

class ThemeSettingsAppIconItemNode: ListViewItemNode, ItemListItemNode {
    private let backgroundNode: ASDisplayNode
    private let highlightNode: ASDisplayNode
    private let topStripeNode: ASDisplayNode
    private let bottomStripeNode: ASDisplayNode
    private let maskNode: ASImageNode
    
    private let containerNode: ASDisplayNode
    private var nodes: [ThemeSettingsAppIconNode] = []
    private let winterTabNode: ThemeSettingsAppIconCollectionNode
    private let regularTabNode: ThemeSettingsAppIconCollectionNode
    private var selectedCollectionIndex: Int = 0
    private var columnCount: Int = 4
    private var iconSpacing: CGFloat = 0.0
    private var iconNodeSize: CGSize = CGSize(width: 74.0, height: 102.0)
    private var iconsTop: CGFloat = 50.0
        
    private var item: ThemeSettingsAppIconItem?
    private var layoutParams: ListViewItemLayoutParams?
    
    var tag: ItemListItemTag? {
        return self.item?.tag
    }
    
    private var lockImage: UIImage?
    
    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        
        self.highlightNode = ASDisplayNode()
        self.highlightNode.isLayerBacked = true
        
        self.topStripeNode = ASDisplayNode()
        self.topStripeNode.isLayerBacked = true
        
        self.bottomStripeNode = ASDisplayNode()
        self.bottomStripeNode.isLayerBacked = true
        
        self.maskNode = ASImageNode()
        
        self.containerNode = ASDisplayNode()
        
        self.winterTabNode = ThemeSettingsAppIconCollectionNode()
        self.regularTabNode = ThemeSettingsAppIconCollectionNode()
        
        super.init(layerBacked: false)
        
        self.containerNode.addSubnode(self.winterTabNode)
        self.containerNode.addSubnode(self.regularTabNode)
        self.addSubnode(self.containerNode)
    }
            
    public func displayHighlight() {
        if self.backgroundNode.supernode != nil {
            self.insertSubnode(self.highlightNode, aboveSubnode: self.backgroundNode)
        } else {
            self.insertSubnode(self.highlightNode, at: 0)
        }
        
        Queue.mainQueue().after(1.2, {
            self.highlightNode.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.3, removeOnCompletion: false, completion: { _ in
                self.highlightNode.removeFromSupernode()
            })
        })
    }
    
    private var winterIcons: [PresentationAppIcon] {
        guard let item = self.item else {
            return []
        }
        return item.icons.filter { !$0.name.hasPrefix("SpyRegular") }
    }
    
    private var regularIcons: [PresentationAppIcon] {
        guard let item = self.item else {
            return []
        }
        return item.icons.filter { $0.name.hasPrefix("SpyRegular") }
    }
    
    private func selectCollection(_ index: Int) {
        guard self.selectedCollectionIndex != index else {
            return
        }
        self.selectedCollectionIndex = index
        self.updateVisibleIcons()
    }
    
    private func updateVisibleIcons() {
        guard let item = self.item else {
            return
        }
        let icons = self.selectedCollectionIndex == 0 ? self.winterIcons : self.regularIcons
        let sideInset: CGFloat = 8.0
        var x: CGFloat = sideInset
        var y: CGFloat = self.iconsTop
        for (i, icon) in icons.enumerated() {
            if i > 0 && i % self.columnCount == 0 {
                x = sideInset
                y += self.iconNodeSize.height
            }
            let nodeFrame = CGRect(x: x, y: y, width: self.iconNodeSize.width, height: self.iconNodeSize.height)
            x += self.iconNodeSize.width + self.iconSpacing
            
            let imageNode: ThemeSettingsAppIconNode
            if self.nodes.count > i {
                imageNode = self.nodes[i]
            } else {
                imageNode = ThemeSettingsAppIconNode()
                self.nodes.append(imageNode)
                self.containerNode.addSubnode(imageNode)
            }
            imageNode.isHidden = false
            imageNode.lockNode.image = self.lockImage
            
            if let image = UIImage(named: icon.imageName, in: getAppBundle(), compatibleWith: nil) {
                let selected = icon.name == item.currentIconName
                let name = appIconTitle(icon)
                imageNode.setup(theme: item.theme, icon: image, title: NSAttributedString(string: name, font: selected ? selectedTextFont : textFont, textColor: selected ? item.theme.list.itemAccentColor : item.theme.list.itemPrimaryTextColor, paragraphAlignment: .center), locked: !item.isPremium && icon.isPremium, color: item.theme.list.itemPrimaryTextColor, bordered: true, selected: selected, action: {
                    item.updated(icon)
                })
            }
            imageNode.frame = nodeFrame
        }
        if self.nodes.count > icons.count {
            for i in icons.count ..< self.nodes.count {
                self.nodes[i].isHidden = true
            }
        }
        
        let tabHeight: CGFloat = 34.0
        let tabSpacing: CGFloat = 8.0
        let contentWidth = self.containerNode.bounds.width - sideInset * 2.0
        let tabWidth = floorToScreenPixels((contentWidth - tabSpacing) / 2.0)
        self.winterTabNode.frame = CGRect(x: sideInset, y: 10.0, width: tabWidth, height: tabHeight)
        self.regularTabNode.frame = CGRect(x: sideInset + tabWidth + tabSpacing, y: 10.0, width: contentWidth - tabWidth - tabSpacing, height: tabHeight)
        self.winterTabNode.setup(title: GGStrings.Interface.AppIcon.winterCollection, selected: self.selectedCollectionIndex == 0, theme: item.theme, action: { [weak self] in
            self?.selectCollection(0)
        })
        self.regularTabNode.setup(title: GGStrings.Interface.AppIcon.regularCollection, selected: self.selectedCollectionIndex == 1, theme: item.theme, action: { [weak self] in
            self?.selectCollection(1)
        })
    }
    
    func asyncLayout() -> (_ item: ThemeSettingsAppIconItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let contentSize: CGSize
            let insets: UIEdgeInsets
            let separatorHeight = UIScreenPixel
            
            let nodeSize = CGSize(width: 74.0, height: 102.0)
            let sideInset: CGFloat = 8.0
            let availableWidth = params.width - sideInset * 2.0 - params.leftInset - params.rightInset
            let columnCount: Int
            if UIDevice.current.userInterfaceIdiom == .pad && availableWidth >= nodeSize.width * 5.0 + 4.0 * 8.0 {
                columnCount = 5
            } else {
                columnCount = 4
            }
            let winterCount = item.icons.filter { !$0.name.hasPrefix("SpyRegular") }.count
            let regularCount = item.icons.filter { $0.name.hasPrefix("SpyRegular") }.count
            let rowCount = ceil(CGFloat(max(winterCount, regularCount)) / CGFloat(columnCount))
            let iconsTop: CGFloat = 50.0
            let height: CGFloat = iconsTop + nodeSize.height * rowCount + 10.0
            
            contentSize = CGSize(width: params.width, height: height)
            insets = itemListNeighborsGroupedInsets(neighbors, params)
            
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let layoutSize = layout.size
            
            return (layout, { [weak self] in
                if let strongSelf = self {
                    let previousItem = strongSelf.item
                    strongSelf.item = item
                    strongSelf.layoutParams = params
                    if previousItem == nil {
                        if item.currentIconName?.hasPrefix("SpyRegular") == true {
                            strongSelf.selectedCollectionIndex = 1
                        } else {
                            strongSelf.selectedCollectionIndex = 0
                        }
                    }
                    
                    if previousItem?.theme !== item.theme {
                        strongSelf.lockImage = generateImage(CGSize(width: badgeSize.width + badgeStrokeSize, height: badgeSize.height + badgeStrokeSize), contextGenerator: { size, context in
                            context.clear(CGRect(origin: .zero, size: size))
                            
                            context.setFillColor(item.theme.list.itemBlocksBackgroundColor.cgColor)
                            context.fillEllipse(in: CGRect(origin: .zero, size: size))
                            
                            context.addEllipse(in: CGRect(origin: .zero, size: size).insetBy(dx: badgeStrokeSize, dy: badgeStrokeSize))
                            context.clip()
                            
                            var locations: [CGFloat] = [0.0, 1.0]
                            let colors: [CGColor] = [UIColor(rgb: 0x9076FF).cgColor, UIColor(rgb: 0xB86DEA).cgColor]
                            let colorSpace = CGColorSpaceCreateDeviceRGB()
                            let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: &locations)!
                            context.drawLinearGradient(gradient, start: CGPoint(x: 0.0, y: 0.0), end: CGPoint(x: size.width, y: 0.0), options: CGGradientDrawingOptions())
                            
                            if let icon = generateTintedImage(image: UIImage(bundleImageName: "Chat/Input/Accessory Panels/TextLockIcon"), color: .white) {
                                context.draw(icon.cgImage!, in: CGRect(origin: CGPoint(x: floorToScreenPixels((size.width - icon.size.width) / 2.0), y: floorToScreenPixels((size.height - icon.size.height) / 2.0)), size: icon.size), byTiling: false)
                            }
                        })
                    }
                    
                    strongSelf.backgroundNode.backgroundColor = item.theme.list.itemBlocksBackgroundColor
                    strongSelf.topStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor
                    strongSelf.bottomStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor
                    strongSelf.highlightNode.backgroundColor = item.theme.list.itemSearchHighlightColor
                    
                    if strongSelf.backgroundNode.supernode == nil {
                        strongSelf.insertSubnode(strongSelf.backgroundNode, at: 0)
                    }
                    if strongSelf.topStripeNode.supernode == nil {
                        strongSelf.insertSubnode(strongSelf.topStripeNode, at: 1)
                    }
                    if strongSelf.bottomStripeNode.supernode == nil {
                        strongSelf.insertSubnode(strongSelf.bottomStripeNode, at: 2)
                    }
                    if strongSelf.maskNode.supernode == nil {
                        strongSelf.insertSubnode(strongSelf.maskNode, at: 3)
                    }
                    
                    let hasCorners = itemListHasRoundedBlockLayout(params)
                    var hasTopCorners = false
                    var hasBottomCorners = false
                    switch neighbors.top {
                        case .sameSection(false):
                            strongSelf.topStripeNode.isHidden = true
                        default:
                            hasTopCorners = true
                            strongSelf.topStripeNode.isHidden = hasCorners
                    }
                    let bottomStripeInset: CGFloat
                    let bottomStripeOffset: CGFloat
                    switch neighbors.bottom {
                        case .sameSection(false):
                            bottomStripeInset = params.leftInset + 16.0
                            bottomStripeOffset = -separatorHeight
                            strongSelf.bottomStripeNode.isHidden = false
                        default:
                            bottomStripeInset = 0.0
                            bottomStripeOffset = 0.0
                            hasBottomCorners = true
                            strongSelf.bottomStripeNode.isHidden = hasCorners
                    }
                    
                    strongSelf.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(item.theme, top: hasTopCorners, bottom: hasBottomCorners, glass: item.systemStyle == .glass) : nil
                    
                    strongSelf.backgroundNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: contentSize.height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight)))
                    strongSelf.highlightNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: contentSize.height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight)))
                    strongSelf.maskNode.frame = strongSelf.backgroundNode.frame.inset(by: UIEdgeInsets(top: 0.0, left: params.leftInset, bottom: 0.0, right: params.rightInset))
                    strongSelf.topStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: layoutSize.width, height: separatorHeight))
                    strongSelf.bottomStripeNode.frame = CGRect(origin: CGPoint(x: bottomStripeInset, y: contentSize.height + bottomStripeOffset), size: CGSize(width: layoutSize.width - bottomStripeInset, height: separatorHeight))
                    
                    strongSelf.containerNode.frame = CGRect(origin: CGPoint(x: params.leftInset, y: 2.0), size: CGSize(width: layoutSize.width - params.leftInset - params.rightInset, height: layoutSize.height))
                    
                    let spacing: CGFloat = floorToScreenPixels((availableWidth - nodeSize.width * CGFloat(columnCount)) / CGFloat(columnCount - 1))
                    strongSelf.columnCount = columnCount
                    strongSelf.iconSpacing = spacing
                    strongSelf.iconNodeSize = nodeSize
                    strongSelf.iconsTop = iconsTop
                    strongSelf.updateVisibleIcons()
                }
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
