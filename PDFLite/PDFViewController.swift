import Cocoa
import PDFKit

/// PDFView 子类 — 自定义右键菜单（已有 annotation 上 → 编辑/删除；普通区域 → 系统默认）
class PDFLiteView: PDFView {
    weak var controller: PDFViewController?
    private(set) var isMouseSelecting: Bool = false
    
    /// 切换选区前，先把旧选区所在页全刷一遍，避免残影
    override func setCurrentSelection(_ selection: PDFSelection?, animate: Bool) {
        if let oldSel = currentSelection {
            for page in oldSel.pages {
                setNeedsDisplay(convert(page.bounds(for: displayBox), from: page))
            }
        }
        super.setCurrentSelection(selection, animate: animate)
        if let newSel = selection {
            for page in newSel.pages {
                setNeedsDisplay(convert(page.bounds(for: displayBox), from: page))
            }
        }
    }
    
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let page = page(for: point, nearest: true) else {
            return super.menu(for: event)
        }
        let pagePoint = convert(point, to: page)
        
        // 命中 annotation？
        if let ann = page.annotation(at: pagePoint),
           let type = ann.type,
           ["Highlight", "Underline", "StrikeOut", "FreeText", "Text"].contains(type) {
            return makeAnnotationMenu(annotation: ann)
        }
        
        return super.menu(for: event)
    }
    
    private func makeAnnotationMenu(annotation: PDFAnnotation) -> NSMenu {
        let menu = NSMenu()
        
        let editItem = NSMenuItem(title: "编辑批注…", action: #selector(controller?.editAnnotation), keyEquivalent: "")
        editItem.target = controller
        editItem.representedObject = annotation
        menu.addItem(editItem)
        
        let deleteItem = NSMenuItem(title: "删除批注", action: #selector(controller?.deleteAnnotation), keyEquivalent: "")
        deleteItem.target = controller
        deleteItem.representedObject = annotation
        menu.addItem(deleteItem)
        
        return menu
    }
    
    override func mouseDown(with event: NSEvent) {
        // 标记进入"鼠标选择中"状态
        isMouseSelecting = true
        controller?.dismissPopover()  // 开始新选择前先关掉旧 popover
        
        // 单击 annotation 时通知侧栏定位 — 仅对**侧栏可见**的批注发通知
        let point = convert(event.locationInWindow, from: nil)
        if let page = page(for: point, nearest: true) {
            let pagePoint = convert(point, to: page)
            if let ann = page.annotation(at: pagePoint),
               AnnotationStore.shared.isVisibleInSidebar(ann),
               let id = AnnotationStore.shared.getID(of: ann) {
                NotificationCenter.default.post(name: .annotationSelected, object: id)
            }
        }
        super.mouseDown(with: event)
    }
    
    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        // 鼠标抬起，选区稳定 — 这时才弹 popover
        isMouseSelecting = false
        controller?.showPopoverIfHasSelection()
    }
    
    // MARK: - Drag and drop（拖文件到窗口打开）
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasPDFFile(sender) { return .copy }
        return []
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = pdfURL(from: sender) else { return false }
        NotificationCenter.default.post(name: .openPDF, object: url)
        return true
    }
    
    private func hasPDFFile(_ info: NSDraggingInfo) -> Bool {
        return pdfURL(from: info) != nil
    }
    
    private func pdfURL(from info: NSDraggingInfo) -> URL? {
        guard let items = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return nil
        }
        return items.first(where: { $0.pathExtension.lowercased() == "pdf" })
    }
}

class PDFViewController: NSViewController {
    var pdfView: PDFLiteView!
    var selectionPopover: NSPopover?
    var currentURL: URL?
    var isDirty: Bool = false
    
    // 搜索状态
    private var lastSearchQuery: String = ""
    private var lastFoundSelection: PDFSelection?
    
