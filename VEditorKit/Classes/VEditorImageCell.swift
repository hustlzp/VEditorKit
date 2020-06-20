//
//  VEditorImageCell.swift
//  VEditorKit
//
//  Created by hustlzp on 2020/6/19.
//

import UIKit
import RxCocoa
import RxSwift
import SDWebImage
import SnapKit

open class VEditorImageCell: VEditorMediaCell {
    private var myImageView = UIImageView()

    private var imageViewRatioConstraint: Constraint?
    
    public required init(isEdit: Bool,
                         deleteView: VEditorDeleteMediaView = .init()) {
        super.init(deleteView: deleteView,
                   isEdit: isEdit)
        setupUserInterface()
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    open override func setMediaRatio(_ ratio: CGFloat) -> Self {
        super.setMediaRatio(ratio)
//        imageViewRatioConstraint?.deactivate()
//        myImageView.snp.makeConstraints { (make) in
//            imageViewRatioConstraint = make.width.equalTo(myImageView.snp.height).multipliedBy(ratio).constraint
//        }
        return self
    }
    
    /**
     Set image url
     
     - important: If you set filePath url than will load data from filepath with make image
     
     - parameters:
     - url: image network url or filepath local url
     - returns: self (VEditorImageNode)
     */
    @discardableResult open func setURL(_ url: URL?) -> Self {
        if url?.isFileURL ?? false {
            guard let imageFileURL = url,
                let imageData = try? Data(contentsOf: imageFileURL,
                                          options: []) else {
                                            myImageView.image = nil
                                            return self
            }
            self.myImageView.image = UIImage(data: imageData)
        } else {
            self.myImageView.sd_setImage(with: url, completed: nil)
        }
        return self
    }

    private func setupUserInterface() {
        myImageView.contentMode = .scaleAspectFit
        mediaContentView.addSubview(myImageView)
        myImageView.snp.makeConstraints { (make) in
            make.edges.equalTo(mediaContentView)
        }
    }

}
