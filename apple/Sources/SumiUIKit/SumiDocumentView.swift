#if canImport(UIKit)
import SumiCore
import UIKit

/// A scrolling Markdown view for iOS.
///
/// Built on `UICollectionView` with a compositional list layout and a
/// diffable data source keyed by block id. Each block is a read-only
/// TextKit 2 `UITextView`, so text can be selected and links tapped. When
/// new blocks arrive during streaming, only changed rows are reconfigured;
/// frozen blocks are never redrawn.
public final class SumiDocumentView: UIView {
    /// Called when a link is tapped. If `nil`, the system opens the link.
    public var onLinkTap: ((URL) -> Void)?
    /// Called by a code block's copy button with the code and its language,
    /// and by a diagram's Copy menu item with its source and `mermaid`.
    /// If `nil`, the code is copied to the general pasteboard.
    public var onCodeCopy: ((String, String?) -> Void)?
    /// Called when a task list box is tapped, with the list item's block
    /// id, its position in its list and the new checked state. Boxes can be
    /// tapped only when this is set; the view does not change the box by
    /// itself. Update the Markdown, for example with `setTaskChecked`, and
    /// show it again.
    public var onTaskToggle: ((UInt64, Int, Bool) -> Void)? {
        didSet {
            if (onTaskToggle == nil) != (oldValue == nil) { reconfigureAll() }
        }
    }
    /// Called when an image on a row of its own is tapped, with its URL and
    /// alternative text.
    public var onImageTap: ((URL, String) -> Void)?
    /// Loads images. Without a loader, images show as their alternative
    /// text. Setting it forgets every loaded image.
    public var imageLoader: SumiImageLoader? {
        get { renderer.images.loader }
        set {
            renderer.images.loader = newValue
            renderer.invalidateAll()
            reloadAll()
        }
    }

    /// The theme, with sizes for the default Dynamic Type size. Setting it
    /// re-renders every row.
    public var theme: SumiTheme {
        didSet { applyTheme() }
    }

    /// The widest that text may run, in points. On a wider screen the side
    /// margins grow, so lines stay short enough to read with ease. `nil`
    /// lets text fill the width.
    public var readableWidth: CGFloat? {
        didSet {
            guard readableWidth != oldValue else { return }
            collectionView?.collectionViewLayout.invalidateLayout()
        }
    }

    /// Whether fonts and spacing follow the reader's Dynamic Type size, as
    /// set in Settings or by SwiftUI's `dynamicTypeSize`. On by default.
    public var adjustsFontForContentSizeCategory = true {
        didSet { applyTheme() }
    }

    /// The theme as drawn: ``theme`` scaled for the current Dynamic Type
    /// size.
    public var effectiveTheme: SumiTheme { renderer.theme }

    /// The underlying collection view, for scrolling and insets.
    public private(set) var collectionView: UICollectionView!

    /// The blocks currently shown.
    public private(set) var blocks: [Block] = []

    private let renderer: SumiRenderer
    private var appliedSizeCategory: UIContentSizeCategory?
    /// The light or dark appearance and contrast that formulas and
    /// diagrams were last drawn for.
    private var appliedAppearance: Int?
    private var sizeObserver: NSObjectProtocol?
    private var items: [UInt64: SumiItem] = [:]
    var dataSource: UICollectionViewDiffableDataSource<Int, UInt64>!
    /// The rows, in the order they are shown.
    private(set) var rows: [SumiItem] = []
    /// Where each row is in ``rows``, by item id.
    private(set) var rowIndex: [UInt64: Int] = [:]
    /// What the find navigator is looking for, and what it found.
    var findState: SumiFindState?
    /// Keeps the find interaction's delegate alive.
    var findController: SumiFindController?
    /// The find interaction, created by ``findInteraction``.
    var findInteractionStorage: UIFindInteraction?

    public init(frame: CGRect = .zero, theme: SumiTheme = .default) {
        self.theme = theme
        renderer = SumiRenderer(theme: theme)
        super.init(frame: frame)
        setUp()
    }

    public required init?(coder: NSCoder) {
        theme = .default
        renderer = SumiRenderer()
        super.init(coder: coder)
        setUp()
    }

    deinit {
        if let sizeObserver { NotificationCenter.default.removeObserver(sizeObserver) }
    }

    /// Renders with ``theme`` scaled for the current Dynamic Type size.
    private func applyTheme() {
        appliedSizeCategory = traitCollection.preferredContentSizeCategory
        let effective = adjustsFontForContentSizeCategory ? theme.scaled(for: traitCollection) : theme
        guard effective != renderer.theme else { return }
        renderer.theme = effective
        reloadAll()
    }

