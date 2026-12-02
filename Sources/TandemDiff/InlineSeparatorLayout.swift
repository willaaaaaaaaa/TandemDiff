import AppKit
import CoreText

final class InlineSeparatorLayout: NSLayoutManager, NSLayoutManagerDelegate, NSTextStorageDelegate {
    private enum Separator: UInt16, CaseIterable {
        case nextLine = 0x0085
        case lineSeparator = 0x2028
        case paragraphSeparator = 0x2029

        var marker: Unicode.Scalar {
            switch self {
            case .nextLine: "␤"
            case .lineSeparator: "↵"
            case .paragraphSeparator: "¶"
            }
        }
    }

    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let separators = CharacterSet(charactersIn: String(decoding: Separator.allCases.map(\.rawValue), as: UTF16.self))
    private static let lineEndings = CharacterSet(charactersIn: "\r\n")

    static func requiresInlineLayout(_ text: String) -> Bool {
        text.rangeOfCharacter(from: separators) != nil
    }

    private struct Marker {
        let font: NSFont
        let glyph: CGGlyph
    }

    private static let markers = Separator.allCases.reduce(into: [Separator: Marker]()) { markers, separator in
        let marker = String(separator.marker)
        let font = CTFontCreateForString(InlineSeparatorLayout.font, marker as CFString, CFRange(location: 0, length: 1))
        var code = UInt16(separator.marker.value), glyph: CGGlyph = 0
        if CTFontGetGlyphsForCharacters(font, &code, &glyph, 1) {
            markers[separator] = Marker(font: font, glyph: glyph)
        }
    }

    override init() {
        super.init()
        delegate = self
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        delegate = self
    }

    override func processEditing(for storage: NSTextStorage, edited mask: NSTextStorageEditActions, range: NSRange,
                                 changeInLength delta: Int, invalidatedRange: NSRange) {
        var update = invalidatedRange
        if update.location > 0 {
            let source = storage.mutableString
            let preceding = NSRange(location: 0, length: update.location)
            let lastEnding = source.rangeOfCharacter(from: Self.lineEndings, options: [.backwards, .literal], range: preceding)
            let lineStart = lastEnding.location == NSNotFound ? 0 : NSMaxRange(lastEnding)
            let beforeEdit = NSRange(location: lineStart, length: update.location - lineStart)
            // TextKit can restart incremental layout at its paragraph boundary inside our logical line.
            if source.rangeOfCharacter(from: Self.separators, options: .literal, range: beforeEdit).location != NSNotFound {
                update = NSRange(location: lineStart, length: NSMaxRange(update) - lineStart)
            }
        }
        super.processEditing(for: storage, edited: mask, range: range, changeInLength: delta, invalidatedRange: update)
    }

    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
        // TextKit can assign an emoji font to a separator next to a joiner or variation selector.
        applyMarkerFonts(to: storage, in: range)
    }

    func applyMarkerFonts(to storage: NSMutableAttributedString, in range: NSRange) {
        let source = storage.mutableString
        var search = range
        while search.length > 0 {
            let match = source.rangeOfCharacter(from: Self.separators, options: .literal, range: search)
            guard match.location != NSNotFound else { break }
            search = NSRange(location: NSMaxRange(match), length: NSMaxRange(range) - NSMaxRange(match))
            if let separator = Separator(rawValue: source.character(at: match.location)), let marker = Self.markers[separator],
               storage.attribute(.font, at: match.location, effectiveRange: nil) as? NSFont != marker.font {
                storage.addAttribute(.font, value: marker.font, range: match)
            }
        }
    }

    func layoutManager(_ layout: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties: UnsafePointer<GlyphProperty>,
                       characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange) -> Int {
        guard let source = layout.textStorage?.mutableString else { return 0 }
        func marker(at index: Int) -> CGGlyph? {
            guard properties[index].contains(.controlCharacter),
                  let separator = Separator(rawValue: source.character(at: characterIndexes[index])),
                  let marker = Self.markers[separator], marker.font == font else { return nil }
            return marker.glyph
        }
        guard let first = (0..<range.length).first(where: { marker(at: $0) != nil }) else { return 0 }
        var output = Array(UnsafeBufferPointer(start: glyphs, count: range.length))
        var flags = Array(UnsafeBufferPointer(start: properties, count: range.length))
        for index in first..<range.length {
            if let glyph = marker(at: index) {
                output[index] = glyph
                flags[index] = []
            }
        }
        layout.setGlyphs(output, properties: flags, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return range.length
    }

    func layoutManager(_ layout: NSLayoutManager, shouldUse action: ControlCharacterAction, forControlCharacterAt index: Int) -> ControlCharacterAction {
        guard let source = layout.textStorage?.mutableString, Separator(rawValue: source.character(at: index)) != nil else { return action }
        return .whitespace
    }
}
