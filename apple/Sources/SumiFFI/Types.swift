// The value types of the Swift bindings. They keep the names, fields,
// initializers and default values of the UniFFI-generated types they
// replace, so that code written against those compiles unchanged.
//
// FlatDecoder.swift reads them from the flat format of
// crates/sumi-ffi/src/flat.rs, field by field in the order declared here.

import Foundation

/// A parsed Markdown document.
public struct Document: Equatable, Hashable, Sendable {
    /// All blocks in document order, containers before their children.
    public var blocks: [Block]
    /// The heading outline.
    public var toc: [TocEntry]

    public init(blocks: [Block], toc: [TocEntry]) {
        self.blocks = blocks
        self.toc = toc
    }
}

/// One block of a document.
public struct Block: Equatable, Hashable, Sendable {
    /// Stable id: `(start_offset << 8) | depth`.
    public var id: UInt64
    /// Nesting depth; top-level blocks have depth 0.
    public var depth: UInt8
    /// The enclosing container's id.
    public var parentId: UInt64?
    /// What kind of block this is.
    public var kind: BlockKind
    /// Inline content (empty for containers, breaks and tables).
    public var text: StyledText
    /// The syntax tokens of a code block's text, when parsed with
    /// ``ParseOptions/highlightCode``; empty for unknown languages. `nil`
    /// for other blocks, or when highlighting is off.
    public var codeTokens: [CodeToken]?

    public init(
        id: UInt64,
        depth: UInt8,
        parentId: UInt64?,
        kind: BlockKind,
        text: StyledText,
        codeTokens: [CodeToken]? = nil
    ) {
        self.id = id
        self.depth = depth
        self.parentId = parentId
        self.kind = kind
        self.text = text
        self.codeTokens = codeTokens
    }
}

/// The kind of a block.
public enum BlockKind: Equatable, Hashable, Sendable {
    /// A paragraph.
    case paragraph
    /// A heading of level 1 to 6.
    case heading(level: UInt8)
    /// A block quote container.
    case blockQuote
    /// A list container. Named `listBlock` rather than `list`, like the
    /// Kotlin type, which must not shadow `kotlin.collections.List`.
    case listBlock(ordered: Bool, start: UInt64, tight: Bool)
    /// A list item container; `task` is set for task list items.
    case listItem(task: Bool?)
    /// A code block; `text.raw` holds the code.
    case codeBlock(language: String?, fenced: Bool)
    /// A raw HTML block; `text.raw` holds the HTML.
    case htmlBlock
    /// A thematic break.
    case thematicBreak
    /// A formula on a line of its own; `text.raw` holds the LaTeX source.
    /// Lay it out with ``mathLayout(latex:display:)`` in display style.
    case math
    /// A GFM table.
    case table(alignments: [Alignment], header: [StyledText], rows: [TableRow])
}

/// Column alignment of a table.
public enum Alignment: Equatable, Hashable, Sendable {
    case none
    case left
    case center
    case right
}

/// A table body row.
public struct TableRow: Equatable, Hashable, Sendable {
    public var cells: [StyledText]

    public init(cells: [StyledText]) {
        self.cells = cells
    }
}

/// Plain text with styled ranges in UTF-16 code units.
public struct StyledText: Equatable, Hashable, Sendable {
    public var raw: String
    public var spans: [TextSpan]

    public init(raw: String, spans: [TextSpan]) {
        self.raw = raw
        self.spans = spans
    }
}

/// A styled range, in UTF-16 code units.
public struct TextSpan: Equatable, Hashable, Sendable {
    public var utf16Start: UInt32
    public var utf16End: UInt32
    public var style: SpanStyle

    public init(utf16Start: UInt32, utf16End: UInt32, style: SpanStyle) {
        self.utf16Start = utf16Start
        self.utf16End = utf16End
        self.style = style
    }
}

/// Semantic inline style.
public enum SpanStyle: Equatable, Hashable, Sendable {
    case emphasis
    case strong
    case strikethrough
    case code
    case link(url: String, title: String)
    case image(url: String, title: String)
    case html
    /// A formula within the text. The range covers one U+FFFC character that
    /// stands for it; lay it out with ``mathLayout(latex:display:)``.
    case math(latex: String, display: Bool)
}

/// One entry of the heading outline.
public struct TocEntry: Equatable, Hashable, Sendable {
    public var level: UInt8
    public var text: String
    public var blockId: UInt64

    public init(level: UInt8, text: String, blockId: UInt64) {
        self.level = level
        self.text = text
        self.blockId = blockId
    }
}

/// How a soft line break appears in the plain text.
public enum SoftBreak: Equatable, Hashable, Sendable {
    /// As a space, like a web browser.
    case space
    /// As a newline.
    case newline
}

