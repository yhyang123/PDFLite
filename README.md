# PDFLite

一个轻量级的 macOS 原生 PDF 阅读器 + 批注工具，**完全用 SwiftPM + AppKit 命令行构建**——不需要 Xcode。

![macOS](https://img.shields.io/badge/macOS-13.0+-blue) ![Swift](https://img.shields.io/badge/Swift-5.9-orange) ![License](https://img.shields.io/badge/license-MIT-green)

## 为什么有这个项目

macOS 自带 Preview.app 已经够用，但它有几个痛点：

- 不能渲染论文 PDF 的二级目录
- 批注做完只能写一行短文字，不支持 Markdown


PDFLite 针对**学术论文阅读场景**做了优化：

- **启发式目录构建**：原生目录缺失时，按字号/粗体/章节关键词扫描全文档自动构建目录树（支持中英文 `第X章` / `1.2 节` / `Abstract`、`Introduction` 等模式）
- **Markdown 批注**：批注侧栏渲染 `**粗体**` `*斜体*` `` `代码` ``，长批注可折叠展开
- **UUID 锚点**：批注存储用 UUID 嵌入 `contents`，侧栏 ↔ 原文双向定位稳定（即使重新打开文档）
- **保留原 PDF 兼容**：批注以标准 PDF annotation 写回原文件，可被 Preview / Adobe Reader 读取


## 功能清单

### 📖 阅读

- 单页连续滚动 / 自动适配宽度 / 缩放（⌘+ / ⌘- / ⌘0 / ⌘1）
- 翻页（方向键 / ⌃ ⌄ / 首末页）+ ⌘⌥G 跳至指定页
- 工具栏页码指示器 `3 / 17`
- ⌘F 全文搜索：实时高亮所有匹配，⌘G / ⌘⇧G 上下一个
- 支持拖 PDF 文件到窗口或 Dock 图标打开
- 启动时自动恢复上次打开的 PDF
- 最近打开列表（⌃⌘1 ~ ⌃⌘9 快捷键）

### 📑 目录

- 优先使用 PDF 内嵌目录（`PDFOutline`）
- 内嵌目录为空或只有 1 条 → **自动回退到启发式构建**：
  - 扫全文档字号直方图，推断正文字号
  - 高于正文且粗体 = 一级标题
  - 略大且匹配 `1.2`、`Abstract`、`第X章` 等模式 = 二级标题
  - 过滤页眉页脚（重复 ≥3 次的短文本剔除）
- 点击目录条目跳转到对应位置

### ✍️ 批注

- 选中文本浮窗：**高亮 / 下划线 / 删除线 / 添加批注**
- 批注编辑窗口支持 **Markdown 实时渲染**
- 右侧批注列表显示引用原文 + 笔记，按页面顺序
- 双向定位：点侧栏跳原文（带视觉强调），点原文 highlight 滚到对应侧栏项
- 长批注可折叠（默认 3 行），点击"展开全文"
- 批注存储为标准 PDF Annotation（Highlight / Underline / StrikeOut），用 UUID 锚点保证 round-trip 稳定

## 系统要求

- macOS 13.0+
- Swift 5.9+（Xcode Command Line Tools 即可，**不需要完整 Xcode**）

## 构建

```bash
# 克隆后直接 build
cd PDFLite
./build.sh
```

`build.sh` 做了三件事：

1. `swift build` 编译可执行文件到 `.build/debug/PDFLite`
2. 拷贝到 `PDFLite.app/Contents/MacOS/PDFLite`（首次会自动创建 .app bundle 骨架）
3. `lsregister` 重新注册 bundle，让 Finder 识别图标更新

构建产物：`PDFLite.app`，可直接双击运行或 `open PDFLite.app`。

### Release 构建

```bash
swift build -c release
cp .build/release/PDFLite PDFLite.app/Contents/MacOS/PDFLite
```

### 命令行启动（看运行日志）

```bash
./PDFLite.app/Contents/MacOS/PDFLite
```

## 打包发布（DMG）

一键生成可分发的 DMG：

```bash
./scripts/package.sh 1.0
```

产物：`dist/PDFLite-1.0.dmg`（约 700KB）。

DMG 内容：
- `PDFLite.app`（release 构建，含 ad-hoc 签名）
- `/Applications` 软链（用户拖动安装）
- `请先阅读.txt`（Gatekeeper 绕过说明）

⚠️ **未经 Apple 公证**：其他用户首次打开会被 Gatekeeper 拦截。绕过方法：
1. 右键 `PDFLite.app` → 打开 → 在弹窗里点"打开"
2. 或：系统设置 → 隐私与安全性 → "已阻止 PDFLite" → "仍要打开"

如需正式分发（双击直接打开），需要 [Apple Developer Program](https://developer.apple.com/programs/) 账号（$99/年）+ 走 `codesign` + `notarytool` 流程。

### 替换图标

`assets/icon-1024.png` 是占位图标（脚本生成）。要换：

```bash
# 1. 放一张 1024x1024 的 PNG 到 assets/icon-1024.png
# 2. 重新生成 .icns
./scripts/make-icon.sh
# 3. 重新打包
./scripts/package.sh 1.0
```

## 项目结构

```
PDFLite/
├── Package.swift                   # SwiftPM 配置（target = AppKit + PDFKit）
├── Info.plist                      # bundle 元信息 + PDF document type 注册
├── build.sh                        # 一键构建脚本
├── PDFLite/                        # 源码
│   ├── main.swift                  # 入口：手动安装 AppDelegate
│   ├── AppDelegate.swift           # 窗口/菜单/工具栏/最近文件
│   ├── PDFViewController.swift     # PDFView 子类 + 选区/批注/搜索/翻页
│   ├── OutlineViewController.swift # 左侧目录栏（原生 + 启发式两种数据源）
│   ├── OutlineBuilder.swift        # 启发式目录提取算法
│   ├── CommentViewController.swift # 右侧批注列表（Markdown + 折叠）
│   ├── AnnotationStore.swift       # 批注 UUID 锚点 + contents 解析
│   ├── SelectionToolbarViewController.swift  # 选中文本浮窗
│   ├── NoteEditorWindowController.swift      # 批注编辑 sheet
│   └── RecentFiles.swift           # UserDefaults 最近文件列表
└── PDFLite.app/                    # 构建输出（gitignore）
```

## 设计选择

### 为什么不用 Xcode？

完全用 `swift build` + 手动维护的 `Info.plist` + 自建 `.app` bundle，理由：

- 一份 `Package.swift` 就能完整描述项目，源代码可读
- 不需要 `.xcodeproj` 这种二进制文件搅 git diff
- 任何只装了 Command Line Tools 的 Mac 都能编

代价：没有 Interface Builder，所有 UI 都是手写 AppKit。

### 为什么自己实现启发式目录？

学术论文 PDF（特别是单栏投稿格式）经常：

- PDF 内嵌 `outlineRoot` 缺失 / 只有 1 条"标题本身"
- TOC 页是栅格化图片，不是结构化数据

启发式判定靠 **字号 + 粗体 + 章节关键词**，对 5 份真实论文的命中率：

| 论文类型 | 原生目录 | 启发式回退 |
|---|---|---|
| ECCV 投稿格式 | ❌ (1 条) | ✅ 6 条顶级章节 |
| 中文论文 (智在无界) | ✅ 15 条 | 不触发 |
| PI 系列 | ✅ 20 条 | 不触发 |
| 综述论文 | ✅ 12 条 | 不触发 |
| PPT 导出 PDF | ❌ | ⚠️ 仅识别 2 条噪声（未来要支持 page-thumbnail 回退） |

### 为什么批注存 `<<UUID>>\n用户笔记` 这种自定义格式？

PDF Annotation 的 `contents` 是用户可见的纯文本字段。要让侧栏稳定地"双向定位"，每个批注需要稳定 ID——但 PDFKit 没暴露 annotation 的持久化 ID。

方案：把 UUID 嵌入 `contents` 头部，正则解析时分离 UUID 和实际用户笔记。代价是直接用 Preview 打开会看到 `<<...>>` 前缀，但保留了完整跨工具兼容性。

## 已知限制

- PPT 类 PDF 的启发式目录识别准确度低
- 没有缩略图侧栏（待加）
- 没有 OCR（图片型 PDF 选不中文字）
- 单文档窗口（不是多 tab）
- 未签名（首次运行需在「系统设置 → 隐私与安全」放行）

## 贡献

欢迎提 issue / PR。在加新功能前请运行下面的测试 harness（位于本仓库 `Tests/` 目录，待添加）确认核心 OutlineBuilder + AnnotationStore round-trip 通过。

## License

MIT
