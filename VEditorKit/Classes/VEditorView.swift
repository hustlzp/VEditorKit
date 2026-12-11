//
//  VEditorView.swift
//  VEditorKit
//
//  Created by hustlzp on 2020/6/19.
//

import UIKit
import RxSwift
import RxCocoa

public protocol VEditorViewDelegate: AnyObject {
    func veditorViewGetRegisterTypingControls(_ veditorView: VEditorView) -> [VEditorTypingControlView]?
    func veditorView(_ veditorView: VEditorView, canUseTypingControl typingControl: VEditorTypingControlView) -> Bool
    func veditorViewDidStyleChanged(_ veditorView: VEditorView)
    func veditorViewDidSetup(_ veditorView: VEditorView)
    func veditorViewDidBecomeFirstResponder(_ veditorView: VEditorView)
    func veditorViewDidResignFirstResponder(_ veditorView: VEditorView)
    func veditorView(_ veditorView: VEditorView, textViewDidChange textView: VEditorTextView)
}

open class VEditorView: UIView {
    public enum Status {
        case loading
        case some
        case error(Error?)
    }
    
    open var controlAreaView: UIView? {
        didSet {
            self.setNeedsLayout()
        }
    }

    open lazy var textView: VEditorTextView = {
        return createTextView()
    }()

    public let parser: VEditorParser
    public let editorRule: VEditorRule
    open var editorContents: [VEditorContent] = []
    public let editorStatusRelay = PublishRelay<Status>()
    private let disposeBag = DisposeBag()
    open weak var delegate: VEditorViewDelegate?
    
    private var typingControls: [VEditorTypingControlView] = []
    private let synchronizeContentLock = NSLock()
    
    public var canUndo: Bool {
        return textView.undoManager?.canUndo ?? false
    }
    
    public var canRedo: Bool {
        return textView.undoManager?.canRedo ?? false
    }

    private let placeholder: String?
    private let isEditable: Bool
    private let contentInsets: UIEdgeInsets

    public init(
        editorRule: VEditorRule,
        controlAreaView: UIView?,
        delegate: VEditorViewDelegate,
        placeholder: String?,
        isEditable: Bool,
        contentInsets: UIEdgeInsets
    ) {
        self.controlAreaView = controlAreaView
        self.parser = VEditorParser(rule: editorRule)
        self.editorRule = editorRule
        self.delegate = delegate
        self.placeholder = placeholder
        self.isEditable = isEditable
        self.contentInsets = contentInsets
        super.init(frame: .zero)
        setupUserInterface()
        setupRxBindings()
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Private

    private func setupUserInterface() {
        backgroundColor = .white
        addSubview(textView)
        rxInitParser()

        if let typingControls = delegate?.veditorViewGetRegisterTypingControls(self) {
            registerTypingContols(typingControls)
        }

        textView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }
}

extension VEditorView {
    open func undo() {
        textView.undoManager?.undo()
    }
    
    open func redo() {
        textView.undoManager?.redo()
    }
    
