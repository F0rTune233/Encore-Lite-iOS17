import Foundation
import OSLog
import SQLite3
import Darwin

// Only categories, numeric codes and allowlisted SQLite function names. Do not pass the
// underlying error, SQL, filenames, account names or group identifiers to UI.
enum EncoreDatabaseChecks {
    static func sqliteReason(_ line: String) -> String? {
        if let missing = line.range(of: "no such function:", options: .caseInsensitive) {
            let name = line[missing.upperBound...].drop(while: { $0.isWhitespace })
                .prefix(while: { $0.isLetter || $0.isNumber || $0 == "_" }).lowercased()
            let allowed = ["octet_length", "concat", "concat_ws", "unhex", "timediff", "jsonb", "string_agg"]
            return allowed.contains(name) ? "SQL 函数不可用：\(name)" : "SQL 函数不可用"
        }
        let names: [(Int, String, String)] = [
            (5,"BUSY","数据库忙"), (6,"LOCKED","数据库锁定"), (8,"READONLY","只读"),
            (10,"IOERR","读写失败"), (11,"CORRUPT","数据库损坏"), (13,"FULL","空间不足"),
            (14,"CANTOPEN","无法打开"), (17,"SCHEMA","结构变更"), (19,"CONSTRAINT","约束冲突"),
            (23,"AUTH","授权失败"), (26,"NOTADB","格式无法识别"), (1,"ERROR","SQL 执行失败")
        ]
        for (code, label, reason) in names where line.contains("SQLITE_" + label) {
            return "\(reason) (\(code))"
        }
        for prefix in ["SQLite error ", "SQLite Error ", "sqlite3_step() returned ", "NSSQLiteErrorDomain Code="] {
            guard let range = line.range(of: prefix),
                  let code = Int(line[range.upperBound...].prefix(while: { $0.isNumber })),
                  code > 0, code <= 65535 else { continue }
            if let known = names.first(where: { $0.0 == (code & 255) }) { return "\(known.2) (\(code))" }
            return "SQLite (\(code))"
        }
        if line.contains("database is locked") { return "数据库锁定" }
        if line.contains("database or disk is full") { return "空间不足" }
        if line.contains("attempt to write a readonly database") { return "数据库只读" }
        if line.contains("no such column:") { return "缺少数据列" }
        return nil
    }

    // Test a fresh connection only. No application data is opened here.
    static func byteLengthStatus() -> String {
        var db: OpaquePointer?
        defer { if let db { sqlite3_close(db) } }
        guard sqlite3_open_v2(":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else { return "无法测试" }
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, "SELECT octet_length('文🙂')", -1, &query, nil) == SQLITE_OK,
              sqlite3_step(query) == SQLITE_ROW else { return "不可用" }
        return sqlite3_column_int(query, 0) == 7 ? "通过" : "字节数异常"
    }

