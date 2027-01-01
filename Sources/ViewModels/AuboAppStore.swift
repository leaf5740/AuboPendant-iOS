import Foundation
import SwiftUI

enum SystemModalSheet: String, Identifiable {
    case settings = "系统设置"
    case about = "关于 AUBO Studio"
    case logout = "登出确认"
    case shutdown = "关机确认"

    var id: String { rawValue }
}

@MainActor
final class AuboAppStore: ObservableObject {
    // Navigation & Global Shell
    @Published var selectedTab: PrimaryTab = .home
    @Published var selectedRobotModel: RobotArmModel = .auboI5
    @Published var controllerSystem: ControllerSystemType = .simulation
    @Published var controllerTime: Date = Date()
    @Published var isScreenLocked: Bool = false
    @Published var activeSystemSheet: SystemModalSheet?
    @Published var showSpeedPopover: Bool = false
    @Published var showEmergencyStopNotice: Bool = false
    @Published var toastMessage: String?

    // Connection Form
    @Published var hostAddress: String = "127.0.0.1"
    @Published var portText: String = "30000"

    // Live Snapshot from active RobotTransport
    @Published var snapshot: RobotSnapshot

    // Move Page State
    @Published var moveControlMode: MoveControlMode = .basic
    @Published var moveAxisGroup: MoveAxisGroup = .robot
    @Published var coordinateFrame: CoordinateFrame = .base
    @Published var linearStepMM: Double = 5.0
    @Published var angularStepDeg: Double = 2.0
    @Published var targetPose: CartesianPose

    // Programming State
    @Published var loadedProgramName: String = "demo_pick_place.aubo"
    @Published var availablePrograms: [String] = [
        "demo_pick_place.aubo",
        "palletize_3x3.aubo",
        "screw_fastening.aubo",
        "welding_path_01.aubo"
    ]
    @Published var programNodes: [ProgramNode] = []
    @Published var selectedProgramNodeId: UUID?

    // Configuration State
    @Published var configuration: RobotConfiguration = RobotConfiguration()
    @Published var availableConfigs: [String] = [
        "default.config",
        "gripper_2f85.config",
        "suction_cup_v2.config"
    ]

    // Variables, Logs, I/O Extras
    @Published var variables: [RobotVariable] = []
    @Published var logs: [RobotLogEntry] = []
    @Published var linkageMappings: [LinkageIOMapping] = []
    @Published var modbusSignals: [ModbusSignal] = []

    // Transports
    private let mockTransport = MockRobotTransport()
    private let arcsTransport = ArcsTransport()
    private let peLegacyTransport = PeLegacyTransport()
    private var activeTransport: RobotTransport
    private var clockTimer: Timer?
    private var toastTask: Task<Void, Never>?

    init() {
        self.activeTransport = mockTransport
        let initial = mockTransport.readState()
        self.snapshot = initial
        self.targetPose = initial.tcpPose

        seedInitialData()
        bindTransport(mockTransport)
        startClock()

        // Default to simulation transport connected so user can inspect telemetry immediately
        connectController()
    }

    // MARK: - Transport Switching & Connection

    func toggleSimulationMode(_ enabled: Bool) {
        selectControllerSystem(enabled ? .simulation : .arcs)
    }

    func selectControllerSystem(_ system: ControllerSystemType) {
        guard system != controllerSystem else { return }
        activeTransport.disconnect()
        activeTransport.onSnapshot = nil
        activeTransport.onLog = nil

        controllerSystem = system
        switch system {
        case .simulation:
            activeTransport = mockTransport
            portText = "30000"
        case .arcs:
            activeTransport = arcsTransport
            portText = "9012"
        case .peLegacy:
            activeTransport = peLegacyTransport
            portText = "8899"
        }

        bindTransport(activeTransport)
        snapshot = activeTransport.readState()
        snapshot.isSimulation = (system == .simulation)
        targetPose = snapshot.tcpPose

        appendLog(
            RobotLogEntry(
                level: .info,
                source: "System",
                message: "控制系统已切换为【\(system.rawValue)】"
            )
        )
        showToast("已切换至 \(system.rawValue)")
    }

    func connectToDiscoveredController(ip: String, system: ControllerSystemType = .arcs) {
        hostAddress = ip
        selectControllerSystem(system)
        portText = "\(system.defaultPort)"
        connectController()
    }

