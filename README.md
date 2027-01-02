# AuboPendant-iOS

**简体中文** | [English](README.en.md)

> **免责与非官方声明**
> - 本项目为**个人自用、非官方**学习与工具工程，**未获得遨博机器人（AUBO Robotics）官方任何授权、认可或背书**。
> - 遨博官方目前未提供 iOS 端示教器应用，本项目仅用于在 iPhone / iPad 上实现与安卓示教器一致的局域网示教体验及离线仿真调试。
> - 本仓库**不包含**任何官方前端构建产物（`web/dist`）。

面向 iPhone / iPad（iOS 17.0+，强制横屏）的遨博机械臂移动端示教器项目，基于 **SwiftUI + SceneKit + WKWebView** 构建，支持通过 GitHub Actions 云端自动构建未签名 `.ipa` 并发布到 **Releases** 供自签安装。

---

## 支持的机械臂型号与控制系统

### 1. 全系列机械臂型号（22 款）

| 系列 | 支持型号 | 负载范围 | 臂展范围 | 控制系统支持 |
| :--- | :--- | :--- | :--- | :--- |
| **i 系列（经典协作）** | `AUBO-i3`, `i5`, `i7`, `i10`, `i12`, `i16`, `i20` | 3 – 20 kg | 625 – 1650 mm | 新系统 **ARCS** / 旧系统 **PE** |
| **iS 系列（工业重载）** | `AUBO-iS5`, `iS7`, `iS10`, `iS20`, `iS35` | 5 – 35 kg | 886 – 1700 mm | 新系统 **ARCS** |
| **C 系列（轻量化）** | `AUBO-C3`, `C5` | 3 – 5 kg | 625 – 886 mm | 新系统 **ARCS** |
| **E 系列（科教智研）** | `AUBO-E3`, `E5`, `E10` | 3 – 10 kg | 625 – 1350 mm | 新系统 **ARCS** |
| **S 系列（行业高性能）** | `AUBO-S3`, `S5`, `S10`, `S20`, `S30` | 3 – 30 kg | 625 – 1700 mm | 新系统 **ARCS** |

### 2. 新系统（ARCS）与旧系统（AuboPE）说明

- **新系统 ARCS（v0.29 / v0.32+，端口 `9012` / `9013` / `30003`）**：
  - 与官方安卓 `AuboStudio for Android` 一致，通过局域网 WebSocket（`ws://<IP>:9012` JSON-RPC 2.0 + `9013` RTDE）完整支持上电、释放抱闸、断电、长按点动、步进、拖动示教、调速、程序运行/暂停/停止/步进、I/O 控制、配置与日志监控。
- **旧系统 AuboPE（V4.x / CB4 控制柜，端口 `8899`）**：
  - 官方安卓端 AuboStudio 仅支持新系统 ARCS，不兼容旧系统 `8899` 接口。
  - 本 iOS 端在局域网扫描器与传输层（`PeLegacyTransport`）中额外提供对旧系统 `8899` 控制柜的自动识别与 TCP 连通性诊断；如需与安卓端完全一致的无线全功能示教，建议按官方指南将控制柜升级至 **ARCS** 新系统。

---

## 核心特性与双模式架构

### 双模式运行架构

- **安卓 1:1 完整模式 (`Sources/WebHost/`)**：
  - 通过原生 Swift `LocalWebServer`（`127.0.0.1`）+ `WKWebView` + 完整 iOS `auboJsBridge`（局域网自动扫描控制柜、相机扫码连接、剪贴板、实时 Wi-Fi 监测、TTS 语音播报、文件/日志分享导出、iPhone 缩放适配与防误触长按补丁），在包含前端资源时提供与官方安卓端一致的完整界面与真机控机能力。
  - 当应用包内未放置 `web/dist` 时自动回退至原生 SwiftUI 界面；在完整模式下也可通过右下角悬浮辅助球随时切换至离线原生 6 轴模拟器。
- **原生 SwiftUI + SceneKit 模式 (`Sources/Views/` & `Sources/Scene3D/`)**：
  - 还原官方浅色橙白三段式界面（首页、编程、配置、移动、I/O 五大模块），内置零外部模型文件的 SceneKit 6 轴机械臂（含正运动学与阻尼最小二乘数值雅可比逆解）。
  - **Mock 仿真 (`MockRobotTransport`)**：无需实体机械臂即可离线体验全流程示教操作。
  - **ARCS WebSocket 真机 (`ArcsTransport`)**：完整接入 `9012` JSON-RPC 2.0 实时轮询与控机指令。

