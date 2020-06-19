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
                     indexPath: IndexPath) -> UITableViewCell?
}

extension Reactive where Base: VEditorView {
    
    public var status: Observable<VEditorView.Status> {
        return base.editorStatusRelay.asObservable()
    }
    
    public func deleteContent(animated: Bool) -> Binder<IndexPath?> {
        return Binder(base) { vc, indexPath in
            vc.deleteTargetContent(indexPath, animated: animated)
        }
    }
    
    public func insertText(with: UITableView.RowAnimation = .automatic) -> Binder<IndexPath> {
        return Binder(base) { vc, indexPath in
            vc.insertEditableTextIfNeeds(indexPath, with: with)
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
        case insert(IndexPath)
    }
    
    internal enum VEditorAttributeControlScope {
        case controlTap(Bool, String)
        case location
    }
    
    private enum ContentFetchIndexScope {
        case indexPath(IndexPath)
        case splitIndex(Int)
    }
    
    open lazy var tableView: UITableView = {
        let view = UITableView()
        view.delegate = self
        view.dataSource = self
        view.backgroundColor = .white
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
    
    open var activeTextIndexPath: IndexPath? {
        guard let cell = activeTextCell else { return nil }
        return tableView.indexPath(for: cell)
    }
    
    open var activeTextView: VEditorTextView? {
        return activeTextCell?.textView
    }
    
    open let parser: VEditorParser
    open let editorRule: VEditorRule
    open var editorContents: [VEditorContent] = []
    open let editorStatusRelay = PublishRelay<Status>()
    open let disposeBag = DisposeBag()
    open weak var delegate: VEditorViewDelegate?
    open var keyboardHeight: CGFloat = 0.0
    
    private var typingControls: [VEditorTypingControlView] = []
    private var activeTextDisposeBag = DisposeBag()
    private let synchronizeContentLock = NSLock()

    private var cells: [String: UITableViewCell] = [:]
    
    public init(editorRule: VEditorRule,
                controlAreaView: UIView?) {
        self.controlAreaView = controlAreaView
        self.parser = VEditorParser(rule: editorRule)
        self.editorRule = editorRule
        super.init(frame: .zero)
        setupUserInterface()
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Private

    private func setupUserInterface() {
        self.backgroundColor = .white
        self.tableView.separatorStyle = .none
        self.tableView.showsVerticalScrollIndicator = false
        self.tableView.showsHorizontalScrollIndicator = false
        self.rxInitParser()
        
        if let typingControls = self.delegate?.getRegisterTypingControls() {
            self.registerTypingContols(typingControls)
        }
        
        if let dismissKeyboardButton = self.delegate?.dismissKeyboardButton() {
            self.observeKeyboardEvent(dismissKeyboardButton)
        }

        tableView.snp.makeConstraints { (make) in
            make.edges.equalToSuperview()
        }
    }
    
}

extension VEditorView: UITableViewDelegate, UITableViewDataSource {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return editorContents.count
    }
    
    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard indexPath.row < self.editorContents.count else { return UITableViewCell() }
        let content = self.editorContents[indexPath.row]
        let id = content.getUniqueId()
        if let cell = self.cells[id] {
            return cell
        }
        
        guard let cell = self.delegate?
            .contentCell(content,
                         indexPath: indexPath) else {
                            return UITableViewCell()
        }
        
        switch cell {
        case let textCell as VEditorTextCell:
            guard textCell.isEdit else { break }
            
            textCell.rx.becomeActive
                .subscribe(onNext: { [weak self, weak textCell] _ in
                    guard let cell = textCell else { return }
                    self?.fetchNewActiveTextView(cell)
                })
                .disposed(by: textCell.disposeBag)
        case let mediaCell as VEditorMediaCell:
            guard mediaCell.isEdit else { break }
            
            mediaCell.didTapDeleteObservable
                .compactMap { (_) -> IndexPath? in
                    return self.tableView.indexPath(for: mediaCell)
                }.bind(to: self.rx.deleteContent(animated: true))
                .disposed(by: mediaCell.disposeBag)
            
            mediaCell.didTapTextInsertObservable
                .compactMap({ (_) -> IndexPath? in
                    return self.tableView.indexPath(for: mediaCell)
                })
                .bind(to: self.rx.insertText())
                .disposed(by: mediaCell.disposeBag)
        default:
            break
        }
        
        return cell
    }

//    private func removeUnusedInternalASTableCellViewIfNeeds() {
//        // Bug Issue:  https://github.com/TextureGroup/Texture/issues/1407
//        let currentActiveTextASCellView = self.activeTextContainCell?.view.superview?.superview
//
//        let invalidSubViews = self.tableView.view.subviews
//            .filter({ subView -> Bool in
//                return !self.tableView.view.visibleCells.map({ $0.frame }).contains(subView.frame)
//            })
//            .filter({ $0 != currentActiveTextASCellView })
//
//        guard !invalidSubViews.filter({ $0 != currentActiveTextASCellView }).isEmpty else { return }
//
//        for view in invalidSubViews {
//            view.removeFromSuperview()
//        }
//    }
    
//    open func scrollViewDidScroll(_ scrollView: UIScrollView) {
//        self.removeUnusedInternalASTableCellViewIfNeeds()
//    }
    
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
        let a = self.tableView.visibleCells
            .compactMap({ $0 as? VEditorTextCell })

        guard let aciveTextCell: VEditorTextCell? =
            self.tableView.visibleCells
                .compactMap({ $0 as? VEditorTextCell })
                .filter({ $0?.textView.isFirstResponder ?? false })
                .first else {
                    return nil
        }
        return activeTextCell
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
                              section: section,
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
                               section: Int = 0,
                               scrollPosition: UITableView.ScrollPosition = .bottom,
                               animated: Bool = true) {
        switch getContentFetchIndexPath(scope, section: section) {
        case .indexPath(let indexPath):
            self.insertContents(contents,
                                indexPath: indexPath,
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
                             indexPath: IndexPath,
                             scrollPosition: UITableView.ScrollPosition = .bottom,
                             animated: Bool = true) {
        guard self.isContentFetchAvailable(contents) else {
            fatalError("VEditorFatalError: Do not pass NSAttributedString on content parameter")
        }
        
        self.editorContents.insert(contentsOf: contents, at: indexPath.row)
        
        var contentIndexPaths: [IndexPath] = contents.enumerated().map({ index, _ -> IndexPath in
            return .init(row: indexPath.row + index, section: indexPath.section)
        })
        
        // NOTE: ** automatically append textContent if last is mediaContent **
        if !(self.editorContents.last is NSAttributedString),
            let lastRow = contentIndexPaths.last?.row {
            contentIndexPaths.append(.init(row: lastRow + 1, section: indexPath.section))
            self.editorContents.append(NSAttributedString(string: ""))
        }
        
        self.tableView.performBatchUpdates({
            self.tableView.insertRows(at: contentIndexPaths,
                                      with: animated ? .automatic: .none)
        }, completion: { fin in
            guard fin, let lastIndexPath = contentIndexPaths.last else { return }
            self.tableView.scrollToRow(at: lastIndexPath,
                                       at: scrollPosition,
                                       animated: animated)
        })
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
        guard let indexPath = self.activeTextIndexPath,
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
        
        if editorContents.count == indexPath.row + 1 {
            self.editorContents.append(contentsOf: insertItems)
        } else{
            self.editorContents.insert(contentsOf: insertItems, at: indexPath.row + 1)
        }
        
        let contentIndexPaths: [IndexPath] = contents.enumerated().map({ index, _ -> IndexPath in
            return .init(row: indexPath.row + 1 + index, section: indexPath.section)
        })
        let splitedTextIndexPath: IndexPath = .init(row: (contentIndexPaths.last?.row ?? 0) + 1,
                                                    section: indexPath.section)
        
        // STEP3: Fetch Placeholder or MediaContent with splitted text
        self.tableView.performBatchUpdates({
            self.tableView.insertRows(at: contentIndexPaths + [splitedTextIndexPath],
                                      with: animated ? .automatic: .none)
        }, completion: { fin in
            guard fin else { return }
            self.activeTextView?.setNeedsLayout()
            if let cellView = self.tableView.cellForRow(at: splitedTextIndexPath) as? VEditorTextCell {
                self.fetchNewActiveTextView(cellView)
            }
            self.tableView.scrollToRow(at: splitedTextIndexPath,
                                       at: scrollPosition,
                                       animated: animated)
        })
    }
    
    /**
     Editable textView insertion if needs
     
     - parameters:
     - indexPath: insert target indexPath
     - with: UITableView rowAnimation, default is automatic
     */
    open func insertEditableTextIfNeeds(_ indexPath: IndexPath,
                                        with: UITableView.RowAnimation = .automatic) {
        let beforeIndex: Int = max(0, indexPath.row - 1)
        guard !(self.editorContents[beforeIndex] is NSAttributedString) else { return }
        var defaultAttributes = self.editorRule.defaultAttribute()
        defaultAttributes[VEditorAttributeKey] = [self.editorRule.defaultStyleXMLTag]
        let emptyAttributedText = NSAttributedString(string: "",
                                                     attributes: defaultAttributes)
        
        self.editorContents.insert(emptyAttributedText, at: indexPath.row)
        let targetIndexPath: IndexPath =
            .init(row: indexPath.row, section: indexPath.section)
        
        self.tableView.performBatchUpdates({
            self.tableView.insertRows(at: [targetIndexPath], with: with)
        }, completion: { fin in
            guard fin else { return }
            guard let cell = self.tableView
                .cellForRow(at: targetIndexPath) as? VEditorTextCell else {
                    return
            }
            self.fetchNewActiveTextView(cell)
        })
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
        return VEditorXMLBuilder.shared
            .buildXML(self.editorContents,
                      rule: customRule ?? editorRule,
                      packageTag: packageTag)
    }
    
    /**
     Synchronize contents fetching
     
     - important: You can use this method before make & save editor draft
     
     - parameters:
     - section: editor target section
     - complate: complate syncronize callback
     */
    open func synchronizeFetchContents(in section: Int = 0) {
        defer { self.synchronizeContentLock.unlock() }
        self.synchronizeContentLock.lock()
        
        let numberOfSection = self.tableView.numberOfSections
        guard section >= 0, section < numberOfSection else {
            fatalError("Invalid access section \(section) in \(numberOfSection)")
        }
        
        let rowsCount = tableView.numberOfRows(inSection: section)
        let cells = (0 ..< rowsCount)
            .map({ IndexPath(row: $0, section: section) })
            .map({ tableView.cellForRow(at: $0) })
            .compactMap({ $0 as? VEditorTextCell })
        
        for cell in cells {
            guard let index = tableView.indexPath(for: cell)?.row else { return }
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
    open func mergeTextContents(from deleteTargetIndexPath: IndexPath,
                                to mergeTargetIndexPath: IndexPath) -> Bool {
        guard deleteTargetIndexPath.row < self.editorContents.count,
            mergeTargetIndexPath.row < self.editorContents.count,
            deleteTargetIndexPath.row >= 0,
            mergeTargetIndexPath.row >= 0 else { return false }
        
        guard let targetCell = tableView.cellForRow(at: deleteTargetIndexPath) as? VEditorTextCell,
            let sourceCell = tableView.cellForRow(at: mergeTargetIndexPath) as? VEditorTextCell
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
    open func deleteTargetContent(_ indexPath: IndexPath?, animated: Bool) {
        guard let indexPath = indexPath,
            indexPath.row < self.editorContents.count else { return }
        var deleteIndexPaths: [IndexPath] = [indexPath]
        let beforeIndex = IndexPath(row: indexPath.row - 1, section: indexPath.section)
        let afterIndex = IndexPath(row: indexPath.row + 1, section: indexPath.section)
        
        if self.mergeTextContents(from: afterIndex, to: beforeIndex) {
            deleteIndexPaths.append(afterIndex)
            self.editorContents.removeSubrange(indexPath.row...afterIndex.row)
        } else {
            self.editorContents.remove(at: indexPath.row)
        }
        
        self.tableView.performBatchUpdates({
            self.tableView.deleteRows(at: deleteIndexPaths,
                                      with: animated ? .automatic: .none)
        }, completion: nil)
    }
    
    /**
     Observe keyboard event and observe dismiss button touchUpInside event.
     
     - parameters:
     - control: Dismiss keyboard button
     */
    @discardableResult open func observeKeyboardEvent(_ control: UIControl?) -> Self {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keyboardWillShow),
                                               name: UIResponder.keyboardWillShowNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keyboardWillHide),
                                               name: UIResponder.keyboardWillHideNotification,
                                               object: nil)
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
     Keyboard will show
     */
    @objc open func keyboardWillShow(notification: Notification) {
        guard let keyboardSize = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else {
            return
        }
        self.keyboardHeight = keyboardSize.height
        self.enableAllOfTypingControls()
        
        if let cell = self.loadActiveTextCell() {
            self.activeTextCell = cell
        }
        
//        self.transitionLayout(withAnimation: true,
//                              shouldMeasureAsync: false,
//                              measurementCompletion: nil)
    }
    
    /**
     Keyboard will show
     */
    @objc open func keyboardWillHide(notification: Notification) {
        self.keyboardHeight = 0.0
        self.disableAllOfTypingControls()
//        self.transitionLayout(withAnimation: true,
//                              shouldMeasureAsync: false,
//                              measurementCompletion: nil)
    }
}

extension VEditorView {
    
    internal func observeActiveTextView() {
        self.activeTextDisposeBag = DisposeBag()
        
        activeTextView?.rx.currentLocationXMLTags
            .subscribe(onNext: { [weak self] activeXMLs in
                self?.enableAllOfTypingControls()
                self?.currentAttributeFetch(.location,
                                            activeXMLs: activeXMLs,
                                            isBlockStyle: false)
            }).disposed(by: activeTextDisposeBag)

//        activeTextView?.rx.caretRect
//            .subscribe(onNext: { [weak self] rect in
//                self?.scrollToCursor(rect)
//            }).disposed(by: activeTextDisposeBag)
        
//        activeTextView?.rx.generateLinkPreview
//            .subscribe(onNext: { [weak self] link, index in
//                self?.generateLinkPreview(link, splitIndex: index)
//            }).disposed(by: activeTextDisposeBag)
        
        activeTextView?.rx.textEmptied
            .subscribe(onNext: { [weak self] () in
                self?.deleteUnnecessaryEditableTextIfNeeds()
            }).disposed(by: activeTextDisposeBag)
        
        activeTextView?.forceFetchCurrentLocationAttribute()
    }
    
    @objc private func didTapTypingControl(_ sender: VEditorTypingControlView) {
        guard !sender.isExternalHandler else { return }
        guard let activeTextView = self.loadActiveTextCell() else { return }
        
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
        case .location:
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
        
        var currentActiveXMLs: [String] = typingControls
            .filter({ $0.isSelected })
            .map({ $0.xmlTag })
        
        if currentActiveXMLs.isEmpty {
            currentActiveXMLs.append(editorRule.defaultStyleXMLTag)
        }
        
        let initialStyle = VEditorStyle([.extraAttributes([VEditorAttributeKey: currentActiveXMLs])])
        
        let currentAttribute: VEditorStyleAttribute = currentActiveXMLs
            .map({ self.editorRule.paragraphStyle($0, attributes: [:]) })
            .filter { $0 != nil }
            .map { $0! }
            .reduce(initialStyle, { result, style -> VEditorStyle in
                return result.byAdding(stringStyle: style)
            }).attributes

//        self.activeTextView?.updateCurrentTypingAttribute(currentAttribute,
//                                                          isBlock: isBlockStyle)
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
    
//    private func scrollToCursor(_ caretRect: CGRect) {
//        var visibleRect =
//            self.tableView.view.convert(caretRect,
//                                        from: self.activeTextView?.view)
//        visibleRect.origin.y = min(visibleRect.origin.y,
//                                   self.tableView.view.contentSize.height)
//        (self.tableView.view as UIScrollView)
//            .scrollRectToVisible(visibleRect, animated: false)
//    }
    
//    private func generateLinkPreview(_ url: URL, splitIndex: Int) {
//        guard let tag = self.editorRule.linkStyleXMLTag else { return }
//        let content = VEditorPlaceholderContent(xmlTag: tag, model: url as Any)
//        self.insertContents([content], splitIndex: splitIndex)
//    }
    
    private func deleteUnnecessaryEditableTextIfNeeds(with: UITableView.RowAnimation = .automatic) {
        guard let indexPath = self.activeTextIndexPath,
            self.editorContents.count > 1,
            indexPath.row != self.editorContents.count - 1 else { return }
        
        self.resignActiveTextView()
        self.editorContents.remove(at: indexPath.row)
        self.tableView.deleteRows(at: [indexPath], with: with)
    }
    
    private func rxInitParser() {
        parser.rx.result
            .subscribe(onNext: { [weak self] scope in
                switch scope {
                case .success(let contents):
                    self?.editorStatusRelay.accept(.some)
                    self?.editorContents = contents
                    self?.tableView.reloadData()
                case .error(let error):
                    self?.editorStatusRelay.accept(.error(error))
                }
            }).disposed(by: disposeBag)
    }
    
    private func getContentFetchIndexPath(_ scope: MediaAppendScope,
                                          section: Int) -> ContentFetchIndexScope {
        switch scope {
        case .automatic:
            if let activeTextView = self.activeTextView {
                if activeTextView.selectedRange.location == 0,
                    let cell = activeTextCell,
                    let indexPath = tableView.indexPath(for: cell) {
                    return .indexPath(indexPath)
                } else {
                    return .splitIndex(activeTextView.selectedRange.location)
                }
            } else {
                let lastIndex: Int = max(0, self.editorContents.count)
                return .indexPath(.init(row: lastIndex, section: section))
            }
        case .first:
            return .indexPath(.init(row: 0, section: section))
        case .last:
            let lastIndex: Int = max(0, self.editorContents.count)
            return .indexPath(.init(row: lastIndex, section: section))
        case .insert(let indexPath):
            return .indexPath(indexPath)
        }
    }
    
    private func isContentFetchAvailable(_ contents: [VEditorContent]) -> Bool {
        return !contents.contains(where: { $0 is NSAttributedString })
    }
    
}
    
extension Array where Element == String {
    
    internal func reduceDuplicateXML() -> [String] {
        return Array<String>(Set(self))
    }
}