/// Parsing options.
public struct ParseOptions: Equatable, Hashable, Sendable {
    public var softBreak: SoftBreak
    /// Streaming only: render unclosed inline markers in the block being
    /// written as if they were closed. Frozen blocks are not affected.
    public var optimisticInline: Bool
    /// Fill in ``Block/codeTokens`` for code blocks. While streaming, the
    /// tokens of an open code block are updated incrementally and sent in
    /// ``TextEdit/tokens``.
    public var highlightCode: Bool
    /// Recognize LaTeX math: `$...$`, `$$...$$` and `math` code blocks.
    /// Off by default, so that dollar signs stay text.
    public var math: Bool

    public init(
        softBreak: SoftBreak, optimisticInline: Bool = false, highlightCode: Bool = false, math: Bool = false
    ) {
        self.softBreak = softBreak
        self.optimisticInline = optimisticInline
        self.highlightCode = highlightCode
        self.math = math
    }
}

/// An incremental update from ``StreamParser``.
///
/// Apply with: keep the first `unchangedPrefixLen` blocks, apply `textEdit`
/// to the last kept block, append `tail`, then replace the blocks listed in
/// `revised` by id.
public struct StreamPatch: Equatable, Hashable, Sendable {
    public var seq: UInt64
    public var unchangedPrefixLen: UInt32
    /// A change at the end of the last kept block's text. While a block is
    /// being written, such as an open code block, only its new text crosses
    /// the boundary instead of the whole block.
    public var textEdit: TextEdit?
    public var tail: [Block]
    public var frozenLen: UInt32
    public var revised: [Block]

    public init(
        seq: UInt64,
        unchangedPrefixLen: UInt32,
        textEdit: TextEdit?,
        tail: [Block],
        frozenLen: UInt32,
        revised: [Block]
    ) {
        self.seq = seq
        self.unchangedPrefixLen = unchangedPrefixLen
        self.textEdit = textEdit
        self.tail = tail
        self.frozenLen = frozenLen
        self.revised = revised
    }
}

/// A change at the end of a block's text. The block's id, depth, parent and
/// kind stay the same.
///
/// To apply: remove the last `removeUtf16` UTF-16 code units of `text.raw`,
/// append `insert`, set `text.spans` to `spans`, and apply `tokens` to
/// `codeTokens`.
public struct TextEdit: Equatable, Hashable, Sendable {
    /// The id of the edited block, the last block the patch keeps.
    public var blockId: UInt64
    /// UTF-16 code units removed from the end of the text, usually 0.
    public var removeUtf16: UInt32
    /// Text appended after the removal.
    public var insert: String
    /// All spans of the new text. Empty for code blocks.
    public var spans: [TextSpan]
    /// New syntax tokens of a highlighted code block.
    public var tokens: TokenEdit?

    public init(blockId: UInt64, removeUtf16: UInt32, insert: String, spans: [TextSpan], tokens: TokenEdit?) {
        self.blockId = blockId
        self.removeUtf16 = removeUtf16
        self.insert = insert
        self.spans = spans
        self.tokens = tokens
    }
}

/// New syntax tokens for the end of a code block: drop the tokens that start
/// at or after `fromUtf16` and append `tokens`. No token spans `fromUtf16`,
/// so the tokens before it stay valid.
public struct TokenEdit: Equatable, Hashable, Sendable {
    public var fromUtf16: UInt32
    public var tokens: [CodeToken]

    public init(fromUtf16: UInt32, tokens: [CodeToken]) {
        self.fromUtf16 = fromUtf16
        self.tokens = tokens
    }
}

/// What a code token is. Code between tokens is plain text.
public enum CodeTokenKind: Equatable, Hashable, Sendable {
    /// A reserved word, such as `fn`, `if` or `return`.
    case keyword
    /// A type name.
    case type
    /// A built-in constant, such as `true` or `nil`.
    case constant
    /// A string or character literal.
    case string
    /// A number literal.
    case number
    /// A comment.
    case comment
    /// The name of a called or declared function, or a macro.
    case function
    /// An attribute, annotation, decorator or preprocessor directive.
    case attribute
    /// A variable reference in shell code, such as `$HOME`.
    case variable
    /// A key in a data format, such as a JSON object key.
    case property
}

/// One token of highlighted code, with UTF-16 offsets into the code.
public struct CodeToken: Equatable, Hashable, Sendable {
    public var kind: CodeTokenKind
    public var utf16Start: UInt32
    public var utf16End: UInt32

    public init(kind: CodeTokenKind, utf16Start: UInt32, utf16End: UInt32) {
        self.kind = kind
        self.utf16Start = utf16Start
        self.utf16End = utf16End
    }
}

