//
//  VEditorView.swift
//  VEditorKit
//
//  Created by hustlzp on 2020/6/19.
//

import UIKit
import RxSwift
import RxCocoa

public protocol VEditorViewDelegate: class {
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

extension Reactive where Base: VEditorView {
    
    public var status: Observable<VEditorView.Status> {
        return base.editorStatusRelay.asObservable()
    }
    
    public func deleteContent(animated: Bool) -> Binder<Int?> {
        return Binder(base) { vc, index in
            vc.deleteTargetContent(index, animated: animated)
        }
    }
    
    public func insertText(animated: Bool) -> Binder<Int> {
        return Binder(base) { vc, index in
            vc.insertEditableTextIfNeeds(index, animated: animated)
        }
    }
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
        self.disableAllOfTypingControls()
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
     Convenience link insert on active text view selectedRange
     
     - parameters:
     - url: Link URL
     */
    open func insertLinkOnActiveTextSelectedRange(_ url: URL) {
        guard let range = self.activeTextView?.selectedRange,
            let attr = self.editorRule.linkAttribute(url)  else { return }
        self.activeTextView?.textStorage.setAttributes(attr, range: range)
        let nextLocation = range.location + range.length + 1
        // NOTE: selectedRange doesn't occur out of bounds crash :) don't worry
        self.activeTextView?.selectedRange = .init(location: nextLocation, length: 0)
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
     Convenience fetch new content
     
     - important: If you use automatic scope than work split text or append last
     
     - parameters:
     - content: placeholder or media content etc
     - scope: VEditorContent (insert, last, first, automatic)
     - section: default is zero(0)
     - scrollPosition: default is bottom
     - animated: Animation, if you set false than doesn't work all of animation
     */
    open func fetchNewContent(_ content: VEditorContent,
                              scope: MediaAppendScope,
                              section: Int = 0,
                              scrollPosition: UITableView.ScrollPosition = .bottom,
                              animated: Bool = true) {
        self.fetchNewContents([content],
                              scope: scope,
                              scrollPosition: scrollPosition,
                              animated: animated)
    }
    
    /**
     Convenience fetch new contents
     
     - important: If you use automatic scope than work split text or append last
     
     - parameters:
     - contents: Array of placeholder or media content etc
     - scope: VEditorContent (insert, last, first, automatic)
     - section: default is zero(0)
     - scrollPosition: default is bottom
     - animated: Animation, if you set false than doesn't work all of animation
     */
    open func fetchNewContents(_ contents: [VEditorContent],
                               scope: MediaAppendScope,
                               scrollPosition: UITableView.ScrollPosition = .bottom,
                               animated: Bool = true) {
        switch getContentFetchIndex(scope) {
        case .index(let index):
            self.insertContents(contents,
                                index: index,
                                scrollPosition: scrollPosition,
                                animated: animated)
        case .splitIndex(let index):
            self.insertContents(contents,
                                splitIndex: index,
                                scrollPosition: scrollPosition,
                                animated: animated)
        }
    }
    
    /**
     Insertion Content Array
     
     - important: Do not pass NSAttributedString on content parameter
     
     - parameters:
     - contents: Array of placeholder or media content
     - indexPath: IndexPath
     */
    open func insertContents(_ contents: [VEditorContent],
                             index: Int,
                             scrollPosition: UITableView.ScrollPosition = .bottom,
                             animated: Bool = true) {
        guard self.isContentFetchAvailable(contents) else {
            fatalError("VEditorFatalError: Do not pass NSAttributedString on content parameter")
        }

        var indexToInsert = index
        for content in contents {
            if let cell = createCell(content, index: indexToInsert) {
                self.editorContents.insert(content, at: indexToInsert)
                stackView.insertArrangedSubview(cell, at: indexToInsert)
                indexToInsert += 1
            }
        }

        // NOTE: ** automatically append textContent if last is mediaContent **
        if !(self.editorContents.last is NSAttributedString) {
            let emptyAttributedString = NSAttributedString(string: "")
            if let cell = createCell(emptyAttributedString, index: self.editorContents.count) {
                self.editorContents.append(emptyAttributedString)
                stackView.addArrangedSubview(cell)
            }
        }

        // TODO: scroll
    }
    
    /**
     Insertion Content with Text Split Index
     
     - important: Do not pass NSAttributedString on content parameter
     
     - parameters:
     - content: Array of placeholder or media content
     - splitIndex: SplitIndex on textView
     */
    open func insertContents(_ contents: [VEditorContent],
                             splitIndex: Int,
                             scrollPosition: UITableView.ScrollPosition = .bottom,
                             animated: Bool = true) {
        guard self.isContentFetchAvailable(contents) else {
            fatalError("VEditorFatalError: Do not pass NSAttributedString on content parameter")
        }
        guard let index = self.activeTextIndex,
            let attrText = self.activeTextView?.textStorage.attributedString() else { return }
        
        // STEP1: Split textStorage with replaceTextStorage
        let length: Int = attrText.length
        let prefixRange: NSRange = .init(location: 0, length: splitIndex)
        let tailRange: NSRange = .init(location: splitIndex, length: length - splitIndex)
        
        let prefixAttrText = attrText.attributedSubstring(from: prefixRange)
        let tailAttrText = attrText.attributedSubstring(from: tailRange)
        
        self.activeTextView?.textStorage.setAttributedString(prefixAttrText)
        
        // STEP2: Get VEditorContent with prepare update editor
        let insertItems: [VEditorContent] = contents + [tailAttrText]
        
        if editorContents.count == index + 1 {
            self.editorContents.append(contentsOf: insertItems)
        } else {
            self.editorContents.insert(contentsOf: insertItems, at: index + 1)
        }
        
        let contentIndexs: [Int] = contents.enumerated().map({ _index, _ -> Int in
            return index + 1 + _index
        })
        let splitedTextIndex: Int = (contentIndexs.last ?? 0) + 1
        
        // STEP3: Fetch Placeholder or MediaContent with splitted text

        // TODO: create subview to insert at contentIndexs + [splitedTextIndex]

        self.activeTextView?.setNeedsLayout()
        if let cellView = self.stackView.subview(at: splitedTextIndex) as? VEditorTextCell {
            self.fetchNewActiveTextView(cellView)
        }

        // TODO: scroll
    }
    
    /**
     Editable textView insertion if needs
     
     - parameters:
     - indexPath: insert target indexPath
     - with: UITableView rowAnimation, default is automatic
     */
    open func insertEditableTextIfNeeds(_ index: Int, animated: Bool) {
        let beforeIndex: Int = max(0, index - 1)
        guard !(self.editorContents[beforeIndex] is NSAttributedString) else { return }
        var defaultAttributes = self.editorRule.defaultAttribute()
        defaultAttributes[VEditorAttributeKey] = [self.editorRule.defaultStyleXMLTag]
        let emptyAttributedText = NSAttributedString(string: "",
                                                     attributes: defaultAttributes)
        guard let cell = createCell(emptyAttributedText, index: index) else { return }
        
        self.editorContents.insert(emptyAttributedText, at: index)
        self.stackView.insertArrangedSubview(cell, at: index)

        if let textCell = cell as? VEditorTextCell {
            self.fetchNewActiveTextView(textCell)
        }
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
     merge two text content
     
     - important: when you remove media content between text views than it should be run
     
     - parameters:
     - target: remove target indexPath
     - to: attach text view indexPath
     - animated: remove view animation
     */
    open func mergeTextContents(from deleteTargetIndex: Int,
                                to mergeTargetIndex: Int) -> Bool {
        guard deleteTargetIndex < self.editorContents.count,
            mergeTargetIndex < self.editorContents.count,
            deleteTargetIndex >= 0,
            mergeTargetIndex >= 0 else { return false }
        
        guard let targetCell = stackView.subview(at: deleteTargetIndex) as? VEditorTextCell,
            let sourceCell = stackView.subview(at: mergeTargetIndex) as? VEditorTextCell
            else { return false }
        let targetAttributedText = targetCell.textView.textStorage.attributedString()
        let sourceAttributedText = sourceCell.textView.textStorage.attributedString()
        
        // NOTE: make merged attributedText
        var mutableAttrText = NSMutableAttributedString(attributedString: sourceAttributedText)
        var newlineAttribute = self.editorRule.defaultAttribute()
        newlineAttribute[VEditorAttributeKey] = [self.editorRule.defaultStyleXMLTag]
        mutableAttrText.append(NSAttributedString.init(string: "\n",
                                                       attributes: newlineAttribute))
        mutableAttrText.append(targetAttributedText)
        sourceCell.textView.textStorage.setAttributedString(mutableAttrText)
        sourceCell.textView.setNeedsLayout()
        
        return true
    }
    
    /**
     delete target content indexPath
     
     - parameters:
     - indexPath: delete target indexPath
     */
    open func deleteTargetContent(_ index: Int?, animated: Bool) {
        guard let index = index,
            index < self.editorContents.count else { return }
        var deleteIndexs: [Int] = [index]
        let beforeIndex = index - 1
        let afterIndex = index + 1
        
        if self.mergeTextContents(from: afterIndex, to: beforeIndex) {
            self.editorContents.remove(at: index)
            self.stackView.removeSubview(at: index)
            // 继续 remove 下一个
            self.editorContents.remove(at: index)
            self.stackView.removeSubview(at: index)
        } else {
            self.editorContents.remove(at: index)
            self.stackView.removeSubview(at: index)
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
                self?.enableAllOfTypingControls()
                self?.currentAttributeFetch(.selection,
                                            activeXMLs: activeXMLs,
                                            isBlockStyle: false)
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

        let isActive: Bool = sender.isSelected
        let currentXMLTag: String = sender.xmlTag
        
        let activeXMLs: [String] =
            typingControls
                .filter({ $0 != sender })
                .filter({ $0.isSelected })
                .map({ $0.xmlTag })
        
        self.currentAttributeFetch(.controlTap(isActive, currentXMLTag),
                                   activeXMLs: activeXMLs,
                                   isBlockStyle: sender.isBlockStyle)
    }
    
    private func currentAttributeFetch(_ scope: VEditorAttributeControlScope,
                                       activeXMLs: [String],
                                       isBlockStyle: Bool) {
        // 更新 control 状态
        var activeXMLs: [String] = activeXMLs
        var inactiveXMLs: [String] = []
        var disableXMLs: [String] = []

        switch scope {
        case .controlTap(let isActive, let currentXMLTag):
            if isActive {
                inactiveXMLs.append(currentXMLTag)
                inactiveXMLs.append(contentsOf: editorRule.enableTypingXMLs(currentXMLTag) ?? [])
                activeXMLs.append(contentsOf: editorRule.activeTypingXMLs(currentXMLTag) ?? [])
            } else {
                activeXMLs.append(currentXMLTag)
                disableXMLs.append(contentsOf: editorRule.disableTypingXMLs(currentXMLTag) ?? [])
                inactiveXMLs.append(contentsOf: editorRule.inactiveTypingXMLs(currentXMLTag) ?? [])
            }
        case .selection:
            for activeXML in activeXMLs {
                disableXMLs.append(contentsOf: editorRule.disableTypingXMLs(activeXML) ?? [])
                inactiveXMLs.append(contentsOf: editorRule.inactiveTypingXMLs(activeXML) ?? [])
            }
        }
        
        // reduce duplicated xml-keys
        activeXMLs = activeXMLs.reduceDuplicateXML()
        inactiveXMLs = inactiveXMLs.reduceDuplicateXML()
        disableXMLs = disableXMLs.reduceDuplicateXML()
        
        activeXMLs = activeXMLs
            .filter({ !inactiveXMLs.contains($0) })
            .filter({ !disableXMLs.contains($0) })
        
        inactiveXMLs = inactiveXMLs
            .filter({ !disableXMLs.contains($0) })
        
        for control in typingControls {
            if activeXMLs.contains(control.xmlTag) {
                control.isSelected = true
                control.isEnabled = true
            } else if inactiveXMLs.contains(control.xmlTag) {
                control.isSelected = false
                control.isEnabled = true
            } else if disableXMLs.contains(control.xmlTag) {
                control.isSelected = false
                control.isEnabled = false
            }
        }

        // 更新属性

        if case .controlTap = scope {
            var currentActiveXMLs: [String] = typingControls
                .filter({ $0.isSelected })
                .map({ $0.xmlTag })
            
            if currentActiveXMLs.isEmpty {
                currentActiveXMLs.append(editorRule.defaultStyleXMLTag)
            }
            
            let initialStyle = VEditorStyle([.extraAttributes([VEditorAttributeKey: currentActiveXMLs])])
            
            let currentAttribute: VEditorStyleAttribute = currentActiveXMLs
                .compactMap({ self.editorRule.paragraphStyle($0, attributes: [:]) })
                .reduce(initialStyle, { result, style -> VEditorStyle in
                    return result.byAdding(stringStyle: style)
                }).attributes

            self.activeTextView?.updateCurrentTypingAttribute(currentAttribute)
            self.delegate?.veditorViewDidStyleChanged(self)
        }
    }
    
    private func disableAllOfTypingControls() {
        self.typingControls.forEach({ view in
            view.isEnabled = false
        })
    }
    
    private func enableAllOfTypingControls() {
        self.typingControls.forEach({ view in
            view.isEnabled = true
            view.isSelected = false
        })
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
    
    private func getContentFetchIndex(_ scope: MediaAppendScope) -> ContentFetchIndexScope {
        switch scope {
        case .automatic:
            if let activeTextView = self.activeTextView {
                if activeTextView.selectedRange.location == 0,
                    let cell = activeTextCell,
                    let index = stackView.indexForSubview(cell) {
                    return .index(index)
                } else {
                    return .splitIndex(activeTextView.selectedRange.location)
                }
            } else {
                let lastIndex: Int = max(0, self.editorContents.count)
                return .index(lastIndex)
            }
        case .first:
            return .index(0)
        case .last:
            let lastIndex: Int = max(0, self.editorContents.count)
            return .index(lastIndex)
        case .insert(let index):
            return .index(index)
        }
    }
    
    private func isContentFetchAvailable(_ contents: [VEditorContent]) -> Bool {
        return !contents.contains(where: { $0 is NSAttributedString })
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
        case let mediaCell as VEditorMediaCell:
            guard mediaCell.isEdit else { break }
            
            mediaCell.didTapDeleteObservable
                .compactMap { (_) -> Int? in
                    return self.stackView.indexForSubview(mediaCell)
                }.bind(to: self.rx.deleteContent(animated: true))
                .disposed(by: mediaCell.disposeBag)
            
            mediaCell.didTapTextInsertObservable
                .compactMap({ (_) -> Int? in
                    return self.stackView.indexForSubview(mediaCell)
                })
                .bind(to: self.rx.insertText(animated: true))
                .disposed(by: mediaCell.disposeBag)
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

        control.map { (control) -> Void in
            didTapTypingControl(control)
        }
        activeTextView?.resignFirstResponder()
        activeTextView?.selectedTextRange = nil
    }
}

extension Array where Element == String {
    
    internal func reduceDuplicateXML() -> [String] {
        return Array<String>(Set(self))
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
