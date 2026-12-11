//
//  VEditorTextView.swift
//  BonMot
//
//  Created by hustlzp on 2020/6/18.
//

import UIKit
import RxCocoa
import RxSwift
import SnapKit
import KMPlaceholderTextView
import MenuItemKit

public protocol VEditorTextViewDelegate: AnyObject {
    func textViewDidChange(_ textView: VEditorTextView)
}

extension Reactive where Base: VEditorTextView {
    public var currentSelectionXMLTags: Observable<[String]> {
        return base.currentSelectionXMLTagsRelay
            .throttle(.milliseconds(100), scheduler: MainScheduler.instance)
    }

    public var becomeActive: Observable<Void> {
        return base.becomeActiveRelay.asObservable()
    }

    internal var typingAction: Observable<VEditorTextView.TypingAction> {
        return base.typingActionRelay.asObservable()
    }
    
    internal var textEmptied: Observable<Void> {
        return base.textEmptiedRelay.asObservable()
    }
}

open class VEditorTextView: KMPlaceholderTextView {
    enum TypingAction {
        case bold
        case italic
        case highlight
    }

    public weak var textViewDelegate: VEditorTextViewDelegate?
    open var isEdit: Bool = true
    public let becomeActiveRelay = PublishRelay<Void>()
    public let resignFirstResponderRelay = PublishRelay<Void>()

    internal let rule: VEditorRule
    internal let currentSelectionXMLTagsRelay = PublishRelay<[String]>()
    internal let textEmptiedRelay = PublishRelay<Void>()
    internal let typingActionRelay = PublishRelay<VEditorTextView.TypingAction>()

    public let disposeBag = DisposeBag()

    private var currentReplacementText: String?
    private var currentShouldChangeTextInRange: NSRange?

    public var canUndo: Bool {
        return undoManager?.canUndo ?? false
    }

    public var canRedo: Bool {
        return undoManager?.canRedo ?? false
    }

    public required init(
        rule: VEditorRule,
        isEditable: Bool,
        placeholderText: NSAttributedString?,
        attributedText: NSAttributedString
    ) {
        self.isEdit = isEditable
        self.rule = rule
        
        super.init(frame: .zero, textContainer: nil)
        
        delegate = self
        isScrollEnabled = false
        self.isEditable = isEditable
        self.placeholderString = placeholderText
        self.dataDetectorTypes = .link
        self.textContainer.lineFragmentPadding = 0
        self.textContainerInset = .zero
        updateAttributedText(attributedText)
        self.snp.makeConstraints { (make) in
            make.height.greaterThanOrEqualTo(minimumTextContainerTextLineHeight())
        }
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    open func updateAttributedText(_ attributedText: NSAttributedString) {
        self.attributedText = attributedText
        // 修复 attributedText.string 为空时，
        // UITextView 字体过小的 BUG
        if attributedText.string.isEmpty {
            self.attributedText = " ".styled(with: rule.defaultStyle)
            self.attributedText = "".styled(with: rule.defaultStyle)
        }
    }

    override open func caretRect(for position: UITextPosition) -> CGRect {
        var originalRect = super.caretRect(for: position)
        originalRect.size.height = rule.caretHeight
        return originalRect
    }

    open func minimumTextContainerTextLineHeight() -> CGFloat {
        guard let paragraph = rule.defaultAttribute()[.paragraphStyle] as? NSParagraphStyle else {
            return 0.0
        }
        return paragraph.minimumLineHeight
    }

    public static func heightForRows(_ rows: Int, rule: VEditorRule) -> CGFloat {
        return CGFloat(rows) * rule.defaultFont.lineHeight + CGFloat(rows - 1) * rule.defaultLineSpacing
    }

    public func undo() {
        undoManager?.undo()
    }

    public func redo() {
        undoManager?.redo()
    }

    open func setContentInsets(_ insets: UIEdgeInsets) {
        self.textContainer.lineFragmentPadding = insets.left
        self.textContainerInset = UIEdgeInsets(
            top: insets.top,
            left: 0,
            bottom: insets.bottom,
            right: 0
        )
    }

    // MARK: Menu

    @discardableResult override open func becomeFirstResponder() -> Bool {
        if #available(iOS 16.0, *) {
        } else {
            // MenuItemKit 仅在 iOS 16.0 以下
            let menuController = UIMenuController.shared

            let boldItem = UIMenuItem(
                title: NSLocalizedString("加粗", comment: "UIMenuItem"),
                image: UIImage(named: "boldMenuIcon", in: Bundle(for: VEditorTextView.self), compatibleWith: nil)
            ) { [weak self] _ in
                self?.bold()
            }

            let italicItem = UIMenuItem(
                title: NSLocalizedString("斜体", comment: "UIMenuItem"),
                image: UIImage(named: "italicMenuIcon", in: Bundle(for: VEditorTextView.self), compatibleWith: nil)
            ) { [weak self] _ in
                self?.italic()
            }

            let highlightItem = UIMenuItem(
                title: NSLocalizedString("高亮", comment: "UIMenuItem"),
                image: UIImage(named: "highlightMenuIcon", in: Bundle(for: VEditorTextView.self), compatibleWith: nil)
            ) { [weak self] _ in
                self?.highlight()
            }

            menuController.menuItems = [boldItem, highlightItem, italicItem]
            UIMenuController.installTo(responder: self) { action, `default` in
                if UIMenuItem.isMenuItemKitSelector(action) {
                    return true
                } else if ["_addShortcut:", "_transliterateChinese:"].contains(action.description) {
                    return false
                } else {
                    return super.canPerformAction(action, withSender: self)
                }
            }
        }

        let didBecomeFirstResponder = super.becomeFirstResponder()
        if didBecomeFirstResponder {
            self.becomeActiveRelay.accept(())
        }

        return didBecomeFirstResponder
    }
    
