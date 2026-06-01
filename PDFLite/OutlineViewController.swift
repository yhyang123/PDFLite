import Cocoa
import PDFKit

/// 左侧目录栏 — 解析 PDF 内嵌目录或启发式构建
class OutlineViewController: NSViewController {
    private var outlineView: NSOutlineView!
    private var scrollView: NSScrollView!
    private var rootNodes: [OutlineNode] = []
    private var emptyLabel: NSTextField!
    private var isHeuristic: Bool = false
    
    override func loadView() {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        
        scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        
        outlineView = NSOutlineView()
        outlineView.headerView = nil
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.style = .sourceList
        outlineView.indentationPerLevel = 16
        outlineView.target = self
        outlineView.action = #selector(rowClicked)
        
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title"))
        column.resizingMask = [.autoresizingMask]
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        
        scrollView.documentView = outlineView
        container.addSubview(scrollView)
        
        emptyLabel = NSTextField(labelWithString: "此 PDF 无目录")
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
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
        NotificationCenter.default.addObserver(self, selector: #selector(reloadOutline),
                                                name: .documentChanged, object: nil)
    }
    
    @objc func reloadOutline() {
        rootNodes.removeAll()
        isHeuristic = false
        
        guard let doc = AnnotationStore.shared.document else {
            emptyLabel.stringValue = "此 PDF 无目录"
            emptyLabel.isHidden = false
            outlineView.reloadData()
            return
        }
        
        // 优先用 PDF 内嵌目录
        var nativeCount = 0
        if let root = doc.outlineRoot {
            for i in 0..<root.numberOfChildren {
                if let child = root.child(at: i), let node = parseNativeOutline(child) {
                    rootNodes.append(node)
                    nativeCount += countLeaves(node)
                }
            }
        }
        
        // 原生目录条数 ≤ 1（只有论文标题/没目录）— 走启发式
        if nativeCount <= 1 {
            rootNodes.removeAll()
            isHeuristic = true
            let heuristic = OutlineBuilder.build(from: doc)
            for h in heuristic {
                rootNodes.append(toOutlineNode(h))
            }
        }
        
        if rootNodes.isEmpty {
            emptyLabel.stringValue = "无法识别此 PDF 的目录"
            emptyLabel.isHidden = false
        } else {
            emptyLabel.isHidden = true
        }
        outlineView.reloadData()
        outlineView.expandItem(nil, expandChildren: true)
    }
    
    private func countLeaves(_ node: OutlineNode) -> Int {
        if node.children.isEmpty { return 1 }
        return node.children.reduce(0) { $0 + countLeaves($1) }
    }
    
    private func parseNativeOutline(_ outline: PDFOutline) -> OutlineNode? {
        let title = outline.label ?? ""
        let node = OutlineNode(title: title, kind: .native(outline))
        for i in 0..<outline.numberOfChildren {
            if let child = outline.child(at: i), let childNode = parseNativeOutline(child) {
                node.children.append(childNode)
            }
        }
        return node
    }
    
    private func toOutlineNode(_ h: HeuristicOutlineNode) -> OutlineNode {
        let node = OutlineNode(title: h.title, kind: .heuristic(pageIndex: h.pageIndex, bounds: h.bounds))
        for c in h.children {
            node.children.append(toOutlineNode(c))
        }
        return node
    }
    
    @objc func rowClicked() {
        let row = outlineView.clickedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? OutlineNode else { return }
        
        switch node.kind {
        case .native(let outline):
            if let dest = outline.destination {
                NotificationCenter.default.post(name: .navigateToDestination, object: dest)
            }
        case .heuristic(let pageIndex, let bounds):
            // 构造一个 PDFDestination 跳过去
            guard let doc = AnnotationStore.shared.document,
                  let page = doc.page(at: pageIndex) else { return }
            // 滚到该 bounds 顶部位置
            let dest = PDFDestination(page: page, at: CGPoint(x: 0, y: bounds.maxY))
            NotificationCenter.default.post(name: .navigateToDestination, object: dest)
        }
    }
}

class OutlineNode {
    enum Kind {
        case native(PDFOutline)
        case heuristic(pageIndex: Int, bounds: CGRect)
    }
    
    let title: String
    let kind: Kind
    var children: [OutlineNode] = []
    
    init(title: String, kind: Kind) {
        self.title = title
        self.kind = kind
    }
}

extension OutlineViewController: NSOutlineViewDataSource {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil { return rootNodes.count }
        return (item as? OutlineNode)?.children.count ?? 0
    }
    
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil { return rootNodes[index] }
        return (item as! OutlineNode).children[index]
    }
    
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        return !((item as? OutlineNode)?.children.isEmpty ?? true)
    }
}

extension OutlineViewController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("OutlineCell")
        var cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = identifier
            let textField = NSTextField(labelWithString: "")
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.lineBreakMode = .byTruncatingTail
            textField.font = NSFont.systemFont(ofSize: 12)
            cell?.addSubview(textField)
            cell?.textField = textField
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 4),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -4),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
            ])
        }
        cell?.textField?.stringValue = (item as? OutlineNode)?.title ?? ""
        return cell
    }
}

extension Notification.Name {
    static let navigateToDestination = Notification.Name("navigateToDestination")
}