    override public var canBecomeFirstResponder: Bool {
        // Once find was used, so that the find navigator, shown above the
        // keyboard, has a responder to belong to.
        findInteractionStorage != nil
    }

    override public func layoutSubviews() {
        if traitCollection.preferredContentSizeCategory != appliedSizeCategory {
            applyTheme()
        }
        appearanceDidChange()
        super.layoutSubviews()
    }

    private static func appearance(of traits: UITraitCollection) -> Int {
        traits.userInterfaceStyle.rawValue * 16 + traits.accessibilityContrast.rawValue
    }

    /// Draws formulas and diagrams again in the colors of a new appearance:
    /// they do not follow dynamic colors by themselves.
    private func appearanceDidChange() {
        let appearance = Self.appearance(of: traitCollection)
        guard appearance != appliedAppearance else { return }
        appliedAppearance = appearance
        guard SumiMath.contains(blocks) || SumiDiagram.contains(blocks) else { return }
        renderer.invalidateAll()
        reconfigureAll()
    }

    private func imageDidLoad(_ url: String) {
        renderer.invalidateImage(url)
        let rows = items.values.filter { item in
            if case .image(let image) = item.kind { return image.url == url }
            return false
        }
        setBlocks(blocks, reconfiguring: Set(rows.map(\.id)))
    }

    private func reconfigureAll() {
        setBlocks(blocks, reconfiguring: Set(items.keys))
    }

    /// Parses `markdown` and shows it.
    public func setMarkdown(_ markdown: String) {
        setBlocks(parse(markdown: markdown, options: nil).blocks)
    }

    /// Shows `blocks`, updating only rows whose content changed.
    public func setBlocks(_ blocks: [Block]) {
        setBlocks(blocks, reconfiguring: [])
    }