    /**
     Register Typing Controls
     
     - parameters:
     - controls: Array of VEditorTypingControlView
     */
    @discardableResult open func registerTypingContols(_ controls: [VEditorTypingControlView]) -> Self {
        guard typingControls.isEmpty else {
            fatalError("VEditorKit Error: Already registed typing controls")
        }
        typingControls = controls
        for control in typingControls {
            control.addTarget(self, action: #selector(didTapTypingControl(_:)), for: .touchUpInside)
        }
        return self
    }

    /**
     Parse XML string to Contents
     
     - parameters:
     - xlmString: XML String
     */
    open func parseXMLString(_ xmlString: String) {
        self.editorStatusRelay.accept(.loading)
        self.parser.parseXML(xmlString)
    }
    
    /**
     Build content to XML string
     
     - important: package tag means capsule tag. eg: <PACKAGE>...output...</PACKAGE>
     
     - parameters:
     - customRule: if you set customReule params than default rule will ignore
     - packageTag: capsule tag for output xml content string
     */
    open func buildXML(_ customRule: VEditorRule? = nil, packageTag: String) -> String? {
        synchronizeFetchContents()
        return VEditorXMLBuilder.shared
            .buildXML(self.editorContents,
                      rule: customRule ?? editorRule,
                      packageTag: packageTag)
    }

    open func buildText() -> String? {
        synchronizeFetchContents()
        return self.editorContents
            .compactMap({ $0 as? NSAttributedString })
            .map({ $0.string })
            .joined(separator: "\n")
    }
    
    /**
     Synchronize contents fetching
     
     - important: You can use this method before make & save editor draft
     
     - parameters:
     - section: editor target section
     - complate: complate syncronize callback
     */
    private func synchronizeFetchContents() {
        defer { self.synchronizeContentLock.unlock() }
        self.synchronizeContentLock.lock()
        self.editorContents = [textView.textStorage.attributedString()]
    }

    /**
     Is empty content
     */
    open var isEmpty: Bool {
        return (textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    open override var isFirstResponder: Bool {
        return textView.isFirstResponder
    }

    open func addActiveXML(_ activeXML: String, range: NSRange) {
        let initialStyle = VEditorStyle([.extraAttributes([VEditorAttributeKey: [activeXML]])])
          
        let attribute: VEditorStyleAttribute = [activeXML]
            .compactMap({ self.editorRule.paragraphStyle($0, attributes: [:]) })
            .reduce(initialStyle, { result, style -> VEditorStyle in
                return result.byAdding(stringStyle: style)
            }).attributes

        self.textView.addTypingAttribute(attribute, range: range)
    }
}

extension VEditorView {
    
    internal func setupRxBindings() {
        textView.rx.currentSelectionXMLTags
            .subscribe(onNext: { [weak self] activeXMLs in
                self?.typingControls.forEach({ control in
                    control.isSelected = activeXMLs.contains(control.xmlTag)
                })
            }).disposed(by: disposeBag)

        textView.rx.typingAction
            .subscribe(onNext: { [weak self] (action) in
                self?.applyTypingAction(action)
            }).disposed(by: disposeBag)
    }
    
    @objc private func didTapTypingControl(_ sender: VEditorTypingControlView) {
        guard !sender.isExternalHandler else { return }
        guard textView.isFirstResponder else { return }
        guard delegate?.veditorView(self, canUseTypingControl: sender) == true else { return }
        guard isFirstResponder else { return }

        let isAddXML = !sender.isSelected
        updateSelectionStyle(isAdd: isAddXML, xmlTag: sender.xmlTag)
        sender.isSelected.toggle()
    }

    private func updateSelectionStyle(isAdd: Bool, xmlTag: String) {
        let textView = textView
        let selectedRange = textView.selectedRange
        let storageLength = textView.textStorage.length
        guard selectedRange.location != NSNotFound,
              selectedRange.location >= 0,
              selectedRange.length > 0,
              selectedRange.location <= storageLength,
              selectedRange.length <= storageLength - selectedRange.location else {
            return
        }

        var range2Attribute = [NSRange: VEditorStyleAttribute]()

        textView.textStorage.enumerateAttributes(in: selectedRange, options: [], using: { (attributes, range, _) in
            var tags = (attributes[VEditorAttributeKey] as? [String]) ?? []
            if isAdd {
                if !tags.contains(xmlTag) {
                    tags.append(xmlTag)
                }
            } else {
                if tags.contains(xmlTag) {
                    tags = tags.filter { $0 != xmlTag }
                }
            }

            if tags.isEmpty {
                tags.append(editorRule.defaultStyleXMLTag)
            }

            let initialStyle = VEditorStyle([.extraAttributes([VEditorAttributeKey: tags])])
            let currentAttribute: VEditorStyleAttribute = tags
                .compactMap({ self.editorRule.paragraphStyle($0, attributes: [:]) })
                .reduce(initialStyle, { result, style -> VEditorStyle in
                    return result.byAdding(stringStyle: style)
                }).attributes

            range2Attribute[range] = currentAttribute
        })

        for (range, attribute) in range2Attribute {
            textView.updateAttribute(attribute, atRange: range)
        }

        delegate?.veditorViewDidStyleChanged(self)
    }

    private func rxInitParser() {
        parser.rx.result
            .subscribe(onNext: { [weak self] scope in
                guard let self = self else { return }
                switch scope {
                case .success(let contents):
                    self.editorStatusRelay.accept(.some)
                    self.editorContents = contents
                    if let attributedText = contents.first as? NSAttributedString {
                        self.textView.updateAttributedText(attributedText)
                    }
                    self.delegate?.veditorViewDidSetup(self)
                case .error(let error):
                    self.editorStatusRelay.accept(.error(error))
                }
            }).disposed(by: disposeBag)
    }

    private func applyTypingAction(_ action: VEditorTextView.TypingAction) {
        var control: VEditorTypingControlView?
        switch action {
        case .bold:
            control = typingControls.first(where: { $0.xmlTag == "b" })
        case .italic:
            control = typingControls.first(where: { $0.xmlTag == "i" })
        case .highlight:
            control = typingControls.first(where: { $0.xmlTag == "cite" })
        }

        if let control = control {
            didTapTypingControl(control)
        }
    }

    private func createTextView() -> VEditorTextView {
        let placeholderText = placeholder?.styled(with: editorRule.placeholderStyle)
        let textView = VEditorTextView(
            rule: editorRule,
            isEditable: isEditable,
            placeholderText: placeholderText,
            attributedText: NSAttributedString()
        )
        textView.textViewDelegate = self
        textView.setContentInsets(contentInsets)
        textView.rx.becomeActive
            .subscribe(onNext: { [weak self] _ in
                guard let self = self else { return }
                self.delegate?.veditorViewDidBecomeFirstResponder(self)
            })
            .disposed(by: textView.disposeBag)
        textView.resignFirstResponderRelay
            .subscribe(onNext: { [weak self] _ in
                guard let self = self else { return }
                self.delegate?.veditorViewDidResignFirstResponder(self)
            })
            .disposed(by: textView.disposeBag)
        return textView
    }
}

extension VEditorView: VEditorTextViewDelegate {
    public func textViewDidChange(_ textView: VEditorTextView) {
        delegate?.veditorView(self, textViewDidChange: textView)
    }
}
