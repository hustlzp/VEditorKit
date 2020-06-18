//
//  VEditorMediaCell.swift
//  VEditorKit
//
//  Created by hustlzp on 2020/6/18.
//

import UIKit
import RxSwift
import RxCocoa
import SnapKit

public protocol VEditorMediaCellEventProtocol {
    var didTapDeleteObservable: Observable<Void> { get }
    var didTapTextInsertObservable: Observable<Void> { get }
    var isEdit: Bool { get }
    var disposeBag: DisposeBag { get }
}

class VEditorMediaCell: UITableViewCell, VEditorMediaCellEventProtocol {
    
    open lazy var textInsertionView: UIControl = {
        let view = UIControl()
        view.backgroundColor = .clear
        return view
    }()
    
    open let deleteView: VEditorDeleteMediaView
    
    public let textInsertionRelay = PublishRelay<Void>()
    public let didTapDeleteRelay = PublishRelay<Void>()
    open var insets: UIEdgeInsets = .zero
    open var ratio: CGFloat = 1.0
    open var isEdit: Bool = true

    private struct Constant {
        static let Insets = UIEdgeInsets(top: 10, left: 10, bottom: 5, right: 10)
        static let TextInsertionHeight: CGFloat = 10
    }
    
    open var didTapDeleteObservable: Observable<Void> {
        return self.didTapDeleteRelay.asObservable()
    }
    
    open var didTapTextInsertObservable: Observable<Void> {
        return self.textInsertionRelay.asObservable()
    }
    
    public var disposeBag: DisposeBag = DisposeBag()

    private var deleteViewRatioConstraint: Constraint?
    
    public init(deleteView: VEditorDeleteMediaView,
                isEdit: Bool) {
        self.isEdit = isEdit
        self.deleteView = deleteView
        super.init(style: .default, reuseIdentifier: nil)
        self.selectionStyle = .none
        setupUserInterface()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    /**
     Set media node ratio
     
     - parameters:
     - ratio: update media node ratio
     - returns: self (VEditorMediaNode or subclass)
     */
    @discardableResult open func setMediaRatio(_ ratio: CGFloat) -> Self {
        self.ratio = ratio
        deleteViewRatioConstraint?.deactivate()
        deleteView.snp.makeConstraints { (make) in
            deleteViewRatioConstraint = make.width.equalTo(self.snp.height).multipliedBy(ratio)
        }
        return self
    }
    
    private func setupUserInterface() {
        guard self.isEdit else { return }

        contentView.addSubview(deleteView)
        contentView.addSubview(textInsertionView)

        deleteView.addTarget(self,
                             action: #selector(didTapMedia),
                             for: .touchUpInside)
        textInsertionView.addTarget(self,
                                    action: #selector(didTapTextInsertion),
                                    for: .touchUpInside)
        deleteView.deleteButton.addTarget(self,
                                          action: #selector(didTapDelete),
                                          for: .touchUpInside)

        deleteView.snp.makeConstraints { (make) in
            make.top.equalToSuperview().offset(Constant.Insets.top)
            make.left.equalToSuperview().offset(Constant.Insets.left)
            make.right.equalToSuperview().offset(Constant.Insets.right)
        }

        textInsertionView.snp.makeConstraints { (make) in
            make.top.equalTo(deleteView.snp.bottom)
            make.left.right.equalTo(deleteView)
            make.bottom.equalToSuperview().offset(-Constant.Insets.bottom)
            make.height.equalTo(Constant.TextInsertionHeight)
        }
    }
    
    /**
     Did tap media content event
     
     - important: It can control delete control box hidden status with anything else
     If you needs more customize logic than have to override this method!
     - returns: (Void)
     */
    @objc open func didTapMedia() {
        guard self.isEdit else { return }
        self.deleteView.isHidden.toggle()
    }
    
    /**
     Did tap text insertion event
     
     - important: It emit textInsert event (insert textView between medias)
     If you needs more customize logic than have to override this method!
     - returns: (Void)
     */
    @objc open func didTapTextInsertion() {
        self.textInsertionRelay.accept(())
    }
    
    /**
     Did tap delete media
     
     - important: It emit delete touched media content from editor
     If you needs more customize logic than have to override this method!
     - returns: (Void)
     */
    @objc open func didTapDelete() {
        self.didTapDeleteRelay.accept(())
    }

}