    private func setBlocks(_ blocks: [Block], reconfiguring forced: Set<UInt64>) {
        self.blocks = blocks
        let newItems = renderer.items(for: blocks)
        var reconfigure: [UInt64] = []
        var reload: [UInt64] = []
        var map = [UInt64: SumiItem](minimumCapacity: newItems.count)
        for item in newItems {
            if let old = items[item.id], forced.contains(item.id) || !old.hasSameContent(as: item) {
                if Self.reuseIdentifier(old.kind) == Self.reuseIdentifier(item.kind) {
                    reconfigure.append(item.id)
                } else {
                    reload.append(item.id)
                }
            }
            map[item.id] = item
        }
        items = map
        rows = newItems
        var positions = [UInt64: Int](minimumCapacity: newItems.count)
        for (row, item) in newItems.enumerated() where positions[item.id] == nil { positions[item.id] = row }
        rowIndex = positions
        // Matches move with the text; find them again before the rows are
        // drawn.
        let highlighted = refreshFindAfterTextChange()
        reconfigure.append(contentsOf: highlighted.filter { map[$0] != nil && !reconfigure.contains($0) && !reload.contains($0) })

        var snapshot = NSDiffableDataSourceSnapshot<Int, UInt64>()
        snapshot.appendSections([0])
        snapshot.appendItems(newItems.map(\.id))
        let existing = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(reconfigure.filter(existing.contains))
        snapshot.reloadItems(reload.filter(existing.contains))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: - Scrolling

    /// The id of the block whose row is at the top of the visible area, below
    /// the content insets, or the first row below that line when it falls
    /// between rows.
    public var firstVisibleBlockId: UInt64? {
        let line = collectionView.contentOffset.y + collectionView.adjustedContentInset.top + 0.5
        let area = CGRect(x: 0, y: line, width: max(1, collectionView.bounds.width), height: max(1, collectionView.bounds.height))
        let rows = collectionView.collectionViewLayout.layoutAttributesForElements(in: area) ?? []
        let top = rows
            .filter { $0.representedElementCategory == .cell && $0.frame.maxY > line }
            .min { $0.frame.minY < $1.frame.minY }
        return top.flatMap { dataSource.itemIdentifier(for: $0.indexPath) }
    }

    /// Scrolls so that block `id` is at the top of the visible area, or as
    /// near as the document's length allows. For a list or block quote,
    /// which have no row of their own, this is the row of their first child.
    ///
    /// Returns `false`, without scrolling, if the block is not shown.
    @discardableResult
    public func scrollToBlock(_ id: UInt64) -> Bool {
        guard let path = indexPath(showing: id) else { return false }
        // Rows far away have estimated heights until they come into view and
        // are measured, which moves the rows below them. Scroll again until
        // the row stays where it was put.
        for _ in 0..<8 {
            collectionView.layoutIfNeeded()
            guard let frame = collectionView.layoutAttributesForItem(at: path)?.frame else { return false }
            let inset = collectionView.adjustedContentInset
            let top = path.item == 0 ? -inset.top : frame.minY - inset.top
            let bottom = max(-inset.top, collectionView.contentSize.height + inset.bottom - collectionView.bounds.height)
            let y = min(top, bottom)
            if abs(collectionView.contentOffset.y - y) < 0.5 { break }
            collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: y), animated: false)
        }
        return true
    }

    /// The row that shows block `id`, or the first row after it for a
    /// container block.
    private func indexPath(showing id: UInt64) -> IndexPath? {
        if let path = dataSource.indexPath(for: id) { return path }
        guard let start = blocks.firstIndex(where: { $0.id == id }) else { return nil }
        return blocks[start...].lazy.compactMap { self.dataSource.indexPath(for: $0.id) }.first
    }

    private func copy(_ code: String, language: String?) {
        if let onCodeCopy {
            onCodeCopy(code, language)
        } else {
            UIPasteboard.general.string = code
        }
    }

    private func reloadAll() {
        let current = blocks
        items.removeAll()
        var snapshot = NSDiffableDataSourceSnapshot<Int, UInt64>()
        snapshot.appendSections([0])
        dataSource.apply(snapshot, animatingDifferences: false)
        setBlocks(current)
    }

    // MARK: - Setup

    private static func reuseIdentifier(_ kind: SumiItem.Kind) -> Int {
        switch kind {
        case .text: return 0
        case .code: return 1
        case .rule: return 2
        case .table: return 3
        case .image: return 4
        case .diagram: return 5
        }
    }

    private func setUp() {
        let layout = UICollectionViewCompositionalLayout { [weak self] _, environment in
            let size = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .estimated(44)
            )
            let item = NSCollectionLayoutItem(layoutSize: size)
            let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            let width = environment.container.effectiveContentSize.width
            var inset: CGFloat = width > 600 ? 24 : 16
            if let readableWidth = self?.readableWidth {
                inset = max(inset, (width - readableWidth) / 2)
            }
            section.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: inset, bottom: 12, trailing: inset)
            return section
        }
        renderer.images.onLoad = { [weak self] url in self?.imageDidLoad(url) }
        renderer.resolveColor = { [weak self] color in
            color.resolvedColor(with: self?.traitCollection ?? UITraitCollection.current).cgColor
        }
        appliedAppearance = Self.appearance(of: traitCollection)
        sizeObserver = NotificationCenter.default.addObserver(
            forName: UIContentSizeCategory.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.setNeedsLayout() }
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: SumiDocumentView, _) in
                view.setNeedsLayout()
            }
            registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
                (view: SumiDocumentView, _) in
                view.appearanceDidChange()
            }
        }
        collectionView = UICollectionView(frame: bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        addSubview(collectionView)

        let text = UICollectionView.CellRegistration<SumiTextCell, UInt64> { [weak self] cell, _, id in
            guard let self, let item = self.items[id] else { return }
            cell.configure(item, text: self.findText(of: item), theme: self.renderer.theme, onLinkTap: self.onLinkTap) { [weak self] task in
                self?.onTaskToggle?(task.itemId, task.index, !task.checked)
            }
            cell.tasksEnabled = self.onTaskToggle != nil
        }
        let code = UICollectionView.CellRegistration<SumiCodeCell, UInt64> { [weak self] cell, _, id in
            guard let self, let item = self.items[id] else { return }
            cell.configure(item, text: self.findText(of: item), theme: self.renderer.theme) { [weak self] code, language in
                self?.copy(code, language: language)
            }
        }
        let diagram = UICollectionView.CellRegistration<SumiDiagramCell, UInt64> { [weak self] cell, _, id in
            guard let self, let item = self.items[id] else { return }
            cell.configure(item, marked: self.findDiagramTexts(of: item), theme: self.renderer.theme) { [weak self] source in
                self?.copy(source, language: "mermaid")
            }
        }
        let rule = UICollectionView.CellRegistration<SumiRuleCell, UInt64> { [weak self] cell, _, id in
            guard let self, let item = self.items[id] else { return }
            cell.configure(item, theme: self.renderer.theme)
        }
        let table = UICollectionView.CellRegistration<SumiTableCell, UInt64> { [weak self] cell, _, id in
            guard let self, let item = self.items[id] else { return }
            cell.configure(item, cellTexts: self.findCellTexts(of: item), theme: self.renderer.theme, onLinkTap: self.onLinkTap)
        }
        let image = UICollectionView.CellRegistration<SumiImageCell, UInt64> { [weak self] cell, _, id in
            guard let self, let item = self.items[id], case .image(let info) = item.kind else { return }
            cell.configure(item, image: self.renderer.images.image(for: info.url), theme: self.renderer.theme) { [weak self] in
                guard let self else { return }
                if let handler = self.onImageTap, let url = URL(string: info.url) {
                    handler(url, info.alt)
                } else if let link = info.link, let url = URL(string: link) {
                    if let onLinkTap = self.onLinkTap { onLinkTap(url) } else { UIApplication.shared.open(url) }
                }
            }
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] view, indexPath, id in
            let kind = self?.items[id]?.kind ?? .text
            switch Self.reuseIdentifier(kind) {
            case 1: return view.dequeueConfiguredReusableCell(using: code, for: indexPath, item: id)
            case 2: return view.dequeueConfiguredReusableCell(using: rule, for: indexPath, item: id)
            case 3: return view.dequeueConfiguredReusableCell(using: table, for: indexPath, item: id)
            case 4: return view.dequeueConfiguredReusableCell(using: image, for: indexPath, item: id)
            case 5: return view.dequeueConfiguredReusableCell(using: diagram, for: indexPath, item: id)
            default: return view.dequeueConfiguredReusableCell(using: text, for: indexPath, item: id)
            }
        }
    }
}

