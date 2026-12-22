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
///
/// The view supports the standard find bar: it handles
/// `performTextFinderAction(_:)`, so menu items such as Find (Command-F),
/// Find Next (Command-G), Find Previous (Shift-Command-G) and Use Selection
/// for Find (Command-E) work when the view or one of its rows is in the
/// responder chain. ``performFindAction(_:)`` does the same from code, for
/// example from a SwiftUI menu. The find bar searches the text of every
/// row, code block, table cell and diagram label, highlights the matches
/// and scrolls to them.
public final class SumiDocumentView: NSView {
    /// Called when a link is clicked. If `nil`, the system opens the link.
    public var onLinkTap: ((URL) -> Void)?
    /// Called by a code block's copy button with the code and its language,
    /// and by a diagram's Copy menu item with its source and `mermaid`.
    /// If `nil`, the code is copied to the general pasteboard.
    public var onCodeCopy: ((String, String?) -> Void)?
    /// Called when a task list box is clicked, with the list item's block
    /// id, its position in its list and the new checked state. Boxes can be
    /// clicked only when this is set; the view does not change the box by
    /// itself. Update the Markdown, for example with `setTaskChecked`, and
    /// show it again.
    public var onTaskToggle: ((UInt64, Int, Bool) -> Void)? {
        didSet {
            if (onTaskToggle == nil) != (oldValue == nil), !items.isEmpty {
                tableView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<items.count), columnIndexes: IndexSet(integer: 0))
            }
        }
    }
    /// Called when an image on a row of its own is clicked, with its URL
    /// and alternative text.
    public var onImageTap: ((URL, String) -> Void)?
    /// Loads images. Without a loader, images show as their alternative
    /// text. Setting it forgets every loaded image.
    public var imageLoader: SumiImageLoader? {
        get { renderer.images.loader }
        set {
            willChangeText()
            renderer.images.loader = newValue
            renderer.invalidateAll()
            heights.removeAll()
            items = renderer.items(for: blocks)
            tableView.reloadData()
            didChangeText()
        }
    }

    /// The theme. Setting it re-renders every row.
    public var theme: SumiTheme {
        get { renderer.theme }
        set {
            guard newValue != renderer.theme else { return }
            willChangeText()
            renderer.theme = newValue
            heights.removeAll()
            items = renderer.items(for: blocks)
            tableView.reloadData()
            didChangeText()
        }
    }

    /// Padding around the document, in points.
    public var contentInset = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20) {
        didSet { heights.removeAll(); tableView.reloadData() }
    }

    /// The widest that text may run, in points. In a wider view the side
    /// margins grow, so lines stay short enough to read with ease while the
    /// scroller stays at the edge. `nil` lets text fill the width.
    public var readableWidth: CGFloat? {
        didSet {
            guard readableWidth != oldValue else { return }
            heights.removeAll()
            tableView.reloadData()
        }
    }

    /// ``contentInset``, with side margins wide enough for
    /// ``readableWidth`` in a view `width` points wide.
    public func inset(forWidth width: CGFloat) -> NSEdgeInsets {
        var inset = contentInset
        if let readableWidth {
            let side = (width - readableWidth) / 2
            inset.left = max(inset.left, side)
            inset.right = max(inset.right, side)
        }
        return inset
    }

    public let scrollView = NSScrollView()
    public let tableView = NSTableView()

    /// The blocks currently shown.
    public private(set) var blocks: [Block] = []
    /// The rows currently shown.
    public private(set) var items: [SumiItem] = []

    private let renderer: SumiRenderer
    fileprivate let measurer = SumiTextMeasurer.main
    private var heights: [UInt64: (width: CGFloat, height: CGFloat)] = [:]
    private var lastWidth: CGFloat = 0

    // Find: see SumiDocumentView+Find.swift.

    /// Created the first time a find action is validated or performed.
    lazy var textFinder: NSTextFinder = {
        let finder = NSTextFinder()
        finder.client = self
        finder.findBarContainer = scrollView
        finder.isIncrementalSearchingEnabled = true
        finder.incrementalSearchingShouldDimContentView = true
        return finder
    }()
    /// Whether a find action has been performed. From then on the search
    /// index follows every change of the rows.
    var isFinding = false
    /// Guards `searchIndexStorage`, which the text finder may read from a
    /// background queue during incremental searches.
    let searchLock = NSLock()
    var searchIndexStorage: SumiTextIndex?
    /// The range selected by the find bar, or by the user in a row that
    /// no longer has the focus, in the search index's string.
    var findSelection: NSRange?
    /// The text view that shows `findSelection`.
    weak var findSelectionView: NSTextView?
    /// The diagram that shows `findSelection`.
    weak var findSelectionDiagram: SumiDiagramCanvas?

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
        willChangeText()
        defer { didChangeText() }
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

    /// The block of the topmost row that is at least partly visible, or
    /// `nil` when no rows are shown. A reader can store it to come back to
    /// the same place, or use it to follow the current section.
    public var firstVisibleBlockId: UInt64? {
        let visible = scrollView.documentVisibleRect
        let row = tableView.row(at: NSPoint(x: visible.midX, y: visible.minY + 0.5))
        guard row >= 0, row < items.count else { return nil }
        return items[row].id
    }

    /// Scrolls so that block `id` is at the top of the view, or as near as
    /// the document's length allows. For a list or block quote, which have
    /// no row of their own, this is the row of their first child.
    ///
    /// Returns `false`, without scrolling, if the block is not shown.
    @discardableResult
    public func scrollToBlock(_ id: UInt64) -> Bool {
        guard let row = row(showing: id) else { return false }
        let clip = scrollView.contentView
        let top = tableView.rect(ofRow: row).minY
        let bottom = max(0, tableView.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(top, bottom)))
        scrollView.reflectScrolledClipView(clip)
        return true
    }

    /// The row that shows block `id`, or the first row after it for a
    /// container block.
    private func row(showing id: UInt64) -> Int? {
        if let row = items.firstIndex(where: { $0.id == id }) { return row }
        guard let start = blocks.firstIndex(where: { $0.id == id }) else { return nil }
        var rows: [UInt64: Int] = [:]
        for (row, item) in items.enumerated() where rows[item.id] == nil { rows[item.id] = row }
        return blocks[start...].lazy.compactMap { rows[$0.id] }.first
    }

    public override func layout() {
        super.layout()
        let width = rowWidth
        if abs(width - lastWidth) > 0.5 {
            lastWidth = width
            if !items.isEmpty {
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<items.count))
                // With a readable width the margins change with the width,
                // so the rows on screen are laid out again.
                if readableWidth != nil {
                    let visible = tableView.rows(in: tableView.visibleRect)
                    if visible.length > 0 {
                        tableView.reloadData(
                            forRowIndexes: IndexSet(integersIn: visible.location..<(visible.location + visible.length)),
                            columnIndexes: IndexSet(integer: 0))
                    }
                }
            }
        }
    }

    // MARK: - Setup

    private var rowWidth: CGFloat {
        max(tableView.bounds.width, scrollView.contentSize.width)
    }

    /// Draws formulas and diagrams again in the colors of the new
    /// appearance: they do not follow dynamic colors by themselves.
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard SumiMath.contains(blocks) || SumiDiagram.contains(blocks) else { return }
        willChangeText()
        renderer.invalidateAll()
        heights.removeAll()
        items = renderer.items(for: blocks)
        tableView.reloadData()
        didChangeText()
    }

    private func setUp() {
        renderer.images.onLoad = { [weak self] url in self?.imageDidLoad(url) }
        renderer.resolveColor = { [weak self] color in
            var resolved = color.cgColor
            (self?.effectiveAppearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
                resolved = color.cgColor
            }
            return resolved
        }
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

    private func imageDidLoad(_ url: String) {
        willChangeText()
        defer { didChangeText() }
        renderer.invalidateImage(url)
        let old = items
        items = renderer.items(for: blocks)
        var changed = IndexSet()
        for (row, item) in items.enumerated() {
            var shows = false
            if case .image(let image) = item.kind { shows = image.url == url }
            if shows || row >= old.count || !old[row].hasSameContent(as: item) {
                changed.insert(row)
                heights[item.id] = nil
            }
        }
        guard !changed.isEmpty else { return }
        tableView.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0))
        tableView.noteHeightOfRows(withIndexesChanged: changed)
    }

    fileprivate func toggle(_ task: SumiTask) {
        onTaskToggle?(task.itemId, task.index, !task.checked)
    }

    fileprivate func tap(_ image: SumiImage) {
        if let onImageTap, let url = URL(string: image.url) {
            onImageTap(url, image.alt)
        } else if let link = image.link, let url = URL(string: link) {
            if let onLinkTap { onLinkTap(url) } else { NSWorkspace.shared.open(url) }
        }
    }

    fileprivate func loadedImage(_ url: String) -> PlatformImage? {
        renderer.images.image(for: url)
    }

    fileprivate func copy(_ item: SumiItem) {
        guard let code = item.code else { return }
        var language: String?
        if case .code(let lang) = item.kind { language = lang }
        if item.kind == .diagram { language = "mermaid" }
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
        let layout = SumiRowLayout(item: item, theme: theme, inset: inset(forWidth: width), width: width)
        let height: CGFloat
        switch item.kind {
        case .rule:
            height = layout.top + 17
        case .text:
            height = layout.top + measurer.size(of: item.text, width: layout.textWidth).height
        case .code:
            let code = measurer.size(of: item.text, width: nil)
            height = layout.top + layout.codeHeader + code.height + 2 * theme.codePadding
        case .table:
            let table = item.table?.layout(width: layout.textWidth, measurer: measurer).size.height ?? 0
            height = layout.top + table + SumiTableRow.scrollerAllowance
        case .diagram:
            let size = item.diagram.map { SumiDiagramRow.fit($0, width: layout.textWidth, theme: theme).size } ?? .zero
            height = layout.top + size.height + 2 * theme.codePadding
        case .image(let image):
            height = layout.top + SumiImageRow.size(
                of: renderer.images.image(for: image.url), alt: item.text, width: layout.textWidth,
                theme: theme, measurer: measurer
            ).height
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
        case .code: identifier = SumiCodeRow.identifier
        case .table: identifier = SumiTableRow.identifier
        case .diagram: identifier = SumiDiagramRow.identifier
        case .rule: identifier = SumiRuleRow.identifier
        case .image: identifier = SumiImageRow.identifier
        }
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? SumiRow ?? {
            switch item.kind {
            case .text: return SumiTextRow()
            case .code: return SumiCodeRow()
            case .table: return SumiTableRow()
            case .diagram: return SumiDiagramRow()
            case .rule: return SumiRuleRow()
            case .image: return SumiImageRow()
            }
        }()
        view.document = self
        view.configure(item, theme: theme, inset: inset(forWidth: rowWidth))
        return view
    }

    public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        false
    }
}

