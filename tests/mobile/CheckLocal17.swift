import Foundation
import SQLite3
import SwiftUI
import AppKit

@main struct CheckLocal17 {
    @MainActor static func checkFormatLayout(dark: Bool) throws {
        let glyph = CGRect(x: 9, y: 14, width: 26, height: 16)
        let cloud = CGRect(x: 9, y: 13, width: 26, height: 18)
        let slot = CGRect(x: 0, y: 0, width: 44, height: 44)
        precondition(!EncoreGlassGeometry.foreground(slot, in: slot))
        precondition(!EncoreGlassGeometry.foreground(slot.insetBy(dx: -2, dy: -2), in: slot))
        precondition(!EncoreGlassGeometry.foreground(glyph.offsetBy(dx: 100, dy: 0), in: slot))
        precondition(EncoreGlassGeometry.foreground(glyph, in: slot))
        let inner = EncoreGlassGeometry.inner(glyph, in: cloud)!
        precondition(cloud.insetBy(dx: 2, dy: 2).contains(inner))
        precondition(EncoreGlassGeometry.inner(inner, in: cloud) == nil)
        precondition(EncoreGlassGeometry.pair(in: slot, cloud: cloud,
            glyph: glyph.offsetBy(dx: 44, dy: 0), rtl: false) == nil)
        precondition(EncoreGlassGeometry.pair(in: slot, cloud: CGRect(x: 0,y: 8,width: 20,height: 12),
            glyph: CGRect(x: 19,y: 8,width: 20,height: 12), rtl: false) != nil)
        let side = CGRect(x: 50, y: -6, width: 72, height: 58)
        let below = CGRect(x: -12, y: 50, width: 36, height: 30)
        let row = [slot, side.offsetBy(dx: 50, dy: 0), side, slot.offsetBy(dx: 240, dy: 0), .zero]
        precondition(EncoreGlassJoin.clusters(row, spacing: 8) { _,_ in true } == [[0,1,2],[3]])
        precondition(EncoreGlassJoin.clusters(row, spacing: 8) { _,k in k != 2 } == [[0],[1],[2],[3]])
        precondition(EncoreGlassJoin.clusters([slot,side], spacing: 6) { _,_ in true } == [[0],[1]])
        precondition(EncoreGlassJoin.bridge(slot, slot.offsetBy(dx: 44, dy: 0), spacing: 8) != nil)
        precondition(EncoreGlassJoin.bridge(slot, side, spacing: 8) != nil)
        precondition(EncoreGlassJoin.bridge(below, slot, spacing: 8) != nil)
        precondition(EncoreGlassJoin.bridge(slot, side, spacing: 6) == nil)
        precondition(EncoreGlassJoin.bridge(slot, side.offsetBy(dx: 0, dy: 58), spacing: 10) == nil)
        for width in [12, 24, 32, 36, 40, 44, 52, 64, 71, 72, 73, 80, 120, 199, 200, 201, 319, 320, 321] {
            for rtl in [true, false] {
                let bounds = CGRect(x: 0, y: 0, width: width, height: 44)
                let (a, b) = EncoreGlassGeometry.pair(in: bounds, cloud: cloud, glyph: glyph, rtl: rtl)!
                precondition(bounds.contains(a) && bounds.contains(b) && !a.intersects(b))
                precondition((a.midX > b.midX) == rtl)
            }
        }
        let (a, b) = EncoreGlassGeometry.pair(in: slot, cloud: cloud, glyph: glyph, rtl: false)!
        let preview = ZStack(alignment: .topLeading) {
            EncoreGlassSurface(shape: Capsule(), clear: false, tint: nil)
            Image(systemName: "cloud").resizable().scaledToFit()
                .frame(width: a.width, height: a.height).position(x: a.midX, y: a.midY)
            Text("TXT").font(.system(size: 11, weight: .semibold)).minimumScaleFactor(0.5).lineLimit(1)
                .frame(width: b.width, height: b.height).position(x: b.midX, y: b.midY)
            Image(systemName: "ellipsis").position(x: 67, y: 22)
        }
        .frame(width: 90, height: 44)
        .padding(8).background(dark ? Color.black : Color.white)
        .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: preview)
        renderer.scale = 3
        let bitmap = NSBitmapImageRep(cgImage: renderer.cgImage!)
        let file = dark ? "glass-dark-compact.png" : "glass-light-compact.png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
        print("Verified overlapping icon geometries, RTL and compact glass", dark)
    }
    @MainActor static func verifyGlassBacking(dark: Bool) throws {
        // Render the same glass over opposite backdrops. A nonzero blur
        // radius is not sufficient: even the corners must hide the content.
        @MainActor func render<V: View>(_ view: V, size: CGSize, over background: Color) -> NSBitmapImageRep {
            let renderer = ImageRenderer(content: view
                .frame(width: size.width, height: size.height)
                .background(background)
                .environment(\.colorScheme, dark ? .dark : .light))
            renderer.scale = 1
            guard let image = renderer.cgImage else { fatalError("missing glass backing") }
            return NSBitmapImageRep(cgImage: image)
        }
        let viewport = CGRect(x: 20, y: 10, width: 160, height: 200)
        precondition(EncoreGlassBacking.covers(viewport, viewport: viewport, pixel: 0.5))
        precondition(!EncoreGlassBacking.covers(viewport.offsetBy(dx: 3, dy: 0), viewport: viewport, pixel: 0.5))
        precondition(!EncoreGlassBacking.covers(.zero, viewport: viewport, pixel: 1))
        let translated = viewport.offsetBy(dx: 0, dy: viewport.height)
        precondition(EncoreGlassBacking.page(translated, size: viewport.size, viewport: viewport, pixel: 0.5))
        precondition(!EncoreGlassBacking.page(translated, size: CGSize(width: 36, height: 44),
                                              viewport: viewport, pixel: 0.5))
        precondition(!EncoreGlassBacking.covers(.infinite, viewport: viewport, pixel: 1))
        precondition(!EncoreGlassBacking.covers(viewport, viewport: viewport, pixel: .nan))
        let page = CGRect(x: 0, y: 0, width: 210, height: 240)
        for scale: CGFloat in [1, 2, 3] {
            let pixel = 1 / scale
            func extended(_ rect: CGRect) -> CGRect {
                EncoreGlassBacking.extended(rect, safe: viewport, page: page, pixel: pixel)
            }
            precondition(extended(viewport) == page)
            precondition(extended(page) == page)
            precondition(extended(.zero) == .zero)
            let interior = viewport.insetBy(dx: 4, dy: 4)
            precondition(extended(interior) == interior)
            let leading = CGRect(x: 20, y: 32, width: 80, height: 50)
            precondition(extended(leading) == CGRect(x: 0, y: 32, width: 100, height: 50))
            let trailing = CGRect(x: 100, y: 32, width: 80, height: 50)
            precondition(extended(trailing) == CGRect(x: 100, y: 32, width: 110, height: 50))
            let local = CGRect(origin: .zero, size: viewport.size)
            let shifted = page.offsetBy(dx: -20, dy: -10)
            precondition(EncoreGlassBacking.extended(local, safe: local, page: shifted, pixel: pixel) == shifted)
        }
        for size in [CGSize(width: 150, height: 182), CGSize(width: 320, height: 480),
                     CGSize(width: 480, height: 320), CGSize(width: 768, height: 1024)] {
            let cover = ZStack {
                EncoreGlassSurface(shape: Capsule(), clear: true, tint: .blue, pressed: true)
                EncoreGlassBase(shape: Capsule(), viewport: CGRect(origin: .zero, size: size))
            }
            let a = render(cover, size: size, over: .black)
            let b = render(cover, size: size, over: .white)
            for x in [0, a.pixelsWide / 2, a.pixelsWide - 1] {
                for y in [0, a.pixelsHigh / 2, a.pixelsHigh - 1] {
                    guard let pixel = a.colorAt(x: x, y: y) else { fatalError("no pixel") }
                    precondition(pixel == b.colorAt(x: x, y: y), "cover leaks at \(x), \(y)")
                    precondition(pixel == a.colorAt(x: 0, y: 0), "page has a glass rim at \(x), \(y)")
                }
            }
        }
        let panel = EncoreGlassBase(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), container: true)
        let size = CGSize(width: 196, height: 130)
        let black = render(panel, size: size, over: .black)
        let white = render(panel, size: size, over: .white)
        precondition(black.colorAt(x: 98, y: 65) == white.colorAt(x: 98, y: 65))
        precondition(black.colorAt(x: 0, y: 0) != white.colorAt(x: 0, y: 0))
        // Compare adjacent pixels, not the corners or the drop shadow.
        // A flat fill or a gradual wash alone must fail in both appearances.
        func red(_ x: Int) -> CGFloat {
            black.colorAt(x: x, y: 65)!.usingColorSpace(.sRGB)!.redComponent
        }
        let sign: CGFloat = dark ? 1 : -1
        precondition((red(0) - red(3)) * sign > 0.04 && (red(195) - red(192)) * sign > 0.04,
                     "Missing menu edge")
        let menu = VStack(alignment: .leading, spacing: 12) {
            Label("Copy", systemImage: "doc.on.doc")
            Label("Share", systemImage: "square.and.arrow.up")
            Label("Delete", systemImage: "trash").foregroundStyle(.red)
        }
        .frame(width: 196, height: 130)
        .background(panel)
        .padding(16)
        let preview = render(menu, size: CGSize(width: 228, height: 162), over: .blue)
        let path = URL(fileURLWithPath: dark ? "glass-dark-menu.png" : "glass-light-menu.png")
        try preview.representation(using: .png, properties: [:])!.write(to: path)
        print("Verified glass cover and menu backing, dark:", dark)
    }

    @MainActor static func verifyScrollEdgeEffects(dark: Bool) throws {
        @MainActor func render<V: View>(_ view: V) -> Data {
            let renderer = ImageRenderer(content: view
                .frame(width: 120, height: 80)
                .environment(\.colorScheme, dark ? .dark : .light))
            renderer.scale = 1
            guard let image = renderer.cgImage else { fatalError("missing scroll edge render") }
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        }
        let content = LinearGradient(colors: [.orange, .blue], startPoint: .top, endPoint: .bottom)
        let plain = render(content)
        let soft = render(content.modifier(EncoreScrollEdgeStyleModifier(kind: 2, edges: .top)))
        let hard = render(content.modifier(EncoreScrollEdgeStyleModifier(kind: 1, edges: .top)))
        let hiddenOuter = render(content
            .modifier(EncoreScrollEdgeStyleModifier(kind: 2, edges: .top))
            .modifier(EncoreScrollEdgeHideModifier(hidden: true, edges: .top)))
        let hiddenInner = render(content
            .modifier(EncoreScrollEdgeHideModifier(hidden: true, edges: .top))
            .modifier(EncoreScrollEdgeStyleModifier(kind: 2, edges: .top)))
        let bothEdges = render(content.modifier(EncoreScrollEdgeStyleModifier(kind: 2, edges: [.top, .bottom])))
        let partialHidden = render(content
            .modifier(EncoreScrollEdgeStyleModifier(kind: 2, edges: [.top, .bottom]))
            .modifier(EncoreScrollEdgeHideModifier(hidden: true, edges: .top)))
        precondition(soft != plain, "soft scroll edge effect rendered identically to plain")
        precondition(hard != plain, "hard scroll edge effect rendered identically to plain")
        precondition(soft != hard, "soft and hard scroll edge effects rendered identically")
        precondition(hiddenOuter == plain, "outer scrollEdgeEffectHidden(true) did not suppress edge effect")
        precondition(hiddenInner == plain, "inner scrollEdgeEffectHidden(true) did not suppress edge effect")
        precondition(partialHidden != plain && partialHidden != bothEdges, "partial edge hide failed")
        try soft.write(to: URL(fileURLWithPath: "glass-\(dark ? "dark" : "light")-scroll-soft.png"))
        try hard.write(to: URL(fileURLWithPath: "glass-\(dark ? "dark" : "light")-scroll-hard.png"))
        print("Verified scroll edge effects (soft/hard/bidirectional-hide/partial), dark:", dark)
    }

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
            try verifyGlassBacking(dark: dark)
            try checkFormatLayout(dark: dark)
            try verifyScrollEdgeEffects(dark: dark)
            let sample = _VariadicView.Tree(EncoreBarItems()) {
                Image(systemName: "cloud").frame(width: 44, height: 34)
                    .background { EncoreGlassSurface(shape: Capsule(), clear: false, tint: nil) }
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

            // Verify rounded glass never leaks a square gradient fill into outer corners.
            let probeBg = Color(red: 0.0, green: 0.8, blue: 0.2)
            let cornerProbe = EncoreGlassSurface(shape: Capsule(), clear: false, tint: .blue)
                .frame(width: 120, height: 60)
                .background(probeBg)
                .environment(\.colorScheme, dark ? .dark : .light)
            let cornerRenderer = ImageRenderer(content: cornerProbe)
            cornerRenderer.scale = 1
            guard let cornerCG = cornerRenderer.cgImage else { fatalError("no corner probe") }
            let cornerRep = NSBitmapImageRep(cgImage: cornerCG)
            let refGreen = ImageRenderer(content: probeBg.frame(width: 4, height: 4).environment(\.colorScheme, dark ? .dark : .light))
            refGreen.scale = 1
            let expectedBg = NSBitmapImageRep(cgImage: refGreen.cgImage!).colorAt(x: 1, y: 1)!.usingColorSpace(.sRGB)!
            for (cx, cy) in [(0, 0), (cornerRep.pixelsWide - 1, 0), (0, cornerRep.pixelsHigh - 1), (cornerRep.pixelsWide - 1, cornerRep.pixelsHigh - 1)] {
                let got = cornerRep.colorAt(x: cx, y: cy)!.usingColorSpace(.sRGB)!
                let diff = max(abs(got.redComponent - expectedBg.redComponent),
                               max(abs(got.greenComponent - expectedBg.greenComponent),
                                   abs(got.blueComponent - expectedBg.blueComponent)))
                precondition(diff < 0.02, "glass gradient leaked square corner at (\(cx), \(cy)): diff=\(diff)")
            }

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
