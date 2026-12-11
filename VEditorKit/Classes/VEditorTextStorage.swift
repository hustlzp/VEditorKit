//
//  VEditorTextStorage.swift
//  VEditorKit
//
//  Created by Geektree0101 on 01/02/19.
//  Copyright © 2019 Geektree0101. All rights reserved.
//

import Foundation

final public class VEditorTextStorage: NSTextStorage {
    
    enum TypingStstus {
        case typing
        case remove
        case paste
        case none
    }
    
    internal var internalAttributedString: NSMutableAttributedString = .init() {
        didSet {
            self.internalString = internalAttributedString.string
        }
    }
    internal var internalString: String = ""
    
    internal var status: TypingStstus = .none
    internal var currentTypingAttribute: [NSAttributedString.Key: Any] = [:]
    
    override public var string: String {
        return self.internalString
    }
    
    override public func attributes(at location: Int,
                                    effectiveRange range: NSRangePointer?) -> [NSAttributedString.Key: Any] {
        guard location >= 0, self.internalAttributedString.length > location else { return [:] }
        return internalAttributedString.attributes(at: location, effectiveRange: range)
    }
    
    override public func setAttributes(_ attrs: [NSAttributedString.Key: Any]?,
                                       range: NSRange) {
        let totalLength = internalAttributedString.length
        guard range.location != NSNotFound,
              range.location >= 0,
              range.length >= 0,
              range.location <= totalLength,
              range.length <= totalLength - range.location else { return }
        
        switch status {
        case .typing, .paste: break
        default: return
        }
        
        self.beginEditing()
        self.internalAttributedString.setAttributes(attrs, range: range)
        self.edited(.editedAttributes, range: range, changeInLength: 0)
        self.endEditing()
    }
    
    override public func setAttributedString(_ attrString: NSAttributedString) {
        self.status = .paste
        super.setAttributedString(attrString)
    }
    
    override public func processEditing() {
        switch status {
        case .typing:
            guard !self.currentTypingAttribute.isEmpty else { break }
            self.internalAttributedString
                .setAttributes(self.currentTypingAttribute,
                               range: self.editedRange)
        default:
            break
        }
        super.processEditing()
    }
    
    override public func replaceCharacters(in range: NSRange, with str: String) {
        if self.status != .paste {
            self.status = str.isEmpty ? .remove: .typing
        }
        
        self.beginEditing()
        self.internalAttributedString
            .replaceCharacters(in: range, with: str)
        self.replaceTextString(in: range, with: str)
        self.edited(.editedCharacters,
                    range: range,
                    changeInLength: str.utf16.count - range.length)
        self.endEditing()
    }
    
    internal func replaceTextString(in range: NSRange, with string: String) {
        let utf16String = internalString.utf16
        let startIndex = utf16String.index(utf16String.startIndex, offsetBy: range.location)
        let endIndex = utf16String.index(startIndex, offsetBy: range.length)
        internalString.replaceSubrange(startIndex..<endIndex, with: string)
    }
}

extension VEditorTextStorage {

    /**
     Convert to paragraph block range
     
     - parameters:
     - range: recommend parameter is selectedRange.
     
     - returns: Paragraph Block Range
     */
    public func paragraphBlockRange(_ range: NSRange) -> NSRange {
        return NSString(string: self.internalAttributedString.string)
            .paragraphRange(for: range)
    }
    
}

extension Dictionary where Key == NSAttributedString.Key, Value == Any {
    
    internal func typingAttribute() -> [String: Any] {
        var dict: [String: Any] = [:]
        self.forEach({ key, value in
            dict[key.rawValue] = value
        })
        return dict
    }
}
