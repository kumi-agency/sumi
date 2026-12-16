import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// One row of a rendered document.
///
/// Container blocks (lists, list items and block quotes) do not get a row of
/// their own; they show up as indentation, markers and quote bars on the
/// rows of their children.
public struct SumiItem: Identifiable {
    public enum Kind: Equatable {
        /// Paragraphs, headings and HTML blocks.
        case text
        /// A code block, shown in monospace with horizontal scrolling.
        case code(language: String?)
        /// A table, laid out from ``SumiItem/table``.
        case table
        /// A paragraph that holds nothing but an image. Only used when the
        /// renderer has an image loader.
        case image(SumiImage)
        /// A thematic break.
        case rule
    }

    /// The id of the block this row shows.
    public let id: UInt64
    public let kind: Kind
    /// The row's text. Empty for rules.
    public let text: NSAttributedString
    /// Code to copy for code blocks.
    public let code: String?
    /// The cells and layout of a table row.
    public let table: SumiTable?
    /// List bullet, number or task box, shown before the first line.
    public let marker: String?
    /// The task list item whose box is the marker, if any.
    public let task: SumiTask?
    /// Indentation level: one per enclosing list item or block quote.
    public let indent: Int
    /// Indentation levels at which a quote bar is drawn.
    public let quoteBars: [Int]
    /// Space above the row, in points.
    public let spacingBefore: CGFloat
    /// The block itself.
    public let block: Block

    /// Whether `other` shows exactly the same thing.
    public func hasSameContent(as other: SumiItem) -> Bool {
        id == other.id && block == other.block && marker == other.marker && task == other.task
            && indent == other.indent && quoteBars == other.quoteBars && spacingBefore == other.spacingBefore
            && text === other.text && table === other.table
    }
}

/// A GFM task list item, as shown by the box before its first line.
public struct SumiTask: Equatable {
    /// The id of the list item block. Pass it to `setTaskChecked` to update
    /// the Markdown source.
    public let itemId: UInt64
    /// The position of the item in its list, from 0.
    public let index: Int
    /// Whether the box is checked.
    public let checked: Bool

    public init(itemId: UInt64, index: Int, checked: Bool) {
        self.itemId = itemId
        self.index = index
        self.checked = checked
    }
}

/// Turns blocks into render items, caching attributed strings so that
/// unchanged blocks are not converted again on every streaming update.
///
/// Shared by the UIKit and AppKit views. Not thread safe: use one renderer
/// per view, from the main thread.
public final class SumiRenderer {
    public var theme: SumiTheme {
        didSet { if theme != oldValue { cache.removeAll() } }
    }

    /// The images of the document. When its loader is set, image-only
    /// paragraphs become image rows and loaded inline images replace their
    /// alternative text.
    public let images: SumiImageStore

    private var cache: [UInt64: (block: Block, text: NSAttributedString, table: SumiTable?)] = [:]

    public init(theme: SumiTheme = .default, images: SumiImageStore = SumiImageStore()) {
        self.theme = theme
        self.images = images
    }

    /// Forgets cached text that shows the image at `url`, so that the next
    /// ``items(for:)`` call draws the loaded image.
    public func invalidateImage(_ url: String) {
        cache = cache.filter { _, entry in
            !entry.block.text.spans.contains { span in
                if case .image(let source, _) = span.style { return source == url }
                return false
            }
        }
    }

    /// Forgets every cached row, for example after the image loader changed.
    public func invalidateAll() {
        cache.removeAll()
    }

