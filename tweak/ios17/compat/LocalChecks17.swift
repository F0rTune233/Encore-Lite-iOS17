import Foundation
import SQLite3

// Operate only on a new scratch directory and one namespaced marker.
// No access to application databases, logs, accounts or document contents.
enum EncoreLocalChecks {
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
            let info = try support.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isWritableKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else { return "应用支持目录异常，已停止" }
            if info.isWritable == false { results.append("应用支持目录不可写") }
            let rc = try checkWrite(in: support)
            results.append(rc == SQLITE_OK ? "临时文件和 SQLite 事务通过" : "临时读写错误 \(rc)")
        } catch {
            let e = error as NSError
            let kind = e.domain == NSCocoaErrorDomain ? "Cocoa" : e.domain == NSPOSIXErrorDomain ? "POSIX" : "其他"
            results.append("文件写入失败 (\(kind) \(e.code))")
        }
        results.append("偏好设置：" + preferences(.standard, session: session))
        return results.joined(separator: "\n")
    }
}