    static func recentErrors() -> String {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let start = store.position(date: Date(timeIntervalSinceNow: -120))
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            var seen = [String]()
            var count = 0
            for entry in try store.getEntries(at: start) {
                guard let log = entry as? OSLogEntryLog else { continue }
                count += 1
                if count > 5000 || ProcessInfo.processInfo.systemUptime > deadline { seen.append("日志检查不完整"); break }
                if let value = sqliteReason(log.composedMessage), !seen.contains(value) { seen.append(value) }
            }
            return seen.isEmpty ? "未见可识别错误码" : seen.suffix(3).joined(separator: "、")
        } catch { return "本进程日志不可用" }
    }

    // Query only the running process's own entitlements, using the same
    // optional APIs as the SwiftData fallback. Never guess group names.
    private static func groups() -> [String]? {
        guard let library = dlopen(nil, RTLD_LAZY) else { return nil }
        defer { dlclose(library) }
        guard let create = dlsym(library, "SecTaskCreateFromSelf"),
              let copy = dlsym(library, "SecTaskCopyValueForEntitlement") else { return nil }
        typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        typealias Copy = @convention(c) (CFTypeRef, CFString, UnsafeMutableRawPointer?) -> Unmanaged<CFTypeRef>?
        guard let task = unsafeBitCast(create, to: Create.self)(nil)?.takeRetainedValue() else { return nil }
        return unsafeBitCast(copy, to: Copy.self)(task, "com.apple.security.application-groups" as CFString, nil)?.takeRetainedValue() as? [String]
    }

    static func containerPath(_ url: URL, shared: Bool) -> String? {
        guard url.isFileURL, UUID(uuidString: url.lastPathComponent) != nil else { return nil }
        let parent = url.deletingLastPathComponent().path
        let suffix = shared ? "/Containers/Shared/AppGroup" : "/Containers/Data/Application"
        guard parent == "/var/mobile" + suffix || parent == "/private/var/mobile" + suffix else { return nil }
        return url.path
    }

    static func directories(_ mask: UInt32) -> String {
        ["应用支持", "文稿", "临时", "缓存"].enumerated().compactMap { index, label in
            mask & (UInt32(1) << index) != 0 ? label : nil
        }.joined(separator: "、")
    }

    struct Report {
        var text: String
        var missing: UInt32 = 0
        var ownerWrite: UInt32 = 0
        var repairable: Bool { missing | ownerWrite != 0 }
    }

    static func inspect() -> Report {
        guard let home = containerPath(URL(fileURLWithPath: NSHomeDirectory()), shared: false) else {
            return Report(text: "无法确认独立应用容器，已跳过检查")
        }
        let local = encoreInspectContainer(home, 0)
        var rows = ["SQLite " + String(cString: sqlite3_libversion()) + " · octet_length：" + byteLengthStatus()]
        func summary(_ report: EncoreContainerReport) -> String {
            var s = "疑似数据库及附属文件 \(report.databases)，不可写 \(report.deniedFiles)，不可写父目录 \(report.deniedParents)"
            if report.errors != 0 || report.limited != 0 { s += "（部分未检查）" }
            return s
        }
        rows.append("应用：" + summary(local))
        if let list = groups() {
            var reachable = 0
            var aggregate = EncoreContainerReport()
            for name in list.prefix(8) {
                guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name),
                      let path = containerPath(url, shared: true) else { continue }
                reachable += 1
                let shared = encoreInspectContainer(path, 1)
                aggregate.databases += shared.databases
                aggregate.deniedFiles += shared.deniedFiles
                aggregate.deniedParents += shared.deniedParents
                aggregate.limited |= shared.limited
                aggregate.errors += shared.errors
            }
            rows.append("共享容器：识别 \(reachable)/\(list.count)（最多检查 8 个）")
            if reachable > 0 { rows.append(summary(aggregate)) }
        } else { rows.append("共享容器：无声明或无法查询") }
        if local.unavailable != 0 { rows.append("跳过异常或受限目录：" + directories(local.unavailable)) }
        if local.missing != 0 { rows.append("尚未创建：" + directories(local.missing)) }
        if local.ownerWrite != 0 { rows.append("所有者缺少写入位：" + directories(local.ownerWrite)) }
        return Report(text: rows.joined(separator: "\n"), missing: local.missing, ownerWrite: local.ownerWrite)
    }

    static func repair(_ previous: Report) -> String {
        guard previous.repairable, geteuid() != 0,
              let home = containerPath(URL(fileURLWithPath: NSHomeDirectory()), shared: false) else {
            return "无法安全确认应用容器，未修复"
        }
        let updated = encoreRestoreDirectories(home, previous.missing, previous.ownerWrite)
        var lines = [updated == 0 ? "没有改动目录" : "已处理：" + directories(updated)]
        let remaining = (previous.missing | previous.ownerWrite) & ~updated
        if remaining != 0 { lines.append("未改动：" + directories(remaining)) }
        lines.append(inspect().text)
        return lines.joined(separator: "\n")
    }
}
