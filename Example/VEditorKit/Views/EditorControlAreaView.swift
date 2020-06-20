//
//  EditorControlAreaView.swift
//  VEditorKit_Example
//
//  Created by hustlzp on 2020/6/19.
//  Copyright © 2020 CocoaPods. All rights reserved.
//

import UIKit
import VEditorKit

class EditorControlAreaView: UIView {

    struct Const {
        static let height: CGFloat = 54.0
        static let insets: UIEdgeInsets = .init(top: 10.0, left: 5.0, bottom: 5.0, right: 10.0)
        static let controlSize: CGSize = .init(width: 44.0, height: 54.0)
    }
    
    lazy var boldButton: VEditorTypingControlView = {
        let view = VEditorTypingControlView(EditorRule.XML.bold.rawValue,
                                            rule: rule)
        view.setTitle("B", font: UIFont.systemFont(ofSize: 20.0), textColor: .black, for: .normal)
        view.setTitle("B", font: UIFont.systemFont(ofSize: 20.0), textColor: .lightGray, for: .disabled)
        view.setTitle("B", font: UIFont.boldSystemFont(ofSize: 20.0), textColor: .blue, for: .selected)
        return view
    }()
    
    lazy var italicButton: VEditorTypingControlView = {
        let view = VEditorTypingControlView(EditorRule.XML.italic.rawValue,
                                            rule: rule)
        view.setTitle("I", font: UIFont.systemFont(ofSize: 20.0), textColor: .black, for: .normal)
        view.setTitle("I", font: UIFont.systemFont(ofSize: 20.0), textColor: .lightGray, for: .disabled)
        view.setTitle("I", font: UIFont.systemFont(ofSize: 20.0, weight: .bold), textColor: .blue, for: .selected)
        return view
    }()
    
    lazy var headingButton: VEditorTypingControlView = {
        let view = VEditorTypingControlView(EditorRule.XML.heading.rawValue,
                                            rule: rule,
                                            isBlockStyle: true)
        view.setTitle("H", font: UIFont.systemFont(ofSize: 20.0), textColor: .black, for: .normal)
        view.setTitle("H", font: UIFont.systemFont(ofSize: 20.0), textColor: .lightGray, for: .disabled)
        view.setTitle("H", font: UIFont.systemFont(ofSize: 20.0, weight: .bold), textColor: .blue, for: .selected)
        return view
    }()

    lazy var citeButton: VEditorTypingControlView = {
        let view = VEditorTypingControlView(EditorRule.XML.highlight.rawValue,
                                            rule: rule)
        view.setTitle("C", font: UIFont.systemFont(ofSize: 20.0), textColor: .black, for: .normal)
        view.setTitle("C", font: UIFont.systemFont(ofSize: 20.0), textColor: .lightGray, for: .disabled)
        view.setTitle("C", font: UIFont.systemFont(ofSize: 20.0, weight: .bold), textColor: .blue, for: .selected)
        return view
    }()
    
    lazy var quoteButton: VEditorTypingControlView = {
        let node = VEditorTypingControlView(EditorRule.XML.quote.rawValue,
                                            rule: rule,
                                            isBlockStyle: true)
        node.setTitle("Q", font: UIFont.systemFont(ofSize: 20.0), textColor: .black, for: .normal)
        node.setTitle("Q", font: UIFont.systemFont(ofSize: 20.0), textColor: .lightGray, for: .disabled)
        node.setTitle("Q", font: UIFont.systemFont(ofSize: 20.0, weight: .bold), textColor: .blue, for: .selected)
        return node
    }()
    
    lazy var linkInsertButton: VEditorTypingControlView = {
        let node = VEditorTypingControlView(EditorRule.XML.article.rawValue,
                                            rule: rule,
                                            isExternalHandler: true)
        node.setTitle("Link", font: UIFont.systemFont(ofSize: 20.0), textColor: .black, for: .normal)
        node.setTitle("Link", font: UIFont.systemFont(ofSize: 20.0), textColor: .lightGray, for: .disabled)
        node.setTitle("Link", font: UIFont.systemFont(ofSize: 20.0, weight: .bold), textColor: .blue, for: .selected)
        return node
    }()
    
    lazy var topBorderView: UIView = {
        let node = UIView()
        node.backgroundColor = .lightGray
        return node
    }()
    
    lazy var scrollView: UIScrollView = {
        let node = UIScrollView()
        return node
    }()
    
    lazy var photoLoadButton: UIButton = {
        let view = UIButton()
        view.setImage(#imageLiteral(resourceName: "image.png"), for: .normal)
        return view
    }()
    
    lazy var videoLoadButton: UIButton = {
        let view = UIButton()
        view.setImage(#imageLiteral(resourceName: "video.png"), for: .normal)
        return view
    }()
    
    lazy var dismissButton: UIButton = {
        let view = UIButton()
        view.setImage(#imageLiteral(resourceName: "keyboard.png"), for: .normal)
        return view
    }()
    
    var typingButtons: [VEditorTypingControlView] {
        return [boldButton, italicButton, quoteButton, citeButton, headingButton, linkInsertButton]
    }

    var mediaButtons: [UIButton] {
        return [photoLoadButton, videoLoadButton]
    }

    private lazy var buttonsStackView: UIStackView = {
        let view = UIStackView()
        view.axis = .horizontal
        view.spacing = 10
        let mediaButtons: [UIView] = [photoLoadButton, videoLoadButton]
        let allButtons = mediaButtons + typingButtons
        allButtons.forEach { view.addArrangedSubview($0) }
        return view
    }()
    
    let rule: EditorRule
    
    init(rule: EditorRule) {
        self.rule = rule
        super.init(frame: .zero)
        setupUserInterface()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupUserInterface() {
        self.backgroundColor = .white
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.showsHorizontalScrollIndicator = false

        addSubview(scrollView)
        scrollView.addSubview(buttonsStackView)
        addSubview(dismissButton)
        addSubview(topBorderView)

        typingButtons.forEach { (view) in
            view.snp.makeConstraints { (make) in
                make.size.equalTo(Const.controlSize)
            }
        }

        mediaButtons.forEach { (button) in
            button.snp.makeConstraints { (make) in
                make.size.equalTo(Const.controlSize)
            }
        }

        dismissButton.snp.makeConstraints { (make) in
            make.size.equalTo(Const.controlSize)
        }

        scrollView.snp.makeConstraints { (make) in
            make.height.equalTo(Const.controlSize.height)
            make.leading.top.bottom.equalToSuperview()
        }

        buttonsStackView.snp.makeConstraints { (make) in
            make.edges.equalToSuperview()
//            make.height.equalToSuperview()
        }

        dismissButton.snp.makeConstraints { (make) in
            make.top.trailing.bottom.equalToSuperview()
            make.leading.equalTo(scrollView.snp.trailing)
        }

        topBorderView.snp.makeConstraints { (make) in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(1 / UIScreen.main.scale)
        }
    }

}

fileprivate extension UIButton {
    func setTitle(_ title: String, font: UIFont, textColor: UIColor, for state: UIControl.State) {
        setAttributedTitle(NSAttributedString(string: title,
                                              attributes: [.font: font, .foregroundColor: textColor]),
                           for: state)
    }
}
