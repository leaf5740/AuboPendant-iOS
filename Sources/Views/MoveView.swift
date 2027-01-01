import SwiftUI

struct MoveView: View {
    @EnvironmentObject private var store: AuboAppStore

    @State private var jointInputTexts: [String] = ["0.0", "-18.0", "82.0", "-14.0", "90.0", "0.0"]
    @State private var editingJointIndex: Int? = nil

    private let linearSteps: [Double] = [0.5, 1.0, 5.0, 10.0, 20.0]
    private let angularSteps: [Double] = [0.5, 1.0, 2.0, 5.0, 10.0]

    var body: some View {
        VStack(spacing: 8) {
            // Top Mode Strip: 基础模式 / 步进模式 / 拖动示教 + 机器人 / 外部轴
            topControlStrip

            // Main Move Workspace
            HStack(alignment: .top, spacing: 8) {
                // Left: 3D Preview + Orange Target Pose Readout + Freedrive Panel
                VStack(spacing: 8) {
                    sceneAndPoseCard
                }
                .frame(width: 248)

                // Right: Controls depending on Axis Group & Mode
                ScrollView(.vertical, showsIndicators: true) {
                    if store.moveAxisGroup == .external {
                        externalAxisControlCard
                    } else if store.moveControlMode == .freedrive {
                        freedriveControlCard
                    } else {
                        VStack(spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                positionControlCard
                                orientationControlCard
                            }
                            jointControlCard
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(8)
        .onAppear {
            syncJointTexts()
        }
        .onChange(of: store.snapshot.joints) { _, _ in
            if editingJointIndex == nil {
                syncJointTexts()
            }
        }
    }

    // MARK: - Top Control Strip

    private var topControlStrip: some View {
        HStack(spacing: 8) {
            // Mode Picker: 基础模式 / 步进模式 / 拖动示教
            HStack(spacing: 4) {
                ForEach(MoveControlMode.allCases) { mode in
                    let active = store.moveControlMode == mode
                    Button(mode.rawValue) {
                        store.moveControlMode = mode
                        if mode != .freedrive && store.snapshot.freedriveEnabled {
                            store.setFreedrive(false)
                        }
                    }
                    .font(.system(size: 11, weight: active ? .bold : .medium))
                    .foregroundColor(active ? .white : AuboTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(active ? AuboTheme.brandOrange : AuboTheme.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 18)

            // Axis Group: 机器人 / 外部轴
            HStack(spacing: 4) {
                ForEach(MoveAxisGroup.allCases) { group in
                    let active = store.moveAxisGroup == group
                    Button(group.rawValue) {
                        store.moveAxisGroup = group
                    }
                    .buttonStyle(AuboNeutralButtonStyle(isSelected: active))
                }
            }

            if store.moveAxisGroup == .robot && store.moveControlMode != .freedrive {
                Menu {
                    ForEach(CoordinateFrame.allCases) { frame in
                        Button(frame.rawValue) {
                            store.coordinateFrame = frame
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("坐标系:")
                            .font(.system(size: 10))
                            .foregroundColor(AuboTheme.textSecondary)
                        Text(store.coordinateFrame.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AuboTheme.brandOrange)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8))
                            .foregroundColor(AuboTheme.textSecondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(AuboTheme.softOrangeBg)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuboTheme.brandOrange.opacity(0.6), lineWidth: 1))
                }
            }

            if store.moveControlMode == .step {
                Menu {
                    ForEach(linearSteps, id: \.self) { step in
                        Button("平移步幅 \(String(format: "%.1f", step)) mm") {
                            store.linearStepMM = step
                        }
                    }
                    Divider()
                    ForEach(angularSteps, id: \.self) { step in
                        Button("角度步幅 \(String(format: "%.1f", step)) °") {
                            store.angularStepDeg = step
                        }
                    }
                } label: {
                    Text("步幅: \(String(format: "%.1f", store.linearStepMM))mm / \(String(format: "%.1f", store.angularStepDeg))°")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(AuboTheme.brandOrange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(AuboTheme.softOrangeBg)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }

            Spacer(minLength: 4)

            if !store.snapshot.robotMode.canMove {
                Button("未上电 · 点击上电") {
                    store.togglePower()
                }
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(AuboTheme.warningText)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(AuboTheme.warningBg)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(AuboTheme.warningBorder, lineWidth: 1))
                .buttonStyle(.plain)
            } else {
                Text(store.moveControlMode == .basic ? "长按运动 · 松开即停" : (store.moveControlMode == .step ? "单击步进移动" : "柔顺拖动示教"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(AuboTheme.textSecondary)
            }
        }
        .auboCard(padding: 7)
    }

    // MARK: - Left 3D Preview & Orange Target Pose Card

    private var sceneAndPoseCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            AuboCardHeader(
                title: "实时位姿与 3D 预览",
                icon: "cube.fill",
                trailing: AnyView(
                    Button("回 Home") {
                        store.resetRobotToHomePose()
                    }
                    .buttonStyle(AuboSecondaryButtonStyle())
                )
            )

            RobotArmSceneView(
                jointAnglesDeg: store.snapshot.joints.map(\.angleDeg),
                isPowered: store.snapshot.robotMode.isPowered
            )
            .frame(height: 148)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuboTheme.borderGray, lineWidth: 1))

            // Target Pose in Official Brand Orange Text
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("目标 / 当前位姿 (\(store.coordinateFrame.rawValue))")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(AuboTheme.textSecondary)
                    Spacer()
                    Text("TCP")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(AuboTheme.brandOrange)
                }

                let pose = store.targetPose
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    poseCell("X", String(format: "%.1f mm", pose.x))
                    poseCell("RX", String(format: "%.1f °", pose.rx))
                    poseCell("Y", String(format: "%.1f mm", pose.y))
                    poseCell("RY", String(format: "%.1f °", pose.ry))
                    poseCell("Z", String(format: "%.1f mm", pose.z))
                    poseCell("RZ", String(format: "%.1f °", pose.rz))
                }
            }
        }
        .auboCard(padding: 8)
    }

    private func poseCell(_ axis: String, _ value: String) -> some View {
        HStack {
            Text(axis)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(AuboTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(AuboTheme.brandOrange) // Official orange target pose text
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(AuboTheme.softOrangeBg.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    // MARK: - Position Control (X± / Y± / Z±)

    private var positionControlCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            AuboCardHeader(title: "位置控制 (mm)", icon: "arrow.up.and.down.and.arrow.left.and.right")

            VStack(spacing: 6) {
                cartesianAxisRow(axis: .x, negativeTitle: "X -", positiveTitle: "X +")
                cartesianAxisRow(axis: .y, negativeTitle: "Y -", positiveTitle: "Y +")
                cartesianAxisRow(axis: .z, negativeTitle: "Z -", positiveTitle: "Z +")
            }
        }
        .auboCard(padding: 8)
    }

    // MARK: - Orientation Control (RX± / RY± / RZ±)

    private var orientationControlCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            AuboCardHeader(title: "姿态控制 (°)", icon: "rotate.3d")

            VStack(spacing: 6) {
                cartesianAxisRow(axis: .rx, negativeTitle: "RX -", positiveTitle: "RX +")
                cartesianAxisRow(axis: .ry, negativeTitle: "RY -", positiveTitle: "RY +")
                cartesianAxisRow(axis: .rz, negativeTitle: "RZ -", positiveTitle: "RZ +")
            }
        }
        .auboCard(padding: 8)
    }

    private func cartesianAxisRow(axis: CartesianAxis, negativeTitle: String, positiveTitle: String) -> some View {
        let disabled = !store.snapshot.robotMode.canMove
        return HStack(spacing: 6) {
            HoldToJogButton(
                title: negativeTitle,
                controlMode: store.moveControlMode,
                isDisabled: disabled,
                onStartJog: { store.startJog(.cartesian(axis: axis, direction: -1, frame: store.coordinateFrame)) },
                onStopJog: { store.stopJog() },
                onStep: { store.stepMove(.cartesian(axis: axis, direction: -1, frame: store.coordinateFrame)) }
            )
            HoldToJogButton(
                title: positiveTitle,
                controlMode: store.moveControlMode,
                isDisabled: disabled,
                onStartJog: { store.startJog(.cartesian(axis: axis, direction: 1, frame: store.coordinateFrame)) },
                onStopJog: { store.stopJog() },
                onStep: { store.stepMove(.cartesian(axis: axis, direction: 1, frame: store.coordinateFrame)) }
            )
        }
    }

    // MARK: - Joint Control (J1–J6 ± Buttons + Numeric Input)

    private var jointControlCard: some View {
        let disabled = !store.snapshot.robotMode.canMove
        return VStack(alignment: .leading, spacing: 7) {
            AuboCardHeader(title: "关节控制 (J1–J6)", icon: "dial.medium.fill")

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                ForEach(0..<6, id: \.self) { index in
                    let joint = store.snapshot.joints[index]
                    HStack(spacing: 5) {
                        Text(joint.name)
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundColor(AuboTheme.textPrimary)
                            .frame(width: 24, alignment: .leading)

                        HoldToJogButton(
                            title: "-",
                            controlMode: store.moveControlMode,
                            isDisabled: disabled,
                            onStartJog: { store.startJog(.joint(index: index, direction: -1)) },
                            onStopJog: { store.stopJog() },
                            onStep: { store.stepMove(.joint(index: index, direction: -1)) }
                        )
                        .frame(width: 40)

                        TextField("0.0", text: Binding(
                            get: { jointInputTexts.indices.contains(index) ? jointInputTexts[index] : String(format: "%.1f", joint.angleDeg) },
                            set: { newValue in
                                editingJointIndex = index
                                if jointInputTexts.indices.contains(index) {
                                    jointInputTexts[index] = newValue
                                }
                            }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(AuboTheme.brandOrange)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 6)
                        .background(AuboTheme.canvasBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuboTheme.borderGray, lineWidth: 1))
                        .keyboardType(.numbersAndPunctuation)
                        .onSubmit {
                            editingJointIndex = nil
                            if let parsed = Double(jointInputTexts[index]) {
                                store.setJointValueDirectly(index: index, degrees: parsed)
                            } else {
                                syncJointTexts()
                            }
                        }

                        HoldToJogButton(
                            title: "+",
                            controlMode: store.moveControlMode,
                            isDisabled: disabled,
                            onStartJog: { store.startJog(.joint(index: index, direction: 1)) },
                            onStopJog: { store.stopJog() },
                            onStep: { store.stepMove(.joint(index: index, direction: 1)) }
                        )
                        .frame(width: 40)
                    }
                }
            }
        }
        .auboCard(padding: 8)
    }

    // MARK: - Freedrive Mode Card

    private var freedriveControlCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            AuboCardHeader(title: "拖动示教 (Freedrive)", icon: "hand.raised.fill")

            HStack(spacing: 12) {
                Button {
                    store.setFreedrive(!store.snapshot.freedriveEnabled)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: store.snapshot.freedriveEnabled ? "hand.raised.fill" : "hand.raised")
                        Text(store.snapshot.freedriveEnabled ? "关闭拖动示教" : "开启拖动示教")
                    }
                }
                .buttonStyle(AuboPrimaryCapsuleButtonStyle(isDisabled: !store.snapshot.robotMode.canMove))
                .disabled(!store.snapshot.robotMode.canMove)

