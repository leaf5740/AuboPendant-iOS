import SwiftUI

struct TopStatusBarView: View {
    @EnvironmentObject private var store: AuboAppStore

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    var body: some View {
        HStack(spacing: 8) {
            // Left & center scrollable group so narrower iPhones never truncate status badges
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // 1. Robot Arm Name Dropdown (All 22 official AUBO models grouped by series)
                    Menu {
                        ForEach(RobotSeries.allCases) { series in
                            Section(series.rawValue) {
                                ForEach(RobotArmModel.models(in: series)) { model in
                                    Button {
                                        store.selectedRobotModel = model
                                        store.showToast("\(model.rawValue) · \(Int(model.payloadKg))kg / \(model.reachMM)mm (\(model.supportedSystemsLabel))")
                                    } label: {
                                        Label(
                                            "\(model.rawValue) (\(Int(model.payloadKg))kg · \(model.reachMM)mm · \(model.supportedSystemsLabel))",
                                            systemImage: store.selectedRobotModel == model ? "checkmark" : "cpu"
                                        )
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "cpu.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AuboTheme.brandOrange)
                            Text(store.selectedRobotModel.rawValue)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(AuboTheme.textPrimary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(AuboTheme.textSecondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(AuboTheme.canvasBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(AuboTheme.borderGray, lineWidth: 1)
                        )
                    }

                    // 2. Controller System Switch: 仿真 / ARCS 新系统 (9012) / AuboPE 旧系统 (8899)
                    Menu {
                        ForEach(ControllerSystemType.allCases) { sys in
                            Button {
                                store.selectControllerSystem(sys)
                            } label: {
                                Label(sys.rawValue, systemImage: store.controllerSystem == sys ? "checkmark" : "server.rack")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(systemBadgeColor(store.controllerSystem))
                                .frame(width: 7, height: 7)
                            Text(store.controllerSystem.shortLabel)
                                .font(.system(size: 11, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        .foregroundColor(systemBadgeColor(store.controllerSystem))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(systemBadgeColor(store.controllerSystem).opacity(0.12))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(systemBadgeColor(store.controllerSystem).opacity(0.55), lineWidth: 1)
                        )
                    }

                    // 3. Operation Mode Dropdown
                    Menu {
                        ForEach(OperationMode.allCases) { mode in
                            Button {
                                store.setOperationMode(mode)
                            } label: {
                                Label(mode.rawValue, systemImage: store.snapshot.operationMode == mode ? "checkmark" : "circle")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("模式:")
                                .font(.system(size: 10))
                                .foregroundColor(AuboTheme.textSecondary)
                            Text(store.snapshot.operationMode.rawValue)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(AuboTheme.textPrimary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(AuboTheme.textSecondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(AuboTheme.surfaceSubtle)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(AuboTheme.borderGray, lineWidth: 1)
                        )
                    }

                    // 4. Robot Mode Status
                    statusPill(
                        label: "机器人",
                        value: store.snapshot.robotMode.rawValue,
                        dotColor: robotModeColor(store.snapshot.robotMode),
                        bgColor: robotModeColor(store.snapshot.robotMode).opacity(0.11)
                    )

                    // 5. Safety Mode Status
                    statusPill(
                        label: "安全",
                        value: store.snapshot.safetyMode.rawValue,
                        dotColor: store.snapshot.safetyMode == .normal ? AuboTheme.successGreen : AuboTheme.warningBorder,
                        bgColor: store.snapshot.safetyMode == .normal ? AuboTheme.successBg : AuboTheme.warningBg
                    )

                    // 6. Controller Date & Time
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 10))
                            .foregroundColor(AuboTheme.textSecondary)
                        Text(Self.timeFormatter.string(from: store.controllerTime))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(AuboTheme.textPrimary)
                    }
                    .padding(.horizontal, 6)
                }
            }

            // 7. Prominent Stop Button (always visible on the far right)
            Button {
                store.triggerEmergencySoftStop()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("停止")
                            .font(.system(size: 11, weight: .bold))
                        Text("非物理急停")
                            .font(.system(size: 7, weight: .medium))
                            .opacity(0.92)
                    }
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(AuboTheme.dangerRed)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .shadow(color: AuboTheme.dangerRed.opacity(0.28), radius: 3, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("停止机器人并断电，不可替代物理急停")
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(AuboTheme.surfaceWhite)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AuboTheme.borderGray)
                .frame(height: 1)
        }
    }

    private func statusPill(label: String, value: String, dotColor: Color, bgColor: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text("\(label):")
                .font(.system(size: 10))
                .foregroundColor(AuboTheme.textSecondary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(AuboTheme.textPrimary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(bgColor)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func systemBadgeColor(_ sys: ControllerSystemType) -> Color {
        switch sys {
        case .simulation: return AuboTheme.simulationBlue
        case .arcs: return AuboTheme.brandOrange
        case .peLegacy: return AuboTheme.warningText
        }
    }

    private func robotModeColor(_ mode: RobotMode) -> Color {
        switch mode {
        case .powerOff: return AuboTheme.textMuted
        case .poweringOn: return AuboTheme.warningBorder
        case .poweredOn, .brakeReleased: return AuboTheme.brandOrange
        case .idle: return AuboTheme.successGreen
        case .running: return AuboTheme.simulationBlue
        }
    }
}
