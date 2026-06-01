import Cocoa

// 显式启动 NSApplication 并安装 AppDelegate
// 不用 @main + NSApplicationMain — 它们对没有 .xib/Storyboard 的纯代码 Cocoa 项目处理不可靠
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
