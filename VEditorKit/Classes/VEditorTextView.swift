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

extension Reactive where Base: VEditorTextView {
    
    public var currentLocationXMLTags: Observable<[String]> {
        return base.currentLocationXMLTagsRelay
            .throttle(0.1, scheduler: MainScheduler.instance)
    }

    public var becomeActive: Observable<Void> {
        return base.becomeActiveRelay.asObservable()
    }

    internal var textEmptied: Observable<Void> {
        return base.textEmptiedRelay.asObservable()
    }
}

open class VEditorTextView: KMPlaceholderTextView {

    open var isEdit: Bool = true
    public let becomeActiveRelay = PublishRelay<Void>()
    
    internal let rule: VEditorRule
    internal let currentLocationXMLTagsRelay = PublishRelay<[String]>()
    internal let caretRectRelay = PublishRelay<CGRect>()
    internal let textEmptiedRelay = PublishRelay<Void>()

    private struct Constant {
        static let horizonalTextInset: CGFloat = 5
        static let verticalTextInset: CGFloat = 8
    }

    public required init(_ rule: VEditorRule,
                         isEdit: Bool,
                         placeholderText: NSAttributedString?,
                         attributedText: NSAttributedString) {
        self.isEdit = isEdit
        self.rule = rule
        
        super.init(frame: .zero, textContainer: nil)
        
        delegate = self
        isScrollEnabled = false
        self.attributedText = attributedText
        self.placeholderString = placeholderText
        self.textContainer.lineFragmentPadding = Constant.horizonalTextInset
        self.textContainerInset = UIEdgeInsets(top: Constant.verticalTextInset,
                                               left: 0,
                                               bottom: Constant.verticalTextInset,
                                               right: 0)
        // 修复 attributedText.string 为空时，
        // UITextView 字体过小的 BUG
        if attributedText.string.isEmpty {
            self.attributedText = " ".styled(with: rule.defaultStyle)
            self.attributedText = "".styled(with: rule.defaultStyle)
        }

        self.snp.makeConstraints { (make) in
            make.height.greaterThanOrEqualTo(minimumTextContainerTextLineHeight())
        }
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override open func caretRect(for position: UITextPosition) -> CGRect {
        var originalRect = super.caretRect(for: position)
        
        originalRect.size.height = rule.defaultLineHeight
        
        return originalRect
    }

    open func minimumTextContainerTextLineHeight() -> CGFloat {
        guard let paragraph = rule.defaultAttribute()[.paragraphStyle] as? NSParagraphStyle else {
            return 0.0
        }
        return paragraph.minimumLineHeight
    }

    public static func heightForRows(_ rows: Int, rule: VEditorRule) -> CGFloat {
        return CGFloat(rows) * rule.defaultLineHeight
            + 2 * Constant.verticalTextInset
    }

}

extension VEditorTextView: UITextViewDelegate {
    public func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        return isEdit
    }

    public func textViewDidBeginEditing(_ textView: UITextView) {
        becomeActiveRelay.accept(())
    }

    public func textView(_ textView: UITextView,
                         shouldChangeTextIn range: NSRange,
                         replacementText text: String) -> Bool {
        if text.isEmpty {
            self.textEmptiedRelay.accept(())
        }
        return true
    }

    public func textViewDidChangeSelection(_ textView: UITextView) {
        // NOTE: Move cursor and pick attribute on cursor
        let index = max(self.selectedRange.location - 1, 0)
        guard index <= self.textStorage.length - 1 else { return }

        let attributes = self.textStorage.attributes(at: index,
                                                     effectiveRange: nil)

        // NOTE: Block current location attributes during drag-selection
        guard selectedRange.length < 1 else { return }
        
        guard let xmlTags = attributes[VEditorAttributeKey] as? [String] else {
            return
        }
        self.currentLocationXMLTagsRelay.accept(xmlTags)
    }

    @discardableResult open func forceFetchCurrentLocationAttribute() -> [String]? {
        let index = max(self.selectedRange.location - 1, 0)
        guard index <= self.textStorage.length - 1 else { return nil }

        let attributes = self.textStorage.attributes(at: index,
                                                     effectiveRange: nil)
        guard let xmlTags = attributes[VEditorAttributeKey] as? [String] else {
            return nil
        }
        self.currentLocationXMLTagsRelay.accept(xmlTags)
        return xmlTags
    }

    open func updateCurrentTypingAttribute(_ attribute: VEditorStyleAttribute) {
        textStorage.setAttributes(attribute, range: selectedRange)
    }
}