extension SumiDocumentView: NSUserInterfaceValidations {
    public override func performTextFinderAction(_ sender: Any?) {
        guard let action = Self.textFinderAction(of: sender) else { return }
        performFindAction(action)
    }

    public func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(performTextFinderAction(_:)) {
            return validateFindAction(item.tag)
        }
        return true
    }
}

// MARK: - Layout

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
        codeHeader = 24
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

    /// The text view that shows `cell` of the row's search pieces (see
    /// `SumiTextIndex`), if any.
    func searchTextView(cell: Int) -> NSTextView? {
        nil
    }

    /// The cell of the row's search pieces that `view` shows.
    func searchCell(of view: NSView) -> Int? {
        nil
    }

    /// The view that draws the row's diagram, whose labels are its search
    /// pieces, if it shows one.
    var searchDiagram: SumiDiagramCanvas? {
        nil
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
    private let text = makeSumiTextView()
    private let marker = SumiMarkerField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        text.delegate = self
        marker.alignment = .right
        marker.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggleTask)))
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
        let clickable = item.task != nil && document?.onTaskToggle != nil
        marker.gestureRecognizers.forEach { $0.isEnabled = clickable }
        marker.onPress = clickable ? { [weak self] in self?.toggleTask() } : nil
        marker.setAccessibilityRole(item.task == nil ? .staticText : (clickable ? .checkBox : .staticText))
        if let task = item.task {
            marker.setAccessibilityValue(task.checked ? 1 : 0)
            marker.setAccessibilityLabel(task.checked ? "Checked" : "Unchecked")
        }
    }

    @objc private func toggleTask() {
        guard let task = item?.task else { return }
        document?.toggle(task)
    }

    override func searchTextView(cell: Int) -> NSTextView? {
        cell == 0 ? text : nil
    }

    override func searchCell(of view: NSView) -> Int? {
        view === text ? 0 : nil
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
        sumiHandleLink(link, document: document)
    }
}

