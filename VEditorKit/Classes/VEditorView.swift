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
    func getRegisterTypingControls() -> [VEditorTypingControlView]?
    func dismissKeyboardButton() -> UIControl?
    func contentCell(_ content: VEditorContent,
                     index: Int) -> UIView?
    func veditorView(_ veditorView: VEditorView,
                     canUseTypingControl typingControl: VEditorTypingControlView) -> Bool
    func veditorViewDidStyleChanged(_ veditorView: VEditorView)
    func veditorViewDidSetup(_ veditorView: VEditorView)
    func veditorViewDidBecomeFirstResponder(_ veditorView: VEditorView)
    func veditorViewDidResignFirstResponder(_ veditorView: VEditorView)
}

open class VEditorView: UIView {

    public enum Status {
        case loading
        case some
        case error(Error?)
    }
    
    public enum MediaAppendScope {
        case automatic
        case last
        case first
        case insert(Int)
    }
    
    internal enum VEditorAttributeControlScope {
        case controlTap(Bool, String)
        case selection
    }
    
    private enum ContentFetchIndexScope {
        case index(Int)
        case splitIndex(Int)
    }
    
    open lazy var stackView: UIStackView = {
        let view = UIStackView()
        view.axis = .vertical
        return view
    }()
    
    open var controlAreaView: UIView? {
        didSet {
            self.setNeedsLayout()
        }
    }
    
    open weak var activeTextCell: VEditorTextCell? {
        didSet {
            self.observeActiveTextView()
        }
    }
    
    open var activeTextIndex: Int? {
        guard let cell = activeTextCell else { return nil }
        return stackView.indexForSubview(cell)
    }
    
    open var activeTextView: VEditorTextView? {
        return activeTextCell?.textView
    }

    private var firstTextView: VEditorTextView? {
        return stackView.arrangedSubviews
            .compactMap({ $0 as? VEditorTextCell })
            .map({ $0.textView })
            .first
    }
    
    private var firstResponderTextView: VEditorTextView? {
        return stackView.arrangedSubviews
            .compactMap({ $0 as? VEditorTextCell })
            .map({ $0.textView })
            .first(where: { $0.isFirstResponder })
    }
    
    public let parser: VEditorParser
    public let editorRule: VEditorRule
    open var editorContents: [VEditorContent] = []
    public let editorStatusRelay = PublishRelay<Status>()
    public let disposeBag = DisposeBag()
    open weak var delegate: VEditorViewDelegate?
    
    private var typingControls: [VEditorTypingControlView] = []
    private var activeTextDisposeBag = DisposeBag()
    private let synchronizeContentLock = NSLock()

    private var cells: [String: UITableViewCell] = [:]
    
    public var canUndo: Bool {
        return firstResponderTextView?.undoManager?.canUndo ?? false
    }
    
    public var canRedo: Bool {
        return firstResponderTextView?.undoManager?.canRedo ?? false
    }
    
    public init(editorRule: VEditorRule,
                controlAreaView: UIView?,
                delegate: VEditorViewDelegate) {
        self.controlAreaView = controlAreaView
        self.parser = VEditorParser(rule: editorRule)
        self.editorRule = editorRule
        self.delegate = delegate
        super.init(frame: .zero)
        setupUserInterface()
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Private

    private func setupUserInterface() {
        self.backgroundColor = .white
        addSubview(stackView)
        self.rxInitParser()
        
        if let typingControls = self.delegate?.getRegisterTypingControls() {
            self.registerTypingContols(typingControls)
        }
        
        self.observeKeyboardEvent(self.delegate?.dismissKeyboardButton())

        stackView.snp.makeConstraints { (make) in
            make.edges.equalToSuperview()
        }
    }
}

extension VEditorView {
    open func undo() {
        firstResponderTextView?.undoManager?.undo()
    }
    
    open func redo() {
        firstResponderTextView?.undoManager?.redo()
    }
    
