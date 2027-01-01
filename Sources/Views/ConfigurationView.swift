import SwiftUI

enum ConfigSubMenu: String, CaseIterable, Identifiable {
    case general = "一般"
    case safety = "安全"
    case fieldbus = "现场总线"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .general: return "wrench.and.screwdriver"
        case .safety: return "checkmark.shield"
        case .fieldbus: return "cable.connector"
        }
    }
}

struct ConfigurationView: View {
    @EnvironmentObject private var store: AuboAppStore

    @State private var selectedSection: ConfigSubMenu = .general
    @State private var showSaveAsAlert: Bool = false
    @State private var saveAsName: String = ""

    var body: some View {
        VStack(spacing: 8) {
            // Top Toolbar: 新建 / 打开 / 保存 / 另存为
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "doc.badge.gearshape")
                        .foregroundColor(AuboTheme.brandOrange)
                    Text(store.configuration.fileName + (store.configuration.isDirty ? " *" : ""))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(AuboTheme.textPrimary)
                }

                Spacer()

                Button {
                    store.newConfiguration()
                } label: {
                    Label("新建", systemImage: "doc.badge.plus")
                }
                .buttonStyle(AuboNeutralButtonStyle())

                Menu {
                    ForEach(store.availableConfigs, id: \.self) { cfg in
                        Button(cfg) {
                            store.loadConfiguration(named: cfg)
                        }
                    }
                } label: {
                    Label("打开", systemImage: "folder")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AuboTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AuboTheme.surfaceWhite)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuboTheme.borderGray, lineWidth: 1))
                }

                Button {
                    store.saveConfiguration()
                } label: {
                    Label("保存", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(AuboPrimaryCapsuleButtonStyle())

                Button {
                    saveAsName = store.configuration.fileName
                    showSaveAsAlert = true
                } label: {
                    Label("另存为", systemImage: "doc.on.doc")
                }
                .buttonStyle(AuboSecondaryButtonStyle())
            }
            .auboCard(padding: 8)

            // Split body: Left sub-menu + Right configuration detail card
            HStack(alignment: .top, spacing: 8) {
                // Left Sub-menu
                VStack(spacing: 5) {
                    ForEach(ConfigSubMenu.allCases) { section in
                        let active = selectedSection == section
                        Button {
                            selectedSection = section
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: section.iconName)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(section.rawValue)
                                    .font(.system(size: 12, weight: active ? .bold : .medium))
                                Spacer()
                            }
                            .foregroundColor(active ? AuboTheme.brandOrange : AuboTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .background(active ? AuboTheme.softOrangeBg : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(active ? AuboTheme.brandOrange : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .frame(width: 140)
                .auboCard(padding: 8)

                // Right Detail Panel
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        switch selectedSection {
                        case .general: generalSectionView
                        case .safety: safetySectionView
                        case .fieldbus: fieldbusSectionView
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .auboCard(padding: 12)
            }
        }
        .padding(8)
        .alert("配置文件另存为", isPresented: $showSaveAsAlert) {
            TextField("文件名 (例如 custom.config)", text: $saveAsName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                store.saveConfigurationAs(newName: saveAsName)
            }
        }
    }

    // MARK: - General

    private var generalSectionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            AuboCardHeader(title: "一般配置 — TCP 与负载安装", icon: "wrench.and.screwdriver")

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("工具中心点 (TCP)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(AuboTheme.brandOrange)

                    HStack {
                        Text("名称").font(.system(size: 11)).foregroundColor(AuboTheme.textSecondary).frame(width: 44, alignment: .leading)
                        TextField("TCP 名称", text: dirtyBinding(\.tcpName))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                    }

                    numericRow("X (mm)", value: dirtyBinding(\.tcpX))
                    numericRow("Y (mm)", value: dirtyBinding(\.tcpY))
                    numericRow("Z (mm)", value: dirtyBinding(\.tcpZ))
                    numericRow("RX (°)", value: dirtyBinding(\.tcpRX))
                    numericRow("RY (°)", value: dirtyBinding(\.tcpRY))
                    numericRow("RZ (°)", value: dirtyBinding(\.tcpRZ))
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 6) {
                    Text("末端负载与安装方式")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(AuboTheme.brandOrange)

                    numericRow("负载质量 (kg)", value: dirtyBinding(\.payloadMassKg))
                    numericRow("质心 CX (mm)", value: dirtyBinding(\.comX))
                    numericRow("质心 CY (mm)", value: dirtyBinding(\.comY))
                    numericRow("质心 CZ (mm)", value: dirtyBinding(\.comZ))
                    numericRow("底座倾角 (°)", value: dirtyBinding(\.mountTiltDeg))

                    HStack {
                        Text("启动默认程序")
                            .font(.system(size: 11))
                            .foregroundColor(AuboTheme.textSecondary)
                        Spacer()
                        Picker("", selection: dirtyBinding(\.startupProgram)) {
                            ForEach(store.availablePrograms, id: \.self) { prog in
                                Text(prog).tag(prog)
                            }
                        }
                        .tint(AuboTheme.brandOrange)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Safety

    private var safetySectionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            AuboCardHeader(
                title: "安全参数配置",
                icon: "checkmark.shield",
                trailing: AnyView(
                    Text("校验码: \(store.snapshot.safetyChecksum)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(AuboTheme.brandOrange)
                )
            )

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    numericRow("最大关节速度 (°/s)", value: dirtyBinding(\.maxJointSpeedDegPerSec))
                    numericRow("最大 TCP 速度 (mm/s)", value: dirtyBinding(\.maxTcpSpeedMMPerSec))
                    numericRow("最大功率限制 (W)", value: dirtyBinding(\.maxPowerW))
                    numericRow("最大末端推力 (N)", value: dirtyBinding(\.maxForceN))
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 8) {
                    Stepper("碰撞检测灵敏度等级: Lv.\(store.configuration.collisionLevel)", value: dirtyBinding(\.collisionLevel), in: 1...10)
                        .font(.system(size: 11.5, weight: .medium))

                    Toggle("启用底面安全边界平面", isOn: dirtyBinding(\.safetyPlaneEnabled))
                        .font(.system(size: 11.5, weight: .medium))
                        .tint(AuboTheme.brandOrange)

                    if store.configuration.safetyPlaneEnabled {
                        numericRow("安全平面 Z 高度 (mm)", value: dirtyBinding(\.safetyPlaneZMM))
                    }

                    Text("修改安全参数并点击「保存」后，将重新计算控制柜安全校验码。")
                        .font(.system(size: 10))
                        .foregroundColor(AuboTheme.textSecondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Fieldbus

    private var fieldbusSectionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            AuboCardHeader(title: "现场总线配置", icon: "cable.connector")

            VStack(spacing: 8) {
                HStack {
                    Toggle("Modbus TCP 从站服务", isOn: dirtyBinding(\.modbusServerEnabled))
                        .font(.system(size: 12, weight: .semibold))
                        .tint(AuboTheme.brandOrange)
                    Spacer()
                    Text("端口: \(store.configuration.modbusPort)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(AuboTheme.textSecondary)
                }
                .padding(8)
                .background(AuboTheme.canvasBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7))

                HStack {
                    Toggle("PROFINET 工业以太网协议", isOn: dirtyBinding(\.profinetEnabled))
                        .font(.system(size: 12, weight: .semibold))
                        .tint(AuboTheme.brandOrange)
                    if store.configuration.profinetEnabled {
                        TextField("站名", text: dirtyBinding(\.profinetStationName))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                            .frame(width: 150)
                    }
                }
                .padding(8)
                .background(AuboTheme.canvasBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7))

                HStack {
                    Toggle("EtherNet/IP 适配器", isOn: dirtyBinding(\.ethernetIPEnabled))
                        .font(.system(size: 12, weight: .semibold))
                        .tint(AuboTheme.brandOrange)
                }
                .padding(8)
                .background(AuboTheme.canvasBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
        }
    }

    private func numericRow(_ label: String, value: Binding<Double>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(AuboTheme.textSecondary)
            Spacer()
            TextField("", value: value, format: .number.precision(.fractionLength(1)))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .frame(width: 82)
                .keyboardType(.numbersAndPunctuation)
        }
    }

    private func dirtyBinding<T>(_ keyPath: WritableKeyPath<RobotConfiguration, T>) -> Binding<T> {
        Binding(
            get: { store.configuration[keyPath: keyPath] },
            set: { newValue in
                store.configuration[keyPath: keyPath] = newValue
                store.configuration.isDirty = true
            }
        )
    }
}
