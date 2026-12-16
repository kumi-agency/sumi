#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import SumiCore

/// A scrolling Markdown view for macOS.
///
/// Built on a view-based `NSTableView` with one row per block. Rows use
/// read-only TextKit 2 `NSTextView`s, so text selection, the context menu
/// and the copy shortcut work as in any native text view. Row heights are
/// measured with TextKit 2 and cached per block; during streaming only the
/// rows that changed are reloaded.
public final class SumiDocumentView: NSView {
    /// Called when a link is clicked. If `nil`, the system opens the link.
    public var onLinkTap: ((URL) -> Void)?
    /// Called by a code block's copy button with the code and its language.
    /// If `nil`, the code is copied to the general pasteboard.
    public var onCodeCopy: ((String, String?) -> Void)?

    /// The theme. Setting it re-renders every row.
    public var theme: SumiTheme {
        get { renderer.theme }
        set {
            guard newValue != renderer.theme else { return }
            renderer.theme = newValue
            heights.removeAll()
            items = renderer.items(for: blocks)
            tableView.reloadData()
        }
    }

    /// Padding around the document, in points.
    public var contentInset = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20) {
        didSet { heights.removeAll(); tableView.reloadData() }
    }

    public let scrollView = NSScrollView()
    public let tableView = NSTableView()

    /// The blocks currently shown.
    public private(set) var blocks: [Block] = []
    /// The rows currently shown.
    public private(set) var items: [SumiItem] = []

    private let renderer: SumiRenderer
    fileprivate let measurer = SumiTextMeasurer()
    private var heights: [UInt64: (width: CGFloat, height: CGFloat)] = [:]
    private var lastWidth: CGFloat = 0

    public init(frame: NSRect = .zero, theme: SumiTheme = .default) {
        renderer = SumiRenderer(theme: theme)
        super.init(frame: frame)
        setUp()
    }

    public required init?(coder: NSCoder) {
        renderer = SumiRenderer()
        super.init(coder: coder)
        setUp()
    }

    /// Parses `markdown` and shows it.
    public func setMarkdown(_ markdown: String) {
        setBlocks(parse(markdown: markdown, options: nil).blocks)
    }

    /// Shows `blocks`, reloading only the rows whose content changed.
    public func setBlocks(_ blocks: [Block]) {
        self.blocks = blocks
        let old = items
        let new = renderer.items(for: blocks)
        items = new

        var same = 0
        var changed = IndexSet()
        while same < old.count, same < new.count, old[same].id == new[same].id {
            if !old[same].hasSameContent(as: new[same]) {
                changed.insert(same)
                heights[new[same].id] = nil
            }
            same += 1
        }
        for item in new[same...] { heights[item.id] = nil }

        tableView.beginUpdates()
        if same < old.count {
            tableView.removeRows(at: IndexSet(integersIn: same..<old.count), withAnimation: [])
        }
        if same < new.count {
            tableView.insertRows(at: IndexSet(integersIn: same..<new.count), withAnimation: [])
        }
        tableView.endUpdates()
        if !changed.isEmpty {
            tableView.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0))
            tableView.noteHeightOfRows(withIndexesChanged: changed)
        }
    }

    public override func layout() {
        super.layout()
        let width = rowWidth
        if abs(width - lastWidth) > 0.5 {
            lastWidth = width
            if !items.isEmpty {
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<items.count))
            }
        }
    }

    // MARK: - Setup

    private var rowWidth: CGFloat {
        max(tableView.bounds.width, scrollView.contentSize.width)
    }

    private func setUp() {
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        addSubview(scrollView)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("block"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.intercellSpacing = .zero
        tableView.selectionHighlightStyle = .none
        tableView.backgroundColor = .clear
        tableView.usesAutomaticRowHeights = false
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        scrollView.documentView = tableView
        tableView.sizeLastColumnToFit()
    }

    fileprivate func copy(_ item: SumiItem) {
        guard let code = item.code else { return }
        var language: String?
        if case .code(let lang) = item.kind { language = lang }
        if let onCodeCopy {
            onCodeCopy(code, language)
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
        }
    }

    fileprivate func height(of item: SumiItem, width: CGFloat) -> CGFloat {
        if let cached = heights[item.id], abs(cached.width - width) < 0.5 {
            return cached.height
        }
        let layout = SumiRowLayout(item: item, theme: theme, inset: contentInset, width: width)
        let height: CGFloat
        switch item.kind {
        case .rule:
            height = layout.top + 17
        case .text:
            height = layout.top + measurer.size(of: item.text, width: layout.textWidth).height
        case .code, .table:
            let code = measurer.size(of: item.text, width: nil)
            height = layout.top + layout.codeHeader + code.height + 2 * theme.codePadding
        }
        let result = ceil(max(height, 1))
        heights[item.id] = (width, result)
        return result
    }
}

