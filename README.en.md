# AuboPendant-iOS

[简体中文](README.md) | **English**

> **Disclaimer & Unofficial Notice**
> - This project is an **unofficial, personal** learning and utility project. It is **not affiliated with, authorized, endorsed, or supported by AUBO Robotics**.
> - Because AUBO Robotics does not currently provide an official iOS teach pendant app, this project aims to bring a comparable LAN teaching experience and offline simulation environment to iPhone and iPad.
> - This repository does **not** bundle any official web frontend assets (`web/dist`).

An unofficial mobile teach pendant client for AUBO robotic arms targeting **iPhone / iPad (iOS 17.0+, landscape-only)**, built with **SwiftUI + SceneKit + WKWebView**. Unsigned `.ipa` packages are automatically built via GitHub Actions and published to **Releases** for sideloading.

---

## Supported Robot Models & Control Systems

### 1. Full Lineup of 22 AUBO Robot Models

| Series | Supported Models | Payload | Reach | Control System Support |
| :--- | :--- | :--- | :--- | :--- |
| **i Series (Classic Cobot)** | `AUBO-i3`, `i5`, `i7`, `i10`, `i12`, `i16`, `i20` | 3 – 20 kg | 625 – 1650 mm | **ARCS** (New) / **PE** (Legacy) |
| **iS Series (Industrial Heavy-Duty)** | `AUBO-iS5`, `iS7`, `iS10`, `iS20`, `iS35` | 5 – 35 kg | 886 – 1700 mm | **ARCS** (New) |
| **C Series (Lightweight)** | `AUBO-C3`, `C5` | 3 – 5 kg | 625 – 886 mm | **ARCS** (New) |
| **E Series (Education & Research)** | `AUBO-E3`, `E5`, `E10` | 3 – 10 kg | 625 – 1350 mm | **ARCS** (New) |
| **S Series (High Performance)** | `AUBO-S3`, `S5`, `S10`, `S20`, `S30` | 3 – 30 kg | 625 – 1700 mm | **ARCS** (New) |

### 2. New System (ARCS) vs. Legacy System (AuboPE)

- **ARCS (v0.29 / v0.32+, ports `9012` / `9013` / `30003`)**:
  - Matches the official `AuboStudio for Android` client over LAN WebSocket (`ws://<IP>:9012` JSON-RPC 2.0 + `9013` RTDE), supporting power on/off, brake release, hold-to-jog, step motion, freedrive teaching, speed scaling, program run/pause/stop/step, I/O control, configuration, and log monitoring.
- **Legacy AuboPE (V4.x / CB4 controllers, port `8899`)**:
  - Official Android AuboStudio only supports ARCS and is incompatible with legacy port `8899`.
  - This iOS client adds automatic discovery and TCP connectivity diagnostics (`PeLegacyTransport`) for legacy `8899` controllers in the LAN scanner. For full wireless teaching parity with Android, upgrading the controller to **ARCS** following AUBO's official guide is recommended.

---

## Core Features & Dual-Mode Architecture

### Dual-Mode Architecture

- **1:1 Android-Parity Web Mode (`Sources/WebHost/`)**:
  - Combines a native Swift `LocalWebServer` (`127.0.0.1`), `WKWebView`, and a full iOS `auboJsBridge` (LAN controller discovery, QR camera scanner, clipboard, live Wi-Fi monitoring, TTS voice announcements, file/log share sheet export, iPhone zoom scaling, and touch/hold-to-jog patches) to deliver the same UI and real-robot control experience as the Android client when frontend assets are bundled.
  - Automatically falls back to the native SwiftUI shell if `web/dist` is not present inside the app bundle. Even in full mode, a floating helper pill lets you switch to the offline native 6-axis simulator at any time.
- **Native SwiftUI + SceneKit Mode (`Sources/Views/` & `Sources/Scene3D/`)**:
  - Recreates the light orange-and-white three-pane pendant layout (Home, Programming, Configuration, Move, and I/O) with a procedural 6-axis SceneKit robot arm requiring zero external 3D model files (complete with forward kinematics and damped least-squares numerical Jacobian IK).
  - **Mock Simulator (`MockRobotTransport`)**: Experience full teach-pendant workflows offline without physical hardware.
  - **ARCS WebSocket Real-Robot Transport (`ArcsTransport`)**: Full `9012` JSON-RPC 2.0 real-time telemetry polling and control commands.