    func connectController() {
        let trimmedHost = hostAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = trimmedHost.isEmpty ? "127.0.0.1" : trimmedHost
        let port = Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? controllerSystem.defaultPort
        if controllerSystem != .simulation {
            SavedControllerStore.shared.recordConnection(ip: host, port: port, systemType: controllerSystem)
        }
        activeTransport.connect(host: host, port: port)
    }

    func disconnectController() {
        activeTransport.disconnect()
    }

    // MARK: - Power & Emergency Stop

    func togglePower() {
        if snapshot.robotMode.isPowered {
            activeTransport.powerOff()
        } else {
            activeTransport.powerOn()
        }
    }

    func triggerEmergencySoftStop() {
        activeTransport.emergencySoftStop()
        showEmergencyStopNotice = true
        showToast("已执行软件停止并断电（不可替代物理急停）")
    }

    // MARK: - Speed & Operation Mode

    func setSpeedPercent(_ percent: Int) {
        activeTransport.setSpeedPercent(percent)
    }

    func setOperationMode(_ mode: OperationMode) {
        activeTransport.setOperationMode(mode)
    }

    func setFreedrive(_ enabled: Bool) {
        activeTransport.setFreedrive(enabled)
    }

    // MARK: - Motion Control

    func startJog(_ command: JogCommand) {
        guard snapshot.robotMode.canMove else {
            showToast("请先在主页点击「上电 / Power on」")
            activeTransport.startJog(command)
            return
        }
        activeTransport.startJog(command)
    }

    func stopJog() {
        activeTransport.stopJog()
        targetPose = snapshot.tcpPose
    }

    /// Invoked automatically when iOS transitions the app to inactive/background (phone call, lock, swipe home).
    func emergencyStopJogOnBackground() {
        activeTransport.stopJog()
    }

    func stepMove(_ command: JogCommand) {
        guard snapshot.robotMode.canMove else {
            showToast("请先在主页点击「上电 / Power on」")
            return
        }
        activeTransport.stepMove(command, linearStepMM: linearStepMM, angularStepDeg: angularStepDeg)
        targetPose = snapshot.tcpPose
    }

    func moveToJointTargets(_ targetsDeg: [Double]) {
        guard snapshot.robotMode.canMove else {
            showToast("请先在主页点击「上电 / Power on」")
            return
        }
        targetPose = RobotKinematics.forwardKinematics(jointAnglesDeg: targetsDeg)
        activeTransport.moveToJointTargets(targetsDeg)
    }

    func setJointValueDirectly(index: Int, degrees: Double) {
        var targets = snapshot.joints.map(\.angleDeg)
        guard targets.indices.contains(index) else { return }
        targets[index] = degrees
        moveToJointTargets(targets)
    }

    func resetRobotToHomePose() {
        moveToJointTargets([0.0, -18.0, 82.0, -14.0, 90.0, 0.0])
    }

    // MARK: - Program Control

    func runOrResumeProgram() {
        guard snapshot.robotMode.canMove else {
            showToast("请先在主页上电后再运行程序")
            return
        }
        activeTransport.runProgram(nodes: programNodes)
    }

    func pauseProgram() {
        activeTransport.pauseProgram()
    }

    func stopProgram() {
        activeTransport.stopProgram()
    }

    func stepProgram() {
        guard snapshot.robotMode.canMove else {
            showToast("请先在主页上电后再单步执行")
            return
        }
        activeTransport.stepProgram(nodes: programNodes)
    }

    func loadProgram(named name: String) {
        loadedProgramName = name
        appendLog(RobotLogEntry(level: .info, source: "Program", message: "已加载程序文件: \(name)"))
        showToast("已加载程序: \(name)")
    }

    func loadConfiguration(named name: String) {
        configuration.fileName = name
        configuration.isDirty = false
        appendLog(RobotLogEntry(level: .info, source: "Config", message: "已加载安装配置: \(name)"))
        showToast("已加载配置: \(name)")
    }

    func addProgramNode(kind: ProgramNodeKind) {
        let count = programNodes.filter { $0.kind == kind }.count + 1
        let needsSetup = (kind == .waypoint || kind == .subprogram || kind == .forceControl || kind == .palletTemplate || kind == .visionPickTemplate)
        let indent = (kind == .waypoint) ? 1 : 0
        let newNode = ProgramNode(
            kind: kind,
            title: "\(kind.shortName)_\(count)",
            indentLevel: indent,
            isReady: !needsSetup,
            waypointJoints: snapshot.joints.map(\.angleDeg)
        )
        if let selectedId = selectedProgramNodeId,
           let idx = programNodes.firstIndex(where: { $0.id == selectedId }) {
            programNodes.insert(newNode, at: idx + 1)
        } else {
            programNodes.append(newNode)
        }
        selectedProgramNodeId = newNode.id
        appendLog(RobotLogEntry(level: .info, source: "Editor", message: "插入程序节点: \(newNode.title)"))
    }

