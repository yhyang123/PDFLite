import Foundation
import PDFKit
import AppKit

/// 从 PDF 文本启发式构建目录。
///
/// 触发条件：PDFDocument 没有 outlineRoot，或 outlineRoot 只有 ≤1 个有意义子项（论文常见情况）。
///
/// 策略：
/// 1. 扫一遍全文档，按字号 + 粗体 + 章节关键词 / 编号特征筛"候选标题行"
/// 2. 推断"正文字号"（最高频字号）
/// 3. 高于正文字号的粗体短行 = 章节标题；同字号且匹配 "数字.数字" 编号或"Abstract/Introduction" 等关键词的粗体短行 = 子节标题
/// 4. 把同坐标连续的多 span（"1" + "Introduction"）合成一行
/// 5. 按 font size 层级排出 1 级 / 2 级目录
enum OutlineBuilder {
    
    /// 构建启发式目录节点（不需要时返回 nil）
    static func build(from document: PDFDocument) -> [HeuristicOutlineNode] {
        // 第一遍：收集所有 span，记录字号 / 粗体 / 文本 / 坐标 / 页号
        struct Span {
            let pageIndex: Int
            let text: String
            let size: CGFloat
            let isBold: Bool
            let y: CGFloat
            let x: CGFloat
            let bounds: CGRect
        }
        
        var allSpans: [Span] = []
        var sizeHistogram: [CGFloat: Int] = [:]
        
        for pno in 0..<document.pageCount {
            guard let page = document.page(at: pno) else { continue }
            // 用 attributedString 拿到字体属性
            guard let attr = page.attributedString else { continue }
            let nsstr = attr.string as NSString
            
            attr.enumerateAttribute(.font, in: NSRange(location: 0, length: attr.length), options: []) { value, range, _ in
                guard let font = value as? NSFont else { return }
                let line = nsstr.substring(with: range)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty { return }
                
                let size = round(font.pointSize * 10) / 10  // 保留 1 位小数
                let traits = NSFontManager.shared.traits(of: font)
                let isBold = traits.contains(.boldFontMask) ||
                             font.fontDescriptor.symbolicTraits.contains(.bold) ||
                             font.fontName.lowercased().contains("bold")
                
                // 取该 range 的页面坐标（用 selection 反推）
                let sel = page.selection(for: range)
                let bounds = sel?.bounds(for: page) ?? .zero
                
                allSpans.append(Span(
                    pageIndex: pno,
                    text: line,
                    size: size,
                    isBold: isBold,
                    y: bounds.maxY,
                    x: bounds.minX,
                    bounds: bounds
                ))
                sizeHistogram[size, default: 0] += line.count
            }
        }
        
        guard !allSpans.isEmpty else { return [] }
        
        // 推断正文字号：字符数最多的那一档
        let bodySize = sizeHistogram.max(by: { $0.value < $1.value })?.key ?? 10.0
        
        // 把同一页同一行 y 接近、字号相同的 span 合并（解决"1" + "Introduction"被切成两 span 的问题）
        var merged: [Span] = []
        for span in allSpans {
            if let last = merged.last,
               last.pageIndex == span.pageIndex,
               abs(last.y - span.y) < 4,
               abs(last.size - span.size) < 0.5,
               last.isBold == span.isBold {
                merged.removeLast()
                let combined = (last.text + " " + span.text).trimmingCharacters(in: .whitespaces)
                let bounds = last.bounds.union(span.bounds)
                merged.append(Span(
                    pageIndex: span.pageIndex,
                    text: combined,
                    size: span.size,
                    isBold: span.isBold,
                    y: span.y,
                    x: min(last.x, span.x),
                    bounds: bounds
                ))
            } else {
                merged.append(span)
            }
        }
        
        // 候选标题判定
        let headingKeywords = #"^(Abstract|Introduction|Related\s+Work|Background|Method(?:s|ology)?|Approach|Experiments?|Results?|Discussion|Conclusion(?:s)?|References?|Acknowledg(?:ments?|ements?)|Appendix)\b"#
        let numberedHeading = #"^\d+(\.\d+)*\s*\.?\s+\S"#
        let romanHeading = #"^[IVX]+\.\s+[A-Z]"#
        let chineseChapter = #"^第[一二三四五六七八九十百零\d]+[章节部分篇]"#
        let keywordRegex = try? NSRegularExpression(pattern: headingKeywords, options: [.caseInsensitive])
        let numberRegex = try? NSRegularExpression(pattern: numberedHeading)
        let romanRegex = try? NSRegularExpression(pattern: romanHeading)
        let chineseRegex = try? NSRegularExpression(pattern: chineseChapter)
        
        func matchAny(_ text: String, _ regexes: [NSRegularExpression?]) -> Bool {
            let range = NSRange(text.startIndex..., in: text)
            for r in regexes {
                if let r, r.firstMatch(in: text, range: range) != nil {
                    return true
                }
            }
            return false
        }
        
        // 候选 = (字号 > 正文 + 粗体)  或  (字号 ≈ 正文 + 粗体 + 匹配章节模式)
        struct Candidate {
            let text: String
            let size: CGFloat
            let pageIndex: Int
            let bounds: CGRect
        }
        var candidates: [Candidate] = []
        
        for span in merged {
            let t = span.text.trimmingCharacters(in: .whitespacesAndNewlines)
            // 太长 = 不是标题
            if t.count < 1 || t.count > 100 { continue }
            // 全数字（页码 / 编号本身）跳过
            if t.allSatisfy({ $0.isNumber || $0.isWhitespace }) { continue }
            
            let biggerThanBody = span.size > bodySize + 0.5
            let muchBiggerThanBody = span.size > bodySize + 1.5
            let matchesPattern = matchAny(t, [keywordRegex, numberRegex, romanRegex, chineseRegex])
            
            let isHeading: Bool
            if muchBiggerThanBody {
                // 字号远大于正文（≥1.5pt）— 大概率标题，不强制 bold（很多 PDF 字体 trait 丢失）
                isHeading = true
            } else if biggerThanBody && span.isBold {
                isHeading = true
            } else if biggerThanBody && matchesPattern {
                isHeading = true
            } else if span.isBold && matchesPattern && span.size >= bodySize - 0.3 {
                // 同字号但粗体且匹配章节关键词 / 数字编号 — 二级标题
                isHeading = true
            } else if matchesPattern && span.size >= bodySize + 0.3 && t.count <= 60 {
                // 不粗体但字号略大且匹配章节模式 — 兜底
                isHeading = true
            } else {
                isHeading = false
            }
            
            if isHeading {
                candidates.append(Candidate(
                    text: t,
                    size: span.size,
                    pageIndex: span.pageIndex,
                    bounds: span.bounds
                ))
            }
        }
        
        // 去重 + 过滤明显是噪声的（页眉页脚重复）
        var seen: Set<String> = []
        var filtered: [Candidate] = []
        var textFrequency: [String: Int] = [:]
        for c in candidates {
            textFrequency[c.text, default: 0] += 1
        }
        for c in candidates {
            // 出现超过 2 次的文本 = 页眉页脚（如 "ECCV 2026 Submission #7522"）
            if (textFrequency[c.text] ?? 0) > 2 { continue }
            // 同一标题去重
            let key = "\(c.text)::\(c.pageIndex)"
            if seen.contains(key) { continue }
            seen.insert(key)
            filtered.append(c)
        }
        
        guard !filtered.isEmpty else { return [] }
        
        // 按字号分层
        let sizes = Set(filtered.map { $0.size }).sorted(by: >)
        // 取最多两层：top size = 一级，next size = 二级
        let level1Size = sizes.first ?? 0
        let level2Size = sizes.count > 1 ? sizes[1] : nil
        
        // 构造节点树（保持文档顺序）
        var nodes: [HeuristicOutlineNode] = []
        for c in filtered {
            let node = HeuristicOutlineNode(
                title: c.text,
                pageIndex: c.pageIndex,
                bounds: c.bounds
            )
            if c.size == level1Size {
                nodes.append(node)
            } else if let l2 = level2Size, c.size == l2 {
                if var last = nodes.last {
                    last.children.append(node)
                    nodes[nodes.count - 1] = last
                } else {
                    // 没有上级，直接当顶层
                    nodes.append(node)
                }
            }
            // 其它字号忽略
        }
        
        return nodes
    }
}

/// 启发式提取的目录节点（与 PDF 原生 PDFOutline 不同，没有 destination，只有页码 + bounds）
struct HeuristicOutlineNode {
    let title: String
    let pageIndex: Int
    let bounds: CGRect
    var children: [HeuristicOutlineNode] = []
}
