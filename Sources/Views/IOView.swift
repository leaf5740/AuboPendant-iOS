import SwiftUI

enum IOSubTab: String, CaseIterable, Identifiable {
    case robot = "机器人"
    case linkage = "联动 I/O"
    case modbus = "Modbus"

    var id: String { rawValue }
}

struct IOView: View {
    @EnvironmentObject private var store: AuboAppStore

    @State private var selectedTab: IOSubTab = .robot
    @State private var newSignalName: String = ""
    @State private var newSignalType: String = "Coil (0x)"
    @State private var newSignalAddress: String = "105"

    var body: some View {
        VStack(spacing: 8) {
            // Sub-tab bar
            HStack(spacing: 6) {
                ForEach(IOSubTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button(tab.rawValue) {
                        selectedTab = tab
                    }
                    .font(.system(size: 12, weight: active ? .bold : .medium))
                    .foregroundColor(active ? .white : AuboTheme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(active ? AuboTheme.brandOrange : AuboTheme.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("I/O 电流: \(String(format: "%.2f A", store.snapshot.metrics.ioCurrentA))  |  工具电流: \(String(format: "%.0f mA", store.snapshot.metrics.toolCurrentMA))")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundColor(AuboTheme.textSecondary)
            }
            .auboCard(padding: 8)

            ScrollView(.vertical, showsIndicators: true) {
                switch selectedTab {
                case .robot: robotIOTab
                case .linkage: linkageIOTab
                case .modbus: modbusTab
                }
            }
        }
        .padding(8)
    }

    // MARK: - 1. Robot I/O Tab (Digital, Analog, Tool I/O)

    private var robotIOTab: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                // Digital Inputs (DI 0-15)
                VStack(alignment: .leading, spacing: 8) {
                    AuboCardHeader(title: "数字输入 (DI 00–15)", icon: "arrow.down.circle.fill")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                        ForEach(0..<16, id: \.self) { idx in
                            let high = store.snapshot.ioState.digitalInputs[idx]
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(high ? AuboTheme.successGreen : AuboTheme.borderGray)
                                    .frame(width: 8, height: 8)
                                Text(String(format: "DI%02d", idx))
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(AuboTheme.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(high ? AuboTheme.successBg : AuboTheme.canvasBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                }
                .auboCard(padding: 9)

                // Digital Outputs (DO 0-15)
                VStack(alignment: .leading, spacing: 8) {
                    AuboCardHeader(title: "数字输出 (DO 00–15)", icon: "arrow.up.circle.fill")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                        ForEach(0..<16, id: \.self) { idx in
                            let high = store.snapshot.ioState.digitalOutputs[idx]
                            Button {
                                store.toggleDigitalOutput(index: idx)
                            } label: {
                                Text(String(format: "DO%02d", idx))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(high ? .white : AuboTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(high ? AuboTheme.brandOrange : AuboTheme.canvasBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(high ? AuboTheme.brandOrangeDark : AuboTheme.borderGray, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .auboCard(padding: 9)
            }

            HStack(alignment: .top, spacing: 8) {
                // Analog I/O (AI 0-3, AO 0-3)
                VStack(alignment: .leading, spacing: 8) {
                    AuboCardHeader(title: "模拟量 I/O (AI / AO)", icon: "waveform")

                    VStack(spacing: 5) {
                        ForEach(0..<4, id: \.self) { idx in
                            HStack(spacing: 8) {
                                Text("AI_\(idx)")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .frame(width: 34, alignment: .leading)
                                ProgressView(value: store.snapshot.ioState.analogInputs[idx], total: 10.0)
                                    .tint(AuboTheme.simulationBlue)
                                Text(String(format: "%.2f V", store.snapshot.ioState.analogInputs[idx]))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .frame(width: 48, alignment: .trailing)
                            }
                        }
                    }

                    Divider()

                    VStack(spacing: 5) {
                        ForEach(0..<4, id: \.self) { idx in
                            HStack(spacing: 8) {
                                Text("AO_\(idx)")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(AuboTheme.brandOrange)
                                    .frame(width: 34, alignment: .leading)
                                Slider(
                                    value: Binding(
                                        get: { store.snapshot.ioState.analogOutputs[idx] },
                                        set: { store.setAnalogOutput(index: idx, value: $0) }
                                    ),
                                    in: 0...10
                                )
                                .tint(AuboTheme.brandOrange)
                                Text(String(format: "%.2f V", store.snapshot.ioState.analogOutputs[idx]))
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .frame(width: 48, alignment: .trailing)
                            }
                        }
                    }
                }
                .auboCard(padding: 9)

                // Tool I/O
                VStack(alignment: .leading, spacing: 8) {
                    AuboCardHeader(title: "工具 I/O (Tool)", icon: "wrench.adjustable.fill")

                    HStack {
                        Text("工具供电电压")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(AuboTheme.textSecondary)
                        Spacer()
                        ForEach([0, 12, 24], id: \.self) { volt in
                            Button("\(volt)V") {
                                store.setToolVoltage(volt)
                            }
                            .buttonStyle(AuboNeutralButtonStyle(isSelected: store.snapshot.ioState.toolVoltage == volt))
                        }
                    }

                    HStack(spacing: 6) {
                        Text("Tool DI")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AuboTheme.textSecondary)
                            .frame(width: 50, alignment: .leading)
                        ForEach(0..<4, id: \.self) { idx in
                            let high = store.snapshot.ioState.toolDigitalInputs[idx]
                            Text("TDI\(idx)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(high ? AuboTheme.successGreen : AuboTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(high ? AuboTheme.successBg : AuboTheme.canvasBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }

                    HStack(spacing: 6) {
                        Text("Tool DO")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AuboTheme.textSecondary)
                            .frame(width: 50, alignment: .leading)
                        ForEach(0..<4, id: \.self) { idx in
                            let high = store.snapshot.ioState.toolDigitalOutputs[idx]
                            Button {
                                store.toggleToolDigitalOutput(index: idx)
                            } label: {
                                Text("TDO\(idx)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(high ? .white : AuboTheme.brandOrange)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(high ? AuboTheme.brandOrange : AuboTheme.softOrangeBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(AuboTheme.brandOrange, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider()

                    HStack(spacing: 10) {
                        ForEach(0..<2, id: \.self) { idx in
                            HStack {
                                Text("Tool_AI_\(idx)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(AuboTheme.textSecondary)
                                Spacer()
                                Text(String(format: "%.2f V", store.snapshot.ioState.toolAnalogInputs[idx]))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(AuboTheme.textPrimary)
                            }
                            .padding(6)
                            .background(AuboTheme.canvasBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
                .auboCard(padding: 9)
            }
        }
    }

    // MARK: - 2. Linkage I/O Tab

    private var linkageIOTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            AuboCardHeader(title: "联动 I/O 映射配置", icon: "link.circle.fill")

            ForEach($store.linkageMappings) { $mapping in
                HStack(spacing: 10) {
                    Text(mapping.direction)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(mapping.direction == "DI" ? AuboTheme.simulationBlue : AuboTheme.brandOrange)
                        .clipShape(Capsule())

                    Text(mapping.pinName)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .frame(width: 56, alignment: .leading)

                    Text(mapping.functionName)
                        .font(.system(size: 12))
                        .foregroundColor(AuboTheme.textPrimary)

                    Spacer()

                    Toggle("", isOn: $mapping.enabled)
                        .labelsHidden()
                        .tint(AuboTheme.brandOrange)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AuboTheme.canvasBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
        }
        .auboCard(padding: 10)
    }

    // MARK: - 3. Modbus Tab

    private var modbusTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            AuboCardHeader(title: "Modbus TCP 客户端信号表", icon: "server.rack")

            // Add new Modbus signal bar
            HStack(spacing: 6) {
                TextField("信号名称", text: $newSignalName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                Picker("", selection: $newSignalType) {
                    Text("Coil (0x)").tag("Coil (0x)")
                    Text("Holding Reg (4x)").tag("Holding Reg (4x)")
                    Text("Discrete In (1x)").tag("Discrete In (1x)")
                    Text("Input Reg (3x)").tag("Input Reg (3x)")
                }
                .tint(AuboTheme.brandOrange)
                TextField("地址", text: $newSignalAddress)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 66)
                    .keyboardType(.numberPad)
                Button("添加信号") {
                    let trimmed = newSignalName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    store.addModbusSignal(name: trimmed, type: newSignalType, address: Int(newSignalAddress) ?? 100)
                    newSignalName = ""
                }
                .buttonStyle(AuboSecondaryButtonStyle())
            }

            ForEach($store.modbusSignals) { $sig in
                HStack(spacing: 8) {
                    Circle()
                        .fill(sig.connected ? AuboTheme.successGreen : AuboTheme.dangerRed)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(sig.name)
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        Text("\(sig.ipAddress):\(sig.port)  Slave \(sig.slaveId) · \(sig.signalType) · Addr \(sig.address)")
                            .font(.system(size: 9.5))
                            .foregroundColor(AuboTheme.textSecondary)
                    }
                    Spacer()

                    if sig.signalType.contains("Coil") {
                        Button(sig.value == 0 ? "OFF (0)" : "ON (1)") {
                            sig.value = sig.value == 0 ? 1 : 0
                        }
                        .buttonStyle(AuboNeutralButtonStyle(isSelected: sig.value != 0))
                    } else {
                        HStack(spacing: 6) {
                            Button("-") { sig.value = max(0, sig.value - 1) }
                                .buttonStyle(AuboNeutralButtonStyle())
                            Text("\(sig.value)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(AuboTheme.brandOrange)
                                .frame(minWidth: 42)
                            Button("+") { sig.value += 1 }
                                .buttonStyle(AuboNeutralButtonStyle())
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AuboTheme.canvasBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
        }
        .auboCard(padding: 10)
    }
}