    @discardableResult override open func resignFirstResponder() -> Bool {
        let menuController = UIMenuController.shared
        
        menuController.menuItems = []
        
        let didResignFirstResponder = super.resignFirstResponder()
        if didResignFirstResponder {
            self.resignFirstResponderRelay.accept(())
        }
        return didResignFirstResponder
    }
    
    @objc private func bold() {
        typingActionRelay.accept(.bold)
    }
    
    @objc private func italic() {
        typingActionRelay.accept(.italic)
    }
    
    @objc private func highlight() {
        typingActionRelay.accept(.highlight)
    }
}

extension VEditorTextView: UITextViewDelegate {
    public func textView(_ textView: UITextView,
                         shouldChangeTextIn range: NSRange,
                         replacementText text: String) -> Bool {
        if text.isEmpty {
            self.textEmptiedRelay.accept(())
        }
        currentReplacementText = text
        currentShouldChangeTextInRange = range
        return true
    }

    public func textViewDidChange(_ textView: UITextView) {
        if textView.markedTextRange == nil,
           let text = currentReplacementText,
           !text.isEmpty,
           let range = currentShouldChangeTextInRange,
           range.location != NSNotFound,
           range.location >= 0 {
            let xmlTags = getXMLTagsAtLocation(range.location)
            if !xmlTags.isEmpty {
                let rangeForAddingAttribute = NSRange(
                    location: range.location,
                    length: (text as NSString).length
                )
                if isValidRange(rangeForAddingAttribute, length: textStorage.length) {
                    textStorage.addAttribute(
                        VEditorAttributeKey,
                        value: xmlTags,
                        range: rangeForAddingAttribute
                    )
                }
            }
        }
        currentReplacementText = nil
        currentShouldChangeTextInRange = nil
        textViewDelegate?.textViewDidChange(self)
    }

