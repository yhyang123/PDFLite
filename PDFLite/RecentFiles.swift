import Foundation

/// 管理最近打开的 PDF 文件列表，存到 UserDefaults。
/// 第 0 个 = 最近一次打开（用于 reopen-on-launch）。
final class RecentFiles {
    static let shared = RecentFiles()
    
    private let key = "RecentPDFFiles.v1"
    private let maxCount = 10
    
    /// 添加一个 URL 到最前面，去重
    func add(_ url: URL) {
        var list = paths()
        let path = url.path
        list.removeAll(where: { $0 == path })
        list.insert(path, at: 0)
        if list.count > maxCount {
            list = Array(list.prefix(maxCount))
        }
        UserDefaults.standard.set(list, forKey: key)
    }
    
    /// 当前列表（最新的在前）
    func paths() -> [String] {
        return UserDefaults.standard.stringArray(forKey: key) ?? []
    }
    
    /// 过滤掉已经不存在的文件后，返回 URL 列表
    func validURLs() -> [URL] {
        let fm = FileManager.default
        return paths()
            .filter { fm.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }
    
    /// 上次打开的（最新一项），用于启动恢复
    func lastOpened() -> URL? {
        return validURLs().first
    }
    
    /// 清空
    func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
    
    /// 移除某一项（文件已不存在的清理用）
    func remove(_ url: URL) {
        var list = paths()
        list.removeAll(where: { $0 == url.path })
        UserDefaults.standard.set(list, forKey: key)
    }
}
