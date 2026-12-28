import Foundation
import SQLite3
import SwiftUI
import AppKit

@main struct CheckLocal17 {
    @MainActor static func main() throws {
        typealias Checks = EncoreLocalChecks
        precondition(Checks.classify("文章保存失败：secret") == "文章保存失败")
        precondition(Checks.classify("文章保存被拒绝：secret") == "应用拒绝保存")
        precondition(Checks.classify("待保存文章与编辑器现场对不上，本轮跳过：secret") == "编辑器与待保存文章不匹配")
        precondition(Checks.classify("unsatisfied (Denied over cellular interface)") == "请求被拒绝使用蜂窝网络")
        precondition(Checks.detail("文章保存失败：database is locked secret") == "数据库锁定")
        precondition(Checks.classify("secret") == nil && Checks.detail("secret") == nil)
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
        print("Storage, SQLite, preferences, redaction and path classification passed")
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
        }
        print("Rendered two 44pt controls with a 10pt gap")
    }
}
