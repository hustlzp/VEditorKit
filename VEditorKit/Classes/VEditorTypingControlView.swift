//
//  VEditorTypingControlView.swift
//  VEditorKit
//
//  Created by hustlzp on 2020/6/19.
//

import UIKit
import RxSwift
import RxCocoa

open class VEditorTypingControlView: UIButton {

    public var typingStyle: VEditorStyle
    public let xmlTag: String
    public let rule: VEditorRule
    public let isBlockStyle: Bool
    public let isExternalHandler: Bool
    
    public init(_ xmlTag: String,
                rule: VEditorRule,
                isBlockStyle: Bool = false,
                isExternalHandler: Bool = false) {
        self.xmlTag = xmlTag
        self.rule = rule
        self.isBlockStyle = isBlockStyle
        self.isExternalHandler = isExternalHandler
        guard let typingStyle = rule.paragraphStyle(xmlTag, attributes: [:]) else {
            fatalError("\(xmlTag) doesn't have attributedStyle, Please check your Editor Rule")
        }
        self.typingStyle = typingStyle
        super.init(frame: .zero)
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