    override func loadView() {
        pdfView = PDFLiteView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        pdfView.controller = self
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = NSColor.windowBackgroundColor
        // 接收文件拖入
        pdfView.registerForDraggedTypes([.fileURL])
        view = pdfView
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        NotificationCenter.default.addObserver(self, selector: #selector(handleOpenPDF(_:)),
                                                name: .openPDF, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleSavePDF),
                                                name: .savePDF, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleSelectionChanged),
                                                name: .PDFViewSelectionChanged, object: pdfView)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAnnotationSelectedFromSidebar(_:)),
                                                name: .focusAnnotation, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleNavigateToDestination(_:)),
                                                name: .navigateToDestination, object: nil)
    }
    
    // MARK: - 缩放 / 翻页（被 AppDelegate 菜单 / 工具栏调用）
    
    func zoomIn() {
        pdfView.scaleFactor = min(pdfView.scaleFactor * 1.15, 6.0)
    }
    
    func zoomOut() {
        pdfView.scaleFactor = max(pdfView.scaleFactor / 1.15, 0.1)
    }
    
    func zoomFit() {
        pdfView.scaleFactor = pdfView.scaleFactorForSizeToFit
    }
    
    func zoomActual() {
        pdfView.scaleFactor = 1.0
    }
    
    func nextPage() {
        if pdfView.canGoToNextPage { pdfView.goToNextPage(nil) }
    }
    
    func prevPage() {
        if pdfView.canGoToPreviousPage { pdfView.goToPreviousPage(nil) }
    }
    
    func firstPage() {
        if pdfView.canGoToFirstPage { pdfView.goToFirstPage(nil) }
    }
    
    func lastPage() {
        if pdfView.canGoToLastPage { pdfView.goToLastPage(nil) }
    }
    
    // MARK: - 搜索
    
    func findNext(query: String) {
        runSearch(query: query, forward: true)
    }
    
    func findPrevious(query: String) {
        runSearch(query: query, forward: false)
    }
    
    func clearSearch() {
        lastFoundSelection = nil
        lastSearchQuery = ""
        pdfView.highlightedSelections = nil
        pdfView.clearSelection()
    }
    
    private func runSearch(query: String, forward: Bool) {
        guard let doc = pdfView.document else { return }
        if query != lastSearchQuery {
            // 新查询：高亮所有匹配，然后跳到第一个
            lastSearchQuery = query
            let allMatches = doc.findString(query, withOptions: [.caseInsensitive])
            if allMatches.isEmpty {
                NSSound.beep()
                pdfView.highlightedSelections = nil
                lastFoundSelection = nil
                return
            }
            pdfView.highlightedSelections = allMatches.map { sel in
                let s = sel.copy() as! PDFSelection
                s.color = NSColor.systemYellow.withAlphaComponent(0.5)
                return s
            }
            lastFoundSelection = allMatches.first
            if let sel = lastFoundSelection {
                pdfView.setCurrentSelection(sel, animate: true)
                pdfView.go(to: sel)
            }
            return
        }
        // 继续查询：以上次为基准向前/后
        let opts: NSString.CompareOptions = forward
            ? [.caseInsensitive]
            : [.caseInsensitive, .backwards]
        let next = doc.findString(query, fromSelection: lastFoundSelection, withOptions: opts)
        if let next = next {
            lastFoundSelection = next
            pdfView.setCurrentSelection(next, animate: true)
            pdfView.go(to: next)
        } else {
            NSSound.beep()
        }
    }
    
    @objc func handleNavigateToDestination(_ note: Notification) {
        guard let dest = note.object as? PDFDestination else { return }
        pdfView.go(to: dest)
    }
    
    @objc func handleOpenPDF(_ note: Notification) {
        guard let url = note.object as? URL else { return }
        openPDF(url: url)
    }
    
    func openPDF(url: URL) {
        guard let doc = PDFDocument(url: url) else {
            NSAlert.showError("无法打开 PDF：\(url.lastPathComponent)")
            return
        }
        pdfView.document = doc
        currentURL = url
        isDirty = false
        AnnotationStore.shared.setDocument(doc, url: url)
        AnnotationStore.shared.backfillIDs()
        view.window?.title = url.lastPathComponent
        
        // 记录到"最近打开"
        RecentFiles.shared.add(url)
        
        // 强制重新布局 + 缩放到合适大小
        pdfView.needsLayout = true
        pdfView.needsDisplay = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.pdfView.scaleFactor = self.pdfView.scaleFactorForSizeToFit
        }
        
        // 通知目录和侧栏刷新
        NotificationCenter.default.post(name: .documentChanged, object: nil)
    }
    
    @objc func handleSavePDF() {
        guard let doc = pdfView.document, let url = currentURL else { return }
        
        // 沙盒权限
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }
        
        if doc.write(to: url) {
            isDirty = false
            view.window?.title = url.lastPathComponent
        } else {
            NSAlert.showError("保存失败")
        }
    }
    
    // MARK: - 选中文本弹窗
    
    @objc func handleSelectionChanged() {
        // 强制全量重绘以清除旧选区残影
        pdfView.needsDisplay = true
        
        // 选择中（拖动）时不弹 popover，避免抖动；mouseUp 后由 showPopoverIfHasSelection 触发
        if pdfView.isMouseSelecting {
            return
        }
        
        // 非鼠标选择路径（如键盘 / 程序选择）：选区为空时关掉旧 popover
        let selection = pdfView.currentSelection
        if selection == nil || (selection?.string ?? "").isEmpty {
            dismissPopover()
        }
    }
    
    /// 鼠标抬起后调用：若有选区则在选区下方弹工具栏
    func showPopoverIfHasSelection() {
        guard let sel = pdfView.currentSelection,
              let str = sel.string,
              !str.isEmpty else {
            dismissPopover()
            return
        }
        showSelectionPopover(selection: sel)
    }
    
    func showSelectionPopover(selection: PDFSelection) {
        dismissPopover()
        
        let popover = NSPopover()
        popover.behavior = .transient
        let vc = SelectionToolbarViewController()
        vc.onHighlight = { [weak self] in self?.applyAnnotation(.highlight, selection: selection) }
        vc.onUnderline = { [weak self] in self?.applyAnnotation(.underline, selection: selection) }
        vc.onStrikeout = { [weak self] in self?.applyAnnotation(.strikeOut, selection: selection) }
        vc.onAddNote = { [weak self] in self?.applyAnnotationWithNote(selection: selection) }
        popover.contentViewController = vc
        
        // 定位到选中区域下方
        guard let firstPage = selection.pages.first else { return }
        let bounds = selection.bounds(for: firstPage)
        let viewRect = pdfView.convert(bounds, from: firstPage)
        
        popover.show(relativeTo: viewRect, of: pdfView, preferredEdge: .minY)
        selectionPopover = popover
    }
    
    func dismissPopover() {
        selectionPopover?.close()
        selectionPopover = nil
    }
    
    // MARK: - 创建批注
    
    func applyAnnotation(_ type: PDFAnnotationSubtype, selection: PDFSelection) {
        dismissPopover()
        for page in selection.pages {
            let lineBounds = selection.selectionsByLine().compactMap { lineSel -> CGRect? in
                if lineSel.pages.contains(page) {
                    return lineSel.bounds(for: page)
                }
                return nil
            }
            for rect in lineBounds {
                let ann = PDFAnnotation(bounds: rect, forType: type, withProperties: nil)
                ann.color = colorFor(type)
                _ = AnnotationStore.shared.ensureID(for: ann)
                page.addAnnotation(ann)
            }
        }
        markDirty()
        pdfView.clearSelection()
        NotificationCenter.default.post(name: .annotationAdded, object: nil)
    }
    
    func applyAnnotationWithNote(selection: PDFSelection) {
        dismissPopover()
        // 先创建 highlight 占位
        var firstAnnotation: PDFAnnotation? = nil
        for page in selection.pages {
            let lineBounds = selection.selectionsByLine().compactMap { lineSel -> CGRect? in
                if lineSel.pages.contains(page) {
                    return lineSel.bounds(for: page)
                }
                return nil
            }
            for rect in lineBounds {
                let ann = PDFAnnotation(bounds: rect, forType: .highlight, withProperties: nil)
                ann.color = NSColor.yellow.withAlphaComponent(0.4)
                _ = AnnotationStore.shared.ensureID(for: ann)
                page.addAnnotation(ann)
                if firstAnnotation == nil { firstAnnotation = ann }
            }
        }
        markDirty()
        pdfView.clearSelection()
        
        if let ann = firstAnnotation {
            promptForNote(annotation: ann, isNew: true)
        }
    }
    
    @objc func editAnnotation(_ sender: NSMenuItem) {
        guard let ann = sender.representedObject as? PDFAnnotation else { return }
        promptForNote(annotation: ann, isNew: false)
    }
    
    @objc func deleteAnnotation(_ sender: NSMenuItem) {
        guard let ann = sender.representedObject as? PDFAnnotation,
              let page = ann.page else { return }
        page.removeAnnotation(ann)
        markDirty()
        NotificationCenter.default.post(name: .annotationAdded, object: nil)
    }
    
    private var noteEditor: NoteEditorWindowController?
    
    func promptForNote(annotation: PDFAnnotation, isNew: Bool) {
        let (_, existing) = AnnotationStore.shared.parseContents(annotation.contents)
        let title = isNew ? "添加批注" : "编辑批注"
        
        guard let parentWindow = view.window else { return }
        
        let editor = NoteEditorWindowController(
            title: title,
            initialText: existing,
            onSave: { [weak self] text in
                AnnotationStore.shared.setUserNote(text, for: annotation)
                self?.markDirty()
                NotificationCenter.default.post(name: .annotationAdded, object: nil)
                self?.noteEditor = nil
            },
            onCancel: { [weak self] in
                // 新建场景下用户取消：保留高亮、空 note，让其不进侧栏
                self?.noteEditor = nil
            }
        )
        noteEditor = editor   // 强引用，防止 sheet 弹出后被释放
        editor.runAsSheet(over: parentWindow)
    }
    
    // MARK: - 侧栏定位回 PDF
    
    @objc func handleAnnotationSelectedFromSidebar(_ note: Notification) {
        guard let id = note.object as? String,
              let (ann, _) = AnnotationStore.shared.findAnnotation(byID: id),
              let page = ann.page else { return }
        pdfView.go(to: ann.bounds, on: page)
        // 视觉强调一下
        let originalColor = ann.color
        ann.color = NSColor.orange
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            ann.color = originalColor
        }
    }
    
    func markDirty() {
        isDirty = true
        if let title = currentURL?.lastPathComponent {
            view.window?.title = "• " + title
        }
    }
    
    private func colorFor(_ type: PDFAnnotationSubtype) -> NSColor {
        switch type {
        case .highlight: return NSColor.yellow.withAlphaComponent(0.4)
        case .underline: return NSColor.systemBlue
        case .strikeOut: return NSColor.systemRed
        default: return NSColor.yellow
        }
    }
}

extension Notification.Name {
    static let documentChanged = Notification.Name("documentChanged")
    static let focusAnnotation = Notification.Name("focusAnnotation")
}

extension NSAlert {
    static func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "错误"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "确定")
        alert.runModal()
    }
}
