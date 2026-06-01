import Cocoa
import PDFKit

/// 批注编辑窗口 — 独立 NSWindow + sheet，绕开 NSAlert 模态循环导致的 ⌘V 失效问题
class NoteEditorWindowController: NSWindowController {
    private var textView: NSTextView!
    private var onSave: ((String) -> Void)?
    private var onCancel: (() -> Void)?
    
    convenience init(title: String, initialText: String,
                     onSave: @escaping (String) -> Void,
                     onCancel: @escaping () -> Void) {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 280),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        win.title = title
        self.init(window: win)
        self.onSave = onSave
        self.onCancel = onCancel
        buildUI(initialText: initialText)
    }
    
    private func buildUI(initialText: String) {
        guard let win = window else { return }
        let content = NSView(frame: win.contentLayoutRect)
        content.autoresizingMask = [.width, .height]
        
        // 提示标签
        let hint = NSTextField(labelWithString: "支持 Markdown 格式（**粗体** *斜体* `代码`）")
        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        content.addSubview(hint)
        
        // 文本编辑区
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.autohidesScrollers = false
        
        textView = NSTextView()
        textView.string = initialText
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: 13)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.usesFindBar = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        content.addSubview(scroll)
        
        // 按钮
        let cancelBtn = NSButton(title: "取消", target: self, action: #selector(cancelTapped))
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        cancelBtn.keyEquivalent = "\u{1b}"  // ESC
        cancelBtn.bezelStyle = .rounded
        content.addSubview(cancelBtn)
        
        let saveBtn = NSButton(title: "保存", target: self, action: #selector(saveTapped))
        saveBtn.translatesAutoresizingMaskIntoConstraints = false
        saveBtn.keyEquivalent = "\r"  // Enter
        saveBtn.bezelStyle = .rounded
        content.addSubview(saveBtn)
        
        NSLayoutConstraint.activate([
            hint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            hint.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            hint.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: saveBtn.topAnchor, constant: -12),
            
            saveBtn.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            saveBtn.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            saveBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
            
            cancelBtn.trailingAnchor.constraint(equalTo: saveBtn.leadingAnchor, constant: -8),
            cancelBtn.bottomAnchor.constraint(equalTo: saveBtn.bottomAnchor),
            cancelBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
        ])
        
        win.contentView = content
        win.initialFirstResponder = textView
    }
    
    /// 以 sheet 形式弹出
    func runAsSheet(over parent: NSWindow) {
        guard let win = window else { return }
        parent.beginSheet(win) { _ in }
        // sheet 弹出后异步把焦点 + 光标设到 textView 末尾
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let win = self.window else { return }
            win.makeFirstResponder(self.textView)
            let end = (self.textView.string as NSString).length
            self.textView.setSelectedRange(NSRange(location: end, length: 0))
        }
    }
    
    @objc private func saveTapped() {
        let text = textView.string
        if let parent = window?.sheetParent {
            parent.endSheet(window!, returnCode: .OK)
        }
        window?.close()
        onSave?(text)
    }
    
    @objc private func cancelTapped() {
        if let parent = window?.sheetParent {
            parent.endSheet(window!, returnCode: .cancel)
        }
        window?.close()
        onCancel?()
    }
}