extension SumiDocumentView: NSTableViewDataSource, NSTableViewDelegate {
    public func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    public func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row < items.count else { return 1 }
        return height(of: items[row], width: rowWidth)
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]
        let identifier: NSUserInterfaceItemIdentifier
        switch item.kind {
        case .text: identifier = SumiTextRow.identifier
        case .code, .table: identifier = SumiCodeRow.identifier
        case .rule: identifier = SumiRuleRow.identifier
        }
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? SumiRow ?? {
            switch item.kind {
            case .text: return SumiTextRow()
            case .code, .table: return SumiCodeRow()
            case .rule: return SumiRuleRow()
            }
        }()
        view.document = self
        view.configure(item, theme: theme, inset: contentInset)
        return view
    }

    public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        false
    }
}

// MARK: - Measuring

/// Measures attributed strings with TextKit 2, matching what the text views
/// in the rows draw.
final class SumiTextMeasurer {
    private let storage = NSTextContentStorage()
    private let layoutManager = NSTextLayoutManager()
    private let container = NSTextContainer(size: .zero)

    init() {
        container.lineFragmentPadding = 0
        layoutManager.textContainer = container
        storage.addTextLayoutManager(layoutManager)
    }

    /// The size of `text` wrapped at `width`, or unwrapped if `width` is nil.
    func size(of text: NSAttributedString, width: CGFloat?) -> CGSize {
        guard text.length > 0 else { return .zero }
        container.size = CGSize(width: width ?? 1_000_000, height: 0)
        storage.attributedString = text
        layoutManager.ensureLayout(for: layoutManager.documentRange)
        let bounds = layoutManager.usageBoundsForTextContainer
        return CGSize(width: ceil(bounds.maxX), height: ceil(bounds.height))
    }
}

/// Geometry shared by measuring and drawing a row.
struct SumiRowLayout {
    let top: CGFloat
    let left: CGFloat
    let textWidth: CGFloat
    let codeHeader: CGFloat

    init(item: SumiItem, theme: SumiTheme, inset: NSEdgeInsets, width: CGFloat) {
        top = item.spacingBefore
        left = inset.left + CGFloat(item.indent) * theme.indentWidth
        textWidth = max(20, width - left - inset.right)
        codeHeader = item.kind == .table ? 0 : 24
    }
}

// MARK: - Rows

class SumiRow: NSTableCellView {
    weak var document: SumiDocumentView?
    var item: SumiItem?
    var theme = SumiTheme.default
    var inset = NSEdgeInsets()
    private var bars: [NSView] = []

    override var isFlipped: Bool { true }

    func configure(_ item: SumiItem, theme: SumiTheme, inset: NSEdgeInsets) {
        self.item = item
        self.theme = theme
        self.inset = inset
        needsLayout = true
    }

    var rowLayout: SumiRowLayout? {
        guard let item else { return nil }
        let width = document.map { max($0.tableView.bounds.width, bounds.width) } ?? bounds.width
        return SumiRowLayout(item: item, theme: theme, inset: inset, width: width)
    }

    override func layout() {
        super.layout()
        guard let item else { return }
        while bars.count < item.quoteBars.count {
            let bar = NSView()
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 1.5
            addSubview(bar)
            bars.append(bar)
        }
        for (i, bar) in bars.enumerated() {
            guard i < item.quoteBars.count else {
                bar.isHidden = true
                continue
            }
            bar.isHidden = false
            bar.layer?.backgroundColor = theme.quoteBarColor.cgColor
            let x = inset.left + CGFloat(item.quoteBars[i]) * theme.indentWidth + 2
            bar.frame = NSRect(x: x, y: item.spacingBefore, width: 3, height: max(0, bounds.height - item.spacingBefore))
        }
    }
}