### Usability & Safety Enhancements

- **Dual-System LAN Scanner (`LanRobotScanner`)**: Automatically detects the device's Wi-Fi subnet and concurrently probes `/api/health`, port `9012` (ARCS), and port `8899` (legacy PE), alongside a native camera QR scanner (`QRScannerView`).
- **Saved & Favorite Controllers (`SavedControllerStore`)**: Persists aliases, IP addresses, ports, and system types for favorite and recently connected controllers in `UserDefaults`.
- **Screen Wake-Lock & Persisted Zoom**: Keeps the screen awake (`isIdleTimerDisabled`) while active in the foreground and remembers custom iPhone/iPad web zoom levels via `@AppStorage`.
- **Background Auto-Stop Safety**: Immediately releases any active web or native jog commands and triggers a soft-stop whenever the app loses foreground focus (switching apps, locking the screen, or receiving a phone call).

---

## Project Metadata

- **Display Name**: `AUBO Studio`
- **Xcode Target / Scheme**: `AuboPendant`
- **Bundle ID**: `com.local.aubopendant`
- **Swift / iOS Requirement**: Swift 5.9 / iOS 17.0+ (iPhone & iPad, landscape-only: Landscape Left / Right)
- **Project Generator**: [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`)

---

## Project Structure

```text
AuboPendant-iOS/
├─ .github/workflows/build-ipa.yml   GitHub Actions CI build & Release workflow
├─ project.yml                       XcodeGen project specification
├─ Resources/
│  ├─ Info.plist                     Landscape orientation, Local Network & Camera permissions
│  └─ Assets.xcassets/               App icon and accent color assets
└─ Sources/
   ├─ App/                           Entry point (AuboPendantApp) and root shell (ContentView)
   ├─ Components/                    Top status bar, left sidebar, hold-to-jog controls
   ├─ Models/                        22 robot specs, 6-DOF FK/IK kinematics, saved controller store
   ├─ Scene3D/                       Procedural 3D SceneKit robot arm visualization
   ├─ Theme/                         Light orange-and-white pendant styling
   ├─ Transport/                     Transport protocol, ARCS WebSocket, PE diagnostics & Mock transport
   ├─ ViewModels/                    Global app state (AuboAppStore)
   ├─ Views/                         Home, Programming, Configuration, Move, and I/O screens
   └─ WebHost/                       Local HTTP server, WKWebView host, JS Bridge, LAN & QR scanners
```

---

## Downloading Unsigned IPAs & Sideloading

### 1. Download from GitHub Releases

Open the **Releases** page on the right side of this repository and choose the package that fits your needs:

- **`AuboPendant-iOS.ipa`** *(Recommended)*: Full 1:1 Android-parity build with ARCS real-robot control, LAN/QR scanning, zoom controls, and one-tap switching to the offline native simulator via the floating corner pill.
- **`AuboPendant-iOS-NativeOnly.ipa`**: Lightweight pure SwiftUI + SceneKit build (~1.2 MB).

### 2. Sideload onto iPhone / iPad

1. Install the `.ipa` using **Sideloadly**, **AltStore**, **SideStore** (or **TrollStore** on supported devices).
2. If signing with a free personal Apple ID, go to **Settings → General → VPN & Device Management** and trust your developer profile before launching.
3. Grant **Local Network** and **Camera** permissions when prompted for controller discovery and QR scanning.

---

## Building from Source (macOS)

Requires macOS, Xcode 15.0+, and XcodeGen:

```bash
brew install xcodegen
xcodegen generate
open AuboPendant.xcodeproj
```

Or build an unsigned Release `.app` from the command line:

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

## Safety Warning

> **WARNING**: The in-app **Stop** button and background auto-stop safeguards only issue software-level motion halt and power-off commands. They **must NEVER be used as a substitute for the physical Emergency Stop (E-Stop) button or three-position enabling switch on the robot controller and hardware teach pendant**. When testing with a real robot, always start at low speed and keep the physical E-Stop within immediate reach.
