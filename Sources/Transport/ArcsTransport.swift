import Foundation
import Network

/// Real AUBO ARCS controller transport using JSON-RPC 2.0 over WebSocket (`ws://<host>:9012`).
///
/// Verified against official AUBO ARCS SDK (`RobotManage`, `RobotState`, `MotionControl`,
/// `IoControl`, `RuntimeMachine`) over port `9012`:
/// - `9012`:  JSON-RPC HTTP / WebSocket (primary control & state RPC channel)
/// - `9013`:  RTDE (Real-Time Data Exchange WebSocket stream)
/// - `30004`: JSON-RPC TCP Socket
/// - `30003`: Script execution port
/// - `30000`: Primary interface
@MainActor
final class ArcsTransport: RobotTransport {
    enum ArcsPort: Int {
        case primaryHome = 30000
        case jsonRpcTcp = 30004
        case jsonRpcHttpWs = 9012
        case rtde = 9013
        case script = 30003
    }

    let displayName = "ARCS 真实控制柜 (JSON-RPC 9012)"

    var onSnapshot: ((RobotSnapshot) -> Void)?
    var onLog: ((RobotLogEntry) -> Void)?

    private(set) var currentSnapshot: RobotSnapshot

    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var pollTimer: Timer?
    private var pollTick: Int = 0
    private var rpcIdCounter: Int = 1
    private var pendingMethods: [Int: String] = [:]
    private var robotName: String = "rob1"
    private var lastJogWasCartesian: Bool = false
    private var connectedHost: String = "127.0.0.1"
    private var connectedPort: Int = ArcsPort.jsonRpcHttpWs.rawValue

    init() {
        let zeros: [Double] = [0, 0, 0, 0, 0, 0]
        let joints = (0..<6).map { i in
            JointState(
                id: i + 1,
                name: "J\(i + 1)",
                angleDeg: 0,
                velocityDegPerSec: 0,
                currentAmp: 0,
                temperatureC: 25.0,
                minDeg: -175,
                maxDeg: 175
            )
        }
        self.currentSnapshot = RobotSnapshot(
            connectionState: .disconnected,
            isSimulation: false,
            operationMode: .manual,
            robotMode: .powerOff,
            safetyMode: .undefined,
            programState: .stopped,
            safetyChecksum: "? ? ? ?",
            speedPercent: 30,
            tcpSpeedMMPerSec: 0,
            joints: joints,
            externalAxes: [
                ExternalAxisState(id: 1, name: "E1 导轨", position: 0, unit: "mm", minVal: 0, maxVal: 2000),
                ExternalAxisState(id: 2, name: "E2 变位机", position: 0, unit: "°", minVal: -180, maxVal: 180)
            ],
            tcpPose: RobotKinematics.forwardKinematics(jointAnglesDeg: zeros),
            metrics: MonitorMetrics(
                mainVoltageV: 0,
                averagePowerW: 0,
                robotCurrentA: 0,
                ioCurrentA: 0,
                toolCurrentMA: 0,
                collisionLevel: 6,
                uptimeSeconds: 0
            ),
            ioState: .initial,
            freedriveEnabled: false,
            activeProgramLineIndex: nil
        )
    }