    /// The rows for `blocks`, in document order.
    public func items(for blocks: [Block]) -> [SumiItem] {
        var containers: [UInt64: Block] = [:]
        var ordinals: [UInt64: UInt64] = [:]
        var itemCounts: [UInt64: Int] = [:]
        // Marker of a list item, waiting for the item's first child, and
        // whether the item is the first of its list.
        var pendingMarkers: [UInt64: (marker: String, first: Bool, task: SumiTask?)] = [:]
        var items: [SumiItem] = []
        items.reserveCapacity(blocks.count)
        var used = Set<UInt64>()

        for (index, block) in blocks.enumerated() {
            switch block.kind {
            case .listBlock, .blockQuote:
                containers[block.id] = block
                continue
            case .listItem(let task):
                containers[block.id] = block
                let marker = listMarker(for: block, task: task, containers: containers, ordinals: &ordinals)
                let listId = block.parentId ?? 0
                let position = itemCounts[listId, default: 0]
                let first = position == 0
                itemCounts[listId, default: 0] += 1
                let taskInfo = task.map { SumiTask(itemId: block.id, index: position, checked: $0) }
                let hasChildren = index + 1 < blocks.count && blocks[index + 1].parentId == block.id
                if hasChildren {
                    pendingMarkers[block.id] = (marker, first, taskInfo)
                } else {
                    // An empty item still shows its marker.
                    let context = self.context(of: block.parentId, containers: containers)
                    items.append(SumiItem(
                        id: block.id, kind: .text, text: NSAttributedString(), code: nil, table: nil,
                        marker: marker, task: taskInfo, indent: context.indent + 1, quoteBars: context.quoteBars,
                        spacingBefore: spacing(before: block, at: items.count, tight: context.tight && !first),
                        block: block
                    ))
                }
                continue
            default:
                break
            }

            let context = self.context(of: block.parentId, containers: containers)
            var marker: String?
            var task: SumiTask?
            var firstInList = false
            if let item = context.nearestItem, let pending = pendingMarkers.removeValue(forKey: item) {
                marker = pending.marker
                task = pending.task
                firstInList = pending.first
            }
            used.insert(block.id)
            let content = self.content(for: block)
            items.append(SumiItem(
                id: block.id,
                kind: kind(of: block),
                text: content.text,
                code: code(of: block),
                table: content.table,
                marker: marker,
                task: task,
                indent: context.indent,
                quoteBars: context.quoteBars,
                spacingBefore: spacing(before: block, at: items.count, tight: context.tight && !firstInList),
                block: block
            ))
        }

        if cache.count > used.count * 2 + 64 {
            cache = cache.filter { used.contains($0.key) }
        }
        return items
    }

    // MARK: - Structure

    private struct Context {
        var indent = 0
        var quoteBars: [Int] = []
        var nearestItem: UInt64?
        /// Inside a tight list: no extra space between paragraphs of items.
        var tight = false
    }

    private func context(of parentId: UInt64?, containers: [UInt64: Block]) -> Context {
        var chain: [Block] = []
        var next = parentId
        while let id = next, let parent = containers[id] {
            chain.append(parent)
            next = parent.parentId
        }
        var context = Context()
        for container in chain.reversed() {
            switch container.kind {
            case .blockQuote:
                context.quoteBars.append(context.indent)
                context.indent += 1
            case .listItem:
                context.indent += 1
            case .listBlock(_, _, let tight):
                context.tight = tight
            default:
                break
            }
        }
        if let item = chain.first(where: { if case .listItem = $0.kind { return true } else { return false } }) {
            context.nearestItem = item.id
        }
        return context
    }

    private func listMarker(
        for item: Block,
        task: Bool?,
        containers: [UInt64: Block],
        ordinals: inout [UInt64: UInt64]
    ) -> String {
        if let task { return task ? "\u{2611}" : "\u{2610}" }
        guard let listId = item.parentId, let list = containers[listId],
              case .listBlock(let ordered, let start, _) = list.kind
        else { return "\u{2022}" }
        let n = ordinals[listId, default: 0]
        ordinals[listId] = n + 1
        if ordered { return "\(start + n)." }
        // Alternate bullets by how many lists enclose this one.
        var level = 0
        var next = list.parentId
        while let id = next, let parent = containers[id] {
            if case .listBlock = parent.kind { level += 1 }
            next = parent.parentId
        }
        return ["\u{2022}", "\u{25E6}", "\u{25AA}"][level % 3]
    }

    private func spacing(before block: Block, at position: Int, tight: Bool) -> CGFloat {
        if position == 0 { return 0 }
        if case .heading = block.kind { return theme.blockSpacing + theme.headingSpacing }
        return tight ? theme.blockSpacing / 4 : theme.blockSpacing
    }

    // MARK: - Content

    private func kind(of block: Block) -> SumiItem.Kind {
        switch block.kind {
        case .codeBlock(let language, _): return .code(language: language)
        case .table: return .table
        case .thematicBreak: return .rule
        case .paragraph where images.isEnabled:
            return SumiImage.block(block).map { .image($0) } ?? .text
        default: return .text
        }
    }

