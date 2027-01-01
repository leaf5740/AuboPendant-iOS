# AuboPendant-iOS

> **免责与非官方声明**
> - 本项目为**个人自用、非官方**开源学习与工具工程，**未获得遨博机器人（AUBO Robotics）官方任何授权、认可或背书**。
> - 遨博官方目前未提供 iOS 端示教器应用，本项目不代表官方产品，也不承诺与所有控制柜固件版本完全兼容。
> - 本仓库代码及 GitHub Releases 构建产物**均不包含、不打包、不分发任何官方前端 `dist` 资源或官方 APK 内的前端文件**。

一款面向 iPhone / iPad（iOS 17.0+，强制横屏）的原生示教器 / 上位机客户端，视觉布局参考 ARCS v0.29 / AuboStudio v0.32 浅色界面风格，通过 GitHub Actions 云端自动编译未签名 `AuboPendant-iOS.ipa` 供自签安装。

---

## 核心特性与技术架构

- **原生 SwiftUI + SceneKit 界面**：
  - 官方浅色三段式布局（顶部纯白状态栏、左侧橙色导航与程序控制栏、右侧圆角卡片主工作区）。
  - 内置零外部模型文件的 **SceneKit 6 轴机械臂 3D 视图**，配合纯 Swift 正运动学与阻尼最小二乘数值雅可比逆解，实时随关节角与笛卡尔点动联动。
  - 完整涵盖 **主页、编程、配置、移动（基础长按点动/步进/拖动示教）、I/O（数字/模拟/工具/联动/Modbus）** 五大一级模块。
- **Mock 仿真 (`MockRobotTransport`)**：
  - 默认内置 6 轴运动学实时模拟器，无实体机械臂时即可离线体验上电自检、安全校验码切换、长按点动、程序单步/连续运行、电气监测数据与日志刷新。
- **ARCS WebSocket 真机通信 (`ArcsTransport`)**：
  - 切换顶部「仿真 / 真实控制柜」开关后，可通过 Apple 原生 WebSocket 连接局域网 ARCS 控制柜 JSON-RPC 2.0 服务（默认 `9012` 端口，支持上电、释放抱闸、断电、关节/直线点动、调速、程序启停与 I/O 指令，并注释记录 `9013` / `30004` / `30003` / `30000` 端口说明）。
- **WebHost 自动回退机制 (`Sources/WebHost/`)**：
  - 工程包含 `LocalWebServer`、`OfficialWebPendantView`、`AuboIOSBridge`、`LanRobotScanner` 与 `QRScannerSheet` 等本地宿主与局域网扫描组件。
  - 由于本仓库与云端 CI **不打包任何官方前端 `dist` 资源**，应用启动时若未在应用包内检测到 `web/dist/index.html`，将**自动回退并直接进入原生 SwiftUI + SceneKit 界面**。
- **GitHub Actions 云端构建未签名 IPA**：
  - 推送至 `main` 分支或手动触发工作流，即可在 `macos-latest` 云端环境通过 XcodeGen 生成工程并无签名编译 `Release` 版本，打包为 `AuboPendant-iOS.ipa` 上传至 Artifacts 并自动发布到 **Releases**。

---

## 工程基本信息

- **App 显示名**：`AUBO Studio`
- **Xcode Target / Scheme**：`AuboPendant`
- **Bundle ID**：`com.local.aubopendant`
- **最低系统**：iOS 17.0（支持 iPhone / iPad，强制横屏 Landscape Left / Right）
- **开发方式**：XcodeGen (`project.yml`) + GitHub Actions 云端构建（无需本地 Mac）

---

## 下载未签名 IPA 与自签安装

### 1. 下载 `AuboPendant-iOS.ipa`
- **方式 A（推荐）**：打开本仓库右侧 **Releases** 页面，直接下载最新版本的 `AuboPendant-iOS.ipa`（无需解压）。
- **方式 B**：进入顶部 **Actions** -> 选择最近一次成功运行的 **Build Unsigned AuboPendant-iOS IPA** -> 在页面底部 **Artifacts** 下载 `AuboPendant-iOS-ipa` 并解压。

### 2. 自签安装到 iPhone
1. 使用 **Sideloadly**、**AltStore**、**SideStore**（或支持设备上的 **TrollStore**）导入下载好的未签名 `AuboPendant-iOS.ipa`。
2. 完成签名并安装到 iPhone / iPad；若使用个人 Apple ID 免费签名，首次打开前需前往系统「设置 -> 通用 -> VPN 与设备管理」信任开发者证书。
3. 首次连接局域网内的控制柜时，请在弹窗中允许「本地网络」访问权限。

### 3. 本地开发与推送触发构建
在项目根目录打开终端执行：

```bash
git add .
git commit -m "your change"
git push origin main
```

推送后 GitHub Actions 将自动编译并发布新版 `AuboPendant-iOS.ipa` 到 **Releases**；也可在 GitHub 仓库的 **Actions** 页面点击 **Run workflow** 手动触发。

---

## 安全提示

> **警告**：本软件顶部及界面内的「停止」按钮仅用于软件层面的运动中止与断电指令发送，**绝对不可替代真实机械臂控制柜与示教器上的物理急停按钮（E-Stop）及三段式使能开关**。连接真实机械臂调试时，请务必先行限低速并确保物理急停在伸手可及范围内。
