//
//  EditorViewController.swift
//  VEditorKit_Example
//
//  Created by Zhipeng Liu on 2020/6/19.
//  Copyright © 2020 CocoaPods. All rights reserved.
//

import UIKit
import VEditorKit
import RxCocoa
import RxSwift
import Photos
import MobileCoreServices

class EditorViewController: UIViewController {

    struct Const {
        static let deleteIcon = UIImage.init(named: "cancel")?.withColor(.white)
        static let defaultContentInsets: UIEdgeInsets =
            .init(top: 15.0, left: 5.0, bottom: 15.0, right: 5.0)
        static let ogObjectContainerInsets: UIEdgeInsets =
            .init(top: 10.0, left: 10.0, bottom: 10.0, right: 10.0)
        static let placeholderTextStyle: VEditorStyle = .init([.font(UIFont.systemFont(ofSize: 16)),
                                                               .minimumLineHeight(24.0),
                                                               .color(.lightGray)])
    }
    let controlAreaView: EditorControlAreaView
    let disposeBag = DisposeBag()
    let isEditMode: Bool
    let xmlString: String?
    let editorView: VEditorView
    
    init(isEditMode: Bool = true, xmlString: String? = nil) {
        let rule = EditorRule()
        let controlAreaView = EditorControlAreaView(rule: rule)
        self.controlAreaView = controlAreaView
        self.isEditMode = isEditMode
        self.xmlString = xmlString
        self.editorView = VEditorView(editorRule: rule, controlAreaView: controlAreaView)
        super.init(nibName: nil, bundle: nil)
        self.title = isEditMode ? "Editor": "Preview"
        self.editorView.delegate = self
        self.controlAreaView.isHidden = !isEditMode
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.setupNavigationBarButtonItem()
        self.loadXMLContent()
        self.rxAlbumAccess()
        self.rxLinkInsert()
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

}

extension EditorViewController: VEditorViewDelegate {
    
    func getRegisterTypingControls() -> [VEditorTypingControlView]? {
        return controlAreaView.typingButtons
    }
    
    func dismissKeyboardButton() -> UIControl? {
        return controlAreaView.dismissButton
    }

    func contentCell(_ content: VEditorContent, indexPath: IndexPath) -> UITableViewCell? {
        switch content {
        case let text as NSAttributedString:
            let placeholderText: NSAttributedString? =
                indexPath.row == 0 ? "Insert text...".styled(with: Const.placeholderTextStyle): nil
            return VEditorTextCell(isEdit: isEditMode,
                                   placeholderText: placeholderText,
                                   attributedText: text,
                                   rule: self.editorView.editorRule)
                .setContentInsets(Const.defaultContentInsets)
            
        case let imageNode as VImageContent:
            return VEditorImageCell(isEdit: isEditMode,
                                    deleteNode: .init(iconImage: Const.deleteIcon))
                .setContentInsets(Const.defaultContentInsets)
                .setTextInsertionHeight(16.0)
                .setURL(imageNode.url)
                .setMediaRatio(imageNode.ratio)
                .setPlaceholderColor(.lightGray)
                .setBackgroundColor(.lightGray)

        default:
            return nil
        }
    }
}

extension EditorViewController {
    
    private func loadXMLContent() {
        if let content = self.xmlString {
            self.editorView.parseXMLString(content)
        } else {
            guard let path = Bundle.main.path(forResource: "content", ofType: "xml"),
                case let pathURL = URL(fileURLWithPath: path),
                let data = try? Data(contentsOf: pathURL),
                let content = String(data: data, encoding: .utf8) else { return }
            
            self.editorView.parseXMLString(content)
        }
    }
    
