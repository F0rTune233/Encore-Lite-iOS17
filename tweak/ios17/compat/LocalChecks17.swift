import Foundation
import OSLog
import SQLite3

// Only classifications may leave this function. Never return messages,
// filenames, SQL, user defaults, account IDs or tokens to the UI.
enum EncoreLocalChecks {
    static func classify(_ message: String) -> String? {
        if message.contains("待保存文章与编辑器现场对不上") { return "编辑器与待保存文章不匹配" }
        if message.contains("文章保存被拒绝") { return "应用拒绝保存" }
        if message.contains("文章保存失败") { return "文章保存失败" }
        if message.contains("交接前保护编辑器现场失败") { return "编辑器交接失败" }
        if message.contains("Denied over cellular interface") { return "请求被拒绝使用蜂窝网络" }
        if message.contains("NSURLErrorDomain") && message.contains("-1009") { return "网络不可用 (-1009)" }
        if message.contains("CFPrefs") && message.contains("Couldn't write") { return "偏好设置写入失败" }
        return nil
    }

    static func detail(_ message: String) -> String? {
        for (needle, label) in [("SQLITE_BUSY", "数据库忙"), ("database is locked", "数据库锁定"),
                                ("SQLITE_READONLY", "数据库只读"), ("SQLITE_FULL", "数据库已满"),
                                ("SQLITE_CANTOPEN", "无法打开数据库"), ("SQLITE_IOERR", "数据库读写错误"),
                                ("no such function:", "SQL 函数不可用"), ("no such column:", "数据库缺列"),
                                ("NSCocoaErrorDomain Code=640", "空间不足"), ("No space left on device", "空间不足"),
                                ("NSCocoaErrorDomain Code=513", "写入权限不足"),
                                ("NSPOSIXErrorDomain Code=13", "访问被拒绝")] {
            if message.contains(needle) { return label }
        }
        return nil
    }

    static func recent() -> String {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let start = store.position(date: Date(timeIntervalSinceNow: -120))
            var found = [String]()
            for entry in try store.getEntries(at: start) {
                guard let log = entry as? OSLogEntryLog else { continue }
                let text = log.composedMessage
                guard let type = classify(text) else { continue }
                let label = type + (detail(text).map { " · " + $0 } ?? "")
                if !found.contains(label) { found.append(label) }
            }
            return found.isEmpty ? "近 2 分钟无匹配记录" : found.suffix(4).joined(separator: "\n")
        } catch { return "无法读取当前进程日志" }
    }

    // Use a new private directory for each check, even after a prior crash.
    // Never open the app's databases or run work on their connections.
    static func checkWrite(in support: URL) throws -> Int32 {
        let fm = FileManager.default
        let dir = support.appendingPathComponent(".encore-test-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let probe = dir.appendingPathComponent("write")
        let sample = Data("示例 ✍️".utf8)
        try Data().write(to: probe)
        try sample.write(to: probe, options: .atomic)
        guard try Data(contentsOf: probe) == sample else { return SQLITE_IOERR }
        let dbURL = dir.appendingPathComponent("probe.sqlite")
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        defer { if let db { sqlite3_close(db) } }
        guard rc == SQLITE_OK else { return rc }
        return sqlite3_exec(db, "PRAGMA journal_mode=WAL; BEGIN IMMEDIATE; CREATE TABLE t(x); INSERT INTO t VALUES(1); COMMIT;", nil, nil, nil)
    }

    static let session = UUID().uuidString
    static let marker = "dev.px86.encore17.persistence-check.v1"

    static func preferences(_ store: UserDefaults, session: String) -> String {
        // Keep only one random marker between checks, then remove it.
        if let previous = store.string(forKey: marker) {
            if previous == session { return "请重新启动应用后复查" }
            store.removeObject(forKey: marker)
            return "重启后读到测试标记"
        }
        store.set(session, forKey: marker)
        return store.string(forKey: marker) == session ? "未找到旧标记，已写入测试标记" : "测试标记写入失败"
    }

    static func storage() -> String {
        let fm = FileManager.default
        var results = [String]()
        if let attributes = try? fm.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let free = attributes[.systemFreeSize] as? NSNumber {
            results.append("剩余 " + ByteCountFormatter.string(fromByteCount: free.int64Value, countStyle: .file))
        }
        do {
            let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let rc = try checkWrite(in: support)
            results.append(rc == SQLITE_OK ? "临时文件和 SQLite 事务通过" : "临时读写错误 \(rc)")
        } catch {
            let e = error as NSError
            results.append("文件写入失败 (\(e.code))")
        }
        results.append("偏好设置：" + preferences(.standard, session: session))
        return results.joined(separator: "\n")
    }
}
