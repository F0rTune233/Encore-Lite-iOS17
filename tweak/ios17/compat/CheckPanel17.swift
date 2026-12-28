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
    private var running = false

    func install() {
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

    @objc private func request(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, !running, let window = press.view as? UIWindow,
              let controller = presenter(window) else { return }
        let message = "只读检查系统权限和网络路径。选做存储测试会在应用支持目录创建并清理临时数据库，写入随机偏好标记，重启应用后复查可移除标记。不会读取文档或上传数据。"
        let alert = UIAlertController(title: "Encore · 系统兼容性", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        for (name, write) in [("检查系统权限", false), ("测试存储与偏好设置", true)] {
            alert.addAction(UIAlertAction(title: name, style: .default) { [weak window] _ in
                guard let window else { return }
                self.run(window, write: write)
            })
        }
        controller.present(alert, animated: true)
    }

    private func run(_ window: UIWindow, write: Bool) {
        running = true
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
            if write {
                detail = unlocked ? EncoreLocalChecks.storage() : "受保护数据不可用，已跳过写入测试"
            } else {
                detail = Self.networkReport()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.running = false
                guard let controller = self.presenter(window) else { return }
                let result = UIAlertController(title: "Encore · 本机结果", message: header + "\n\n" + detail, preferredStyle: .alert)
                result.addAction(UIAlertAction(title: "查看应用设置", style: .default) { _ in
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                })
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
        let lines = monitors.indices.map { index -> String in
            let name = names[index] + "："
            guard pulses[index].wait(timeout: deadline) == .success else { return name + "未知" }
            let path = monitors[index].currentPath
            if path.status == .satisfied { return name + "路径可用" }
            if path.status == .requiresConnection { return name + "需建立连接" }
            switch path.unsatisfiedReason {
            case .cellularDenied: return name + "拒绝使用蜂窝网络"
            case .wifiDenied: return name + "拒绝使用 Wi-Fi"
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
        return "蜂窝数据权限：" + access + "\n" + lines.joined(separator: "\n") + "\n单个请求可能另有限制"
    }
}
