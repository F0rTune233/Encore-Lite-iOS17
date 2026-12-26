# Encore Lite for iOS 17.0 (Dopamine-RootHide)

这是基于 `px86-dev/Encore-Lite` 改造的 **iOS 17.0 + Dopamine-RootHide (`iphoneos-arm64e`)** 移植版本，用于在 iOS 17.0 越狱设备上运行原生最低要求 **iOS 18** 的 App Store 应用。

## 相比原版（iOS 16）的核心改动

1. **独立的 `EncoreApps17.dylib`（零私有基线依赖）**（`scripts/build_mobile_ios17.py`）
   - iOS 17.0 已原生提供 `Observation`、`SwiftData`、`TipKit`、`TraitObserver` 和 iOS 17 SwiftUI/UIKit，因此移除了原版 iOS 16 的冲突补丁以及 `EncoreUIKit16.dylib`、`libswiftObservation.dylib`，**不再依赖未公开的 `local/takeover/base/*.o`**。
   - 完整保留了 Swift 6 运行时修复（`0x0c` ObjC 协议解析、`AsyncSequence.Failure`、`AsyncIteratorProtocol.next(isolation:)`、`Continuations`、`swift_coroFrameAlloc`、`Int128`、`RangeSet`、`VariadicGenerics`）、iOS 17.2–18 框架补丁（`libswiftSynchronization`、`libswift_errno/stdio/signal`、`ImagePlayground`、`ContactProvider`、`MarketplaceKit`、`FinanceKit`、`ControlWidget`、`ActivityKit`、`CoreLocation`、`BNNSGraph`、`HealthTypes`、`LocalAuthPolicy`）、Metal MSL 3.2+ 降级以及缺失函数/常量/类兜底桩。
2. **完整的 iOS 17.0 Tweak 与 Patcher 适配**
   - `EncoreInstaller`、`EncoreLaunch`、`EncoreStore`、`EncoreLite.app`、`encore-patch` 均通过 `-DENCORE_HOST_IOS=17` 适配 iOS 17.0，仅对 `MinimumOSVersion >= 18` 的应用触发重写。
   - `rewrite.cpp` 移除了对 iOS 17.0 原生已有的 `libswiftObservation`、`Symbols` 和旧 Widget 边距包装的误重映射。
   - `tweak/package/control-ios17` 声明 `firmware (>= 17.0), firmware (<< 18.0)` 并按 RootHide (`iphoneos-arm64e`) 打包。
3. **无 Mac 云端编译（GitHub Actions）**
   - `.github/workflows/build-ios17-roothide.yml` 在免费的 Apple Silicon `macos-15` Runner 上自动从 Apple 官方 iOS 17.0 IPSW 提取 `dyld_shared_cache_arm64e` 生成 `ios17_tbds`，拉取开源 Swift 6.4.2 头文件，编译全部组件并输出可直接安装的 `.deb`。

## 无需 Mac 的构建与安装步骤

1. 在 GitHub 上新建一个仓库（推荐 **Public** 仓库，GitHub Actions `macos-15` 免费额度更充裕）。
2. 将本目录推送到你的 GitHub 仓库的 `main` 分支：
   ```powershell
   git init
   git add .
   git commit -m "Port Encore Lite to iOS 17.0 Dopamine-RootHide"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<你的仓库名>.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库的 **Actions** 页面，等待 **Build Encore Lite for iOS 17.0 (Dopamine-RootHide)** 运行完成（首次需远程提取 iOS 17.0 共享缓存，约 5–10 分钟；后续命中缓存仅需约 2–3 分钟）。
4. 在 Workflow 底部的 **Artifacts** 中下载 `encore-lite-ios17-roothide-deb`，解压得到 `dev.px86.encore-lite_0.4.12-ios17.1_iphoneos-arm64e.deb`。
5. 将 `.deb` 传到手机，在 **Sileo** 中安装（需先确保已安装 **AppSync Unified** 与 **ElleKit**），安装后按提示重启 SpringBoard。
6. **RootHide 关键设置**：
   - 安装或下载好 iOS 18 App 后，等待后台适配完成（约 20–60 秒，可在桌面 **Encore Lite** App 中查看进度与 Live Log）。
   - **务必在 RootHide Manager 的 App List 中为目标 App 开启插件注入（Tweak Injection）**，否则 Swift 6 运行时 Hook 无法加载会导致闪退。