                Text(store.snapshot.freedriveEnabled
                     ? "当前已进入柔顺拖动状态，可滑动下方关节滑块模拟手动拖动。"
                     : "点击开启后，末端进入零力矩柔顺模式，支持直接拖动记录路点。")
                    .font(.system(size: 11))
                    .foregroundColor(AuboTheme.textSecondary)
            }

            Divider()

            VStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { idx in
                    let joint = store.snapshot.joints[idx]
                    HStack(spacing: 8) {
                        Text(joint.name)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(AuboTheme.brandOrange)
                            .frame(width: 24)
                        Slider(
                            value: Binding(
                                get: { store.snapshot.joints[idx].angleDeg },
                                set: { newVal in
                                    if store.snapshot.freedriveEnabled {
                                        store.setJointValueDirectly(index: idx, degrees: newVal)
                                    }
                                }
                            ),
                            in: joint.minDeg...joint.maxDeg
                        )
                        .tint(AuboTheme.brandOrange)
                        .disabled(!store.snapshot.freedriveEnabled)

                        Text(String(format: "%6.1f°", joint.angleDeg))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(AuboTheme.textPrimary)
                            .frame(width: 54, alignment: .trailing)
                    }
                }
            }
        }
        .auboCard(padding: 10)
    }

    // MARK: - External Axis Control Card

    private var externalAxisControlCard: some View {
        let disabled = !store.snapshot.robotMode.canMove
        return VStack(alignment: .leading, spacing: 10) {
            AuboCardHeader(title: "外部轴控制", icon: "arrow.left.and.right.square")

            ForEach(Array(store.snapshot.externalAxes.enumerated()), id: \.element.id) { index, axis in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(axis.name)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(AuboTheme.textPrimary)
                        Text("量程: \(Int(axis.minVal)) ~ \(Int(axis.maxVal)) \(axis.unit)")
                            .font(.system(size: 10))
                            .foregroundColor(AuboTheme.textSecondary)
                    }
                    .frame(width: 120, alignment: .leading)

                    HoldToJogButton(
                        title: "\(axis.name.prefix(2)) -",
                        controlMode: store.moveControlMode,
                        isDisabled: disabled,
                        onStartJog: { store.startJog(.externalAxis(index: index, direction: -1)) },
                        onStopJog: { store.stopJog() },
                        onStep: { store.stepMove(.externalAxis(index: index, direction: -1)) }
                    )
                    .frame(width: 72)

                    Text(String(format: "%.1f %@", axis.position, axis.unit))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(AuboTheme.brandOrange)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(AuboTheme.softOrangeBg)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    HoldToJogButton(
                        title: "\(axis.name.prefix(2)) +",
                        controlMode: store.moveControlMode,
                        isDisabled: disabled,
                        onStartJog: { store.startJog(.externalAxis(index: index, direction: 1)) },
                        onStopJog: { store.stopJog() },
                        onStep: { store.stepMove(.externalAxis(index: index, direction: 1)) }
                    )
                    .frame(width: 72)
                }
                .padding(8)
                .background(AuboTheme.surfaceSubtle)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuboTheme.borderGray, lineWidth: 1))
            }
        }
        .auboCard(padding: 10)
    }

    private func syncJointTexts() {
        jointInputTexts = store.snapshot.joints.map { String(format: "%.1f", $0.angleDeg) }
    }
}