    private func code(of block: Block) -> String? {
        switch block.kind {
        case .codeBlock: return block.text.raw
        default: return nil
        }
    }

    private func content(for block: Block) -> (text: NSAttributedString, table: SumiTable?) {
        if let cached = cache[block.id], cached.block == block {
            return (cached.text, cached.table)
        }
        let text = makeText(for: block)
        var table: SumiTable?
        if case .table(let alignments, let header, let rows) = block.kind {
            table = SumiTable(alignments: alignments, header: header, rows: rows, theme: theme)
        }
        cache[block.id] = (block, text, table)
        return (text, table)
    }

    private func makeText(for block: Block) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = theme.lineSpacing
        let result: NSMutableAttributedString
        switch block.kind {
        case .heading(let level):
            result = NSMutableAttributedString(attributedString: SumiAttributedText.make(
                block.text, font: theme.headingFont(level: Int(level)), color: theme.textColor, theme: theme))
        case .codeBlock(let language, _):
            result = NSMutableAttributedString(string: block.text.raw, attributes: [
                .font: theme.codeFont, .foregroundColor: theme.textColor,
            ])
            if let colors = theme.syntaxColors, let language, !language.isEmpty {
                SumiRenderer.highlight(result, language: language, colors: colors)
            }
        case .htmlBlock:
            result = NSMutableAttributedString(string: block.text.raw, attributes: [
                .font: theme.codeFont, .foregroundColor: theme.secondaryTextColor,
            ])
        case .table(_, let header, let rows):
            result = tableText(header: header, rows: rows)
        case .thematicBreak:
            return NSAttributedString()
        default:
            result = NSMutableAttributedString(attributedString: SumiAttributedText.make(
                block.text, font: theme.bodyFont, color: theme.textColor, theme: theme))
        }
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: result.length))
        if images.isEnabled { insertInlineImages(into: result) }
        return result
    }

    /// Colors the tokens of the code in `text`.
    static func highlight(_ text: NSMutableAttributedString, language: String, colors: SumiSyntaxColors) {
        let length = UInt32(text.length)
        for token in highlightCode(code: text.string, language: language) {
            guard let color = colors.color(for: token.kind), token.utf16End <= length else { continue }
            let range = NSRange(location: Int(token.utf16Start), length: Int(token.utf16End - token.utf16Start))
            text.addAttribute(.foregroundColor, value: color, range: range)
        }
    }

    /// Replaces the alternative text of inline images that have loaded with
    /// the images, one line high.
    private func insertInlineImages(into text: NSMutableAttributedString) {
        var ranges: [(NSRange, String)] = []
        text.enumerateAttribute(.sumiImage, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let url = value as? String { ranges.append((range, url)) }
        }
        // Adjacent runs of one image (for example partly bold alt text)
        // become one image.
        var merged: [(NSRange, String)] = []
        for (range, url) in ranges {
            if let last = merged.last, last.1 == url, NSMaxRange(last.0) == range.location {
                merged[merged.count - 1].0.length += range.length
            } else {
                merged.append((range, url))
            }
        }
        for (range, url) in merged.reversed() {
            guard let image = images.image(for: url), image.size.height > 0 else { continue }
            let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? PlatformFont ?? theme.bodyFont
            let height = ceil(font.ascender - font.descender)
            let width = ceil(height * image.size.width / image.size.height)
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = CGRect(x: 0, y: font.descender, width: width, height: height)
            let replacement = NSMutableAttributedString(attachment: attachment)
            var attributes = text.attributes(at: range.location, effectiveRange: nil)
            attributes[.attachment] = attachment
            replacement.addAttributes(attributes, range: NSRange(location: 0, length: replacement.length))
            text.replaceCharacters(in: range, with: replacement)
        }
    }

    /// The text of a table as tab-separated lines, for accessibility and
    /// copying. The table itself is drawn from ``SumiTable``.
    private func tableText(header: [StyledText], rows: [TableRow]) -> NSMutableAttributedString {
        let lines = ([header] + rows.map(\.cells)).map { $0.map(\.raw).joined(separator: "\t") }
        return NSMutableAttributedString(string: lines.joined(separator: "\n"), attributes: [
            .font: theme.bodyFont, .foregroundColor: theme.textColor,
        ])
    }
}
