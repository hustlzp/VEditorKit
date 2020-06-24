//
//  VEditorDeleteMediaView.swift
//  VEditorKit
//
//  Created by hustlzp on 2020/6/18.
//

import UIKit
import SnapKit

open class VEditorDeleteMediaView: UIControl {
    public let deleteButton = UIButton()

    public init(_ color: UIColor = .red,
                borderWidth: CGFloat = 5.0, // default is 5.0pt
                iconImage: UIImage? = nil,
                buttonSize: CGSize = .init(width: 50.0, height: 50.0)) {
        super.init(frame: .zero)

        self.deleteButton.backgroundColor = color
        self.deleteButton.setImage(iconImage, for: .normal)
        self.layer.borderWidth = borderWidth
        self.layer.borderColor = color.cgColor
        self.isHidden = true
        setupUserInterface(buttonSize: buttonSize)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUserInterface(buttonSize: CGSize) {
        addSubview(deleteButton)
        deleteButton.snp.makeConstraints { (make) in
            make.size.equalTo(buttonSize)
            make.right.top.equalToSuperview()
        }
    }

}
