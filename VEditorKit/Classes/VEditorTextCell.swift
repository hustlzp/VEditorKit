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

open class VEditorTextCell: UITableViewCell {

    public var insets: UIEdgeInsets = .zero
    public var isEdit: Bool = true
    public var textView: VEditorTextView
    public let disposeBag = DisposeBag()
    public let deleteRelay = PublishRelay<Void>()

    public required init(isEdit: Bool,
                         placeholderText: NSAttributedString?,
                         attributedText: NSAttributedString,
                         rule: VEditorRule,
                         regexDelegate: VEditorRegexApplierDelegate? = nil,
                         automaticallyGenerateLinkPreview: Bool = false) {
        self.isEdit = isEdit
        self.textView = VEditorTextView(rule,
                                        isEdit: isEdit,
                                        placeholderText: placeholderText,
                                        attributedText: attributedText)

        super.init(style: .default, reuseIdentifier: nil)
        selectionStyle = .none

        self.textView.rx.textEmptied
            .bind(to: deleteRelay)
            .disposed(by: disposeBag)

        contentView.addSubview(textView)
        textView.snp.makeConstraints { (make) in
            make.edges.equalToSuperview().inset(insets)
        }
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    @discardableResult open func setContentInsets(_ insets: UIEdgeInsets) -> Self {
        self.insets = insets
        return self
    }

}
