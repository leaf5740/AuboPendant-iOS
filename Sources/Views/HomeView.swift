import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: AuboAppStore

    @State private var monitorTab: Int = 0 // 0: 监测, 1: 关节
    @State private var bottomTab: Int = 0  // 0: 变量, 1: 日志
    @StateObject private var lanScanner = LanRobotScanner()
    @State private var showLanScanner: Bool = false
    @State private var showQRScanner: Bool = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 8) {
                // Top Row: Robot Connection + System Control Buttons (top-right orange wireframe icons)
                HStack(alignment: .center, spacing: 8) {
                    connectionCard
                    systemControlButtonsCard
                }

                // Main 2-Column Dashboard Grid
                HStack(alignment: .top, spacing: 8) {
                    // Left Column: Robot Status + Config & Program + Monitor & Joints
                    VStack(spacing: 8) {
                        robotStatusCard
                        configAndProgramCard
                        monitorAndJointsCard
                    }
                    .frame(maxWidth: .infinity)

                    // Right Column: 3D Robot Card + Variables & Logs
                    VStack(spacing: 8) {
                        robot3DCard
                        variablesAndLogsCard
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(8)
        }
        .sheet(isPresented: $showLanScanner) {
            LanRobotScannerSheet(
                scanner: lanScanner,
                onSelectIP: { ip in
                    store.connectToDiscoveredController(ip: ip, system: .arcs)
                },
                onSelectController: { ctrl in
                    store.connectToDiscoveredController(ip: ctrl.ip, system: ctrl.systemType)
                },
                onScanQR: {
                    showLanScanner = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showQRScanner = true
                    }
                }
            )
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerSheet { scanned in
                let pattern = #"(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})"#
                let ip: String
                if let range = scanned.range(of: pattern, options: .regularExpression) {
                    ip = String(scanned[range])
                } else {
                    ip = scanned.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if !ip.isEmpty {
                    store.connectToDiscoveredController(ip: ip)
                }
            }
        }
    }

    // MARK: - 1. Robot Connection Card

    private var connectionCard: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "network")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AuboTheme.brandOrange)
                Text("机器人连接")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AuboTheme.textPrimary)
            }

            HStack(spacing: 4) {
                TextField("控制柜 IP", text: $store.hostAddress)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(width: 114)
                    .background(AuboTheme.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuboTheme.borderGray, lineWidth: 1))
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)

                Text(":")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AuboTheme.textSecondary)

                TextField("端口", text: $store.portText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(width: 56)
                    .background(AuboTheme.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuboTheme.borderGray, lineWidth: 1))
                    .keyboardType(.numberPad)
            }

            if store.snapshot.connectionState.isConnected {
                Button("断开连接") {
                    store.disconnectController()
                }
                .buttonStyle(AuboSecondaryButtonStyle())
            } else {
                Button("连接") {
                    store.connectController()
                }
                .buttonStyle(AuboPrimaryCapsuleButtonStyle())
            }

            Button {
                showLanScanner = true
            } label: {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(AuboSecondaryButtonStyle())
            .accessibilityLabel("扫描局域网控制柜")

            Button {
                showQRScanner = true
            } label: {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(AuboSecondaryButtonStyle())
            .accessibilityLabel("扫码连接控制柜")

            HStack(spacing: 4) {
                Circle()
                    .fill(store.snapshot.connectionState.isConnected ? AuboTheme.successGreen : AuboTheme.textMuted)
                    .frame(width: 7, height: 7)
                Text(store.snapshot.connectionState.label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(AuboTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .auboCard(padding: 8)
    }

    // MARK: - 2. System Control Buttons (Top-Right Orange Wireframe Icons)

    private var systemControlButtonsCard: some View {
        HStack(spacing: 6) {
            systemIconButton(icon: "gearshape", label: "设置") {
                store.activeSystemSheet = .settings
            }
            systemIconButton(icon: "info.circle", label: "关于") {
                store.activeSystemSheet = .about
            }
            systemIconButton(icon: "rectangle.portrait.and.arrow.right", label: "登出") {
                store.activeSystemSheet = .logout
            }
            systemIconButton(icon: "lock", label: "锁屏") {
                store.isScreenLocked = true
            }
            systemIconButton(icon: "power", label: "关机") {
                store.activeSystemSheet = .shutdown
            }
        }
        .auboCard(padding: 6)
    }

    private func systemIconButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                Text(label)
                    .font(.system(size: 9, weight: .medium))
            }
            .foregroundColor(AuboTheme.brandOrange)
            .frame(width: 38, height: 32)
            .background(AuboTheme.softOrangeBg.opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(AuboTheme.brandOrange.opacity(0.6), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Robot Status Card

    private var robotStatusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            AuboCardHeader(
                title: "机器人状态",
                icon: "bolt.shield.fill",
                trailing: AnyView(
                    Text(store.snapshot.robotMode.rawValue)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(store.snapshot.robotMode.isPowered ? AuboTheme.successGreen : AuboTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(store.snapshot.robotMode.isPowered ? AuboTheme.successBg : AuboTheme.canvasBackground)
                        .clipShape(Capsule())
                )
            )

            // Yellow Exclamation Warning Banner
            HStack(alignment: .center, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundColor(AuboTheme.warningBorder)
                Text("请确认机器人安装配置与末端负载参数（当前负载 \(String(format: "%.1f", store.configuration.payloadMassKg)) kg）正确后再执行上电操作。")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(AuboTheme.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AuboTheme.warningBg)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(AuboTheme.warningBorder.opacity(0.55), lineWidth: 1)
            )

            HStack(spacing: 8) {
                Button {
                    store.togglePower()
                } label: {
                    HStack(spacing: 6) {
                        if store.snapshot.robotMode == .poweringOn {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "power")
                                .font(.system(size: 12, weight: .bold))
                        }
                        Text(powerButtonTitle)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(AuboPrimaryCapsuleButtonStyle(isDisabled: !store.snapshot.connectionState.isConnected))
                .disabled(!store.snapshot.connectionState.isConnected || store.snapshot.robotMode == .poweringOn)

                if store.snapshot.robotMode.isPowered {
                    Button("复位姿态") {
                        store.resetRobotToHomePose()
                    }
                    .buttonStyle(AuboSecondaryButtonStyle(cornerRadius: 16))
                }
            }
        }
        .auboCard()
    }

    private var powerButtonTitle: String {
        switch store.snapshot.robotMode {
        case .powerOff: return "上电 / Power on"
        case .poweringOn: return "上电自检中..."
        case .poweredOn, .idle, .brakeReleased, .running: return "断电 / Power off"
        }
    }

    // MARK: - 4. Config & Program Card

    private var configAndProgramCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            AuboCardHeader(title: "配置与程序", icon: "folder.fill")

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前程序")
                        .font(.system(size: 10))
                        .foregroundColor(AuboTheme.textSecondary)
                    Text(store.loadedProgramName)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(AuboTheme.textPrimary)
                        .lineLimit(1)
                }
                Spacer()
                Menu {
                    ForEach(store.availablePrograms, id: \.self) { program in
                        Button(program) {
                            store.loadProgram(named: program)
                        }
                    }
                } label: {
                    Text("加载程序")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AuboTheme.brandOrange)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AuboTheme.softOrangeBg)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuboTheme.brandOrange, lineWidth: 1))
                }
            }

            Divider()

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("安装配置")
                        .font(.system(size: 10))
                        .foregroundColor(AuboTheme.textSecondary)
                    Text(store.configuration.fileName)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(AuboTheme.textPrimary)
                        .lineLimit(1)
                }
                Spacer()
                Menu {
                    ForEach(store.availableConfigs, id: \.self) { cfg in
                        Button(cfg) {
                            store.loadConfiguration(named: cfg)
                        }
                    }
                } label: {
                    Text("加载配置")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AuboTheme.brandOrange)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AuboTheme.softOrangeBg)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuboTheme.brandOrange, lineWidth: 1))
                }
            }
        }
        .auboCard()
    }

    // MARK: - 5. Monitor & Joints Dual-Tab Card

    private var monitorAndJointsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AuboCardHeader(title: "监测与关节", icon: "waveform.path.ecg")
                segmentedPills(titles: ["监测", "关节"], selection: $monitorTab)
            }

            if monitorTab == 0 {
                let m = store.snapshot.metrics
                let up = m.uptimeComponents
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    metricTile(label: "主电压", value: String(format: "%.1f V", m.mainVoltageV))
                    metricTile(label: "平均功率", value: String(format: "%.1f W", m.averagePowerW))
                    metricTile(label: "机器人电流", value: String(format: "%.2f A", m.robotCurrentA))
                    metricTile(label: "I/O 电流", value: String(format: "%.2f A", m.ioCurrentA))
                    metricTile(label: "工具电流", value: String(format: "%.0f mA", m.toolCurrentMA))
                    metricTile(label: "碰撞等级", value: "Lv.\(m.collisionLevel)")
                }

                HStack {
                    Text("运行时间")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(AuboTheme.textSecondary)
                    Spacer()
                    Text("\(up.days) Day  \(String(format: "%02d", up.hours)) Hour  \(String(format: "%02d", up.minutes)) Min  \(String(format: "%02d", up.seconds)) Sec")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(AuboTheme.textPrimary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(AuboTheme.canvasBackground)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                VStack(spacing: 4) {
                    ForEach(store.snapshot.joints) { joint in
                        HStack(spacing: 8) {
                            Text(joint.name)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(AuboTheme.brandOrange)
                                .frame(width: 24, alignment: .leading)
                            Text(String(format: "%7.2f°", joint.angleDeg))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(AuboTheme.textPrimary)
                                .frame(width: 62, alignment: .trailing)
                            Text(String(format: "%.2f rad", joint.angleRad))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(AuboTheme.textSecondary)
                                .frame(width: 58, alignment: .trailing)
                            Spacer()
                            Text(String(format: "%.2f A", joint.currentAmp))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(AuboTheme.textSecondary)
                            Text(String(format: "%.1f°C", joint.temperatureC))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(AuboTheme.textSecondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(AuboTheme.canvasBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                }
            }
        }
        .auboCard()
    }

    private func metricTile(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundColor(AuboTheme.textSecondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(AuboTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(AuboTheme.canvasBackground)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    // MARK: - 6. 3D Robot Arm Card

    private var robot3DCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            AuboCardHeader(
                title: "机器人 (\(store.selectedRobotModel.rawValue))",
                icon: "cube.transparent.fill",
                trailing: AnyView(
                    Text("拖拽旋转视角")
                        .font(.system(size: 9.5))
                        .foregroundColor(AuboTheme.textMuted)
                )
            )

            ZStack(alignment: .bottomLeading) {
                RobotArmSceneView(
                    jointAnglesDeg: store.snapshot.joints.map(\.angleDeg),
                    isPowered: store.snapshot.robotMode.isPowered
                )
                .frame(height: 196)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(AuboTheme.borderGray, lineWidth: 1)
                )

                // Compact live TCP overlay pill
                let pose = store.snapshot.tcpPose
                Text(String(format: "TCP: X %.0f  Y %.0f  Z %.0f mm", pose.x, pose.y, pose.z))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(AuboTheme.textPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.88))
                    .clipShape(Capsule())
                    .padding(6)
            }

            HStack {
                let up = store.snapshot.metrics.uptimeComponents
                Label("累计使用: \(up.days)天 \(up.hours)小时", systemImage: "timer")
                    .font(.system(size: 10))
                    .foregroundColor(AuboTheme.textSecondary)
                Spacer()
                Text("ARCS v0.29.4 | AuboStudio v0.32.1")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(AuboTheme.textSecondary)
            }
        }
        .auboCard()
    }

    // MARK: - 7. Variables & Logs Dual-Tab Card

    private var variablesAndLogsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AuboCardHeader(title: "变量与日志", icon: "list.bullet.rectangle")
                segmentedPills(titles: ["变量", "日志"], selection: $bottomTab)
            }

            if bottomTab == 0 {
                VStack(spacing: 4) {
                    ForEach(store.variables) { variable in
                        HStack {
                            Text(variable.name)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(AuboTheme.textPrimary)
                            Text(variable.scope)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(AuboTheme.brandOrange)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(AuboTheme.softOrangeBg)
                                .clipShape(Capsule())
                            Spacer()
                            Text(variable.typeName)
                                .font(.system(size: 10))
                                .foregroundColor(AuboTheme.textMuted)
                            Text(variable.value)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(AuboTheme.textPrimary)
                                .frame(minWidth: 54, alignment: .trailing)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(AuboTheme.canvasBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                }
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(store.logs.prefix(20)) { entry in
                            HStack(alignment: .top, spacing: 5) {
                                Text(entry.level.rawValue)
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1.5)
                                    .background(logBadgeColor(entry.level))
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                                Text("[\(entry.source)] \(entry.message)")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(AuboTheme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(AuboTheme.canvasBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                }
                .frame(height: 128)
            }
        }
        .auboCard()
    }

    private func segmentedPills(titles: [String], selection: Binding<Int>) -> some View {
        HStack(spacing: 3) {
            ForEach(titles.indices, id: \.self) { idx in
                let active = selection.wrappedValue == idx
                Button(titles[idx]) {
                    selection.wrappedValue = idx
                }
                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                .foregroundColor(active ? .white : AuboTheme.textSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(active ? AuboTheme.brandOrange : AuboTheme.canvasBackground)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
        }
    }

    private func logBadgeColor(_ level: LogLevel) -> Color {
        switch level {
        case .info: return AuboTheme.simulationBlue
        case .warn: return AuboTheme.warningBorder
        case .error: return AuboTheme.dangerRed
        }
    }
}