// MARK: - Cells

/// Lays out quote bars to the left of a row.
private func layoutQuoteBars(_ bars: inout [UIView], in view: UIView, item: SumiItem, theme: SumiTheme) {
    while bars.count < item.quoteBars.count {
        let bar = UIView()
        bar.layer.cornerRadius = 1.5
        view.addSubview(bar)
        bars.append(bar)
    }
    for (i, bar) in bars.enumerated() {
        guard i < item.quoteBars.count else {
            bar.isHidden = true
            continue
        }
        bar.isHidden = false
        bar.backgroundColor = theme.quoteBarColor
        let x = CGFloat(item.quoteBars[i]) * theme.indentWidth + 2
        bar.frame = CGRect(x: x, y: item.spacingBefore, width: 3, height: max(0, view.bounds.height - item.spacingBefore))
    }
}

/// Routes link taps in a text view to the document's handler.
final class SumiLinkHandler: NSObject, UITextViewDelegate {
    var onLinkTap: ((URL) -> Void)?

    func textView(
        _ textView: UITextView,
        shouldInteractWith url: URL,
        in characterRange: NSRange,
        interaction: UITextItemInteraction
    ) -> Bool {
        guard let onLinkTap else { return true }
        if interaction == .invokeDefaultAction { onLinkTap(url) }
        return false
    }

    @available(iOS 17.0, *)
    func textView(
        _ textView: UITextView,
        primaryActionFor textItem: UITextItem,
        defaultAction: UIAction
    ) -> UIAction? {
        guard let onLinkTap, case .link(let url) = textItem.content else { return defaultAction }
        return UIAction { _ in onLinkTap(url) }
    }
}

/// The frame of `range` of a text view's text, in its coordinates.
func sumiRect(of range: NSRange, in textView: UITextView) -> CGRect? {
    guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
          let end = textView.position(from: start, offset: range.length),
          let textRange = textView.textRange(from: start, to: end)
    else { return nil }
    let rect = textView.firstRect(for: textRange)
    return rect.isNull || rect.isInfinite ? nil : rect
}

/// A read-only TextKit 2 text view with no insets, as used by every row.
func makeSumiTextView() -> UITextView {
    let textView = UITextView(usingTextLayoutManager: true)
    textView.isEditable = false
    textView.isSelectable = true
    textView.isScrollEnabled = false
    textView.backgroundColor = .clear
    textView.textContainerInset = .zero
    textView.textContainer.lineFragmentPadding = 0
    textView.dataDetectorTypes = []
    textView.adjustsFontForContentSizeCategory = false
    return textView
}