    private func setupNavigationBarButtonItem() {
        guard self.isEditMode else { return }
        let xmlBuildItem = UIBarButtonItem.init(title: "XML",
                                                style: .plain,
                                                target: self,
                                                action: #selector(pushXMLViewer))
        let previewItem = UIBarButtonItem.init(title: "Preview",
                                               style: .plain,
                                               target: self,
                                               action: #selector(previewViewer))
        self.navigationItem.rightBarButtonItems = [xmlBuildItem, previewItem]
    }
    
    @objc func pushXMLViewer() {
        self.editorView.synchronizeFetchContents()
        guard let output = self.editorView.buildXML(packageTag: "content") else { return }
        let vc = XMLViewController.init(output)
        self.navigationController?.pushViewController(vc, animated: true)
    }
    
    @objc func previewViewer() {
        self.editorView.synchronizeFetchContents()
        let xmlString = self.editorView.buildXML(packageTag: "content")
        let vc = EditorNodeController(isEditMode: false, xmlString: xmlString)
        self.navigationController?.pushViewController(vc, animated: true)
    }
}

extension EditorViewController {
    
    private func rxLinkInsert() {
        self.controlAreaView.linkInsertButton
            .addTarget(self,
                       action: #selector(didTapLinkInsert),
                       for: .touchUpInside)
    }
    
    @objc private func didTapLinkInsert() {
        let vc = UIAlertController.init(title: "Link Insert", message: nil, preferredStyle: .alert)
        vc.addTextField(configurationHandler: { field in
            field.placeholder = "Link Insert..."
            return
        })
        vc.addAction(.init(title: "Confirm", style: .default, handler: { [weak self] action in
            guard let `self` = self else { return }
            
            guard let field: UITextField = vc.textFields?.first,
                let text = field.text,
                !text.isEmpty,
                let url = URL(string: text) else { return }
            
            self.editorView.insertLinkOnActiveTextSelectedRange(url)
            vc.dismiss(animated: true, completion: nil)
        }))
        vc.addAction(.init(title: "Cancel", style: .cancel, handler: nil))
        
        self.present(vc, animated: true, completion: nil)
    }
}

extension EditorViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    private func rxAlbumAccess() {
        
        self.controlAreaView.photoLoadButton
            .addTarget(self,
                       action: #selector(didTapPhotoAlbumControl),
                       for: .touchUpInside)
        
        self.controlAreaView.videoLoadButton
            .addTarget(self,
                       action: #selector(didTapVideoAlbumControl),
                       for: .touchUpInside)
    }
    
    @objc private func didTapPhotoAlbumControl() {
        self.openAlbum(.imageOnly)
    }
    
    @objc private func didTapVideoAlbumControl() {
        self.openAlbum(.videoOnly)
    }
    
    enum MeidaScope {
        
        case imageOnly
        case videoOnly
        
        var value: String {
            switch self {
            case .imageOnly:
                return kUTTypeImage as String
            case .videoOnly:
                return kUTTypeMovie as String
            }
        }
    }
    
    private func openAlbum(_ type: MeidaScope) {
        let imagePickerController = UIImagePickerController()
        imagePickerController.delegate = self
        imagePickerController.sourceType = .photoLibrary
        imagePickerController.mediaTypes = [type.value]
        imagePickerController.allowsEditing = false
        self.present(imagePickerController, animated: true, completion: nil)
    }
    
    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
        
        if let videoURL = info[.mediaURL] as? URL,
            case let asset = AVAsset.init(url: videoURL),
            let size = asset.tracks.map({ $0.naturalSize }).filter({ $0 != .zero }).first {
            
            let content = VVideoContent.init(EditorRule.XML.video.rawValue, attributes: [:])
            content.url = videoURL
            content.height = size.height
            content.width = size.width
            picker.dismiss(animated: true, completion: {
                self.editorView.fetchNewContent(content, scope: .automatic)
            })
            return
        }
        
        if #available(iOS 11.0, *) {
            if let imageURL = info[.imageURL] as? URL,
                let imageData = try? Data(contentsOf: imageURL, options: []),
                let image = UIImage(data: imageData) {
                let imageSize = image.size
                
                let content = VImageContent.init(EditorRule.XML.image.rawValue, attributes: [:])
                content.url = imageURL
                content.height = imageSize.height
                content.width = imageSize.width
                picker.dismiss(animated: true, completion: {
                    self.editorView.fetchNewContent(content, scope: .automatic)
                })
                return
            }
        } else {
            // :( i don't care
            picker.dismiss(animated: true, completion: nil)
        }
        
    }
}

