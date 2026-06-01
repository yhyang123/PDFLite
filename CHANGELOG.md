# Changelog

本项目遵循 [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) 格式。

## [Unreleased]

### Added
- 工具栏搜索框（⌘F）+ 全文匹配高亮，⌘G / ⌘⇧G 前后翻找
- 缩放控件：⌘+ / ⌘- / ⌘0（适合宽度） / ⌘1（实际大小），工具栏对应按钮
- 翻页控件：方向键、首末页跳转、⌘⌥G 跳至指定页
- 工具栏页码指示器 `当前页 / 总页数`
- 拖文件到窗口或 Dock 图标打开
- 启动时自动恢复上次打开的 PDF
- 最近打开子菜单（⌃⌘1 ~ ⌃⌘9 快捷键），自动过滤已不存在的文件
- "关于 PDFLite" 菜单项

### Fixed
- **Critical**：打开带原生目录的 PDF 必崩 —— `PDFOutline.child(at:)` 越界抛 `NSException`，改用 `numberOfChildren` 边界迭代
- 启发式目录构建在已有原生目录时仍空跑一遍（性能浪费 0.2-0.3s）
- 启发式目录对无 bold trait 的论文 PDF 命中率低 —— 加 `muchBiggerThanBody`（字号 >1.5pt）兜底判定

## [1.0] - 2026-05-29

初版：

- 三栏布局（目录 / PDF / 批注）
- 选中文本浮窗：高亮、下划线、删除线、添加批注
- Markdown 批注编辑窗口
- 批注侧栏 + UUID 双向定位
- 启发式目录构建（OutlineBuilder）
- 命令行构建（SwiftPM + 手动 .app bundle）
