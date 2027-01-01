import SwiftUI

struct ProgrammingView: View {
    @EnvironmentObject private var store: AuboAppStore

    @State private var selectedNodeCategory: ProgramNodeCategory = .basic
    @State private var infoTab: Int = 0 // 0: 命令, 1: 图形, 2: 变量, 3: 跟踪
    @State private var newVarName: String = ""
    @State private var newVarValue: String = "0"

    private var selectedNodeIndex: Int? {
        guard let id = store.selectedProgramNodeId else { return nil }
        return store.programNodes.firstIndex(where: { $0.id == id })
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // Left Card: Program Nodes Palette (基础 / 高级 / 模板)
            programNodesPaletteCard
                .frame(width: 170)

            // Center Card: Program Tree Editor (yellow highlight for unready nodes)
            programEditorCard
                .frame(maxWidth: .infinity)

            // Right Card: Program Info (命令 / 图形 / 变量 / 跟踪)
            programInfoCard
                .frame(maxWidth: .infinity)
        }
        .padding(8)
    }

    // MARK: - 1. Program Nodes Card

    private var programNodesPaletteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            AuboCardHeader(title: "程序节点", icon: "plus.square.on.square")

            // Category switcher: 基础 / 高级 / 模板
            HStack(spacing: 4) {
                ForEach(ProgramNodeCategory.allCases) { category in
                    let active = selectedNodeCategory == category
                    Button(category.rawValue) {
                        selectedNodeCategory = category
                    }
                    .font(.system(size: 10.5, weight: active ? .bold : .medium))
                    .foregroundColor(active ? .white : AuboTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(active ? AuboTheme.brandOrange : AuboTheme.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .buttonStyle(.plain)
                }
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 5) {
                    ForEach(ProgramNodeKind.allCases.filter { $0.category == selectedNodeCategory }) { kind in
                        Button {
                            store.addProgramNode(kind: kind)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: kind.iconName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AuboTheme.brandOrange)
                                    .frame(width: 16)
                                Text(kind.shortName)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(AuboTheme.textPrimary)
                                Spacer()
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(AuboTheme.brandOrange)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                            .background(AuboTheme.surfaceSubtle)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(AuboTheme.borderGray, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .auboCard()
    }

    // MARK: - 2. Program Editor Card

    private var programEditorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            AuboCardHeader(
                title: "程序编辑",
                icon: "list.bullet.indent",
                trailing: AnyView(
                    Text(store.loadedProgramName)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(AuboTheme.textSecondary)
                        .lineLimit(1)
                )
            )

            // Editor mini toolbar
            HStack(spacing: 5) {
                editorActionChip(icon: "arrow.up", label: "上移") {
                    store.moveSelectedProgramNode(offset: -1)
                }
                editorActionChip(icon: "arrow.down", label: "下移") {
                    store.moveSelectedProgramNode(offset: 1)
                }
                editorActionChip(icon: "eye.slash", label: "抑制") {
                    if let idx = selectedNodeIndex {
                        store.programNodes[idx].isSuppressed.toggle()
                    }
                }
                editorActionChip(icon: "trash", label: "删除", isDestructive: true) {
                    store.deleteSelectedProgramNode()
                }
                Spacer()
            }

            // Program Tree List
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 4) {
                    ForEach(Array(store.programNodes.enumerated()), id: \.element.id) { index, node in
                        programTreeRow(index: index, node: node)
                    }
                }
            }
        }
        .auboCard()
    }

    private func programTreeRow(index: Int, node: ProgramNode) -> some View {
        let isSelected = store.selectedProgramNodeId == node.id
        let isExecuting = store.snapshot.activeProgramLineIndex == index
        let bgColor: Color = {
            if !node.isReady { return AuboTheme.warningBg }
            if isSelected { return AuboTheme.softOrangeBg }
            return AuboTheme.surfaceSubtle
        }()
        let borderColor: Color = {
            if isExecuting { return AuboTheme.successGreen }
            if isSelected { return AuboTheme.brandOrange }
            if !node.isReady { return AuboTheme.warningBorder }
            return AuboTheme.borderGray
        }()

        return Button {
            store.selectedProgramNodeId = node.id
        } label: {
            HStack(spacing: 6) {
                Text(String(format: "%02d", index + 1))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(AuboTheme.textMuted)
                    .frame(width: 18)

                if isExecuting {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9))
                        .foregroundColor(AuboTheme.successGreen)
                }

                Image(systemName: node.isReady ? node.kind.iconName : "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(node.isReady ? AuboTheme.brandOrange : AuboTheme.warningBorder)
                    .padding(.leading, CGFloat(node.indentLevel * 12))

                VStack(alignment: .leading, spacing: 1) {
                    Text(node.title)
                        .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
                        .foregroundColor(node.isSuppressed ? AuboTheme.textMuted : AuboTheme.textPrimary)
                        .strikethrough(node.isSuppressed)
                        .lineLimit(1)
                    Text(node.summaryText)
                        .font(.system(size: 9.5))
                        .foregroundColor(node.isReady ? AuboTheme.textSecondary : AuboTheme.warningText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if !node.isReady {
                    Text("未就绪")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(AuboTheme.warningText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.75))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .background(bgColor)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(borderColor, lineWidth: (isSelected || isExecuting) ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func editorActionChip(icon: String, label: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(isDestructive ? AuboTheme.dangerRed : AuboTheme.textPrimary)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(AuboTheme.canvasBackground)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(AuboTheme.borderGray, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Program Info Card (命令 / 图形 / 变量 / 跟踪)

    private var programInfoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            AuboCardHeader(title: "程序信息", icon: "doc.plaintext")

            HStack(spacing: 4) {
                let tabs = ["命令", "图形", "变量", "跟踪"]
                ForEach(tabs.indices, id: \.self) { idx in
                    let active = infoTab == idx
                    Button(tabs[idx]) {
                        infoTab = idx
                    }
                    .font(.system(size: 11, weight: active ? .bold : .medium))
                    .foregroundColor(active ? .white : AuboTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(active ? AuboTheme.brandOrange : AuboTheme.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Group {
                switch infoTab {
                case 0: commandInspectorTab
                case 1: graphicsTab
                case 2: programVariablesTab
                default: traceTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .auboCard()
    }

    private var commandInspectorTab: some View {
        ScrollView(.vertical, showsIndicators: true) {
            if let idx = selectedNodeIndex {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(store.programNodes[idx].kind.rawValue)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(AuboTheme.brandOrange)
                        Spacer()
                        Toggle("节点就绪", isOn: $store.programNodes[idx].isReady)
                            .labelsHidden()
                            .tint(AuboTheme.brandOrange)
                        Text(store.programNodes[idx].isReady ? "已就绪" : "未就绪")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(store.programNodes[idx].isReady ? AuboTheme.successGreen : AuboTheme.warningText)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("节点名称")
                            .font(.system(size: 10))
                            .foregroundColor(AuboTheme.textSecondary)
                        TextField("节点标题", text: $store.programNodes[idx].title)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }

                    switch store.programNodes[idx].kind {
                    case .moveJ, .moveL:
                        Stepper("关节/直线速度: \(store.programNodes[idx].moveSpeedPercent)%", value: $store.programNodes[idx].moveSpeedPercent, in: 5...100, step: 5)
                            .font(.system(size: 11.5))
                        Stepper("交融半径: \(String(format: "%.0f", store.programNodes[idx].blendRadiusMM)) mm", value: $store.programNodes[idx].blendRadiusMM, in: 0...100, step: 5)
                            .font(.system(size: 11.5))

                    case .waypoint:
                        VStack(alignment: .leading, spacing: 6) {
                            Text("目标路点关节角 (J1–J6)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(AuboTheme.textSecondary)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                                ForEach(0..<6, id: \.self) { j in
                                    Text(String(format: "J%d: %.1f°", j + 1, store.programNodes[idx].waypointJoints[j]))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .padding(5)
                                        .frame(maxWidth: .infinity)
                                        .background(AuboTheme.canvasBackground)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                            }
                            HStack(spacing: 6) {
                                Button("设当前位姿 (就绪)") {
                                    store.teachCurrentPoseToSelectedNode()
                                }
                                .buttonStyle(AuboPrimaryCapsuleButtonStyle())

                                Button("移动到此路点") {
                                    store.moveToJointTargets(store.programNodes[idx].waypointJoints)
                                }
                                .buttonStyle(AuboSecondaryButtonStyle())
                            }
                        }

                    case .wait:
                        Stepper("等待时间: \(String(format: "%.1f", store.programNodes[idx].waitSeconds)) s", value: $store.programNodes[idx].waitSeconds, in: 0.1...30.0, step: 0.5)
                            .font(.system(size: 11.5))

                    case .setDO, .condition:
                        Stepper("数字端口编号: \(String(format: "%02d", store.programNodes[idx].ioPort))", value: $store.programNodes[idx].ioPort, in: 0...15)
                            .font(.system(size: 11.5))
                        Toggle("目标电平: \(store.programNodes[idx].ioValue ? "HIGH (1)" : "LOW (0)")", isOn: $store.programNodes[idx].ioValue)
                            .font(.system(size: 11.5))
                            .tint(AuboTheme.brandOrange)

                    case .loop:
                        Stepper("循环次数: \(store.programNodes[idx].loopCount) 次", value: $store.programNodes[idx].loopCount, in: 1...999)
                            .font(.system(size: 11.5))

                    default:
                        VStack(alignment: .leading, spacing: 6) {
                            Text("参数备注")
                                .font(.system(size: 10))
                                .foregroundColor(AuboTheme.textSecondary)
                            TextField("输入参数说明...", text: $store.programNodes[idx].comment)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))
                            if !store.programNodes[idx].isReady {
                                Button("确认参数并设为就绪") {
                                    store.programNodes[idx].isReady = true
                                }
                                .buttonStyle(AuboPrimaryCapsuleButtonStyle())
                            }
                        }
                    }
                }
            } else {
                Text("请在中间程序树中选择一个节点进行编辑。")
                    .font(.system(size: 12))
                    .foregroundColor(AuboTheme.textSecondary)
            }
        }
    }

    private var graphicsTab: some View {
        VStack(spacing: 6) {
            RobotArmSceneView(
                jointAnglesDeg: store.snapshot.joints.map(\.angleDeg),
                isPowered: store.snapshot.robotMode.isPowered
            )
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuboTheme.borderGray, lineWidth: 1))

            let p = store.snapshot.tcpPose
            HStack {
                Text(String(format: "X:%.1f Y:%.1f Z:%.1f", p.x, p.y, p.z))
                Spacer()
                Text(String(format: "RX:%.1f RY:%.1f RZ:%.1f", p.rx, p.ry, p.rz))
            }
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundColor(AuboTheme.brandOrange)
        }
    }

    private var programVariablesTab: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                TextField("新变量名", text: $newVarName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                TextField("初值", text: $newVarValue)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .frame(width: 60)
                Button("添加") {
                    store.addVariable(name: newVarName, typeName: "Double", value: newVarValue, scope: "程序")
                    newVarName = ""
                }
                .buttonStyle(AuboSecondaryButtonStyle())
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 4) {
                    ForEach(store.variables) { v in
                        HStack {
                            Text(v.name)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            Spacer()
                            Text(v.value)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(AuboTheme.brandOrange)
                        }
                        .padding(6)
                        .background(AuboTheme.canvasBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
        }
    }

    private var traceTab: some View {
        let unreadyCount = store.programNodes.filter { !$0.isReady }.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                traceBadge("状态", store.snapshot.programState.rawValue, AuboTheme.brandOrange)
                traceBadge("总节点", "\(store.programNodes.count)", AuboTheme.textPrimary)
                traceBadge("未就绪", "\(unreadyCount)", unreadyCount > 0 ? AuboTheme.warningBorder : AuboTheme.successGreen)
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(store.logs.prefix(15)) { entry in
                        Text("[\(entry.source)] \(entry.message)")
                            .font(.system(size: 10.5))
                            .foregroundColor(AuboTheme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(5)
                            .background(AuboTheme.canvasBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
        }
    }

    private func traceBadge(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundColor(AuboTheme.textSecondary)
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(AuboTheme.canvasBackground)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