final class SumiTextRow: SumiRow, NSTextViewDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("SumiTextRow")
    private let text = NSTextView(usingTextLayoutManager: true)
    private let marker = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.textContainerInset = .zero
        text.textContainer?.lineFragmentPadding = 0
        text.textContainer?.widthTracksTextView = true
        text.isVerticallyResizable = false
        text.isHorizontallyResizable = false
        text.delegate = self
        marker.alignment = .right
        addSubview(text)
        addSubview(marker)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func configure(_ item: SumiItem, theme: SumiTheme, inset: NSEdgeInsets) {
        super.configure(item, theme: theme, inset: inset)
        text.linkTextAttributes = [.foregroundColor: theme.linkColor, .cursor: NSCursor.pointingHand]
        text.textStorage?.setAttributedString(item.text)
        marker.isHidden = item.marker == nil
        marker.stringValue = item.marker ?? ""
        marker.font = theme.bodyFont
        marker.textColor = theme.secondaryTextColor
    }

    override func layout() {
        super.layout()
        guard let layout = rowLayout else { return }
        text.frame = NSRect(x: layout.left, y: layout.top, width: layout.textWidth, height: max(0, bounds.height - layout.top))
        marker.sizeToFit()
        marker.frame = NSRect(
            x: layout.left - marker.frame.width - 6, y: layout.top,
            width: marker.frame.width, height: marker.frame.height
        )
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let handler = document?.onLinkTap else { return false }
        if let url = link as? URL {
            handler(url)
        } else if let string = link as? String, let url = URL(string: string) {
            handler(url)
        }
        return true
    }
}

final class SumiCodeRow: SumiRow {
    static let identifier = NSUserInterfaceItemIdentifier("SumiCodeRow")
    private let box = NSView()
    private let language = NSTextField(labelWithString: "")
    private let copyButton = NSButton(title: "Copy", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let code = NSTextView(usingTextLayoutManager: true)

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        box.wantsLayer = true
        copyButton.bezelStyle = .inline
        copyButton.controlSize = .small
        copyButton.target = self
        copyButton.action = #selector(copyCode)
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.scrollerStyle = .overlay
        code.isEditable = false
        code.isSelectable = true
        code.drawsBackground = false
        code.textContainerInset = .zero
        code.textContainer?.lineFragmentPadding = 0
        code.textContainer?.widthTracksTextView = false
        code.isHorizontallyResizable = true
        scroll.documentView = code
        addSubview(box)
        box.addSubview(language)
        box.addSubview(copyButton)
        box.addSubview(scroll)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func configure(_ item: SumiItem, theme: SumiTheme, inset: NSEdgeInsets) {
        super.configure(item, theme: theme, inset: inset)
        box.layer?.backgroundColor = theme.codeBackgroundColor.cgColor
        box.layer?.cornerRadius = theme.codeCornerRadius
        code.textStorage?.setAttributedString(item.text)
        let showHeader = item.kind != .table
        language.isHidden = !showHeader
        copyButton.isHidden = !showHeader
        if case .code(let lang) = item.kind {
            language.stringValue = lang ?? ""
        }
        language.font = theme.codeFont
        language.textColor = theme.secondaryTextColor
    }

    override func layout() {
        super.layout()
        guard let item, let layout = rowLayout else { return }
        box.frame = NSRect(x: layout.left, y: layout.top, width: layout.textWidth, height: max(0, bounds.height - layout.top))
        let pad = theme.codePadding
        language.sizeToFit()
        language.frame.origin = NSPoint(x: pad, y: box.bounds.height - language.frame.height - 4)
        copyButton.sizeToFit()
        copyButton.frame.origin = NSPoint(x: box.bounds.width - copyButton.frame.width - 6, y: box.bounds.height - copyButton.frame.height - 2)
        let size = document?.measurer.size(of: item.text, width: nil) ?? .zero
        scroll.frame = NSRect(x: pad, y: pad, width: max(0, box.bounds.width - 2 * pad), height: size.height)
        code.textContainer?.containerSize = NSSize(width: 1_000_000, height: 1_000_000)
        code.frame = NSRect(x: 0, y: 0, width: max(size.width, scroll.frame.width), height: size.height)
    }

    @objc private func copyCode() {
        if let item { document?.copy(item) }
    }
}

final class SumiRuleRow: SumiRow {
    static let identifier = NSUserInterfaceItemIdentifier("SumiRuleRow")
    private let line = NSView()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        line.wantsLayer = true
        addSubview(line)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        guard let layout = rowLayout else { return }
        line.layer?.backgroundColor = theme.ruleColor.cgColor
        line.frame = NSRect(x: layout.left, y: layout.top + 8, width: layout.textWidth, height: 1)
    }
}
#endif