final class SumiTextCell: UICollectionViewCell {
    private let textView = makeSumiTextView()
    private let markerLabel = UILabel()
    private let links = SumiLinkHandler()
    private var onTask: ((SumiTask) -> Void)?
    /// Whether the task box can be tapped.
    var tasksEnabled = false {
        didSet { updateMarkerInteraction() }
    }
    private var bars: [UIView] = []
    private var item: SumiItem?
    private var theme = SumiTheme.default
    private var leading: NSLayoutConstraint!
    private var top: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        textView.delegate = links
        textView.translatesAutoresizingMaskIntoConstraints = false
        markerLabel.translatesAutoresizingMaskIntoConstraints = false
        markerLabel.textAlignment = .right
        markerLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(toggleTask)))
        contentView.addSubview(textView)
        contentView.addSubview(markerLabel)
        leading = textView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor)
        top = textView.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            leading, top,
            textView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            markerLabel.trailingAnchor.constraint(equalTo: textView.leadingAnchor, constant: -6),
            markerLabel.topAnchor.constraint(equalTo: textView.topAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// - Parameter text: the text to show in place of the item's, with the
    ///   matches of a find marked.
    func configure(
        _ item: SumiItem,
        text: NSAttributedString? = nil,
        theme: SumiTheme,
        onLinkTap: ((URL) -> Void)?,
        onTask: @escaping (SumiTask) -> Void
    ) {
        self.item = item
        self.theme = theme
        self.onTask = onTask
        links.onLinkTap = onLinkTap
        leading.constant = CGFloat(item.indent) * theme.indentWidth
        top.constant = item.spacingBefore
        textView.linkTextAttributes = [.foregroundColor: theme.linkColor]
        textView.attributedText = text ?? item.text
        markerLabel.isHidden = item.marker == nil
        markerLabel.text = item.marker
        markerLabel.font = theme.bodyFont
        markerLabel.textColor = theme.secondaryTextColor
        updateMarkerInteraction()
        setNeedsLayout()
    }

    private func updateMarkerInteraction() {
        let task = item?.task
        markerLabel.isUserInteractionEnabled = tasksEnabled && task != nil
        markerLabel.isAccessibilityElement = task != nil
        if let task {
            markerLabel.accessibilityLabel = task.checked ? "Checked" : "Unchecked"
            markerLabel.accessibilityTraits = tasksEnabled ? .button : .staticText
        }
    }

    /// The frame of `range` of the text, in the cell's coordinates.
    func findRect(of range: NSRange, cell: Int) -> CGRect? {
        layoutIfNeeded()
        return sumiRect(of: range, in: textView).map { textView.convert($0, to: contentView) }
    }

    @objc private func toggleTask() {
        guard tasksEnabled, let task = item?.task else { return }
        onTask?(task)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let item { layoutQuoteBars(&bars, in: contentView, item: item, theme: theme) }
    }
}

