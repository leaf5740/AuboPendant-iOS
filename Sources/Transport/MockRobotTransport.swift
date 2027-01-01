import Foundation

/// Built-in 6-DOF robot simulator driving live joint telemetry, TCP kinematics,
/// electrical metrics, I/O states, program execution, and real-time SceneKit animation.
@MainActor
final class MockRobotTransport: RobotTransport {
    let displayName = "Mock 6轴仿真控制柜"

    var onSnapshot: ((RobotSnapshot) -> Void)?
    var onLog: ((RobotLogEntry) -> Void)?

    private(set) var currentSnapshot: RobotSnapshot

    private var tickTimer: Timer?
    private var activeJog: JogCommand?
    private var targetJointsDeg: [Double]?
    private var tickCounter: Int = 0
    private var powerTask: Task<Void, Never>?

    // Program execution state
    private var runningNodes: [ProgramNode] = []
    private var programCursor: Int = 0
    private var waitRemainingSeconds: Double = 0
    private var singleStepMode: Bool = false

    private let tickInterval: Double = 0.04 // 25 Hz smooth telemetry & 3D refresh

    init() {
        let initialAngles: [Double] = [0.0, -18.0, 82.0, -14.0, 90.0, 0.0]
        let joints = Self.makeJoints(angles: initialAngles)
        let pose = RobotKinematics.forwardKinematics(jointAnglesDeg: initialAngles)
        self.currentSnapshot = RobotSnapshot(
            connectionState: .disconnected,
            isSimulation: true,
            operationMode: .manual,
            robotMode: .powerOff,
            safetyMode: .undefined,
            programState: .stopped,
            safetyChecksum: "? ? ? ?",
            speedPercent: 50,
            tcpSpeedMMPerSec: 0.0,
            joints: joints,
            externalAxes: [
                ExternalAxisState(id: 1, name: "E1 导轨", position: 120.0, unit: "mm", minVal: 0, maxVal: 2000),
                ExternalAxisState(id: 2, name: "E2 变位机", position: 0.0, unit: "°", minVal: -180, maxVal: 180)
            ],
            tcpPose: pose,
            metrics: .initial,
            ioState: .initial,
            freedriveEnabled: false,
            activeProgramLineIndex: nil
        )
    }

