//
//  VEditorTextCell.swift
//  VEditorKit
//
//  Created by hustlzp on 2020/6/18.
//

import UIKit
import RxSwift
import RxCocoa

extension Reactive where Base: VEditorTextCell {
    public var becomeActive: Observable<Void> {
        return base.textView.rx.becomeActive.asObservable()
    }
    
    public var deleted: Observable<Void> {
        return base.deleteRelay.asObservable()
    }
}

public protocol VEditorTextCellDelegate: VEditorTextViewDelegate {
}

open class VEditorTextCell: UIView {
    public var canUndo: Bool {
        return textView.undoManager?.canUndo ?? false
    }
    
    public var canRedo: Bool {
        return textView.undoManager?.canRedo ?? false
    }
    
    public weak var delegate: VEditorTextCellDelegate? {
        didSet {
            textView.textViewDelegate = delegate
        }
    }
    
    public var insets: UIEdgeInsets = .zero
    public var isEdit: Bool = true
    public var textView: VEditorTextView
    public let disposeBag = DisposeBag()
    public let deleteRelay = PublishRelay<Void>()
    public let resignFirstResponderRelay = PublishRelay<Void>()
    
    public var textViewContentInset: UIEdgeInsets {
        return UIEdgeInsets(
            top: textView.textContainerInset.top,
            left: textView.textContainer.lineFragmentPadding,
            bottom: textView.textContainerInset.bottom,
            right: textView.textContainer.lineFragmentPadding
        )
    }
    
    public required init(
        isEdit: Bool,
        placeholderText: NSAttributedString?,
        attributedText: NSAttributedString,
        rule: VEditorRule,
        regexDelegate: VEditorRegexApplierDelegate? = nil,
        automaticallyGenerateLinkPreview: Bool = false
    ) {
        self.isEdit = isEdit
        self.textView = VEditorTextView(rule,
                                        isEdit: isEdit,
                                        placeholderText: placeholderText,
                                        attributedText: attributedText)
        super.init(frame: .zero)
        
        textView.rx.textEmptied
            .bind(to: deleteRelay)
            .disposed(by: disposeBag)
        
        textView.resignFirstResponderRelay
            .bind(to: resignFirstResponderRelay)
            .disposed(by: disposeBag)

        addSubview(textView)
        textView.snp.makeConstraints { (make) in
            make.edges.equalToSuperview().inset(insets)
        }
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    @discardableResult open func setContentInsets(_ insets: UIEdgeInsets) -> Self {
        self.insets = insets
        textView.snp.remakeConstraints { (make) in
            make.edges.equalToSuperview().inset(insets)
        }
        return self
    }
    
    public func undo() {
        textView.undoManager?.undo()
    }
    
    public func redo() {
        textView.undoManager?.redo()
    }

}