    func deleteSelectedProgramNode() {
        guard let id = selectedProgramNodeId,
              let idx = programNodes.firstIndex(where: { $0.id == id }) else { return }
        let removed = programNodes.remove(at: idx)
        selectedProgramNodeId = programNodes.indices.contains(idx) ? programNodes[idx].id : programNodes.last?.id
        appendLog(RobotLogEntry(level: .warn, source: "Editor", message: "删除程序节点: \(removed.title)"))
    }

    func moveSelectedProgramNode(offset: Int) {
        guard let id = selectedProgramNodeId,
              let idx = programNodes.firstIndex(where: { $0.id == id }) else { return }
        let targetIdx = idx + offset
        guard programNodes.indices.contains(targetIdx) else { return }
        programNodes.swapAt(idx, targetIdx)
    }

    func teachCurrentPoseToSelectedNode() {
        guard let id = selectedProgramNodeId,
              let idx = programNodes.firstIndex(where: { $0.id == id }) else { return }
        programNodes[idx].waypointJoints = snapshot.joints.map(\.angleDeg)
        programNodes[idx].isReady = true
        appendLog(RobotLogEntry(level: .info, source: "Editor", message: "已将当前位姿写入节点 \(programNodes[idx].title)"))
        showToast("已记录当前位姿至 \(programNodes[idx].title)")
    }

    // MARK: - Configuration Toolbar Actions

    func newConfiguration() {
        configuration = RobotConfiguration(fileName: "untitled.config", isDirty: true)
        showToast("已新建空白配置文件")
    }

    func saveConfiguration() {
        configuration.isDirty = false
        activeTransport.setCollisionLevel(configuration.collisionLevel)
        if !availableConfigs.contains(configuration.fileName) {
            availableConfigs.append(configuration.fileName)
        }
        appendLog(RobotLogEntry(level: .info, source: "Config", message: "已保存配置 \(configuration.fileName)"))
        showToast("配置已保存: \(configuration.fileName)")
    }

    func saveConfigurationAs(newName: String) {
        let sanitized = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitized.isEmpty else { return }
        let finalName = sanitized.hasSuffix(".config") ? sanitized : "\(sanitized).config"
        configuration.fileName = finalName
        saveConfiguration()
    }

    // MARK: - I/O Controls

    func toggleDigitalOutput(index: Int) {
        guard snapshot.ioState.digitalOutputs.indices.contains(index) else { return }
        activeTransport.setDigitalOutput(index: index, value: !snapshot.ioState.digitalOutputs[index])
    }

    func setAnalogOutput(index: Int, value: Double) {
        activeTransport.setAnalogOutput(index: index, value: value)
    }

    func toggleToolDigitalOutput(index: Int) {
        guard snapshot.ioState.toolDigitalOutputs.indices.contains(index) else { return }
        activeTransport.setToolDigitalOutput(index: index, value: !snapshot.ioState.toolDigitalOutputs[index])
    }

    func setToolVoltage(_ voltage: Int) {
        activeTransport.setToolVoltage(voltage)
    }

    func addModbusSignal(name: String, type: String, address: Int) {
        let signal = ModbusSignal(name: name, signalType: type, address: address, value: 0)
        modbusSignals.append(signal)
        appendLog(RobotLogEntry(level: .info, source: "Modbus", message: "新增 Modbus 信号 \(name) (Addr \(address))"))
    }

    func addVariable(name: String, typeName: String, value: String, scope: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        variables.append(RobotVariable(name: trimmed, typeName: typeName, value: value, scope: scope))
    }

    // MARK: - Helpers

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    private func bindTransport(_ transport: RobotTransport) {
        transport.onSnapshot = { [weak self] newSnapshot in
            guard let self else { return }
            self.snapshot = newSnapshot
            if newSnapshot.tcpSpeedMMPerSec > 0.1 {
                self.targetPose = newSnapshot.tcpPose
            }
        }
        transport.onLog = { [weak self] entry in
            self?.appendLog(entry)
        }
    }

