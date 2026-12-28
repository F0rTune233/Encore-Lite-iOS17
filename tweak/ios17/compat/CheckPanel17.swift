import UIKit
import Network
import CoreTelephony

@_cdecl("encoreEnableLocalChecks")
func encoreEnableLocalChecks() {
    DispatchQueue.main.async { EncoreCheckPanel.shared.install() }
}

// A deliberate local gesture only. No launch prompts, uploads, request
// interception or changes to system networking preferences.
@MainActor private final class EncoreCheckPanel: NSObject, UIGestureRecognizerDelegate {
    static let shared = EncoreCheckPanel()
    private var activeCheck: UUID?
    private var running: Bool { activeCheck != nil }

    func install() {
        NotificationCenter.default.addObserver(self, selector: #selector(resumed),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(activated),
            name: UIWindow.didBecomeKeyNotification, object: nil)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.isKeyWindow { attach(window) }
        }
    }

    @objc private func activated(_ notification: Notification) {
        if let window = notification.object as? UIWindow { attach(window) }
    }

    private func attach(_ window: UIWindow) {
        guard window.windowLevel == .normal,
              window.gestureRecognizers?.contains(where: { $0.delegate === self }) != true else { return }
        let press = UILongPressGestureRecognizer(target: self, action: #selector(request(_:)))
        press.numberOfTouchesRequired = 3
        press.minimumPressDuration = 2
        press.cancelsTouchesInView = false
        press.delaysTouchesBegan = false
        press.delaysTouchesEnded = false
        press.delegate = self
        window.addGestureRecognizer(press)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    private enum Check {
        case permissions, storage, database, logs, repair(EncoreDatabaseChecks.Report)
    }

    private weak var recheckWindow: UIWindow?
    private var recheckUntil: Date?

    @objc private func resumed(_ notification: Notification) {
        guard let window = recheckWindow, let until = recheckUntil else { return }
        recheckWindow = nil
        recheckUntil = nil
        guard until > Date() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard !self.running, self.presenter(window) != nil else { return }
            self.run(window, check: .permissions)
        }
    }

    @objc private func request(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, !running, let window = press.view as? UIWindow,
              let controller = presenter(window) else { return }
        let message = """
        权限检查不发网络请求。排查保存会检查当前容器及已授权共享容器的文件权限，并测试内存库。单独查看近两分钟本进程 SQLite 日志分类，不打开文章库、不上传数据。
        存储测试会创建临时数据库和偏好标记，重启后复查可移除标记。
        """
        let alert = UIAlertController(title: "Encore · 系统兼容性", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        let options: [(String, Check)] = [("检查系统权限", .permissions), ("排查保存与容器", .database), ("查看 SQLite 错误", .logs),
                                          ("测试存储与偏好设置", .storage)]
        for (name, check) in options {
            alert.addAction(UIAlertAction(title: name, style: .default) { [weak window] _ in
                if let window { self.run(window, check: check) }
            })
        }
        controller.present(alert, animated: true)
    }

    private func confirm(_ report: EncoreDatabaseChecks.Report, in window: UIWindow) {
        guard let controller = presenter(window) else { return }
        var message = ["目录尚未创建也可能是正常状态。仅在需要时修复。"]
        if report.missing != 0 { message.append("创建：" + EncoreDatabaseChecks.directories(report.missing)) }
        if report.ownerWrite != 0 { message.append("恢复所有者写入位：" + EncoreDatabaseChecks.directories(report.ownerWrite)) }
        message.append("只处理上述应用标准目录。不会更改数据库文件、共享容器或系统权限。")
        let alert = UIAlertController(title: "修复标准目录？", message: message.joined(separator: "\n"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "确认修复", style: .default) { [weak window] _ in
            if let window { self.run(window, check: .repair(report)) }
        })
        controller.present(alert, animated: true)
    }

    private func run(_ window: UIWindow, check: Check) {
        guard !running else { return }
        let token = UUID()
        activeCheck = token
        // A slow unified log store must not disable the gesture indefinitely.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak window] in
            guard let self, self.activeCheck == token else { return }
            self.activeCheck = nil
            guard let window, let controller = self.presenter(window) else { return }
            let alert = UIAlertController(title: "检查仍在进行", message: "已恢复检查入口。请稍后复查，避免重复执行修复。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
            controller.present(alert, animated: true)
        }
        let app = UIApplication.shared
        let unlocked = app.isProtectedDataAvailable
        let refresh: String
        switch app.backgroundRefreshStatus {
        case .available: refresh = "可用"
        case .denied: refresh = "已关闭"
        case .restricted: refresh = "受限"
        @unknown default: refresh = "未知"
        }
        let longTask = NSClassFromString("BGContinuedProcessingTaskRequest") != nil &&
                       NSClassFromString("BGContinuedProcessingTask") != nil
        let header = "受保护数据：" + (unlocked ? "可用" : "不可用") +
            "\n后台刷新：" + refresh + "\niOS 26 持续处理类：" + (longTask ? "已加载" : "未检测到")
        DispatchQueue.global(qos: .utility).async {
            let detail: String
            var preview: EncoreDatabaseChecks.Report?
            switch check {
            case .permissions: detail = Self.networkReport()
            case _ where !unlocked: detail = "受保护数据不可用，已跳过容器检查与写入"
            case .storage: detail = EncoreLocalChecks.storage()
            case .logs: detail = "近 2 分钟 SQLite：" + EncoreDatabaseChecks.recentErrors()
            case .database:
                let report = EncoreDatabaseChecks.inspect()
                detail = report.text
                if report.repairable { preview = report }
            case .repair(let report): detail = EncoreDatabaseChecks.repair(report)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [preview] in
                guard self.activeCheck == token else { return }
                self.activeCheck = nil
                guard let controller = self.presenter(window) else { return }
                let result = UIAlertController(title: "Encore · 本机结果", message: header + "\n\n" + detail, preferredStyle: .alert)
                if case .permissions = check {
                    result.addAction(UIAlertAction(title: "查看应用设置并返回复查", style: .default) { _ in
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        self.recheckWindow = window
                        self.recheckUntil = Date(timeIntervalSinceNow: 180)
                        UIApplication.shared.open(url, options: [:]) { ok in
                            if !ok { self.recheckWindow = nil }
                        }
                    })
                }
                if let preview {
                    result.addAction(UIAlertAction(title: "查看可修复目录", style: .default) { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.confirm(preview, in: window) }
                    })
                }
                result.addAction(UIAlertAction(title: "关闭", style: .cancel))
                controller.present(result, animated: true)
            }
        }
    }

    private func presenter(_ window: UIWindow) -> UIViewController? {
        guard window.isKeyWindow, window.windowScene?.activationState == .foregroundActive else { return nil }
        var top = window.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top is UIAlertController ? nil : top
    }

    nonisolated private static func networkReport() -> String {
        let policy = CTCellularData()
        let updated = DispatchSemaphore(value: 0)
        policy.cellularDataRestrictionDidUpdateNotifier = { _ in updated.signal() }
        defer { policy.cellularDataRestrictionDidUpdateNotifier = nil }
        let monitors = [NWPathMonitor(), NWPathMonitor(requiredInterfaceType: .wifi),
                        NWPathMonitor(requiredInterfaceType: .cellular)]
        let queue = DispatchQueue(label: "encore.path-check")
        let pulses = monitors.map { monitor in
            let ready = DispatchSemaphore(value: 0)
            monitor.pathUpdateHandler = { _ in ready.signal() }
            monitor.start(queue: queue)
            return ready
        }
        defer { monitors.forEach { $0.cancel() } }
        let deadline = DispatchTime.now() + 2
        let names = ["默认", "Wi-Fi", "蜂窝网络"]
        var denied = 0
        let lines = monitors.indices.map { index -> String in
            let name = names[index] + "："
            guard pulses[index].wait(timeout: deadline) == .success else { return name + "未知" }
            let path = monitors[index].currentPath
            if path.status == .satisfied { return name + "路径可用" }
            if path.status == .requiresConnection { return name + "需建立连接" }
            switch path.unsatisfiedReason {
            case .cellularDenied: denied += 1; return name + "拒绝使用蜂窝网络"
            case .wifiDenied: denied += 1; return name + "拒绝使用 Wi-Fi"
            default: return name + "路径未就绪"
            }
        }
        if policy.restrictedState == .restrictedStateUnknown { _ = updated.wait(timeout: deadline) }
        let access: String
        switch policy.restrictedState {
        case .notRestricted: access = "未受限"
        case .restricted: access = "受限"
        default: access = "未知"
        }
        let hint = denied > 0 || policy.restrictedState == .restricted
            ? "检测到系统限制。请在应用设置里检查无线数据权限，返回后复查。"
            : "当前路径状态不能保证单个请求一定成功。"
        return "蜂窝数据权限：" + access + "\n" + lines.joined(separator: "\n") + "\n" + hint
    }
}