/// Sends a clicked link to the document's handler; `false` lets the text
/// view open it.
private func sumiHandleLink(_ link: Any, document: SumiDocumentView?) -> Bool {
    guard let handler = document?.onLinkTap else { return false }
    if let url = link as? URL {
        handler(url)
    } else if let string = link as? String, let url = URL(string: string) {
        handler(url)
    }
    return true
}

/// A read-only TextKit 2 text view with no insets, as used by every row.
private func makeSumiTextView() -> NSTextView {
    let text = SumiTextView(usingTextLayoutManager: true)
    text.isEditable = false
    text.isSelectable = true
    text.drawsBackground = false
    text.textContainerInset = .zero
    text.textContainer?.lineFragmentPadding = 0
    text.textContainer?.widthTracksTextView = true
    text.isVerticallyResizable = false
    text.isHorizontallyResizable = false
    return text
}

/// A list marker that VoiceOver can press when it is a task box.
final class SumiMarkerField: NSTextField {
    var onPress: (() -> Void)?

    override func accessibilityPerformPress() -> Bool {
        guard let onPress else { return false }
        onPress()
        return true
    }
}

final class SumiCodeRow: SumiRow {
    static let identifier = NSUserInterfaceItemIdentifier("SumiCodeRow")
    private let box = NSView()
    private let language = NSTextField(labelWithString: "")
    private let copyButton = NSButton(title: "Copy", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let code = SumiTextView(usingTextLayoutManager: true)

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

    override func searchTextView(cell: Int) -> NSTextView? {
        cell == 0 ? code : nil
    }

    override func searchCell(of view: NSView) -> Int? {
        view === code ? 0 : nil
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
final class SumiTableRow: SumiRow, NSTextViewDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("SumiTableRow")
    /// Room below the table for an overlay scroller.
    static let scrollerAllowance: CGFloat = 4

    private let scroll = NSScrollView()
    private let grid = SumiTableGridView()
    private var cells: [NSTextView] = []
    private var table: SumiTable?

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.scrollerStyle = .overlay
        scroll.documentView = grid
        addSubview(scroll)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func configure(_ item: SumiItem, theme: SumiTheme, inset: NSEdgeInsets) {
        super.configure(item, theme: theme, inset: inset)
        guard let table = item.table else { return }
        let changed = table !== self.table
        self.table = table
        let texts = table.rows.flatMap { $0 }
        while cells.count < texts.count {
            let view = makeSumiTextView()
            view.delegate = self
            grid.addSubview(view)
            cells.append(view)
        }
        for (i, view) in cells.enumerated() {
            view.isHidden = i >= texts.count
            guard i < texts.count, changed else { continue }
            view.linkTextAttributes = [.foregroundColor: theme.linkColor, .cursor: NSCursor.pointingHand]
            view.textStorage?.setAttributedString(texts[i])
        }
        if changed { scroll.contentView.scroll(to: .zero) }
        setAccessibilityLabel(item.text.string)
    }

    override func layout() {
        super.layout()
        guard let table, let layout = rowLayout, let item else { return }
        let measurer = document?.measurer ?? .main
        let tableLayout = table.layout(width: layout.textWidth, measurer: measurer)
        let size = tableLayout.size
        scroll.frame = NSRect(
            x: layout.left, y: item.spacingBefore,
            width: layout.textWidth, height: size.height + Self.scrollerAllowance
        )
        grid.frame = NSRect(origin: .zero, size: NSSize(width: max(size.width, layout.textWidth), height: size.height))
        grid.update(layout: tableLayout, theme: theme)
        for row in 0..<table.rows.count {
            for column in 0..<table.columnCount {
                let index = row * table.columnCount + column
                guard index < cells.count else { continue }
                cells[index].frame = tableLayout.textFrame(row: row, column: column)
            }
        }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        sumiHandleLink(link, document: document)
    }

    override func searchTextView(cell: Int) -> NSTextView? {
        guard let table, cell >= 0, cell < table.rows.count * table.columnCount, cell < cells.count else { return nil }
        return cells[cell]
    }

    override func searchCell(of view: NSView) -> Int? {
        guard let table, let cell = cells.firstIndex(where: { $0 === view }),
              cell < table.rows.count * table.columnCount else { return nil }
        return cell
    }
}

/// Draws a table's header background and borders behind its cells.
final class SumiTableGridView: NSView {
    private var tableLayout: SumiTable.Layout?
    private var theme = SumiTheme.default

    override var isFlipped: Bool { true }

    func update(layout: SumiTable.Layout, theme: SumiTheme) {
        guard layout != tableLayout || theme != self.theme else { return }
        tableLayout = layout
        self.theme = theme
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout = tableLayout else { return }
        let size = layout.size
        if let header = layout.rowHeights.first {
            theme.tableHeaderBackgroundColor.setFill()
            NSRect(x: 0, y: 0, width: size.width, height: header).fill()
        }
        let line = 1 / (window?.backingScaleFactor ?? 2)
        theme.tableBorderColor.setFill()
        var y: CGFloat = 0
        for height in [0] + layout.rowHeights {
            y += height
            NSRect(x: 0, y: min(y, size.height - line), width: size.width, height: line).fill()
        }
        var x: CGFloat = 0
        for width in [0] + layout.columnWidths {
            x += width
            NSRect(x: min(x, size.width - line), y: 0, width: line, height: size.height).fill()
        }
    }
}

final class SumiImageRow: SumiRow {
    static let identifier = NSUserInterfaceItemIdentifier("SumiImageRow")
    private let picture = NSImageView()
    private let alt = NSTextField(wrappingLabelWithString: "")
    private var image: PlatformImage?

    /// The size of an image row's content `width` points wide.
    static func size(
        of image: PlatformImage?,
        alt: NSAttributedString,
        width: CGFloat,
        theme: SumiTheme,
        measurer: SumiTextMeasurer
    ) -> CGSize {
        guard let image, image.size.width > 0, image.size.height > 0 else {
            let text = measurer.size(of: alt, width: max(1, width - 2 * theme.codePadding))
            return CGSize(width: width, height: text.height + 2 * theme.codePadding)
        }
        let shown = min(image.size.width, width)
        return CGSize(width: shown, height: ceil(shown * image.size.height / image.size.width))
    }

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.wantsLayer = true
        picture.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clicked)))
        alt.alignment = .center
        addSubview(picture)
        picture.addSubview(alt)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func configure(_ item: SumiItem, theme: SumiTheme, inset: NSEdgeInsets) {
        super.configure(item, theme: theme, inset: inset)
        guard case .image(let info) = item.kind else { return }
        image = document?.loadedImage(info.url)
        picture.image = image
        picture.layer?.backgroundColor = image == nil ? theme.codeBackgroundColor.cgColor : nil
        picture.layer?.cornerRadius = theme.codeCornerRadius
        picture.setAccessibilityLabel(info.alt)
        alt.isHidden = image != nil
        alt.attributedStringValue = item.text
    }

    override func layout() {
        super.layout()
        guard let item, let layout = rowLayout else { return }
        let measurer = document?.measurer ?? .main
        let size = Self.size(of: image, alt: item.text, width: layout.textWidth, theme: theme, measurer: measurer)
        picture.frame = NSRect(origin: NSPoint(x: layout.left, y: layout.top), size: size)
        alt.frame = picture.bounds.insetBy(dx: theme.codePadding, dy: theme.codePadding)
    }

    @objc private func clicked() {
        if let item, case .image(let info) = item.kind { document?.tap(info) }
    }
}