final class SumiCodeCell: UICollectionViewCell {
    private let box = UIView()
    private let languageLabel = UILabel()
    private let copyButton = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let codeLabel = UILabel()
    private var bars: [UIView] = []
    private var item: SumiItem?
    private var theme = SumiTheme.default
    private var onCopy: ((String, String?) -> Void)?
    private var leading: NSLayoutConstraint!
    private var top: NSLayoutConstraint!
    private var header: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        for view in [box, languageLabel, copyButton, scrollView, codeLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        contentView.addSubview(box)
        box.addSubview(languageLabel)
        box.addSubview(copyButton)
        box.addSubview(scrollView)
        scrollView.addSubview(codeLabel)
        box.clipsToBounds = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        codeLabel.numberOfLines = 0
        codeLabel.lineBreakMode = .byClipping
        copyButton.setTitle("Copy", for: .normal)
        copyButton.addAction(UIAction { [weak self] _ in
            guard let self, let item = self.item, let code = item.code else { return }
            guard case .code(let language) = item.kind else { return }
            self.onCopy?(code, language)
        }, for: .touchUpInside)

        leading = box.leadingAnchor.constraint(equalTo: contentView.leadingAnchor)
        top = box.topAnchor.constraint(equalTo: contentView.topAnchor)
        header = scrollView.topAnchor.constraint(equalTo: box.topAnchor)
        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        NSLayoutConstraint.activate([
            leading, top, header,
            box.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            box.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            languageLabel.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            languageLabel.topAnchor.constraint(equalTo: box.topAnchor, constant: 6),
            copyButton.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
            copyButton.centerYAnchor.constraint(equalTo: languageLabel.centerYAnchor),
            scrollView.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            codeLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            codeLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            codeLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            codeLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
            frame.heightAnchor.constraint(equalTo: codeLabel.heightAnchor, constant: 20),
            content.heightAnchor.constraint(equalTo: frame.heightAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(
        _ item: SumiItem,
        text: NSAttributedString? = nil,
        theme: SumiTheme,
        onCopy: @escaping (String, String?) -> Void
    ) {
        self.item = item
        self.theme = theme
        self.onCopy = onCopy
        leading.constant = CGFloat(item.indent) * theme.indentWidth
        top.constant = item.spacingBefore
        box.backgroundColor = theme.codeBackgroundColor
        box.layer.cornerRadius = theme.codeCornerRadius
        codeLabel.attributedText = text ?? item.text
        var language: String?
        if case .code(let lang) = item.kind { language = lang }
        languageLabel.text = language ?? ""
        languageLabel.font = theme.codeFont.withSize(theme.codeFont.pointSize * 0.85)
        languageLabel.textColor = theme.secondaryTextColor
        header.constant = 26
        setNeedsLayout()
    }

    /// The frame of `range` of the code, in the cell's coordinates, after
    /// scrolling the code sideways to show it.
    func findRect(of range: NSRange, cell: Int) -> CGRect? {
        layoutIfNeeded()
        guard let text = codeLabel.attributedText, NSMaxRange(range) <= text.length else { return nil }
        // The label lays out each line on its own, without wrapping, as a
        // text container of unlimited width does.
        let storage = NSTextStorage(attributedString: text)
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let bounds = manager.boundingRect(forGlyphRange: glyphs, in: container)
        let rect = bounds.offsetBy(dx: codeLabel.frame.minX, dy: codeLabel.frame.minY)
        scrollView.scrollRectToVisible(rect.insetBy(dx: -24, dy: 0), animated: false)
        return scrollView.convert(rect, to: contentView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let item { layoutQuoteBars(&bars, in: contentView, item: item, theme: theme) }
    }
}

final class SumiRuleCell: UICollectionViewCell {
    private let line = UIView()
    private var item: SumiItem?
    private var theme = SumiTheme.default

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubview(line)
        let height = contentView.heightAnchor.constraint(equalToConstant: 17)
        height.priority = .defaultHigh
        height.isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(_ item: SumiItem, theme: SumiTheme) {
        self.item = item
        self.theme = theme
        line.backgroundColor = theme.ruleColor
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let x = CGFloat(item?.indent ?? 0) * theme.indentWidth
        let scale = window?.screen.scale ?? 2
        line.frame = CGRect(x: x, y: contentView.bounds.midY, width: contentView.bounds.width - x, height: 1 / scale)
    }
}
final class SumiTableCell: UICollectionViewCell {
    private let scrollView = UIScrollView()
    private let grid = SumiTableGridView()
    private let links = SumiLinkHandler()
    private var textViews: [UITextView] = []
    private var bars: [UIView] = []
    private var item: SumiItem?
    private var theme = SumiTheme.default

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.addSubview(grid)
        contentView.addSubview(scrollView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// - Parameter cellTexts: texts to show in place of the cells' at
    ///   these indexes, with the matches of a find marked.
    func configure(
        _ item: SumiItem,
        cellTexts: [Int: NSAttributedString] = [:],
        theme: SumiTheme,
        onLinkTap: ((URL) -> Void)?
    ) {
        let changed = item.table !== self.item?.table
        self.item = item
        self.theme = theme
        links.onLinkTap = onLinkTap
        guard let table = item.table else { return }
        let cells = table.rows.flatMap { $0 }
        while textViews.count < cells.count {
            let view = makeSumiTextView()
            view.delegate = links
            grid.addSubview(view)
            textViews.append(view)
        }
        for (i, view) in textViews.enumerated() {
            view.isHidden = i >= cells.count
            guard i < cells.count else { continue }
            view.linkTextAttributes = [.foregroundColor: theme.linkColor]
            let text = cellTexts[i] ?? cells[i]
            if changed || view.attributedText != text { view.attributedText = text }
        }
        if changed { scrollView.contentOffset = .zero }
        accessibilityLabel = item.text.string
        setNeedsLayout()
    }

    private var leading: CGFloat { CGFloat(item?.indent ?? 0) * theme.indentWidth }

    /// The frame of `range` in table cell `cell`, in the collection view
    /// cell's coordinates, after scrolling the table sideways to show it.
    func findRect(of range: NSRange, cell: Int) -> CGRect? {
        layoutIfNeeded()
        guard cell < textViews.count, let rect = sumiRect(of: range, in: textViews[cell]) else { return nil }
        let inTable = textViews[cell].convert(rect, to: scrollView)
        scrollView.scrollRectToVisible(inTable.insetBy(dx: -24, dy: 0), animated: false)
        return scrollView.convert(inTable, to: contentView)
    }

    override func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        guard let item, let table = item.table else { return attributes }
        let result = attributes.copy() as! UICollectionViewLayoutAttributes
        let layout = table.layout(width: max(1, attributes.size.width - leading))
        result.size.height = ceil(item.spacingBefore + layout.size.height)
        return result
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let item, let table = item.table else { return }
        let width = max(1, contentView.bounds.width - leading)
        let layout = table.layout(width: width)
        scrollView.frame = CGRect(x: leading, y: item.spacingBefore, width: width, height: layout.size.height)
        scrollView.contentSize = layout.size
        grid.frame = CGRect(origin: .zero, size: layout.size)
        grid.update(layout: layout, theme: theme)
        for row in 0..<table.rows.count {
            for column in 0..<table.columnCount {
                let index = row * table.columnCount + column
                guard index < textViews.count else { continue }
                textViews[index].frame = layout.textFrame(row: row, column: column)
            }
        }
        layoutQuoteBars(&bars, in: contentView, item: item, theme: theme)
    }
}

/// Draws a table's header background and borders behind its cells.
final class SumiTableGridView: UIView {
    private var layout: SumiTable.Layout?
    private var theme = SumiTheme.default

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func update(layout: SumiTable.Layout, theme: SumiTheme) {
        guard layout != self.layout || theme != self.theme else { return }
        self.layout = layout
        self.theme = theme
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let layout, let context = UIGraphicsGetCurrentContext() else { return }
        let size = layout.size
        if let header = layout.rowHeights.first {
            context.setFillColor(theme.tableHeaderBackgroundColor.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: header))
        }
        let line = 1 / (window?.screen.scale ?? 2)
        context.setFillColor(theme.tableBorderColor.cgColor)
        var y: CGFloat = 0
        for height in [0] + layout.rowHeights {
            y += height
            context.fill(CGRect(x: 0, y: min(y, size.height - line), width: size.width, height: line))
        }
        var x: CGFloat = 0
        for width in [0] + layout.columnWidths {
            x += width
            context.fill(CGRect(x: min(x, size.width - line), y: 0, width: line, height: size.height))
        }
    }
}
final class SumiImageCell: UICollectionViewCell {
    private let imageView = UIImageView()
    private let altLabel = UILabel()
    private var bars: [UIView] = []
    private var item: SumiItem?
    private var image: PlatformImage?
    private var theme = SumiTheme.default
    private var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.isUserInteractionEnabled = true
        imageView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        altLabel.numberOfLines = 0
        altLabel.textAlignment = .center
        contentView.addSubview(imageView)
        imageView.addSubview(altLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(_ item: SumiItem, image: PlatformImage?, theme: SumiTheme, onTap: @escaping () -> Void) {
        self.item = item
        self.image = image
        self.theme = theme
        self.onTap = onTap
        imageView.image = image
        imageView.backgroundColor = image == nil ? theme.codeBackgroundColor : .clear
        imageView.layer.cornerRadius = theme.codeCornerRadius
        altLabel.isHidden = image != nil
        if case .image(let info) = item.kind {
            altLabel.text = info.alt
            imageView.accessibilityLabel = info.alt
        }
        altLabel.font = theme.bodyFont
        altLabel.textColor = theme.secondaryTextColor
        imageView.isAccessibilityElement = true
        imageView.accessibilityTraits = .image
        setNeedsLayout()
    }

    private var leading: CGFloat { CGFloat(item?.indent ?? 0) * theme.indentWidth }

    /// The size of the image on a row `width` points wide.
    private func imageSize(width: CGFloat) -> CGSize {
        guard let image, image.size.width > 0, image.size.height > 0 else {
            let text = altLabel.sizeThatFits(CGSize(width: max(1, width - 2 * theme.codePadding), height: .greatestFiniteMagnitude))
            return CGSize(width: width, height: ceil(text.height) + 2 * theme.codePadding)
        }
        let shown = min(image.size.width, width)
        return CGSize(width: shown, height: ceil(shown * image.size.height / image.size.width))
    }

    override func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        guard let item else { return attributes }
        let result = attributes.copy() as! UICollectionViewLayoutAttributes
        result.size.height = item.spacingBefore + imageSize(width: max(1, attributes.size.width - leading)).height
        return result
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let item else { return }
        let size = imageSize(width: max(1, contentView.bounds.width - leading))
        imageView.frame = CGRect(origin: CGPoint(x: leading, y: item.spacingBefore), size: size)
        altLabel.frame = imageView.bounds.insetBy(dx: theme.codePadding, dy: theme.codePadding)
        layoutQuoteBars(&bars, in: contentView, item: item, theme: theme)
    }

    @objc private func tapped() {
        onTap?()
    }
}

/// A diagram in a box like that of a code block: centered, shrunk a little
/// to fit, and scrolling sideways when that is not enough.
final class SumiDiagramCell: UICollectionViewCell, UIContextMenuInteractionDelegate {
    private let scrollView = UIScrollView()
    private let canvas = SumiDiagramCanvas()
    private var bars: [UIView] = []
    private var item: SumiItem?
    private var theme = SumiTheme.default
    private var onCopy: ((String) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.addSubview(canvas)
        scrollView.addInteraction(UIContextMenuInteraction(delegate: self))
        contentView.addSubview(scrollView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// - Parameter marked: labels to show in place of the diagram's at these
    ///   indexes, with the matches of a find marked.
    func configure(
        _ item: SumiItem,
        marked: [Int: NSAttributedString] = [:],
        theme: SumiTheme,
        onCopy: @escaping (String) -> Void
    ) {
        if item.id != self.item?.id { scrollView.contentOffset = .zero }
        self.item = item
        self.theme = theme
        self.onCopy = onCopy
        scrollView.backgroundColor = item.diagram.map { UIColor(cgColor: $0.backgroundColor) }
        scrollView.layer.cornerRadius = theme.codeCornerRadius
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = item.diagram?.layout.label
        canvas.accessibilityTraits = .image
        canvas.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Copy") { [weak self] _ in
                self?.copySource()
                return true
            },
        ]
        canvas.show(item.diagram, marked: marked)
        setNeedsLayout()
    }

    private func copySource() {
        if let source = item?.code { onCopy?(source) }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in self?.copySource() },
            ])
        }
    }