    func connect(host: String, port: Int) {
        currentSnapshot.connectionState = .connecting
        emitSnapshot()
        emitLog(.info, source: "Transport", message: "正在连接仿真控制柜 \(host):\(port)...")

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self else { return }
            self.currentSnapshot.connectionState = .connected
            self.startTelemetryLoop()
            self.emitSnapshot()
            self.emitLog(.info, source: "ARCS-Sim", message: "已连接仿真控制柜 \(host):\(port) (ARCS v0.29.4)")
        }
    }

    func disconnect() {
        stopTelemetryLoop()
        powerTask?.cancel()
        activeJog = nil
        targetJointsDeg = nil
        runningNodes = []
        currentSnapshot.connectionState = .disconnected
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        currentSnapshot.programState = .stopped
        currentSnapshot.freedriveEnabled = false
        currentSnapshot.tcpSpeedMMPerSec = 0
        currentSnapshot.activeProgramLineIndex = nil
        emitSnapshot()
        emitLog(.warn, source: "Transport", message: "已断开与仿真控制柜的连接")
    }

    func powerOn() {
        guard currentSnapshot.connectionState.isConnected else {
            emitLog(.warn, source: "Power", message: "未连接控制柜，无法上电")
            return
        }
        guard currentSnapshot.robotMode == .powerOff else { return }

        powerTask?.cancel()
        currentSnapshot.robotMode = .poweringOn
        emitSnapshot()
        emitLog(.info, source: "Power", message: "正在执行机器人上电自检...")

        powerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard let self, !Task.isCancelled else { return }
            self.currentSnapshot.robotMode = .poweredOn
            self.currentSnapshot.safetyMode = .normal
            self.currentSnapshot.safetyChecksum = "A3 F9"
            self.emitSnapshot()
            self.emitLog(.info, source: "Safety", message: "安全参数校验通过 (校验码: A3 F9)")

            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self.currentSnapshot.robotMode = .brakeReleased
            self.emitSnapshot()
            self.emitLog(.info, source: "Servo", message: "6 轴抱闸已释放")

            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self.currentSnapshot.robotMode = .idle
            self.emitSnapshot()
            self.emitLog(.info, source: "ARCS-Sim", message: "机器人上电完成，当前处于空闲就绪状态")
        }
    }

    func powerOff() {
        powerTask?.cancel()
        activeJog = nil
        targetJointsDeg = nil
        currentSnapshot.programState = .stopped
        currentSnapshot.activeProgramLineIndex = nil
        currentSnapshot.freedriveEnabled = false
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        currentSnapshot.tcpSpeedMMPerSec = 0
        for i in 0..<currentSnapshot.joints.count {
            currentSnapshot.joints[i].velocityDegPerSec = 0
        }
        emitSnapshot()
        emitLog(.warn, source: "Power", message: "机器人已断电并锁定抱闸")
    }

    func releaseBrake() {
        guard currentSnapshot.connectionState.isConnected, currentSnapshot.robotMode.isPowered else { return }
        currentSnapshot.robotMode = .brakeReleased
        emitSnapshot()
        emitLog(.info, source: "Servo", message: "手动执行刹车释放")
    }

    func emergencySoftStop() {
        powerTask?.cancel()
        activeJog = nil
        targetJointsDeg = nil
        runningNodes = []
        currentSnapshot.programState = .stopped
        currentSnapshot.activeProgramLineIndex = nil
        currentSnapshot.freedriveEnabled = false
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        currentSnapshot.tcpSpeedMMPerSec = 0
        for i in 0..<currentSnapshot.joints.count {
            currentSnapshot.joints[i].velocityDegPerSec = 0
        }
        emitSnapshot()
        emitLog(.error, source: "STOP", message: "触发软件停止：已中止运动与程序并执行断电（注意：不可替代物理急停）")
    }

    func readState() -> RobotSnapshot {
        currentSnapshot
    }

    func startJog(_ command: JogCommand) {
        guard ensureMovable(actionName: "点动") else { return }
        targetJointsDeg = nil
        activeJog = command
        if currentSnapshot.robotMode != .running {
            currentSnapshot.robotMode = .running
        }
        emitSnapshot()
    }

    func stopJog() {
        guard activeJog != nil else { return }
        activeJog = nil
        currentSnapshot.tcpSpeedMMPerSec = 0
        for i in 0..<currentSnapshot.joints.count {
            currentSnapshot.joints[i].velocityDegPerSec = 0
        }
        if currentSnapshot.programState != .running && currentSnapshot.robotMode == .running {
            currentSnapshot.robotMode = .idle
        }
        emitSnapshot()
    }

    func stepMove(_ command: JogCommand, linearStepMM: Double, angularStepDeg: Double) {
        guard ensureMovable(actionName: "步进移动") else { return }
        activeJog = nil
        targetJointsDeg = nil

        switch command {
        case let .joint(index, direction):
            guard currentSnapshot.joints.indices.contains(index) else { return }
            let nextAngle = clampJoint(
                currentSnapshot.joints[index].angleDeg + direction * angularStepDeg,
                joint: currentSnapshot.joints[index]
            )
            currentSnapshot.joints[index].angleDeg = nextAngle
            refreshForwardKinematics()
            emitLog(.info, source: "Move", message: "步进移动 \(currentSnapshot.joints[index].name) \(direction > 0 ? "+" : "-")\(String(format: "%.1f", angularStepDeg))°")

        case let .cartesian(axis, direction, frame):
            let delta = direction * (axis.isLinear ? linearStepMM : angularStepDeg)
            let q = currentSnapshot.joints.map(\.angleDeg)
            let dq = RobotKinematics.computeJointDelta(currentJointsDeg: q, axis: axis, delta: delta, frame: frame)
            for i in 0..<6 {
                currentSnapshot.joints[i].angleDeg = clampJoint(q[i] + dq[i], joint: currentSnapshot.joints[i])
            }
            refreshForwardKinematics()
            let unit = axis.isLinear ? "mm" : "°"
            emitLog(.info, source: "Move", message: "步进 \(frame.rawValue) \(axis.rawValue)\(direction > 0 ? "+" : "-")\(String(format: "%.1f", abs(delta)))\(unit)")

        case let .externalAxis(index, direction):
            guard currentSnapshot.externalAxes.indices.contains(index) else { return }
            let step = currentSnapshot.externalAxes[index].unit == "mm" ? linearStepMM : angularStepDeg
            let axisState = currentSnapshot.externalAxes[index]
            currentSnapshot.externalAxes[index].position = max(axisState.minVal, min(axisState.maxVal, axisState.position + direction * step))
            emitLog(.info, source: "Move", message: "外部轴 \(axisState.name) 步进 \(direction > 0 ? "+" : "-")\(String(format: "%.1f", step))\(axisState.unit)")
        }
        emitSnapshot()
    }

    func moveToJointTargets(_ targetsDeg: [Double]) {
        guard ensureMovable(actionName: "目标关节定位") else { return }
        guard targetsDeg.count == 6 else { return }
        activeJog = nil
        targetJointsDeg = zip(targetsDeg, currentSnapshot.joints).map { clampJoint($0, joint: $1) }
        currentSnapshot.robotMode = .running
        emitSnapshot()
        emitLog(.info, source: "Move", message: "正在运动至指定关节目标位姿")
    }

    func setSpeedPercent(_ percent: Int) {
        let clamped = max(1, min(100, percent))
        currentSnapshot.speedPercent = clamped
        emitSnapshot()
    }

    func setOperationMode(_ mode: OperationMode) {
        currentSnapshot.operationMode = mode
        emitSnapshot()
        emitLog(.info, source: "Mode", message: "操作模式切换为「\(mode.rawValue)」")
    }

    func setFreedrive(_ enabled: Bool) {
        if enabled && !ensureMovable(actionName: "拖动示教") { return }
        currentSnapshot.freedriveEnabled = enabled
        emitSnapshot()
        emitLog(.info, source: "Freedrive", message: enabled ? "已开启拖动示教模式（零力矩柔顺）" : "已关闭拖动示教模式")
    }

    func runProgram(nodes: [ProgramNode]) {
        guard ensureMovable(actionName: "运行程序") else { return }
        guard !nodes.isEmpty else {
            emitLog(.warn, source: "Program", message: "当前程序为空")
            return
        }
        singleStepMode = false
        if currentSnapshot.programState == .paused && !runningNodes.isEmpty {
            currentSnapshot.programState = .running
            currentSnapshot.robotMode = .running
            emitSnapshot()
            emitLog(.info, source: "Program", message: "恢复程序执行")
            return
        }
        runningNodes = nodes
        programCursor = 0
        waitRemainingSeconds = 0
        currentSnapshot.programState = .running
        currentSnapshot.robotMode = .running
        currentSnapshot.activeProgramLineIndex = 0
        prepareCurrentProgramNode()
        emitSnapshot()
        emitLog(.info, source: "Program", message: "开始运行程序（共 \(nodes.count) 个节点）")
    }

    func pauseProgram() {
        guard currentSnapshot.programState == .running else { return }
        currentSnapshot.programState = .paused
        targetJointsDeg = nil
        currentSnapshot.tcpSpeedMMPerSec = 0
        if currentSnapshot.robotMode == .running {
            currentSnapshot.robotMode = .idle
        }
        emitSnapshot()
        emitLog(.warn, source: "Program", message: "程序已暂停")
    }

    func stopProgram() {
        runningNodes = []
        programCursor = 0
        waitRemainingSeconds = 0
        targetJointsDeg = nil
        currentSnapshot.programState = .stopped
        currentSnapshot.activeProgramLineIndex = nil
        currentSnapshot.tcpSpeedMMPerSec = 0
        if currentSnapshot.robotMode == .running {
            currentSnapshot.robotMode = .idle
        }
        emitSnapshot()
        emitLog(.info, source: "Program", message: "程序已停止")
    }

    func stepProgram(nodes: [ProgramNode]) {
        guard ensureMovable(actionName: "单步执行") else { return }
        guard !nodes.isEmpty else { return }
        runningNodes = nodes
        singleStepMode = true
        if currentSnapshot.programState == .stopped {
            programCursor = 0
        }
        if programCursor >= runningNodes.count {
            programCursor = 0
        }
        currentSnapshot.programState = .running
        currentSnapshot.robotMode = .running
        currentSnapshot.activeProgramLineIndex = programCursor
        prepareCurrentProgramNode()
        emitSnapshot()
        emitLog(.info, source: "Program", message: "单步执行第 \(programCursor + 1) 行: \(runningNodes[programCursor].title)")
    }

    func setDigitalOutput(index: Int, value: Bool) {
        guard currentSnapshot.ioState.digitalOutputs.indices.contains(index) else { return }
        currentSnapshot.ioState.digitalOutputs[index] = value
        emitSnapshot()
        emitLog(.info, source: "I/O", message: "DO_\(String(format: "%02d", index)) -> \(value ? "ON (1)" : "OFF (0)")")
    }

    func setAnalogOutput(index: Int, value: Double) {
        guard currentSnapshot.ioState.analogOutputs.indices.contains(index) else { return }
        currentSnapshot.ioState.analogOutputs[index] = max(0, min(10.0, value))
        emitSnapshot()
    }

    func setToolDigitalOutput(index: Int, value: Bool) {
        guard currentSnapshot.ioState.toolDigitalOutputs.indices.contains(index) else { return }
        currentSnapshot.ioState.toolDigitalOutputs[index] = value
        emitSnapshot()
        emitLog(.info, source: "Tool I/O", message: "Tool_DO_\(index) -> \(value ? "ON" : "OFF")")
    }

    func setToolVoltage(_ voltage: Int) {
        currentSnapshot.ioState.toolVoltage = voltage
        currentSnapshot.metrics.toolCurrentMA = voltage == 0 ? 0.0 : (voltage == 12 ? 68.0 : 122.0)
        emitSnapshot()
        emitLog(.info, source: "Tool I/O", message: "工具输出电压设置为 \(voltage)V")
    }

    func setCollisionLevel(_ level: Int) {
        currentSnapshot.metrics.collisionLevel = max(1, min(10, level))
        emitSnapshot()
    }

    // MARK: - Simulation Loop

    private func startTelemetryLoop() {
        stopTelemetryLoop()
        tickTimer = Timer.scheduledTimer(withTimeInterval: tickInterval, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            Task { @MainActor in
                self.stepSimulation()
            }
        }
    }

    private func stopTelemetryLoop() {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    private func stepSimulation() {
        guard currentSnapshot.connectionState.isConnected else { return }
        tickCounter += 1

        let prevPose = currentSnapshot.tcpPose
        let speedScale = Double(currentSnapshot.speedPercent) / 100.0
        var isMoving = false

        // 1. Continuous Jogging (Basic mode press-and-hold)
        if let jog = activeJog, currentSnapshot.robotMode.canMove {
            isMoving = true
            switch jog {
            case let .joint(index, direction):
                if currentSnapshot.joints.indices.contains(index) {
                    let rateDegPerSec = 42.0 * speedScale
                    let delta = direction * rateDegPerSec * tickInterval
                    let oldVal = currentSnapshot.joints[index].angleDeg
                    let newVal = clampJoint(oldVal + delta, joint: currentSnapshot.joints[index])
                    currentSnapshot.joints[index].angleDeg = newVal
                    currentSnapshot.joints[index].velocityDegPerSec = (newVal - oldVal) / tickInterval
                }

            case let .cartesian(axis, direction, frame):
                let rate = (axis.isLinear ? 160.0 : 38.0) * speedScale
                let delta = direction * rate * tickInterval
                let q = currentSnapshot.joints.map(\.angleDeg)
                let dq = RobotKinematics.computeJointDelta(currentJointsDeg: q, axis: axis, delta: delta, frame: frame)
                for i in 0..<6 {
                    let newVal = clampJoint(q[i] + dq[i], joint: currentSnapshot.joints[i])
                    currentSnapshot.joints[i].angleDeg = newVal
                    currentSnapshot.joints[i].velocityDegPerSec = (newVal - q[i]) / tickInterval
                }

            case let .externalAxis(index, direction):
                if currentSnapshot.externalAxes.indices.contains(index) {
                    let axisState = currentSnapshot.externalAxes[index]
                    let rate = (axisState.unit == "mm" ? 180.0 : 40.0) * speedScale
                    let next = max(axisState.minVal, min(axisState.maxVal, axisState.position + direction * rate * tickInterval))
                    currentSnapshot.externalAxes[index].position = next
                }
            }
            refreshForwardKinematics()
        }
        // 2. Target Joint Interpolation (Direct target or Program Waypoint)
        else if let targets = targetJointsDeg, currentSnapshot.robotMode.canMove {
            let maxStepDeg = 48.0 * speedScale * tickInterval
            var maxRemaining = 0.0
            for i in 0..<6 {
                let diff = targets[i] - currentSnapshot.joints[i].angleDeg
                maxRemaining = max(maxRemaining, abs(diff))
                let step = max(-maxStepDeg, min(maxStepDeg, diff))
                currentSnapshot.joints[i].angleDeg += step
                currentSnapshot.joints[i].velocityDegPerSec = step / tickInterval
            }
            refreshForwardKinematics()
            isMoving = maxRemaining > 0.05
            if !isMoving {
                targetJointsDeg = nil
                for i in 0..<6 { currentSnapshot.joints[i].velocityDegPerSec = 0 }
                if currentSnapshot.programState == .running {
                    advanceProgramCursor()
                } else if currentSnapshot.robotMode == .running {
                    currentSnapshot.robotMode = .idle
                }
            }
        }
        // 3. Program Wait / Non-motion node stepping
        else if currentSnapshot.programState == .running {
            if waitRemainingSeconds > 0 {
                waitRemainingSeconds = max(0, waitRemainingSeconds - tickInterval)
                if waitRemainingSeconds == 0 {
                    advanceProgramCursor()
                }
            } else {
                advanceProgramCursor()
            }
        } else {
            for i in 0..<6 {
                currentSnapshot.joints[i].velocityDegPerSec = 0
            }
        }

        // Compute TCP speed (mm/s)
        let dx = currentSnapshot.tcpPose.x - prevPose.x
        let dy = currentSnapshot.tcpPose.y - prevPose.y
        let dz = currentSnapshot.tcpPose.z - prevPose.z
        let distMM = sqrt(dx * dx + dy * dy + dz * dz)
        let instantSpeed = distMM / tickInterval
        currentSnapshot.tcpSpeedMMPerSec = isMoving ? (currentSnapshot.tcpSpeedMMPerSec * 0.55 + instantSpeed * 0.45) : 0.0

        // Update electrical metrics and runtime (every 1s = 25 ticks for uptime, subtle jitter every 5 ticks)
        if tickCounter % 25 == 0 {
            currentSnapshot.metrics.uptimeSeconds += 1
        }
        if tickCounter % 5 == 0 {
            let powered = currentSnapshot.robotMode.isPowered
            let loadFactor = isMoving ? (1.2 + speedScale * 1.4) : (powered ? 0.55 : 0.12)
            let wave = sin(Double(tickCounter) * 0.13) * 0.08
            currentSnapshot.metrics.mainVoltageV = powered ? (48.2 + wave * 0.5) : 0.4
            currentSnapshot.metrics.robotCurrentA = max(0.05, loadFactor + wave)
            currentSnapshot.metrics.averagePowerW = currentSnapshot.metrics.mainVoltageV * currentSnapshot.metrics.robotCurrentA
            currentSnapshot.metrics.ioCurrentA = powered ? (0.14 + abs(wave) * 0.2) : 0.02
            currentSnapshot.metrics.toolCurrentMA = currentSnapshot.ioState.toolVoltage == 0 ? 0.0 : (115.0 + wave * 30.0)

            for i in 0..<6 {
                let vel = abs(currentSnapshot.joints[i].velocityDegPerSec)
                currentSnapshot.joints[i].currentAmp = powered ? (0.18 + vel * 0.015 + abs(wave) * 0.08) : 0.0
                currentSnapshot.joints[i].temperatureC = powered ? (32.5 + Double(i) * 0.7 + (isMoving ? 1.4 : 0.0)) : 26.0
            }
        }

        emitSnapshot()
    }

    private func prepareCurrentProgramNode() {
        guard runningNodes.indices.contains(programCursor) else {
            stopProgram()
            return
        }
        let node = runningNodes[programCursor]
        currentSnapshot.activeProgramLineIndex = programCursor

        if node.isSuppressed || !node.isReady {
            waitRemainingSeconds = 0.25
            return
        }

        switch node.kind {
        case .waypoint:
            targetJointsDeg = node.waypointJoints
        case .wait:
            waitRemainingSeconds = max(0.2, node.waitSeconds)
        case .setDO:
            setDigitalOutput(index: node.ioPort, value: node.ioValue)
            waitRemainingSeconds = 0.35
        default:
            waitRemainingSeconds = 0.35
        }
    }

    private func advanceProgramCursor() {
        programCursor += 1
        if singleStepMode {
            currentSnapshot.programState = .paused
            currentSnapshot.robotMode = .idle
            emitSnapshot()
            return
        }
        if programCursor >= runningNodes.count {
            programCursor = 0
            emitLog(.info, source: "Program", message: "程序循环完成一轮，继续下一周期")
        }
        prepareCurrentProgramNode()
    }

    private func ensureMovable(actionName: String) -> Bool {
        guard currentSnapshot.connectionState.isConnected else {
            emitLog(.warn, source: "Control", message: "未连接控制柜，无法执行\(actionName)")
            return false
        }
        guard currentSnapshot.robotMode.canMove else {
            emitLog(.warn, source: "Control", message: "机器人尚未上电就绪，请先在主页点击「上电 / Power on」后再执行\(actionName)")
            return false
        }
        return true
    }

    private func refreshForwardKinematics() {
        let angles = currentSnapshot.joints.map(\.angleDeg)
        currentSnapshot.tcpPose = RobotKinematics.forwardKinematics(jointAnglesDeg: angles)
    }

    private func clampJoint(_ angle: Double, joint: JointState) -> Double {
        max(joint.minDeg, min(joint.maxDeg, angle))
    }

    private static func makeJoints(angles: [Double]) -> [JointState] {
        (0..<6).map { i in
            JointState(
                id: i + 1,
                name: "J\(i + 1)",
                angleDeg: angles[i],
                velocityDegPerSec: 0,
                currentAmp: 0,
                temperatureC: 28.0 + Double(i) * 0.6,
                minDeg: -175.0,
                maxDeg: 175.0
            )
        }
    }

    private func emitSnapshot() {
        onSnapshot?(currentSnapshot)
    }

    private func emitLog(_ level: LogLevel, source: String, message: String) {
        onLog?(RobotLogEntry(level: level, source: source, message: message))
    }
}
