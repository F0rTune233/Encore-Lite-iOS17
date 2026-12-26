# Encore Lite for iOS 17.0 (Dopamine-RootHide)

这是基于 `px86-dev/Encore-Lite` 改造的 **iOS 17.0 + Dopamine-RootHide (`iphoneos-arm64e`)** 移植版本（100% 开源 GPL-3.0 代码，仓库中不含任何苹果闭源二进制），提供**两个版本**的 `.deb` 安装包：

| 版本 | 包名 | 目标兼容性 | 适用场景 |
| --- | --- | --- | --- |
| **第一版（稳定版）** | `dev.px86.encore-lite_0.4.12-ios17.1_iphoneos-arm64e.deb` | iOS 17.0 → **iOS 18** | 日常最稳：App Store 伪装 iOS 18.7，专攻 iOS 18 应用，避免拉到需要 iOS 26 SwiftUI 的新版 App |
| **第二版（iOS 26 扩展版）** | `dev.px86.encore-lite_0.4.12-ios17.2-ios26_iphoneos-arm64e.deb` | iOS 17.0 → **iOS 18 + iOS 26** | 体验/测试 iOS 26 App：包含 Swift 6.2/6.4 运行时 + iOS 26 框架垫片 + 解锁 `MinimumOSVersion < 28` 安装与重写入 |

---

## 第一版与第二版的核心改动

### 1. 第一版（iOS 17.0 → iOS 18，`v0.4.12-ios17.1`）
- **独立的 `EncoreApps17.dylib`（零私有基线依赖）**（`scripts/build_mobile_ios17.py`）：iOS 17.0 已原生提供 `Observation`、`SwiftData`、`TipKit`、`TraitObserver` 和 iOS 17 SwiftUI/UIKit，移除了原版 iOS 16 的冲突补丁，不再依赖未公开的 `local/takeover/base/*.o`。
- 完整保留 Swift 6 运行时修复（`0x0c` ObjC 协议解析、`AsyncSequence.Failure`、`AsyncIteratorProtocol.next(isolation:)`、`Continuations`、`swift_coroFrameAlloc`、`Int128`、`RangeSet`、`VariadicGenerics`）、iOS 17.2–18 框架补丁（`libswiftSynchronization`、`libswift_errno/stdio/signal`、`ImagePlayground`、`ContactProvider`、`MarketplaceKit`、`FinanceKit`、`ControlWidget`、`ActivityKit`、`CoreLocation`、`BNNSGraph`、`HealthTypes`、`LocalAuthPolicy`）、Metal MSL 3.2+ 降级及缺失 API 兜底桩。
- `EncoreInstaller`、`EncoreLaunch`、`EncoreStore`、`EncoreLite.app`、`encore-patch` 均通过 `-DENCORE_HOST_IOS=17` 适配 iOS 17.0，仅对 `MinimumOSVersion >= 18` 的应用触发重写。

### 2. 第二版新增（iOS 17.0 → iOS 18 + iOS 26 扩展版，`v0.4.12-ios17.2-ios26`）
- **解锁 iOS 26 安装与补丁链路**（`-DENCORE_MAX_TARGET_IOS=28 -DENCORE_SPOOF_IOS26=1`）：`encore-patch`、`EncoreLaunch`、`EncoreLite.app`（含 `decrypt.day` 渠道）均放开至 `MinimumOSVersion < 28`。
- **可切换的 App Store 版本伪装**：
  - 默认伪装为 **iOS 26.2 (`23C55`)**，可直接从 App Store 下载仅限 iOS 26 的 App；
  - 若想切回 **iOS 18.7 (`22H20`)**，只需在手机上创建空文件 `/private/var/tmp/encore-spoof-ios18`（删除即恢复 26.2）；
  - 也支持写入自定义 `<版本号> <构建号>` 到 `/private/var/tmp/encore-spoof-version`（如 `18.7 22H20` 或 `26.2 23C55`）。
- **Swift 6.2 / 6.4 运行时后移植**（编入 `EncoreApps17.dylib`）：`InlineArray`、`swift_getFixedArrayTypeMetadata`、`UTF8Span`、`OutputSpan`、`String(copying: UTF8Span)`、`swift_cvw_*` 布局字符串值见证、`reflection` 辅助，以及 iOS 26 Swift overlay 强制加载标记（`libswift_Builtin_float`、`libswift_DarwinFoundation1/2`、`libswiftsys_time`、`libswift_math`、`libswift_time`、`libswift_unistd`、`libswiftCompatibilitySpan`）。
- **iOS 26 框架垫片**：`FoundationModels`、`GenerativeModels`、`IntelligenceFlow`、`IntelligenceFlowProto`、`IntelligencePlatform`、`PhotosIntelligence`、`CommunicationsUI`、`CoreText`（`AdaptiveImageGlyph`、`CoreTextAttributes`）、`DataDetection`、`GeoServices`、`JetEngine`、`MusicKit`、`AVFoundation`（`value(of:)`）、`os`（`Logger.disabled`、`isEnabled(type:)`）。
- **兼容边界说明**：第二版采用 100% 开源垫片路线，适合以 UIKit / 常规 SwiftUI / Swift 6.2 运行时为主、或只是提高了 `MinimumOSVersion` 到 26 的 App；如果某款 App 重度强依赖 iOS 26 独占的全新 SwiftUI 26 / Liquid Glass 渲染组件，纯开源垫片仍可能无法完整渲染，建议通过 `/private/var/tmp/encore-spoof-ios18` 切回下载其 iOS 18 版本。

---

## 安装与使用说明（Dopamine-RootHide）

1. 在 **Sileo** 中安装对应版本的 `.deb`（需先确保已安装 **ElleKit**、**AppSync Unified**、`ldid`、`launchctl`），安装后按提示重启 SpringBoard。
2. **RootHide 关键设置**：
   - 在 **RootHide Manager → App List** 中为需要适配的目标 App 开启 **插件注入（Tweak Injection）**（若直接通过 App Store 下载 iOS 18/26 App，建议确认 `App Store` / 系统下载进程正常生效）。
   - 下载或安装好 App 后等待后台自动适配（约 20–60 秒），可在桌面 **Encore Lite** App 中查看进度与 Live Log。
   - 如需记录缺失函数调用排查闪退，可创建 `/private/var/tmp/encore-log-missing`，日志会写入 `/private/var/tmp/encore-missing-calls.txt`。

## 无 Mac 云端构建（GitHub Actions）

- 第一版工作流：`.github/workflows/build-ios17-roothide.yml`（`macos-26-intel`）
- 第二版工作流：`.github/workflows/build-ios17-ios26-roothide.yml`（`macos-26-intel`，复用 `ios17-0-arm64e-tbds-v1` 缓存）