    private var leading: CGFloat { CGFloat(item?.indent ?? 0) * theme.indentWidth }

    /// The diagram's scale and size in a box `width` points wide.
    private func fit(_ diagram: SumiDiagram, width: CGFloat) -> (scale: CGFloat, size: CGSize) {
        let scale = diagram.scale(fontSize: theme.bodyFont.pointSize, width: width - 2 * theme.codePadding)
        return (scale, diagram.size(scale: scale))
    }

    /// The frame of `range` of the label `cell`, in the collection view
    /// cell's coordinates, after scrolling the diagram sideways to show it.
    func findRect(of range: NSRange, cell: Int) -> CGRect? {
        layoutIfNeeded()
        guard let rect = item?.diagram?.rect(of: range, inText: cell, scale: canvas.scale) else { return nil }
        let shown = canvas.convert(rect, to: scrollView)
        scrollView.scrollRectToVisible(shown.insetBy(dx: -24, dy: 0), animated: false)
        return scrollView.convert(shown, to: contentView)
    }

    override func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        guard let item, let diagram = item.diagram else { return attributes }
        let result = attributes.copy() as! UICollectionViewLayoutAttributes
        let size = fit(diagram, width: max(1, attributes.size.width - leading)).size
        result.size.height = ceil(item.spacingBefore + size.height + 2 * theme.codePadding)
        return result
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let item, let diagram = item.diagram else { return }
        let pad = theme.codePadding
        let width = max(1, contentView.bounds.width - leading)
        let (scale, size) = fit(diagram, width: width)
        scrollView.frame = CGRect(x: leading, y: item.spacingBefore, width: width, height: size.height + 2 * pad)
        scrollView.contentSize = CGSize(width: max(width, size.width + 2 * pad), height: size.height + 2 * pad)
        canvas.frame = CGRect(origin: CGPoint(x: max(pad, (width - size.width) / 2), y: pad), size: size)
        canvas.scale = scale
        layoutQuoteBars(&bars, in: contentView, item: item, theme: theme)
    }
}

