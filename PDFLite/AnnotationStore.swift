import Cocoa
import PDFKit

/// 注释数据模型 — 用于侧栏列表展示
struct CommentItem {
    let id: String           // annotation 的 contents 里嵌入的 UUID，作为锚点
    let annotation: PDFAnnotation
    let pageIndex: Int
    let quotedText: String   // 被高亮的原文
    let userNote: String     // 用户写的笔记 markdown
    let type: String         // highlight / underline / strikeOut / freeText 等
}

/// 注释管理器：维护当前 PDFDocument 的注释 ID ↔ annotation 映射
/// 注释的 UUID 嵌在 annotation.contents 里，格式：`<<UUID>>\nUSER_TEXT`
class AnnotationStore {
    static let shared = AnnotationStore()
    
    private(set) var document: PDFDocument?
    private(set) var sourceURL: URL?
    
    func setDocument(_ doc: PDFDocument?, url: URL?) {
        document = doc
        sourceURL = url
    }
    
    /// 列出所有 **应当显示在侧栏的** 注释
    /// 规则：
    ///   - 高亮 / 下划线 / 删除线：**仅当用户写了笔记**才进侧栏（纯标记不污染列表）
    ///   - 批注类（FreeText / Text）：始终进
    func listComments() -> [CommentItem] {
        guard let doc = document else { return [] }
        var items: [CommentItem] = []
        
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let annotations = page.annotations.sorted { a, b in
                a.bounds.maxY > b.bounds.maxY
            }
            for ann in annotations {
                guard let type = ann.type, isUserAnnotation(type) else { continue }
                let (uuid, userText) = parseContents(ann.contents)
                let trimmedNote = userText.trimmingCharacters(in: .whitespacesAndNewlines)
                
                // 高亮/下划线/删除线没有笔记 → 不进侧栏
                if ["Highlight", "Underline", "StrikeOut"].contains(type) && trimmedNote.isEmpty {
                    continue
                }
                
                let quoted = extractQuotedText(for: ann, on: page)
                items.append(CommentItem(
                    id: uuid,
                    annotation: ann,
                    pageIndex: i,
                    quotedText: quoted,
                    userNote: trimmedNote,
                    type: type
                ))
            }
        }
        return items
    }
    
    /// 加载文档时调用：给所有已有 annotation 补上 UUID（如果没有的话）
    /// 这样无论 PDF 是本应用之前保存的还是别的工具批注过的，都能在侧栏正确显示
    func backfillIDs() {
        guard let doc = document else { return }
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for ann in page.annotations {
                guard let type = ann.type, isUserAnnotation(type) else { continue }
                _ = ensureID(for: ann)
            }
        }
    }
    
    /// 该 annotation 是否会出现在侧栏列表里（用于判断"点击 PDF 是否需要联动侧栏"）
    func isVisibleInSidebar(_ annotation: PDFAnnotation) -> Bool {
        guard let type = annotation.type, isUserAnnotation(type) else { return false }
        let (_, userText) = parseContents(annotation.contents)
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        if ["Highlight", "Underline", "StrikeOut"].contains(type) && trimmed.isEmpty {
            return false
        }
        return true
    }
    
    /// 给 annotation 写入或更新 contents，保证有 UUID 锚点
    func ensureID(for annotation: PDFAnnotation) -> String {
        let (existing, userText) = parseContents(annotation.contents)
        if !existing.isEmpty {
            return existing
        }
        let new = UUID().uuidString
        annotation.contents = "<<\(new)>>\n\(userText)"
        return new
    }
    
    /// 更新用户笔记内容（保留 UUID）
    func setUserNote(_ note: String, for annotation: PDFAnnotation) {
        let id = ensureID(for: annotation)
        annotation.contents = "<<\(id)>>\n\(note)"
    }
    
    /// 通过 UUID 找回 annotation
    func findAnnotation(byID id: String) -> (PDFAnnotation, Int)? {
        guard let doc = document else { return nil }
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for ann in page.annotations {
                let (uuid, _) = parseContents(ann.contents)
                if uuid == id {
                    return (ann, i)
                }
            }
        }
        return nil
    }
    
    /// 反向：通过 annotation 拿 ID
    func getID(of annotation: PDFAnnotation) -> String? {
        let (uuid, _) = parseContents(annotation.contents)
        return uuid.isEmpty ? nil : uuid
    }
    
    // MARK: - 私有
    
    private func isUserAnnotation(_ type: String) -> Bool {
        // 我们关心的注释类型
        return ["Highlight", "Underline", "StrikeOut", "FreeText", "Text"].contains(type)
    }
    
    /// 解析 contents：`<<UUID>>\nUSER_TEXT` → (uuid, userText)
    func parseContents(_ contents: String?) -> (String, String) {
        guard let c = contents else { return ("", "") }
        let pattern = #"^<<([0-9A-Fa-f-]{36})>>\n?(.*)$"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
           let m = regex.firstMatch(in: c, range: NSRange(c.startIndex..., in: c)) {
            let uuid = (c as NSString).substring(with: m.range(at: 1))
            let user = (c as NSString).substring(with: m.range(at: 2))
            return (uuid, user)
        }
        return ("", c)
    }
    
    /// 从 highlight annotation 提取被标记的原文
    private func extractQuotedText(for annotation: PDFAnnotation, on page: PDFPage) -> String {
        // 优先用 quadrilateralPoints 圈出的精确选区
        if let quads = annotation.quadrilateralPoints, quads.count >= 4 {
            // 简化：直接用 annotation.bounds 提取文本
            let bounds = annotation.bounds
            if let sel = page.selection(for: bounds) {
                return sel.string ?? ""
            }
        }
        if let sel = page.selection(for: annotation.bounds) {
            return sel.string ?? ""
        }
        return ""
    }
}
