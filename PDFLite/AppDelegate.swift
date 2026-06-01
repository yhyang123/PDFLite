import Cocoa
import PDFKit

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var splitViewController: NSSplitViewController!
    var pdfVC: PDFViewController!
    var searchField: NSSearchField?
    var pageIndicator: NSTextField?
    var recentMenu: NSMenu?
    
    // 启动时若收到 open file 请求（dock 拖入）
    private var pendingOpenURL: URL?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        
        // 菜单栏 — 必须在窗口之前
        setupMenu()
        
        // 创建主窗口
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "PDFLite"
        window.center()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = false
        
        // 工具栏（含侧栏开关按钮）
        setupToolbar()
        
        // 创建三栏布局
        splitViewController = NSSplitViewController()
        splitViewController.splitView.dividerStyle = .thin
        
        // 左侧：目录栏
        let outlineVC = OutlineViewController()
        let outlineItem = NSSplitViewItem(sidebarWithViewController: outlineVC)
        outlineItem.canCollapse = true
        outlineItem.isCollapsed = true  // 默认收起
        outlineItem.minimumThickness = 150
        outlineItem.maximumThickness = 400
        outlineItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 250)
        splitViewController.addSplitViewItem(outlineItem)
        
        // 中间：PDF 预览
        pdfVC = PDFViewController()
        let pdfItem = NSSplitViewItem(viewController: pdfVC)
        pdfItem.minimumThickness = 400
        pdfItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 200)
        splitViewController.addSplitViewItem(pdfItem)
        
        // 右侧：批注栏
        let commentVC = CommentViewController()
        let commentItem = NSSplitViewItem(sidebarWithViewController: commentVC)
        commentItem.canCollapse = true
        commentItem.isCollapsed = true
        commentItem.minimumThickness = 200
        commentItem.maximumThickness = 500
        commentItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 250)
        splitViewController.addSplitViewItem(commentItem)
        
        window.contentViewController = splitViewController
        window.makeKeyAndOrderFront(nil)
        
        // 点击 PDF 上的 annotation 时，强制展开右侧批注栏
        NotificationCenter.default.addObserver(
            forName: .annotationSelected, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self = self,
                  let commentItem = self.splitViewController.splitViewItems.last,
                  commentItem.isCollapsed else { return }
            commentItem.animator().isCollapsed = false
        }
        
        // 监听页面变化，刷新页码指示
        NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshPageIndicator()
        }
        NotificationCenter.default.addObserver(
            forName: .documentChanged, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshPageIndicator()
        }
        
        NSApp.activate(ignoringOtherApps: true)
        
        // 处理待打开文件（拖到 dock）
        if let url = pendingOpenURL {
            NotificationCenter.default.post(name: .openPDF, object: url)
            pendingOpenURL = nil
        } else if let last = RecentFiles.shared.lastOpened() {
            // 没有 dock 拖入 → 自动恢复上次打开的 PDF
            NotificationCenter.default.post(name: .openPDF, object: last)
        }
    }
    
    // dock 拖入 / open with PDFLite
    func application(_ sender: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if window == nil {
            // 启动期：缓存到 pending
            pendingOpenURL = url
        } else {
            NotificationCenter.default.post(name: .openPDF, object: url)
        }
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
    
    func setupMenu() {
        let mainMenu = NSMenu()
        
        // App 菜单
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(withTitle: "关于 PDFLite", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "退出 PDFLite", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        
        // 文件菜单
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "文件")
        fileMenuItem.submenu = fileMenu
        fileMenu.addItem(withTitle: "打开…", action: #selector(openDocument), keyEquivalent: "o")
        // 最近打开子菜单
        let recentItem = NSMenuItem(title: "打开最近", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: "打开最近")
        recentMenu.delegate = self  // 每次展开前重建（保持最新）
        recentItem.submenu = recentMenu
        self.recentMenu = recentMenu
        fileMenu.addItem(recentItem)
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "保存", action: #selector(saveDocument), keyEquivalent: "s")
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        
        // 编辑菜单
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pastePlainItem = editMenu.addItem(
            withTitle: "粘贴并匹配样式",
            action: #selector(NSTextView.pasteAsPlainText(_:)),
            keyEquivalent: "V"
        )
        pastePlainItem.keyEquivalentModifierMask = [.command, .shift, .option]
        editMenu.addItem(withTitle: "删除", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "查找…", action: #selector(focusSearchField), keyEquivalent: "f")
        editMenu.addItem(withTitle: "查找下一个", action: #selector(findNext), keyEquivalent: "g")
        let findPrev = editMenu.addItem(withTitle: "查找上一个", action: #selector(findPrevious), keyEquivalent: "g")
        findPrev.keyEquivalentModifierMask = [.command, .shift]
        
        // 视图菜单
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "视图")
        viewMenuItem.submenu = viewMenu
        let outlineItem = viewMenu.addItem(withTitle: "切换目录", action: #selector(toggleOutline), keyEquivalent: "1")
        outlineItem.keyEquivalentModifierMask = [.command, .option]
        let commentItem = viewMenu.addItem(withTitle: "切换批注栏", action: #selector(toggleComments), keyEquivalent: "2")
        commentItem.keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "放大", action: #selector(zoomIn), keyEquivalent: "=")
        viewMenu.addItem(withTitle: "缩小", action: #selector(zoomOut), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "适合宽度", action: #selector(zoomFit), keyEquivalent: "0")
        viewMenu.addItem(withTitle: "实际大小", action: #selector(zoomActual), keyEquivalent: "1")
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "下一页", action: #selector(nextPage), keyEquivalent: String(format: "%c", NSRightArrowFunctionKey))
        viewMenu.addItem(withTitle: "上一页", action: #selector(prevPage), keyEquivalent: String(format: "%c", NSLeftArrowFunctionKey))
        viewMenu.addItem(withTitle: "跳到首页", action: #selector(firstPage), keyEquivalent: String(format: "%c", NSHomeFunctionKey))
        viewMenu.addItem(withTitle: "跳到末页", action: #selector(lastPage), keyEquivalent: String(format: "%c", NSEndFunctionKey))
        viewMenu.addItem(withTitle: "跳至页…", action: #selector(goToPagePrompt), keyEquivalent: "g")
            .keyEquivalentModifierMask = [.command, .option]
        
        NSApp.mainMenu = mainMenu
    }
    
    @objc func showAbout() {
        let alert = NSAlert()
        alert.messageText = "PDFLite"
        alert.informativeText = "轻量 PDF 阅读器 + 批注工具\n版本 1.0"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "确定")
        alert.runModal()
    }
    
    @objc func openDocument() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            NotificationCenter.default.post(name: .openPDF, object: url)
        }
    }
    
    @objc func saveDocument() {
        NotificationCenter.default.post(name: .savePDF, object: nil)
    }
    
    @objc func toggleOutline() {
        guard let outlineItem = splitViewController.splitViewItems.first else { return }
        outlineItem.animator().isCollapsed.toggle()
    }
    
    @objc func toggleComments() {
        guard let commentItem = splitViewController.splitViewItems.last else { return }
        commentItem.animator().isCollapsed.toggle()
    }
    
    // MARK: - 缩放 / 翻页
    
    @objc func zoomIn() { pdfVC?.zoomIn() }
    @objc func zoomOut() { pdfVC?.zoomOut() }
    @objc func zoomFit() { pdfVC?.zoomFit() }
    @objc func zoomActual() { pdfVC?.zoomActual() }
    @objc func nextPage() { pdfVC?.nextPage() }
    @objc func prevPage() { pdfVC?.prevPage() }
    @objc func firstPage() { pdfVC?.firstPage() }
    @objc func lastPage() { pdfVC?.lastPage() }
    
    @objc func goToPagePrompt() {
        guard let doc = pdfVC?.pdfView.document else { return }
        let alert = NSAlert()
        alert.messageText = "跳至页"
        alert.informativeText = "请输入页码（1-\(doc.pageCount)）"
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        input.placeholderString = "页码"
        alert.accessoryView = input
        alert.addButton(withTitle: "跳转")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn,
           let n = Int(input.stringValue.trimmingCharacters(in: .whitespaces)),
           n >= 1, n <= doc.pageCount,
           let page = doc.page(at: n - 1) {
            pdfVC?.pdfView.go(to: page)
        }
    }
    
    // MARK: - 搜索
    
    @objc func focusSearchField() {
        if let field = searchField {
            window.makeFirstResponder(field)
        }
    }
    
    @objc func findNext() {
        guard let field = searchField, !field.stringValue.isEmpty else { return }
        pdfVC?.findNext(query: field.stringValue)
    }
    
    @objc func findPrevious() {
        guard let field = searchField, !field.stringValue.isEmpty else { return }
        pdfVC?.findPrevious(query: field.stringValue)
    }
    
    // MARK: - 页码指示
    
    func refreshPageIndicator() {
        guard let view = pdfVC?.pdfView,
              let page = view.currentPage,
              let doc = view.document else {
            pageIndicator?.stringValue = ""
            return
        }
        let i = doc.index(for: page) + 1
        pageIndicator?.stringValue = "\(i) / \(doc.pageCount)"
    }
    
    // MARK: - Toolbar
    
    func setupToolbar() {
        let toolbar = NSToolbar(identifier: "PDFLiteMainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        window.toolbar = toolbar
        if #available(macOS 11.0, *) {
            window.toolbarStyle = .unified
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    /// 每次展开"最近打开"子菜单前，根据 RecentFiles 重建
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        let urls = RecentFiles.shared.validURLs()
        if urls.isEmpty {
            let empty = NSMenuItem(title: "（无）", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        for (idx, url) in urls.enumerated() {
            let item = NSMenuItem(
                title: url.lastPathComponent,
                action: #selector(openRecentFile(_:)),
                keyEquivalent: idx < 9 ? "\(idx + 1)" : ""
            )
            item.keyEquivalentModifierMask = [.command, .control]
            item.target = self
            item.representedObject = url
            item.toolTip = url.path
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())
        let clearItem = NSMenuItem(title: "清除最近记录", action: #selector(clearRecent), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)
    }
    
    @objc func openRecentFile(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            NotificationCenter.default.post(name: .openPDF, object: url)
        } else {
            // 文件已被移动/删除 — 从列表移掉，告知用户
            RecentFiles.shared.remove(url)
            NSAlert.showError("文件不存在或已被移动：\n\(url.path)")
        }
    }
    
    @objc func clearRecent() {
        RecentFiles.shared.clear()
    }
}

extension AppDelegate: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return [
            .toggleOutline,
            .openPDF,
            .savePDF,
            .flexibleSpace,
            .prevPage,
            .pageIndicator,
            .nextPage,
            .flexibleSpace,
            .zoomOut,
            .zoomIn,
            .zoomFit,
            .flexibleSpace,
            .searchField,
            .toggleComments,
        ]
    }
    
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return toolbarDefaultItemIdentifiers(toolbar) + [.flexibleSpace, .space]
    }
    
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch itemIdentifier {
        case .toggleOutline:
            return makeToolbarButton(id: itemIdentifier, label: "目录", symbol: "sidebar.left", action: #selector(toggleOutline))
        case .toggleComments:
            return makeToolbarButton(id: itemIdentifier, label: "批注", symbol: "sidebar.right", action: #selector(toggleComments))
        case .openPDF:
            return makeToolbarButton(id: itemIdentifier, label: "打开", symbol: "folder", action: #selector(openDocument))
        case .savePDF:
            return makeToolbarButton(id: itemIdentifier, label: "保存", symbol: "square.and.arrow.down", action: #selector(saveDocument))
        case .zoomIn:
            return makeToolbarButton(id: itemIdentifier, label: "放大", symbol: "plus.magnifyingglass", action: #selector(zoomIn))
        case .zoomOut:
            return makeToolbarButton(id: itemIdentifier, label: "缩小", symbol: "minus.magnifyingglass", action: #selector(zoomOut))
        case .zoomFit:
            return makeToolbarButton(id: itemIdentifier, label: "适合", symbol: "arrow.up.left.and.arrow.down.right", action: #selector(zoomFit))
        case .prevPage:
            return makeToolbarButton(id: itemIdentifier, label: "上一页", symbol: "chevron.up", action: #selector(prevPage))
        case .nextPage:
            return makeToolbarButton(id: itemIdentifier, label: "下一页", symbol: "chevron.down", action: #selector(nextPage))
        case .pageIndicator:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "页码"
            let field = NSTextField(labelWithString: "— / —")
            field.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            field.textColor = .secondaryLabelColor
            field.alignment = .center
            field.frame = NSRect(x: 0, y: 0, width: 60, height: 24)
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: 70).isActive = true
            self.pageIndicator = field
            item.view = field
            return item
        case .searchField:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "查找"
            item.paletteLabel = "查找"
            let field = NSSearchField()
            field.placeholderString = "在文档中查找"
            field.target = self
            field.action = #selector(searchFieldSubmitted(_:))
            field.sendsSearchStringImmediately = false
            field.sendsWholeSearchString = true
            field.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: 200).isActive = true
            self.searchField = field
            item.view = field
            return item
        default:
            return nil
        }
    }
    
    @objc func searchFieldSubmitted(_ sender: NSSearchField) {
        let q = sender.stringValue
        if q.isEmpty {
            pdfVC?.clearSearch()
        } else {
            pdfVC?.findNext(query: q)
        }
    }
    
    private func makeToolbarButton(id: NSToolbarItem.Identifier, label: String, symbol: String, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = label
        item.paletteLabel = label
        item.toolTip = label
        
        let button = NSButton()
        button.bezelStyle = .texturedRounded
        button.isBordered = true
        button.target = self
        button.action = action
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
            button.image = img
            button.imagePosition = .imageOnly
        } else {
            button.title = label
        }
        button.frame = NSRect(x: 0, y: 0, width: 38, height: 28)
        item.view = button
        return item
    }
}

extension NSToolbarItem.Identifier {
    static let toggleOutline = NSToolbarItem.Identifier("toggleOutline")
    static let toggleComments = NSToolbarItem.Identifier("toggleComments")
    static let openPDF = NSToolbarItem.Identifier("openPDF")
    static let savePDF = NSToolbarItem.Identifier("savePDF")
    static let zoomIn = NSToolbarItem.Identifier("zoomIn")
    static let zoomOut = NSToolbarItem.Identifier("zoomOut")
    static let zoomFit = NSToolbarItem.Identifier("zoomFit")
    static let prevPage = NSToolbarItem.Identifier("prevPage")
    static let nextPage = NSToolbarItem.Identifier("nextPage")
    static let pageIndicator = NSToolbarItem.Identifier("pageIndicator")
    static let searchField = NSToolbarItem.Identifier("searchField")
}

extension Notification.Name {
    static let openPDF = Notification.Name("openPDF")
    static let savePDF = Notification.Name("savePDF")
    static let annotationAdded = Notification.Name("annotationAdded")
    static let annotationSelected = Notification.Name("annotationSelected")
}
