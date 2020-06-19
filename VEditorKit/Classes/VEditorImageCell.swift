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

class VEditorImagseCell: VEditorMediaCell {
    private var myImageView = UIImageView()

    public required init(isEdit: Bool,
                         deleteView: VEditorDeleteMediaView = .init()) {
        super.init(deleteView: deleteView,
                   isEdit: isEdit)
        self.selectionStyle = .none
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

}
