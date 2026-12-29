import Foundation
import SQLite3
import SwiftUI
import AppKit

@main struct CheckLocal17 {
    @MainActor static func main() throws {
        typealias DB = EncoreDatabaseChecks
        precondition(DB.sqliteReason("SQLite error 2067: secret") == "约束冲突 (2067)")
        precondition(DB.sqliteReason("SQLITE_READONLY_DBMOVED file:///secret") == "只读 (8)")
        precondition(DB.sqliteReason("SQLite error 1: no such function: octet_length, SQL: private") == "SQL 函数不可用：octet_length")
        precondition(DB.sqliteReason("no such function: private_name") == "SQL 函数不可用")
        precondition(DB.sqliteReason("SQLITE_BUSY") == "数据库忙 (5)")
        precondition(DB.sqliteReason("SQLite error 13: /secret") == "空间不足 (13)")
        precondition(DB.sqliteReason("No database error") == nil)
        precondition(DB.directories(5) == "应用支持、临时")
        let uuid = UUID().uuidString
        let home = URL(fileURLWithPath: "/private/var/mobile/Containers/Data/Application/" + uuid)
        let shared = URL(fileURLWithPath: "/var/mobile/Containers/Shared/AppGroup/" + uuid)
        precondition(DB.containerPath(home, shared: false) != nil)
        precondition(DB.containerPath(shared, shared: true) != nil)
        precondition(DB.containerPath(shared, shared: false) == nil)
        precondition(DB.containerPath(home.appendingPathComponent(uuid), shared: false) == nil)
        precondition(DB.containerPath(URL(fileURLWithPath: "/"), shared: false) == nil)
        print("SQLite classification and private/shared container validation passed")
        typealias Checks = EncoreLocalChecks
        let name = "test." + UUID().uuidString
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(name)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let original = dir.appendingPathComponent("probe.sqlite")
        try Data("original".utf8).write(to: original)
        let rc = try Checks.checkWrite(in: dir)
        let after = try Data(contentsOf: original)
        let files = try fm.contentsOfDirectory(atPath: dir.path)
        precondition(rc == SQLITE_OK && after == Data("original".utf8) && files == ["probe.sqlite"])
        do {
            _ = try Checks.checkWrite(in: original)
            fatalError("write unexpectedly succeeded")
        } catch { }
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        store.set("kept", forKey: "existing")
        precondition(Checks.preferences(store, session: "a").contains("已写入"))
        precondition(Checks.preferences(store, session: "a").contains("重新启动"))
        precondition(Checks.preferences(store, session: "b").contains("读到"))
        precondition(store.object(forKey: Checks.marker) == nil && store.string(forKey: "existing") == "kept")
        print("Isolated writes, SQLite, preferences and error handling passed")
        for dark in [false, true] {
            let sample = HStack(spacing: 0) {
                Image(systemName: "cloud").frame(width: 44, height: 34)
                    .background { EncoreGlassSurface(shape: Capsule(), clear: false, tint: nil) }
                EncoreToolbarGap(fixed: true)
                Text("TXT").frame(width: 44, height: 34)
                    .background { EncoreGlassSurface(shape: Capsule(), clear: true, tint: .blue) }
            }
            .foregroundStyle(dark ? Color.white : Color.black)
            .padding(10).background(dark ? Color.black : Color.white)
            .environment(\.colorScheme, dark ? .dark : .light)
            let renderer = ImageRenderer(content: sample)
            renderer.scale = 3
            guard let image = renderer.cgImage else { fatalError("no image") }
            precondition(image.width == 354 && image.height == 162)
            let rep = NSBitmapImageRep(cgImage: image)
            let output = URL(fileURLWithPath: dark ? "glass-dark.png" : "glass-light.png")
            try rep.representation(using: .png, properties: [:])!.write(to: output)

            // Use the same geometry for every state. A press must change
            // pixels without resizing the surrounding toolbar.
            var samples: [Data] = []
            for state in ["regular", "clear", "pressed", "tinted", "prominent"] {
                let plate = EncoreGlassSurface(shape: Capsule(), clear: state == "clear",
                                               tint: state == "tinted" ? .blue : nil, pressed: state == "pressed",
                                               prominent: state == "prominent")
                    .frame(width: 100, height: 44)
                    .padding(12)
                    .background(LinearGradient(colors: [.orange, .purple, .blue],
                                               startPoint: .leading, endPoint: .trailing))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let preview = ImageRenderer(content: plate)
                preview.scale = 2
                guard let result = preview.cgImage else { fatalError("no glass sample") }
                precondition(result.width == 248 && result.height == 136)
                let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])!
                samples.append(png)
                try png.write(to: URL(fileURLWithPath: "glass-\(dark ? "dark" : "light")-\(state).png"))
            }
            precondition(Set(samples).count == samples.count, "glass variants rendered identically")
        }
        print("Rendered two 44pt controls with a 10pt gap")
    }
}