    private func appendLog(_ entry: RobotLogEntry) {
        logs.insert(entry, at: 0)
        if logs.count > 120 {
            logs.removeLast(logs.count - 120)
        }
    }

    private func startClock() {
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            Task { @MainActor in
                self.controllerTime = Date()
            }
        }
    }

    private func seedInitialData() {
        programNodes = [
            ProgramNode(kind: .loop, title: "主循环_MainLoop", indentLevel: 0, isReady: true, loopCount: 10),
            ProgramNode(kind: .moveJ, title: "MoveJ_回到安全位", indentLevel: 1, isReady: true, moveSpeedPercent: 60, blendRadiusMM: 10),
            ProgramNode(kind: .waypoint, title: "路点_Home", indentLevel: 2, isReady: true, waypointJoints: [0, -18, 82, -14, 90, 0]),
            ProgramNode(kind: .moveL, title: "MoveL_抓取点上方", indentLevel: 1, isReady: true, moveSpeedPercent: 45, blendRadiusMM: 5),
            ProgramNode(kind: .waypoint, title: "路点_PickAbove", indentLevel: 2, isReady: true, waypointJoints: [28, -8, 95, 12, 85, 15]),
            ProgramNode(kind: .setDO, title: "吸盘真空开启", indentLevel: 1, isReady: true, ioPort: 1, ioValue: true),
            ProgramNode(kind: .wait, title: "等待吸盘稳压", indentLevel: 1, isReady: true, waitSeconds: 0.8),
            ProgramNode(kind: .waypoint, title: "路点_PlaceTarget (待示教)", indentLevel: 2, isReady: false, waypointJoints: [-32, -10, 92, 10, 88, -18]),
            ProgramNode(kind: .setDO, title: "释放吸盘真空", indentLevel: 1, isReady: true, ioPort: 1, ioValue: false)
        ]
        selectedProgramNodeId = programNodes.first?.id

        variables = [
            RobotVariable(name: "cycle_count", typeName: "Int", value: "12", scope: "程序"),
            RobotVariable(name: "gripper_ready", typeName: "Bool", value: "true", scope: "全局"),
            RobotVariable(name: "payload_mass", typeName: "Double", value: "2.50", scope: "全局"),
            RobotVariable(name: "workpiece_offset_z", typeName: "Double", value: "14.5", scope: "程序"),
            RobotVariable(name: "station_name", typeName: "String", value: "\"LINE_A_01\"", scope: "全局")
        ]

        linkageMappings = [
            LinkageIOMapping(direction: "DI", pinName: "DI_00", functionName: "外部启动程序 (Start)", enabled: true),
            LinkageIOMapping(direction: "DI", pinName: "DI_01", functionName: "外部暂停程序 (Pause)", enabled: true),
            LinkageIOMapping(direction: "DI", pinName: "DI_02", functionName: "外部停止程序 (Stop)", enabled: true),
            LinkageIOMapping(direction: "DI", pinName: "DI_03", functionName: "远程上电/释放抱闸", enabled: false),
            LinkageIOMapping(direction: "DI", pinName: "DI_04", functionName: "拖动示教使能 (Freedrive)", enabled: false),
            LinkageIOMapping(direction: "DO", pinName: "DO_00", functionName: "机器人运行中状态输出", enabled: true),
            LinkageIOMapping(direction: "DO", pinName: "DO_01", functionName: "程序报警/安全停机输出", enabled: true)
        ]

        modbusSignals = [
            ModbusSignal(name: "plc_start_cmd", ipAddress: "192.168.1.10", port: 502, slaveId: 1, signalType: "Coil (0x)", address: 100, value: 1),
            ModbusSignal(name: "conveyor_speed", ipAddress: "192.168.1.10", port: 502, slaveId: 1, signalType: "Holding Reg (4x)", address: 200, value: 450),
            ModbusSignal(name: "part_present", ipAddress: "192.168.1.10", port: 502, slaveId: 1, signalType: "Discrete In (1x)", address: 10, value: 1),
            ModbusSignal(name: "vision_x_mm", ipAddress: "192.168.1.20", port: 502, slaveId: 2, signalType: "Input Reg (3x)", address: 300, value: 312)
        ]

        logs = [
            RobotLogEntry(level: .info, source: "ARCS", message: "AUBO Studio v0.32.1 上位机界面初始化完成"),
            RobotLogEntry(level: .info, source: "Kernel", message: "ARCS v0.29.4 实时控制内核已就绪")
        ]
    }
}