    public func textViewDidChangeSelection(_ textView: UITextView) {
        guard let attributedText = self.attributedText,
              selectedRange.length >= 1,
              isValidRange(selectedRange, length: attributedText.length) else {
            self.currentSelectionXMLTagsRelay.accept([])
            return
        }

        // 计算当前选中的 xml 标签
        var xmlTags: [String] = []
        var xmlTagWithRangesArray = [XmlTagWithRanges]()

        attributedText.enumerateAttributes(in: selectedRange, options: [], using: { (attributes, range, _) in
            guard let tags = attributes[VEditorAttributeKey] as? [String] else {
                return
            }
            
            tags.forEach { (tag) in
                if let matchedObject = xmlTagWithRangesArray.first(where: { $0.xmlTag == tag }) {
                    matchedObject.ranges.append(range)
                } else {
                    xmlTagWithRangesArray.append(XmlTagWithRanges(xmlTag: tag, ranges: [range]))
                }
            }
        })

        xmlTagWithRangesArray.forEach { (xmlTagWithRanges) in
            if xmlTagWithRanges.checkExactlyMatchRange(selectedRange) {
                xmlTags.append(xmlTagWithRanges.xmlTag)
            }
        }

        self.currentSelectionXMLTagsRelay.accept(xmlTags)
    }

    public func updateCurrentTypingAttribute(_ attribute: VEditorStyleAttribute) {
        guard isValidRange(selectedRange, length: textStorage.length) else { return }
        textStorage.setAttributes(attribute, range: selectedRange)
    }

    public func updateAttribute(_ attribute: VEditorStyleAttribute, atRange range: NSRange) {
        guard isValidRange(range, length: textStorage.length) else { return }
        textStorage.setAttributes(attribute, range: range)
    }

    public func addTypingAttribute(_ attribute: VEditorStyleAttribute, range: NSRange) {
        guard isValidRange(range, length: textStorage.length) else { return }

        textStorage.addAttributes(attribute, range: range)
    }

    private func isValidRange(_ range: NSRange, length: Int) -> Bool {
        return range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && range.location <= length
            && range.length <= length - range.location
    }

    private func getXMLTagsAtLocation(_ location: Int) -> [String] {
        guard location >= 0 else { return [] }
        let targetLocation = max(location - 1, 0)
        guard targetLocation < textStorage.length else {
            return []
        }

        let attributes = self.textStorage.attributes(at: targetLocation,
                                                     effectiveRange: nil)
        guard let xmlTags = attributes[VEditorAttributeKey] as? [String] else {
            return []
        }

        return xmlTags
    }

    @available(iOS 16.0, *)
    public func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        let boldItem = UIAction(
            title: "",
            image: UIImage(named: "boldMenuIconDark", in: Bundle(for: VEditorTextView.self), compatibleWith: nil)
        ) { [weak self] _ in
            self?.bold()
        }

        let italicItem = UIAction(
            title: "",
            image: UIImage(named: "italicMenuIconDark", in: Bundle(for: VEditorTextView.self), compatibleWith: nil)
        ) { [weak self] _ in
            self?.italic()
        }

        let highlightItem = UIAction(
            title: "",
            image: UIImage(named: "highlightMenuIconDark", in: Bundle(for: VEditorTextView.self), compatibleWith: nil)
        ) { [weak self] _ in
            self?.highlight()
        }

        return UIMenu(children: [boldItem, highlightItem, italicItem] + suggestedActions)
    }
}

private class XmlTagWithRanges {
    var xmlTag: String
    var ranges: [NSRange]

    init(xmlTag: String, ranges: [NSRange]) {
        self.xmlTag = xmlTag
        self.ranges = ranges
    }

    /// 判断 ranges 是否和 rangeToMatch 完全匹配
    func checkExactlyMatchRange(_ rangeToMatch: NSRange) -> Bool {
        let ranges = self.ranges
        guard ranges.count > 0 else { return false }

        var startLocation = 0
        var length = 0
        for (index, range) in ranges.enumerated() {
            if index == 0 {
                startLocation = range.location
                length = range.length
            } else {
                if (startLocation + length) != range.location {
                    return false
                } else {
                    length += range.length
                }
            }
        }

        return startLocation == rangeToMatch.location
            && length == rangeToMatch.length
    }
}