/// Errors from ``StreamParser``.
public enum SumiError: Swift.Error, Equatable, Hashable, Sendable {
    /// The stream was already finished.
    case AlreadyFinished
}

extension SumiError: Foundation.LocalizedError {
    public var errorDescription: String? {
        String(reflecting: self)
    }
}

// MARK: Math

/// A laid out formula, from ``mathLayout(latex:display:)``.
///
/// Coordinates are in em, the font size of the surrounding text: multiply by
/// the font size to draw. The origin is the top left corner and y grows
/// downwards; the baseline is at `y = height`.
public struct MathLayout: Equatable, Hashable, Sendable {
    /// Width of the formula.
    public var width: Float
    /// Height above the baseline.
    public var height: Float
    /// Depth below the baseline.
    public var depth: Float
    /// What to draw, in order.
    public var items: [MathItem]

    public init(width: Float, height: Float, depth: Float, items: [MathItem]) {
        self.width = width
        self.height = height
        self.depth = depth
        self.items = items
    }
}

/// One drawing command of a ``MathLayout``. `color` is `nil` for the color of
/// the surrounding text, or an explicit color as `0xRRGGBBAA`.
public enum MathItem: Equatable, Hashable, Sendable {
    /// A character of a math font, with its baseline origin at (`x`, `y`)
    /// and a font size of `size` em.
    case glyph(x: Float, y: Float, size: Float, font: MathFont, char: UInt32, color: UInt32?)
    /// A horizontal rule centered on `y`.
    case line(x: Float, y: Float, width: Float, thickness: Float, dashed: Bool, color: UInt32?)
    /// A filled rectangle; (`x`, `y`) is its top left corner.
    case rect(x: Float, y: Float, width: Float, height: Float, color: UInt32?)
    /// A path with its commands relative to (`x`, `y`). Fill each subpath on
    /// its own when `fill` is set; otherwise stroke it with a line of
    /// ``MathLayout/strokeWidth`` em.
    case path(x: Float, y: Float, fill: Bool, commands: [MathPathCommand], color: UInt32?)
}

extension MathLayout {
    /// The width, in em, of the line that strokes an unfilled path.
    public static let strokeWidth: Float = 0.04
}

/// A command of a ``MathItem/path(x:y:fill:commands:color:)``.
public enum MathPathCommand: Equatable, Hashable, Sendable {
    case moveTo(x: Float, y: Float)
    case lineTo(x: Float, y: Float)
    case cubicTo(x1: Float, y1: Float, x2: Float, y2: Float, x: Float, y: Float)
    case quadTo(x1: Float, y1: Float, x: Float, y: Float)
    case close
}

/// The fonts of formulas: KaTeX's, whose files are `KaTeX_<name>.ttf`, and
/// the system font for characters that KaTeX's fonts lack.
public enum MathFont: UInt8, CaseIterable, Equatable, Hashable, Sendable {
    case amsRegular = 0
    case caligraphicRegular
    case frakturRegular
    case frakturBold
    case mainBold
    case mainBoldItalic
    case mainItalic
    case mainRegular
    case mathBoldItalic
    case mathItalic
    case sansSerifBold
    case sansSerifItalic
    case sansSerifRegular
    case scriptRegular
    case size1Regular
    case size2Regular
    case size3Regular
    case size4Regular
    case typewriterRegular
    case system = 255

    /// The KaTeX name, such as `Main-Regular`; `nil` for ``system``.
    public var name: String? {
        switch self {
        case .amsRegular: return "AMS-Regular"
        case .caligraphicRegular: return "Caligraphic-Regular"
        case .frakturRegular: return "Fraktur-Regular"
        case .frakturBold: return "Fraktur-Bold"
        case .mainBold: return "Main-Bold"
        case .mainBoldItalic: return "Main-BoldItalic"
        case .mainItalic: return "Main-Italic"
        case .mainRegular: return "Main-Regular"
        case .mathBoldItalic: return "Math-BoldItalic"
        case .mathItalic: return "Math-Italic"
        case .sansSerifBold: return "SansSerif-Bold"
        case .sansSerifItalic: return "SansSerif-Italic"
        case .sansSerifRegular: return "SansSerif-Regular"
        case .scriptRegular: return "Script-Regular"
        case .size1Regular: return "Size1-Regular"
        case .size2Regular: return "Size2-Regular"
        case .size3Regular: return "Size3-Regular"
        case .size4Regular: return "Size4-Regular"
        case .typewriterRegular: return "Typewriter-Regular"
        case .system: return nil
        }
    }
}

/// Why a formula could not be laid out.
public struct MathError: Swift.Error, Equatable, Hashable, Sendable, LocalizedError {
    /// A description in English.
    public var message: String

    public init(message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}