### 实用与安全增强特性

- **双系统局域网扫描 (`LanRobotScanner`)**：自动读取 iPhone / iPad Wi-Fi 网段，并发探测 `/api/health`、`9012`（ARCS 新系统）与 `8899`（PE 旧系统），并支持原生相机扫码识别控制柜 IP (`QRScannerView`)。
- **常用控制柜收藏与历史记录 (`SavedControllerStore`)**：本地持久化保存收藏及最近连接过的控制柜别名、IP、端口与系统类型，方便多台机械臂快速切换。
- **屏幕常亮与缩放比例持久化**：前台示教期间自动禁用息屏（`isIdleTimerDisabled`），并持久化保存 iPhone / iPad 页面缩放比例。
- **切后台自动急停保护**：当 App 进入后台、锁屏或来电失去前台焦点时，自动释放所有长按点动状态并触发停止保护。

---

## 工程基本信息

- **App 显示名**：`AUBO Studio`
- **Xcode Target / Scheme**：`AuboPendant`
- **Bundle ID**：`com.local.aubopendant`
- **Swift / iOS 版本**：Swift 5.9 / iOS 17.0+（支持 iPhone / iPad，强制横屏 Landscape Left / Right）
- **工程生成工具**：[XcodeGen](https://github.com/yonaskolb/XcodeGen)（配置文件见 `project.yml`）

---

## 目录结构

```text
AuboPendant-iOS/
├─ .github/workflows/build-ipa.yml   GitHub Actions 自动构建与 Release 发布工作流
├─ project.yml                       XcodeGen 工程定义文件
├─ Resources/
│  ├─ Info.plist                     横屏、本地网络与相机权限等配置
│  └─ Assets.xcassets/               应用图标与主题色资源
└─ Sources/
   ├─ App/                           应用入口 (AuboPendantApp) 与主壳视图 (ContentView)
   ├─ Components/                    顶部状态栏、左侧导航栏、长按点动按钮等公共组件
   ├─ Models/                        22 款机械臂参数、6 轴运动学正逆解、常用控制柜存储
   ├─ Scene3D/                       基于 SceneKit 的实时 3D 机械臂视图
   ├─ Theme/                         浅色橙白示教器主题样式
   ├─ Transport/                     抽象传输协议、ARCS WebSocket、AuboPE 诊断与 Mock 仿真
   ├─ ViewModels/                    全局状态管理 (AuboAppStore)
   ├─ Views/                         首页、编程、配置、移动、I/O 五大原生视图
   └─ WebHost/                       本地 HTTP 服务、WKWebView 宿主、JS Bridge、局域网/二维码扫描
```

---

## 下载未签名 IPA 与自签安装

### 1. 从 Releases 下载安装包

打开本仓库右侧 **Releases** 页面，按需选择由 GitHub Actions 自动构建的安装包：

- **`AuboPendant-iOS.ipa`**（推荐）：与安卓端界面、图标及 ARCS 真机功能 1:1 一致的完整版（右下角悬浮球可一键切换缩放、扫描控制柜或进入离线原生模拟器）。
- **`AuboPendant-iOS-NativeOnly.ipa`**：纯原生 SwiftUI + SceneKit 轻量版（约 1.2 MB）。

### 2. 自签安装到 iPhone / iPad

1. 使用 **Sideloadly**、**AltStore**、**SideStore**（或支持设备上的 **TrollStore**）导入 `.ipa` 并安装。
2. 若使用个人 Apple ID 免费签名，首次打开前请前往「设置 -> 通用 -> VPN 与设备管理」信任开发者证书。
3. 首次连接局域网控制柜或使用扫码功能时，请允许「本地网络」与「相机」权限。

---

## 本地从源码构建（macOS）

需要 macOS + Xcode 15.0+ + XcodeGen：

```bash
brew install xcodegen
xcodegen generate
open AuboPendant.xcodeproj
```

或在命令行构建未签名 Release `.app`：

```bash
xcodebuild \
  -project AuboPendant.xcodeproj \
  -scheme AuboPendant \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  clean build
```

---

## 安全提示

> **警告**：本软件顶部及界面内的「停止」按钮以及切后台自动停止机制仅用于软件层面的运动中止与断电指令发送，**绝对不可替代真实机械臂控制柜与示教器上的物理急停按钮（E-Stop）及三段式使能开关**。连接真实机械臂调试时，请务必先行限低速并确保物理急停在伸手可及范围内。
