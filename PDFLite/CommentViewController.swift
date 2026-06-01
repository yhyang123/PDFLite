import Cocoa
import PDFKit

/// 右侧批注栏 — 汇总所有 annotation，支持点击定位 + Markdown 渲染
class CommentViewController: NSViewController {
    private var tableView: NSTableView!
    private var scrollView: NSScrollView!
    private var emptyLabel: NSTextField!
    private var items: [CommentItem] = []
    private var focusedID: String?
    private var expandedIDs: Set<String> = []   // 哪些批注当前是展开全文状态
    
    override func loadView() {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        
        scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        
        tableView = NSTableView()
        tableView.headerView = nil
        tableView.dataSource = self
        tableView.delegate = self
        tableView.intercellSpacing = NSSize(width: 0, height: 8)
        tableView.usesAutomaticRowHeights = true
        tableView.selectionHighlightStyle = .regular
        tableView.target = self
        tableView.action = #selector(rowClicked)
        
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("comment"))
        column.resizingMask = [.autoresizingMask]
        tableView.addTableColumn(column)
        
        scrollView.documentView = tableView
        container.addSubview(scrollView)
        
        emptyLabel = NSTextField(labelWithString: "暂无批注")
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        container.addSubview(emptyLabel)
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        
        view = container
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(reload),
                                                name: .annotationAdded, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reload),
                                                name: .documentChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(focusFromPDF(_:)),
                                                name: .annotationSelected, object: nil)
    }
    
    @objc func reload() {
        items = AnnotationStore.shared.listComments()
        emptyLabel.isHidden = !items.isEmpty
        tableView.reloadData()
    }
    
    @objc func rowClicked() {
        let row = tableView.clickedRow
        guard row >= 0, row < items.count else { return }
        let item = items[row]
        // 点击侧栏 → 定位 PDF
        NotificationCenter.default.post(name: .focusAnnotation, object: item.id)
    }
    
    @objc func focusFromPDF(_ note: Notification) {
        guard let id = note.object as? String,
              let idx = items.firstIndex(where: { $0.id == id }) else { return }
        focusedID = id
        tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        tableView.scrollRowToVisible(idx)
    }
    
    /// cell 的"展开/收起"按钮回调
    func toggleExpanded(id: String) {
        if expandedIDs.contains(id) {
            expandedIDs.remove(id)
        } else {
            expandedIDs.insert(id)
        }
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items[idx]
        let expanded = isExpanded(id: id)
        
        // 直接更新现有 cell view（保留选中态，不触发 reload）
        if let cell = tableView.view(atColumn: 0, row: idx, makeIfNecessary: false) as? CommentCellView {
            cell.configure(with: item, expanded: expanded) { [weak self] in
                self?.toggleExpanded(id: id)
            }
        }
        
        // 通知 tableView 该行高度已变，触发 row-height 重算
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.allowsImplicitAnimation = true
            tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integer: idx))
        }
    }
    
    func isExpanded(id: String) -> Bool {
        expandedIDs.contains(id)
    }
}

extension CommentViewController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }
}

extension CommentViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("CommentCell")
        var cell = tableView.makeView(withIdentifier: identifier, owner: self) as? CommentCellView
        if cell == nil {
            cell = CommentCellView()
            cell?.identifier = identifier
        }
        let item = items[row]
        let expanded = isExpanded(id: item.id)
        cell?.configure(with: item, expanded: expanded) { [weak self] in
            self?.toggleExpanded(id: item.id)
        }
        return cell
    }
}

/// 单个批注的 cell：引用原文 + 用户笔记 (markdown，可折叠展开) + 页码
/// 折叠态：noteText 限 3 行；展开态：完整显示
class CommentCellView: NSTableCellView {
    private let quotedField = NSTextField(labelWithString: "")
    private let noteField = NSTextField(wrappingLabelWithString: "")
    private let toggleButton = NSButton()
    private let pageField = NSTextField(labelWithString: "")
    private let colorBar = NSView()
    
    private var noteFullText: String = ""
    private var isExpanded: Bool = false
    private var onToggle: (() -> Void)?
    private var toggleHeightConstraint: NSLayoutConstraint!
    private var noteHeightConstraint: NSLayoutConstraint!   // 显式控制 note 高度
    
