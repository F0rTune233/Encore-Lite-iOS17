import UIKit
import Network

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
        let network = Bundle.main.bundleIdentifier == "com.google.Antigravity"
        let message = network ? "检查当前网络路径和本进程最近两分钟的错误分类。不会发送请求或改变网络权限。" :
            "检查本进程最近两分钟的错误分类。在应用支持目录内测试临时文件和数据库，写入一条随机偏好标记，重启应用后再次检查可验证标记并将其移除。不会打开文章数据库或上传日志。"
        let alert = UIAlertController(title: "Encore · 本机检查", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "开始检查", style: .default) { [weak window] _ in
            guard let window else { return }
            self.running = true
            DispatchQueue.global(qos: .utility).async {
                let detail = network ? Self.pathReport() : EncoreLocalChecks.storage()
                let report = detail + "\n\n" + EncoreLocalChecks.recent()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.running = false
                    guard let controller = self.presenter(window) else { return }
                    let result = UIAlertController(title: "Encore · 本机结果", message: report, preferredStyle: .alert)
                    if network {
                        result.addAction(UIAlertAction(title: "查看应用设置", style: .default) { _ in
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        })
                    }
                    result.addAction(UIAlertAction(title: "关闭", style: .cancel))
                    controller.present(result, animated: true)
                }
            }
        })
        controller.present(alert, animated: true)
    }

    private func presenter(_ window: UIWindow) -> UIViewController? {
        guard window.isKeyWindow, window.windowScene?.activationState == .foregroundActive else { return nil }
        var top = window.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top is UIAlertController ? nil : top
    }

    nonisolated private static func pathReport() -> String {
        let monitor = NWPathMonitor()
        defer { monitor.cancel() }
        let ready = DispatchSemaphore(value: 0)
        monitor.pathUpdateHandler = { _ in ready.signal() }
        monitor.start(queue: DispatchQueue(label: "encore.path-check"))
        guard ready.wait(timeout: .now() + 2) == .success else { return "当前路径未知" }
        let path = monitor.currentPath
        if path.status == .satisfied {
            let medium = path.usesInterfaceType(.wifi) ? "Wi-Fi" : path.usesInterfaceType(.cellular) ? "蜂窝网络" : "其他接口"
            return "当前默认路径可用（\(medium)）\n登录请求可能有独立限制"
        }
        switch path.unsatisfiedReason {
        case .cellularDenied: return "当前路径拒绝蜂窝网络，请检查应用设置或切换 Wi-Fi"
        case .wifiDenied: return "当前路径拒绝 Wi-Fi，请检查应用设置"
        default: return "当前默认网络路径未就绪"
        }
    }
}