    /**
     Register Typing Controls
     
     - parameters:
     - controls: Array of VEditorTypingControlView
     */
    @discardableResult open func registerTypingContols(_ controls: [VEditorTypingControlView]) -> Self {
        guard self.typingControls.isEmpty else {
            fatalError("VEditorKit Error: Already registed typing controls")
        }
        self.typingControls = controls
        for control in self.typingControls {
            control.addTarget(self, action: #selector(didTapTypingControl(_:)), for: .touchUpInside)
        }
        return self
    }
    
    /**
     Load already active(firstResponder) textView from cells
     
     - returns: ActiveTextView from first responder cell
     */
    open func loadActiveTextCell() -> VEditorTextCell? {
        guard self.activeTextCell == nil else {
            return self.activeTextCell
        }

        return stackView.arrangedSubviews
            .compactMap({ $0 as? VEditorTextCell })
            .filter({ $0.textView.isFirstResponder })
            .first
    }

    /**
     Fetch new activeTextView with resign before activeTextView
     
     - parameters:
     - cell: new active textView
     */
    open func fetchNewActiveTextView(_ cell: VEditorTextCell) {
        // NOTE: filter duplicated
        guard self.activeTextCell != cell else { return }
        self.activeTextView?.resignFirstResponder()
        self.activeTextCell = cell
        cell.textView.becomeFirstResponder()
    }
    
    /**
     resign current activeTextView
     */
    open func resignActiveTextView() {
        self.activeTextView?.resignFirstResponder()
        self.activeTextCell = nil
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
    open func synchronizeFetchContents() {
        defer { self.synchronizeContentLock.unlock() }
        self.synchronizeContentLock.lock()

        stackView.arrangedSubviews
            .compactMap({ $0 as? VEditorTextCell })
            .forEach { (cell) in
                guard let index = stackView.indexForSubview(cell) else { return }
                let currentAttributedText = cell.textView.textStorage.attributedString()
                self.editorContents[index] = currentAttributedText
        }
    }
    
    /**
     Observe keyboard event and observe dismiss button touchUpInside event.
     
     - parameters:
     - control: Dismiss keyboard button
     */
    @discardableResult open func observeKeyboardEvent(_ control: UIControl?) -> Self {
        control?.addTarget(self,
                           action: #selector(keyboardDismissIfNeeds),
                           for: .touchUpInside)
        return self
    }
    
    /**
     Dismiss Keyboard from ActiveTextView
     */
    @objc open func keyboardDismissIfNeeds() {
        guard let cell = self.loadActiveTextCell() else { return }
        cell.textView.resignFirstResponder()
        self.activeTextCell = nil
    }

    /**
     Is empty content
     */
    open var isEmpty: Bool {
        let allAreTextCell = stackView.arrangedSubviews
            .allSatisfy({ $0.isKind(of: VEditorTextCell.self) })
        if !allAreTextCell {
            return false
        }

        let textViews = stackView.arrangedSubviews
            .compactMap({ $0 as? VEditorTextCell })
            .map({ $0.textView })

        return textViews.allSatisfy { (textView) -> Bool in
            let text = (textView.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty
        }
    }
    
    open override var isFirstResponder: Bool {
        return stackView.arrangedSubviews
            .compactMap({ $0 as? VEditorTextCell })
            .contains(where: { $0.textView.isFirstResponder })
    }

    open func addActiveXML(_ activeXML: String, range: NSRange) {
        let initialStyle = VEditorStyle([.extraAttributes([VEditorAttributeKey: [activeXML]])])
          
        let attribute: VEditorStyleAttribute = [activeXML]
            .compactMap({ self.editorRule.paragraphStyle($0, attributes: [:]) })
            .reduce(initialStyle, { result, style -> VEditorStyle in
                return result.byAdding(stringStyle: style)
            }).attributes

       self.firstTextView?.addTypingAttribute(attribute, range: range)
    }
}

extension VEditorView {
    
    internal func observeActiveTextView() {
        self.activeTextDisposeBag = DisposeBag()
        
        activeTextView?.rx.currentSelectionXMLTags
            .subscribe(onNext: { [weak self] activeXMLs in
                self?.typingControls.forEach({ control in
                    control.isSelected = activeXMLs.contains(control.xmlTag)
                })
            }).disposed(by: activeTextDisposeBag)
        
        activeTextView?.rx.textEmptied
            .subscribe(onNext: { [weak self] () in
                self?.deleteUnnecessaryEditableTextIfNeeds(animated: false)
            }).disposed(by: activeTextDisposeBag)

        activeTextView?.rx.typingAction
            .subscribe(onNext: { [weak self] (action) in
                self?.applyTypingAction(action)
            }).disposed(by: activeTextDisposeBag)
    }
    
    @objc private func didTapTypingControl(_ sender: VEditorTypingControlView) {
        guard !sender.isExternalHandler else { return }
        guard loadActiveTextCell() != nil else { return }
        guard delegate?.veditorView(self, canUseTypingControl: sender) == true else { return }
        guard isFirstResponder else { return }

        let isAddXML = !sender.isSelected
        updateSelectionStyle(isAdd: isAddXML, xmlTag: sender.xmlTag)
        sender.isSelected.toggle()
    }

    private func updateSelectionStyle(isAdd: Bool, xmlTag: String) {
        guard let activeTextView = activeTextView else { return }

        var range2Attribute = [NSRange: VEditorStyleAttribute]()

        activeTextView.textStorage.enumerateAttributes(in: activeTextView.selectedRange, options: [], using: { (attributes, range, _) in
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
            activeTextView.updateAttribute(attribute, atRange: range)
        }

        delegate?.veditorViewDidStyleChanged(self)
    }

    private func deleteUnnecessaryEditableTextIfNeeds(animated: Bool) {
        guard let index = self.activeTextIndex,
            self.editorContents.count > 1,
            index != self.editorContents.count - 1 else { return }

        self.resignActiveTextView()
        self.editorContents.remove(at: index)
        self.stackView.removeSubview(at: index)
    }

    private func rxInitParser() {
        parser.rx.result
            .subscribe(onNext: { [weak self] scope in
                guard let self = self else { return }
                switch scope {
                case .success(let contents):
                    self.editorStatusRelay.accept(.some)
                    self.editorContents = contents
                    self.setupStackView()
                    self.delegate?.veditorViewDidSetup(self)
                case .error(let error):
                    self.editorStatusRelay.accept(.error(error))
                }
            }).disposed(by: disposeBag)
    }

    private func setupStackView() {
        stackView.arrangedSubviews.forEach { (view) in
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        for (index, content) in editorContents.enumerated() {
            if let cell = createCell(content, index: index) {
                stackView.addArrangedSubview(cell)
            }
        }
    }

    private func createCell(_ content: VEditorContent, index: Int) -> UIView? {
        guard let cell = delegate?.contentCell(content, index: index) else { return nil }
        
        switch cell {
        case let textCell as VEditorTextCell:
            textCell.rx.becomeActive
                .subscribe(onNext: { [weak self, weak textCell] _ in
                    guard let cell = textCell, let self = self else { return }
                    self.delegate?.veditorViewDidBecomeFirstResponder(self)
                    self.fetchNewActiveTextView(cell)
                })
                .disposed(by: textCell.disposeBag)
            textCell.resignFirstResponderRelay
                .subscribe(onNext: { [weak self] _ in
                    guard let self = self else { return }
                    if self.firstResponderTextView == nil {
                        self.delegate?.veditorViewDidResignFirstResponder(self)
                    }
                })
                .disposed(by: textCell.disposeBag)
        default:
            break
        }

        return cell
    }

    private func applyTypingAction(_ action: VEditorTextViewTypingAction) {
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
        activeTextView?.resignFirstResponder()
        activeTextView?.selectedTextRange = nil
    }
}

extension UIStackView {
    internal func indexForSubview(_ subview: UIView) -> Int? {
        return arrangedSubviews.firstIndex(of: subview)
    }

    internal func removeSubview(at index: Int) {
        guard index >= 0, index <= arrangedSubviews.count - 1 else { return }
        let view = arrangedSubviews[index]
        removeArrangedSubview(view)
    }

    internal func subview(at index: Int) -> UIView? {
        guard index >= 0, index <= arrangedSubviews.count - 1 else { return nil }
        return arrangedSubviews[index]
    }
}