    /// 收起态最多显示几行；超过才出现"展开"按钮
    private let collapsedLineLimit = 3
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }
    
    private func setup() {
        wantsLayer = true
        
        colorBar.translatesAutoresizingMaskIntoConstraints = false
        colorBar.wantsLayer = true
        addSubview(colorBar)
        
        // 引用原文：限 2 行
        quotedField.translatesAutoresizingMaskIntoConstraints = false
        quotedField.font = NSFont.systemFont(ofSize: 11)
        quotedField.textColor = .secondaryLabelColor
        quotedField.lineBreakMode = .byTruncatingTail
        quotedField.maximumNumberOfLines = 2
        quotedField.cell?.wraps = true
        quotedField.cell?.truncatesLastVisibleLine = true
        addSubview(quotedField)
        
        // 用户笔记：wrappingLabel，自适应换行；行数由 maximumNumberOfLines 控制
        noteField.translatesAutoresizingMaskIntoConstraints = false
        noteField.font = NSFont.systemFont(ofSize: 13)
        noteField.textColor = .labelColor
        noteField.cell?.wraps = true
        noteField.cell?.truncatesLastVisibleLine = true
        noteField.allowsEditingTextAttributes = true
        noteField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(noteField)
        
        // 展开/收起按钮
        toggleButton.translatesAutoresizingMaskIntoConstraints = false
        toggleButton.bezelStyle = .inline
        toggleButton.isBordered = false
        toggleButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        toggleButton.contentTintColor = .controlAccentColor
        toggleButton.target = self
        toggleButton.action = #selector(toggleTapped)
        toggleButton.isHidden = true
        addSubview(toggleButton)
        
        pageField.translatesAutoresizingMaskIntoConstraints = false
        pageField.font = NSFont.systemFont(ofSize: 10)
        pageField.textColor = .tertiaryLabelColor
        addSubview(pageField)
        
        NSLayoutConstraint.activate([
            colorBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            colorBar.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            colorBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            colorBar.widthAnchor.constraint(equalToConstant: 3),
            
            quotedField.leadingAnchor.constraint(equalTo: colorBar.trailingAnchor, constant: 10),
            quotedField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            quotedField.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            
            noteField.leadingAnchor.constraint(equalTo: quotedField.leadingAnchor),
            noteField.trailingAnchor.constraint(equalTo: quotedField.trailingAnchor),
            noteField.topAnchor.constraint(equalTo: quotedField.bottomAnchor, constant: 6),
            
            toggleButton.leadingAnchor.constraint(equalTo: noteField.leadingAnchor),
            toggleButton.topAnchor.constraint(equalTo: noteField.bottomAnchor, constant: 2),
            
            pageField.leadingAnchor.constraint(equalTo: noteField.leadingAnchor),
            pageField.trailingAnchor.constraint(equalTo: noteField.trailingAnchor),
            pageField.topAnchor.constraint(equalTo: toggleButton.bottomAnchor, constant: 4),
            pageField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
        
        // 默认隐藏 toggle 时不占高度
        toggleHeightConstraint = toggleButton.heightAnchor.constraint(equalToConstant: 0)
        toggleHeightConstraint.isActive = true
        
        // 显式 note 高度约束 — 由我们自己根据 collapsed/expanded 状态设置
        // 不让 NSTextField 的 intrinsicContentSize 说了算（它对 maximumNumberOfLines 不响应）
        noteHeightConstraint = noteField.heightAnchor.constraint(equalToConstant: 0)
        noteHeightConstraint.priority = .required
        noteHeightConstraint.isActive = true
    }
    
    @objc private func toggleTapped() {
        onToggle?()
    }
    
    func configure(with item: CommentItem, expanded: Bool, onToggle: @escaping () -> Void) {
        self.noteFullText = item.userNote.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isExpanded = expanded
        self.onToggle = onToggle
        
        // 颜色条
        colorBar.layer?.backgroundColor = colorFor(item.type).cgColor
        
        // 引用原文
        let quoted = item.quotedText.trimmingCharacters(in: .whitespacesAndNewlines)
        quotedField.stringValue = quoted.isEmpty ? "（无文本）" : "「\(quoted)」"
        
        // 用户笔记 — Markdown 渲染 + 折叠
        if noteFullText.isEmpty {
            noteField.attributedStringValue = NSAttributedString(string: "")
            noteField.isHidden = true
            noteHeightConstraint.constant = 0
            toggleButton.isHidden = true
            toggleHeightConstraint.isActive = true
        } else {
            noteField.isHidden = false
            applyNoteTextAndSize()
        }
        
        // 页码
        pageField.stringValue = "第 \(item.pageIndex + 1) 页 · \(typeLabel(item.type))"
        
        needsLayout = true
    }
    
    /// 一次性算好 attr text + 折叠后实际显示高度 + toggle 显隐
    private func applyNoteTextAndSize() {
        // 1) 准备 attributed text
        let attr: NSAttributedString
        if let parsed = try? AttributedString(
            markdown: noteFullText,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            attr = NSAttributedString(parsed)
        } else {
            attr = NSAttributedString(string: noteFullText)
        }
        noteField.attributedStringValue = attr
        // maximumNumberOfLines 用来截显示，但**不影响**我们手动指定的高度（高度由约束控制）
        noteField.maximumNumberOfLines = isExpanded ? 0 : collapsedLineLimit
        
        // 2) 测量完整高度
        // 用 cell 的当前宽度反推 noteField 可用宽度（约束：leading 13, trailing -10）
        let cellWidth = bounds.width > 1 ? bounds.width : (superview?.bounds.width ?? 280)
        let availableWidth = max(cellWidth - 13 - 10, 100)
        let measureSize = NSSize(width: availableWidth, height: .greatestFiniteMagnitude)
        let fullRect = attr.boundingRect(
            with: measureSize,
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let lineHeight = noteField.font?.boundingRectForFont.height ?? 17
        let fullLines = max(1, Int(ceil(fullRect.height / lineHeight)))
        
        // 3) 决定显示高度
        let visibleLines: Int
        let needsToggle = fullLines > collapsedLineLimit
        if needsToggle {
            visibleLines = isExpanded ? fullLines : collapsedLineLimit
        } else {
            visibleLines = fullLines
        }
        // +2 防止贴边裁字
        noteHeightConstraint.constant = ceil(CGFloat(visibleLines) * lineHeight) + 2
        
        // 4) toggle 按钮显隐
        toggleButton.isHidden = !needsToggle
        toggleHeightConstraint.isActive = !needsToggle
        if needsToggle {
            toggleButton.title = isExpanded ? "收起 ▴" : "展开全文 ▾"
        }
    }
    
    private func colorFor(_ type: String) -> NSColor {
        switch type {
        case "Highlight": return NSColor.systemYellow
        case "Underline": return NSColor.systemBlue
        case "StrikeOut": return NSColor.systemRed
        case "FreeText", "Text": return NSColor.systemGreen
        default: return NSColor.systemGray
        }
    }
    
    private func typeLabel(_ type: String) -> String {
        switch type {
        case "Highlight": return "高亮"
        case "Underline": return "下划线"
        case "StrikeOut": return "删除线"
        case "FreeText", "Text": return "批注"
        default: return type
        }
    }
}
