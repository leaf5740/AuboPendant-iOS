import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: AuboAppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var useOfficialWebMode: Bool = WebPendantHostController.bundledWebDistURL != nil

    var body: some View {
        Group {
            if useOfficialWebMode {
                OfficialWebPendantView {
                    useOfficialWebMode = false
                }
            } else {
                nativeSimulatorShell
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                UIApplication.shared.isIdleTimerDisabled = true
            } else {
                // Safety: immediately halt any active robot jog if app loses foreground focus
                UIApplication.shared.isIdleTimerDisabled = false
                store.emergencyStopJogOnBackground()
            }
        }
    }

    private var nativeSimulatorShell: some View {
        ZStack {
            // Base official light gray canvas
            AuboTheme.canvasBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                TopStatusBarView()

                HStack(spacing: 0) {
                    LeftSidebarView()

                    // Main Operation Area
                    Group {
                        switch store.selectedTab {
                        case .home:
                            HomeView()
                        case .programming:
                            ProgrammingView()
                        case .configuration:
                            ConfigurationView()
                        case .move:
                            MoveView()
                        case .io:
                            IOView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AuboTheme.canvasBackground)
                }
            }

            // Quick return pill back to Official Android 1:1 Web Pendant Mode
            if WebPendantHostController.bundledWebDistURL != nil {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            useOfficialWebMode = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.uturn.backward.circle.fill")
                                Text("返回官方原版界面 (真机直连)")
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(AuboTheme.brandOrange)
                            .clipShape(Capsule())
                            .shadow(color: .black.opacity(0.22), radius: 5, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 12)
                        .padding(.bottom, 10)
                    }
                }
            }

            // Toast notification banner
            if let toast = store.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color(hex: 0x1F2937).opacity(0.9))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 2)
                        .padding(.bottom, 14)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
            }

            // Lock Screen Overlay
            if store.isScreenLocked {
                lockScreenOverlay
            }
        }
        .sheet(item: $store.activeSystemSheet) { sheet in
            SystemModalView(sheet: sheet)
                .environmentObject(store)
        }
        .alert("软件停止已触发", isPresented: $store.showEmergencyStopNotice) {
            Button("我知道了", role: .cancel) {}
        } message: {
            Text("已停止当前程序/运动并执行机器人断电。\n\n安全提示：本 App 的软件「停止」按钮仅用于上位机控制演示，绝对不可替代真实机器人示教器与控制柜上的物理急停按钮（E-Stop）。")
        }
    }

    private var lockScreenOverlay: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 40))
                    .foregroundColor(AuboTheme.brandOrange)
                Text("AUBO Studio 示教器已锁屏")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(AuboTheme.textPrimary)
                Text("当前机械臂: \(store.selectedRobotModel.rawValue) | 模式: \(store.snapshot.robotMode.rawValue)")
                    .font(.system(size: 12))
                    .foregroundColor(AuboTheme.textSecondary)
                Button("点击解锁示教器") {
                    store.isScreenLocked = false
                }
                .buttonStyle(AuboPrimaryCapsuleButtonStyle())
            }
            .padding(24)
            .background(AuboTheme.surfaceWhite)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(radius: 16)
        }
    }
}

struct SystemModalView: View {
    let sheet: SystemModalSheet
    @EnvironmentObject private var store: AuboAppStore
    @Environment(\.dismiss) private var dismiss

    @State private var languageSelection: String = "简体中文"
    @State private var autoReconnect: Bool = true
    @State private var telemetryHz: Int = 25

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                switch sheet {
                case .settings:
                    Form {
                        Section("界面与通信偏好") {
                            Picker("系统语言", selection: $languageSelection) {
                                Text("简体中文").tag("简体中文")
                                Text("English").tag("English")
                            }
                            Toggle("断线后自动重连控制柜", isOn: $autoReconnect)
                            Stepper("仿真刷新频率: \(telemetryHz) Hz", value: $telemetryHz, in: 10...50, step: 5)
                        }
                        Section("ARCS 常用端口参考") {
                            portRow("30000", "主页连接 / Primary Interface")
                            portRow("30004", "JSON-RPC TCP Socket")
                            portRow("9012", "JSON-RPC HTTP / WebSocket")
                            portRow("9013", "RTDE 实时状态与 I/O 数据流")
                            portRow("30003", "Script 脚本接口")
                        }
                    }

                case .about:
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(AuboTheme.brandOrange)
                                .frame(width: 52, height: 52)
                                .overlay(
                                    Text("AUBO")
                                        .font(.system(size: 13, weight: .black))
                                        .foregroundColor(.white)
                                )
                            VStack(alignment: .leading, spacing: 3) {
                                Text("AUBO Studio (AuboPendant)")
                                    .font(.system(size: 17, weight: .bold))
                                Text("界面参考: ARCS v0.29 / AuboStudio v0.32")
                                    .font(.system(size: 12))
                                    .foregroundColor(AuboTheme.textSecondary)
                                Text("Bundle ID: com.local.aubopendant")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AuboTheme.textMuted)
                            }
                        }
                        Divider()
                        Text("本应用为原生 iOS SwiftUI + SceneKit 示教器上位机，默认内置 6 轴运动学仿真控制柜，并预留基于 Apple Network 框架的 ARCS 真实控制柜通信层骨架。")
                            .font(.system(size: 12))
                            .foregroundColor(AuboTheme.textSecondary)
                        Spacer()
                    }
                    .padding()

                case .logout:
                    VStack(spacing: 14) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 32))
                            .foregroundColor(AuboTheme.brandOrange)
                        Text("确认登出当前操作员账号（Admin）？")
                            .font(.system(size: 14, weight: .semibold))
                        Text("登出后将断开当前控制柜连接并锁定运动控制。")
                            .font(.system(size: 12))
                            .foregroundColor(AuboTheme.textSecondary)
                        HStack(spacing: 12) {
                            Button("取消") { dismiss() }
                                .buttonStyle(AuboNeutralButtonStyle())
                            Button("确认登出") {
                                store.disconnectController()
                                store.showToast("已登出并断开控制柜连接")
                                dismiss()
                            }
                            .buttonStyle(AuboPrimaryCapsuleButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .shutdown:
                    VStack(spacing: 14) {
                        Image(systemName: "power")
                            .font(.system(size: 32))
                            .foregroundColor(AuboTheme.dangerRed)
                        Text("确认关闭控制柜电源？")
                            .font(.system(size: 14, weight: .semibold))
                        Text("执行后将立即停止程序、机器人断电并断开通信会话。")
                            .font(.system(size: 12))
                            .foregroundColor(AuboTheme.textSecondary)
                        HStack(spacing: 12) {
                            Button("取消") { dismiss() }
                                .buttonStyle(AuboNeutralButtonStyle())
                            Button("确认关机") {
                                store.triggerEmergencySoftStop()
                                store.disconnectController()
                                dismiss()
                            }
                            .buttonStyle(AuboPrimaryCapsuleButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(sheet.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(AuboTheme.brandOrange)
                }
            }
        }
        .preferredColorScheme(.light)
    }

    private func portRow(_ port: String, _ desc: String) -> some View {
        HStack {
            Text(port)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(AuboTheme.brandOrange)
                .frame(width: 54, alignment: .leading)
            Text(desc)
                .font(.system(size: 12))
                .foregroundColor(AuboTheme.textPrimary)
        }
    }
}
