import Cocoa

/// 选中文本浮动工具栏（高亮 / 下划线 / 删除线 / 批注）
class SelectionToolbarViewController: NSViewController {
    var onHighlight: (() -> Void)?
    var onUnderline: (() -> Void)?
    var onStrikeout: (() -> Void)?
    var onAddNote: (() -> Void)?
    
    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 40))
        
        let stack = NSStackView(frame: container.bounds)
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        stack.distribution = .fillEqually
        stack.autoresizingMask = [.width, .height]
        
        stack.addArrangedSubview(makeButton(title: "高亮", icon: "highlighter", action: #selector(highlight)))
        stack.addArrangedSubview(makeButton(title: "下划", icon: "underline", action: #selector(underline)))
        stack.addArrangedSubview(makeButton(title: "删除", icon: "strikethrough", action: #selector(strikeout)))
        stack.addArrangedSubview(makeButton(title: "批注", icon: "text.bubble", action: #selector(addNote)))
        
        container.addSubview(stack)
        view = container
    }
    
    private func makeButton(title: String, icon: String, action: Selector) -> NSButton {
        let btn = NSButton()
        if let img = NSImage(systemSymbolName: icon, accessibilityDescription: title) {
            btn.image = img
            btn.imagePosition = .imageOnly
        } else {
            btn.title = title
        }
        btn.toolTip = title
        btn.target = self
        btn.action = action
        btn.bezelStyle = .accessoryBarAction
        btn.isBordered = false
        return btn
    }
    
    @objc func highlight() { onHighlight?() }
    @objc func underline() { onUnderline?() }
    @objc func strikeout() { onStrikeout?() }
    @objc func addNote() { onAddNote?() }
}