/// A diagram in a box like that of a code block: centered, shrunk a little
/// to fit, and scrolling sideways when that is not enough.
final class SumiDiagramRow: SumiRow {
    static let identifier = NSUserInterfaceItemIdentifier("SumiDiagramRow")
    private let box = NSView()
    private let scroll = NSScrollView()
    private let content = SumiFlippedView()
    private let canvas = SumiDiagramCanvas()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        box.wantsLayer = true
        box.layer?.masksToBounds = true
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.scrollerStyle = .overlay
        content.addSubview(canvas)
        scroll.documentView = content
        box.addSubview(scroll)
        addSubview(box)
        canvas.onCopy = { [weak self] in
            if let self, let item = self.item { self.document?.copy(item) }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The diagram's scale and size in a box `width` points wide.
    static func fit(_ diagram: SumiDiagram, width: CGFloat, theme: SumiTheme) -> (scale: CGFloat, size: CGSize) {
        let scale = diagram.scale(fontSize: theme.bodyFont.pointSize, width: width - 2 * theme.codePadding)
        return (scale, diagram.size(scale: scale))
    }

    override func configure(_ item: SumiItem, theme: SumiTheme, inset: NSEdgeInsets) {
        if item.id != self.item?.id { scroll.contentView.scroll(to: .zero) }
        super.configure(item, theme: theme, inset: inset)
        box.layer?.backgroundColor = item.diagram?.backgroundColor
        box.layer?.cornerRadius = theme.codeCornerRadius
        canvas.diagram = item.diagram
    }

    override func layout() {
        super.layout()
        guard let diagram = item?.diagram, let layout = rowLayout else { return }
        let pad = theme.codePadding
        let (scale, size) = Self.fit(diagram, width: layout.textWidth, theme: theme)
        let height = size.height + 2 * pad
        box.frame = NSRect(x: layout.left, y: layout.top, width: layout.textWidth, height: height)
        scroll.frame = box.bounds
        content.frame = NSRect(x: 0, y: 0, width: max(layout.textWidth, size.width + 2 * pad), height: height)
        canvas.frame = NSRect(
            x: max(pad, (layout.textWidth - size.width) / 2).rounded(), y: pad, width: size.width, height: size.height)
        canvas.scale = scale
    }

    override var searchDiagram: SumiDiagramCanvas? {
        item?.diagram == nil ? nil : canvas
    }
}

/// A view whose y axis points down.
private final class SumiFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Draws a diagram.
final class SumiDiagramCanvas: NSView {
    var diagram: SumiDiagram? {
        didSet {
            guard diagram !== oldValue else { return }
            selection = nil
            needsDisplay = true
        }
    }
    /// Points to the diagram's unit.
    var scale: CGFloat = 1 {
        didSet { if scale != oldValue { needsDisplay = true } }
    }
    /// The part of a label that the find bar selected.
    var selection: (text: Int, range: NSRange)? {
        didSet { if selection != nil || oldValue != nil { needsDisplay = true } }
    }
    /// Copies the diagram's source.
    var onCopy: (() -> Void)?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let diagram, let context = NSGraphicsContext.current?.cgContext else { return }
        context.setFillColor(diagram.backgroundColor)
        context.fill(bounds)
        var marked: [Int: NSAttributedString] = [:]
        if let selection, diagram.texts.indices.contains(selection.text),
           NSMaxRange(selection.range) <= diagram.texts[selection.text].length {
            let text = NSMutableAttributedString(attributedString: diagram.texts[selection.text])
            text.addAttributes(
                [.backgroundColor: NSColor.selectedTextBackgroundColor, .foregroundColor: NSColor.selectedTextColor],
                range: selection.range)
            marked[selection.text] = text
        }
        diagram.draw(in: context, scale: scale, marked: marked)
    }

    /// The frame of `range` of the label at `index`.
    func rect(of range: NSRange, inText index: Int) -> CGRect? {
        diagram?.rect(of: range, inText: index, scale: scale)
    }

    /// Draws the part of the diagram around `range` of the label at `index`
    /// for the find bar: over its yellow indicator, dark text alone.
    func drawCharacters(in range: NSRange, ofText index: Int, indicator: Bool) {
        guard let diagram, let rect = rect(of: range, inText: index), let context = NSGraphicsContext.current?.cgContext
        else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: rect)
        guard indicator else {
            diagram.draw(in: context, scale: scale)
            return
        }
        let text = NSMutableAttributedString(attributedString: diagram.texts[index])
        text.addAttribute(.foregroundColor, value: NSColor.black, range: NSRange(location: 0, length: text.length))
        diagram.drawText(text, at: index, in: context, scale: scale)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let item = NSMenuItem(title: "Copy", action: #selector(copySource), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func copySource() {
        onCopy?()
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .image }
    override func accessibilityLabel() -> String? { diagram?.layout.label }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [NSAccessibilityCustomAction(name: "Copy") { [weak self] in
            self?.onCopy?()
            return true
        }]
    }
}
#endif