/// Draws a diagram.
final class SumiDiagramCanvas: UIView {
    private(set) var diagram: SumiDiagram?
    private var marked: [Int: NSAttributedString] = [:]
    /// Points to the diagram's unit.
    var scale: CGFloat = 1 {
        didSet { if scale != oldValue { setNeedsDisplay() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ diagram: SumiDiagram?, marked: [Int: NSAttributedString]) {
        guard diagram !== self.diagram || marked != self.marked else { return }
        self.diagram = diagram
        self.marked = marked
        setNeedsDisplay()
    }

    /// The most pixels a diagram is drawn with: 64 MB of them. A larger one
    /// is drawn less sharp, rather than running out of memory.
    static let largestArea: CGFloat = 16_000_000
    /// The longest side of a layer that every GPU can show, in pixels.
    static let largestSide: CGFloat = 8_192

    /// Pixels to the point for a diagram of `size` on a screen of `screen`.
    static func contentScale(for size: CGSize, screen: CGFloat) -> CGFloat {
        let area = max(1, size.width * size.height)
        return min(screen, (largestArea / area).squareRoot(), largestSide / max(size.width, size.height, 1))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let screen = window?.screen.scale ?? max(1, traitCollection.displayScale)
        let wanted = Self.contentScale(for: bounds.size, screen: screen)
        if abs(contentScaleFactor - wanted) > 0.001 {
            contentScaleFactor = wanted
            setNeedsDisplay()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    override func draw(_ rect: CGRect) {
        guard let diagram, let context = UIGraphicsGetCurrentContext() else { return }
        context.setFillColor(diagram.backgroundColor)
        context.fill(bounds)
        diagram.draw(in: context, scale: scale, marked: marked)
    }
}
#endif