    func connect(host: String, port: Int) {
        disconnect()

        let effectivePort = (port == 30000) ? ArcsPort.jsonRpcHttpWs.rawValue : port
        guard effectivePort > 0, effectivePort <= 65535,
              let wsURL = URL(string: "ws://\(host):\(effectivePort)") else {
            currentSnapshot.connectionState = .failed("地址无效")
            emitSnapshot()
            emitLog(.error, source: "ARCS", message: "无效的控制柜地址: \(host):\(port)")
            return
        }

        connectedHost = host
        connectedPort = effectivePort
        currentSnapshot.connectionState = .connecting
        emitSnapshot()
        emitLog(.info, source: "ARCS", message: "正在连接真实控制柜 ws://\(host):\(effectivePort)...")

        let session = URLSession(configuration: .default)
        let task = session.webSocketTask(with: wsURL)
        self.urlSession = session
        self.webSocketTask = task
        task.resume()

        startReceiveLoop()

        // Authenticate with standard ARCS JSON-RPC client login & discover robot instance name
        sendRpc(method: "login", params: ["aubo_studio_app", "123456"])
        sendRpc(method: "getRobotNames", params: [])

        task.sendPing { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error {
                    self.currentSnapshot.connectionState = .failed("连接失败")
                    self.emitSnapshot()
                    self.emitLog(.error, source: "ARCS", message: "无法连接 ws://\(host):\(effectivePort) - \(error.localizedDescription)")
                    self.disconnect()
                } else {
                    self.currentSnapshot.connectionState = .connected
                    self.emitSnapshot()
                    self.emitLog(.info, source: "ARCS", message: "已连接真实控制柜 ws://\(host):\(effectivePort)，开始同步实时状态")
                    self.startStatePolling()
                }
            }
        }
    }

    func disconnect() {
        pollTimer?.invalidate()
        pollTimer = nil
        pendingMethods.removeAll()
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
        currentSnapshot.connectionState = .disconnected
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        currentSnapshot.programState = .stopped
        currentSnapshot.freedriveEnabled = false
        emitSnapshot()
    }

    func powerOn() {
        guard ensureConnected("上电") else { return }
        currentSnapshot.robotMode = .poweringOn
        emitSnapshot()
        emitLog(.info, source: "ARCS", message: "发送上电指令 \(robotName).RobotManage.poweron")
        sendRpc(method: "\(robotName).RobotManage.poweron", params: [])
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, self.currentSnapshot.connectionState.isConnected else { return }
            self.emitLog(.info, source: "ARCS", message: "发送释放抱闸启动指令 \(self.robotName).RobotManage.startup")
            self.sendRpc(method: "\(self.robotName).RobotManage.startup", params: [])
        }
    }

    func powerOff() {
        guard ensureConnected("断电") else { return }
        sendRpc(method: "\(robotName).RobotManage.poweroff", params: [])
        emitLog(.warn, source: "ARCS", message: "已发送机器人断电指令")
    }

    func releaseBrake() {
        guard ensureConnected("释放抱闸") else { return }
        sendRpc(method: "\(robotName).RobotManage.releaseRobotBrake", params: [])
        sendRpc(method: "\(robotName).RobotManage.startup", params: [])
    }

    func emergencySoftStop() {
        sendRpc(method: "RuntimeMachine.abort", params: [])
        sendRpc(method: "\(robotName).MotionControl.stopJoint", params: [3.0])
        sendRpc(method: "\(robotName).MotionControl.stopLine", params: [3.0, 3.0])
        sendRpc(method: "\(robotName).RobotManage.poweroff", params: [])
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        currentSnapshot.programState = .stopped
        emitSnapshot()
        emitLog(.error, source: "STOP", message: "已向控制柜下发软件停止与断电指令（注意：不可替代物理急停）")
    }

    func readState() -> RobotSnapshot {
        currentSnapshot
    }

    func startJog(_ command: JogCommand) {
        guard ensureConnected("点动") else { return }
        let scale = Double(currentSnapshot.speedPercent) / 100.0
        switch command {
        case let .joint(index, direction):
            lastJogWasCartesian = false
            var velocities = Array(repeating: 0.0, count: 6)
            if velocities.indices.contains(index) {
                velocities[index] = direction * 0.45 * scale // rad/s
            }
            sendRpc(method: "\(robotName).MotionControl.speedJoint", params: [velocities, 1.2, 10.0])

        case let .cartesian(axis, direction, _):
            lastJogWasCartesian = true
            var twist = Array(repeating: 0.0, count: 6)
            let linSpeed = 0.12 * scale // m/s
            let rotSpeed = 0.35 * scale // rad/s
            switch axis {
            case .x: twist[0] = direction * linSpeed
            case .y: twist[1] = direction * linSpeed
            case .z: twist[2] = direction * linSpeed
            case .rx: twist[3] = direction * rotSpeed
            case .ry: twist[4] = direction * rotSpeed
            case .rz: twist[5] = direction * rotSpeed
            }
            sendRpc(method: "\(robotName).MotionControl.speedLine", params: [twist, 1.2, 10.0])

        case .externalAxis:
            emitLog(.warn, source: "ARCS", message: "外部轴点动需在控制柜配置对应外部轴组")
        }
    }

    func stopJog() {
        guard currentSnapshot.connectionState.isConnected else { return }
        if lastJogWasCartesian {
            sendRpc(method: "\(robotName).MotionControl.stopLine", params: [3.0, 3.0])
            sendRpc(method: "\(robotName).MotionControl.stopJoint", params: [3.0])
        } else {
            sendRpc(method: "\(robotName).MotionControl.stopJoint", params: [3.0])
        }
    }

    func stepMove(_ command: JogCommand, linearStepMM: Double, angularStepDeg: Double) {
        guard ensureConnected("步进移动") else { return }
        let scale = max(0.1, Double(currentSnapshot.speedPercent) / 100.0)
        switch command {
        case let .joint(index, direction):
            guard currentSnapshot.joints.indices.contains(index) else { return }
            var qRad = currentSnapshot.joints.map(\.angleRad)
            qRad[index] += direction * angularStepDeg * .pi / 180.0
            sendRpc(method: "\(robotName).MotionControl.moveJoint", params: [qRad, 0.8 * scale, 0.6 * scale, 0.0, 0.0])

        case let .cartesian(axis, direction, _):
            var pose = [
                currentSnapshot.tcpPose.x / 1000.0,
                currentSnapshot.tcpPose.y / 1000.0,
                currentSnapshot.tcpPose.z / 1000.0,
                currentSnapshot.tcpPose.rx * .pi / 180.0,
                currentSnapshot.tcpPose.ry * .pi / 180.0,
                currentSnapshot.tcpPose.rz * .pi / 180.0
            ]
            let linDeltaM = direction * linearStepMM / 1000.0
            let angDeltaRad = direction * angularStepDeg * .pi / 180.0
            switch axis {
            case .x: pose[0] += linDeltaM
            case .y: pose[1] += linDeltaM
            case .z: pose[2] += linDeltaM
            case .rx: pose[3] += angDeltaRad
            case .ry: pose[4] += angDeltaRad
            case .rz: pose[5] += angDeltaRad
            }
            sendRpc(method: "\(robotName).MotionControl.moveLine", params: [pose, 0.5 * scale, 0.25 * scale, 0.0, 0.0])

        case .externalAxis:
            emitLog(.warn, source: "ARCS", message: "外部轴步进需在控制柜配置对应外部轴组")
        }
    }

    func moveToJointTargets(_ targetsDeg: [Double]) {
        guard ensureConnected("目标关节移动"), targetsDeg.count == 6 else { return }
        let scale = max(0.1, Double(currentSnapshot.speedPercent) / 100.0)
        let qRad = targetsDeg.map { $0 * .pi / 180.0 }
        sendRpc(method: "\(robotName).MotionControl.moveJoint", params: [qRad, 0.8 * scale, 0.6 * scale, 0.0, 0.0])
    }

    func setSpeedPercent(_ percent: Int) {
        let clamped = max(1, min(100, percent))
        currentSnapshot.speedPercent = clamped
        emitSnapshot()
        if currentSnapshot.connectionState.isConnected {
            sendRpc(method: "\(robotName).MotionControl.setSpeedFraction", params: [Double(clamped) / 100.0])
        }
    }

    func setOperationMode(_ mode: OperationMode) {
        currentSnapshot.operationMode = mode
        emitSnapshot()
        guard currentSnapshot.connectionState.isConnected else { return }
        let arcsMode: String
        switch mode {
        case .manual: arcsMode = "Manual"
        case .auto: arcsMode = "Automatic"
        case .linkage: arcsMode = "Automatic"
        case .local: arcsMode = "Manual"
        }
        sendRpc(method: "\(robotName).RobotManage.setOperationalMode", params: [arcsMode])
    }

    func setFreedrive(_ enabled: Bool) {
        guard ensureConnected("拖动示教") else { return }
        currentSnapshot.freedriveEnabled = enabled
        emitSnapshot()
        sendRpc(method: "\(robotName).RobotManage.freedrive", params: [enabled])
    }

    func runProgram(nodes: [ProgramNode]) {
        guard ensureConnected("运行程序") else { return }
        if currentSnapshot.programState == .paused {
            sendRpc(method: "RuntimeMachine.resume", params: [])
        } else {
            sendRpc(method: "RuntimeMachine.start", params: [])
        }
    }

    func pauseProgram() {
        guard ensureConnected("暂停程序") else { return }
        sendRpc(method: "RuntimeMachine.pause", params: [])
    }

    func stopProgram() {
        guard ensureConnected("停止程序") else { return }
        sendRpc(method: "RuntimeMachine.abort", params: [])
    }

    func stepProgram(nodes: [ProgramNode]) {
        guard ensureConnected("单步执行") else { return }
        sendRpc(method: "RuntimeMachine.step", params: [])
    }

    func setDigitalOutput(index: Int, value: Bool) {
        guard ensureConnected("设置数字输出") else { return }
        sendRpc(method: "\(robotName).IoControl.setStandardDigitalOutput", params: [index, value])
    }

    func setAnalogOutput(index: Int, value: Double) {
        guard ensureConnected("设置模拟输出") else { return }
        sendRpc(method: "\(robotName).IoControl.setStandardAnalogOutput", params: [index, value])
    }

    func setToolDigitalOutput(index: Int, value: Bool) {
        guard ensureConnected("设置工具数字输出") else { return }
        sendRpc(method: "\(robotName).IoControl.setToolDigitalOutput", params: [index, value])
    }

    func setToolVoltage(_ voltage: Int) {
        guard ensureConnected("设置工具电压") else { return }
        sendRpc(method: "\(robotName).IoControl.setToolVoltageOutputDomain", params: [voltage])
    }

    func setCollisionLevel(_ level: Int) {
        guard currentSnapshot.connectionState.isConnected else { return }
        sendRpc(method: "\(robotName).RobotConfig.setCollisionLevel", params: [level])
    }

    // MARK: - JSON-RPC 2.0 WebSocket Engine

    private func ensureConnected(_ action: String) -> Bool {
        guard currentSnapshot.connectionState.isConnected else {
            emitLog(.warn, source: "ARCS", message: "尚未连接真实控制柜，无法执行\(action)")
            return false
        }
        return true
    }

    private func sendRpc(method: String, params: [Any]) {
        guard let ws = webSocketTask else { return }
        let reqId = rpcIdCounter
        rpcIdCounter += 1
        pendingMethods[reqId] = method
        // Keep pending map bounded even if some requests never return
        if pendingMethods.count > 200 {
            let cutoff = reqId - 120
            pendingMethods = pendingMethods.filter { $0.key > cutoff }
        }

        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
            "params": params,
            "id": reqId
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }

        ws.send(.string(text)) { [weak self] error in
            if let error {
                Task { @MainActor [weak self] in
                    self?.emitLog(.error, source: "ARCS-TX", message: "发送 \(method) 失败: \(error.localizedDescription)")
                }
            }
        }
    }

    private func startReceiveLoop() {
        webSocketTask?.receive { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text):
                        self.handleRpcResponse(text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) {
                            self.handleRpcResponse(text)
                        }
                    @unknown default:
                        break
                    }
                    self.startReceiveLoop()
                case .failure(let error):
                    if self.currentSnapshot.connectionState.isConnected {
                        self.emitLog(.error, source: "ARCS-RX", message: "控制柜连接断开: \(error.localizedDescription)")
                        self.disconnect()
                    }
                }
            }
        }
    }

    private func startStatePolling() {
        pollTimer?.invalidate()
        pollTick = 0
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            Task { @MainActor in
                self.pollControllerState()
            }
        }
    }

    private func pollControllerState() {
        guard currentSnapshot.connectionState.isConnected else { return }
        pollTick += 1

        // High-frequency kinematics (~8 Hz)
        sendRpc(method: "\(robotName).RobotState.getJointPositions", params: [])
        sendRpc(method: "\(robotName).RobotState.getTcpPose", params: [])

        // Medium-frequency modes, electrical & I/O (~1.6 Hz)
        if pollTick % 5 == 1 {
            sendRpc(method: "\(robotName).RobotState.getRobotModeType", params: [])
            sendRpc(method: "\(robotName).RobotState.getSafetyModeType", params: [])
            sendRpc(method: "RuntimeMachine.getRuntimeState", params: [])
            sendRpc(method: "\(robotName).MotionControl.getSpeedFraction", params: [])
            sendRpc(method: "\(robotName).RobotState.getTcpSpeed", params: [])
        }
        if pollTick % 8 == 2 {
            sendRpc(method: "\(robotName).RobotState.getMainVoltage", params: [])
            sendRpc(method: "\(robotName).RobotState.getRobotCurrent", params: [])
            sendRpc(method: "\(robotName).RobotState.getJointCurrents", params: [])
            sendRpc(method: "\(robotName).RobotState.getJointTemperatures", params: [])
            sendRpc(method: "\(robotName).IoControl.getStandardDigitalInputs", params: [])
            sendRpc(method: "\(robotName).IoControl.getStandardDigitalOutputs", params: [])
            sendRpc(method: "\(robotName).IoControl.getToolDigitalInputs", params: [])
            sendRpc(method: "\(robotName).IoControl.getToolDigitalOutputs", params: [])
        }
    }

    private func handleRpcResponse(_ jsonText: String) {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

        let reqId = obj["id"] as? Int
        let method = reqId.flatMap { pendingMethods.removeValue(forKey: $0) } ?? ""

        if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String {
            if !method.contains("RobotState.") && !method.contains("IoControl.get") {
                emitLog(.warn, source: "ARCS", message: "\(method) 返回错误: \(msg)")
            }
            return
        }

        guard let result = obj["result"] else { return }

        if method == "getRobotNames", let names = result as? [String], let first = names.first {
            robotName = first
            emitLog(.info, source: "ARCS", message: "识别到机械臂实例: \(first)")
            return
        }

        if method.hasSuffix(".getJointPositions"), let arr = toDoubleArray(result), arr.count >= 6 {
            for i in 0..<6 {
                currentSnapshot.joints[i].angleDeg = arr[i] * 180.0 / .pi
            }
            emitSnapshot()
        } else if method.hasSuffix(".getTcpPose"), let arr = toDoubleArray(result), arr.count >= 6 {
            currentSnapshot.tcpPose = CartesianPose(
                x: arr[0] * 1000.0,
                y: arr[1] * 1000.0,
                z: arr[2] * 1000.0,
                rx: arr[3] * 180.0 / .pi,
                ry: arr[4] * 180.0 / .pi,
                rz: arr[5] * 180.0 / .pi
            )
            emitSnapshot()
        } else if method.hasSuffix(".getTcpSpeed"), let arr = toDoubleArray(result), arr.count >= 3 {
            let speedMps = sqrt(arr[0] * arr[0] + arr[1] * arr[1] + arr[2] * arr[2])
            currentSnapshot.tcpSpeedMMPerSec = speedMps * 1000.0
            emitSnapshot()
        } else if method.hasSuffix(".getRobotModeType"), let modeStr = result as? String {
            currentSnapshot.robotMode = mapRobotMode(modeStr)
            if currentSnapshot.robotMode.isPowered && currentSnapshot.safetyChecksum == "? ? ? ?" {
                currentSnapshot.safetyChecksum = "ARCS"
            } else if !currentSnapshot.robotMode.isPowered {
                currentSnapshot.safetyChecksum = "? ? ? ?"
            }
            emitSnapshot()
        } else if method.hasSuffix(".getSafetyModeType"), let safetyStr = result as? String {
            let lower = safetyStr.lowercased()
            currentSnapshot.safetyMode = lower.contains("normal") || lower.contains("reduced") ? .normal : .undefined
            emitSnapshot()
        } else if method == "RuntimeMachine.getRuntimeState", let stateStr = result as? String {
            let lower = stateStr.lowercased()
            if lower.contains("run") {
                currentSnapshot.programState = .running
            } else if lower.contains("paus") {
                currentSnapshot.programState = .paused
            } else {
                currentSnapshot.programState = .stopped
            }
            emitSnapshot()
        } else if method.hasSuffix(".getSpeedFraction"), let frac = result as? Double {
            currentSnapshot.speedPercent = max(1, min(100, Int((frac * 100.0).rounded())))
            emitSnapshot()
        } else if method.hasSuffix(".getMainVoltage"), let v = result as? Double {
            currentSnapshot.metrics.mainVoltageV = v
            currentSnapshot.metrics.averagePowerW = v * currentSnapshot.metrics.robotCurrentA
            emitSnapshot()
        } else if method.hasSuffix(".getRobotCurrent"), let c = result as? Double {
            currentSnapshot.metrics.robotCurrentA = c
            currentSnapshot.metrics.averagePowerW = currentSnapshot.metrics.mainVoltageV * c
            emitSnapshot()
        } else if method.hasSuffix(".getJointCurrents"), let arr = toDoubleArray(result), arr.count >= 6 {
            for i in 0..<6 { currentSnapshot.joints[i].currentAmp = arr[i] }
            emitSnapshot()
        } else if method.hasSuffix(".getJointTemperatures"), let arr = toDoubleArray(result), arr.count >= 6 {
            for i in 0..<6 { currentSnapshot.joints[i].temperatureC = arr[i] }
            emitSnapshot()
        } else if method.hasSuffix(".getStandardDigitalInputs") {
            currentSnapshot.ioState.digitalInputs = decodeBoolBits(result, count: 16)
            emitSnapshot()
        } else if method.hasSuffix(".getStandardDigitalOutputs") {
            currentSnapshot.ioState.digitalOutputs = decodeBoolBits(result, count: 16)
            emitSnapshot()
        } else if method.hasSuffix(".getToolDigitalInputs") {
            currentSnapshot.ioState.toolDigitalInputs = decodeBoolBits(result, count: 4)
            emitSnapshot()
        } else if method.hasSuffix(".getToolDigitalOutputs") {
            currentSnapshot.ioState.toolDigitalOutputs = decodeBoolBits(result, count: 4)
            emitSnapshot()
        }
    }

    private func mapRobotMode(_ raw: String) -> RobotMode {
        let lower = raw.lowercased()
        if lower.contains("poweroff") || lower.contains("disconnected") || lower.contains("no_controller") {
            return .powerOff
        }
        if lower.contains("boot") || lower.contains("confirm") {
            return .poweringOn
        }
        if lower.contains("poweron") {
            return .poweredOn
        }
        if lower.contains("idle") {
            return .idle
        }
        if lower.contains("backdrive") || lower.contains("brake") {
            return .brakeReleased
        }
        if lower.contains("running") {
            return .running
        }
        return .idle
    }

    private func toDoubleArray(_ raw: Any) -> [Double]? {
        if let doubles = raw as? [Double] { return doubles }
        if let nums = raw as? [NSNumber] { return nums.map(\.doubleValue) }
        return nil
    }

    private func decodeBoolBits(_ raw: Any, count: Int) -> [Bool] {
        if let bools = raw as? [Bool] {
            return (0..<count).map { $0 < bools.count ? bools[$0] : false }
        }
        if let mask = raw as? Int {
            return (0..<count).map { (mask & (1 << $0)) != 0 }
        }
        if let num = raw as? NSNumber {
            let mask = num.intValue
            return (0..<count).map { (mask & (1 << $0)) != 0 }
        }
        return Array(repeating: false, count: count)
    }

    private func emitSnapshot() {
        onSnapshot?(currentSnapshot)
    }

    private func emitLog(_ level: LogLevel, source: String, message: String) {
        onLog?(RobotLogEntry(level: level, source: source, message: message))
    }
}
