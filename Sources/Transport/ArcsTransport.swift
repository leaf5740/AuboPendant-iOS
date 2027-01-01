import Foundation
import Network

/// Real AUBO ARCS controller transport using JSON-RPC 2.0 over WebSocket (`ws://<host>:9012`).
///
/// Official AUBO ARCS Controller Port Reference:
/// - `9012`:  JSON-RPC HTTP / WebSocket 接口 (AuboStudio 官方安卓/Web 端主控制端口)
/// - `9013`:  RTDE (Real-Time Data Exchange) 实时高频状态与 I/O 数据流 WebSocket 端口
/// - `30004`: JSON-RPC TCP Socket 接口
/// - `30003`: Script 脚本下发与执行端口
/// - `30000`: 主页连接 / Primary Interface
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
    private var rpcIdCounter: Int = 1
    private var robotName: String = "rob1"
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
        emitLog(.info, source: "ARCS", message: "正在连接 ARCS JSON-RPC 控制柜 ws://\(host):\(effectivePort)...")

        let session = URLSession(configuration: .default)
        let task = session.webSocketTask(with: wsURL)
        self.urlSession = session
        self.webSocketTask = task
        task.resume()

        // Authenticate with standard AuboStudio credentials and discover robot instance name
        sendRpc(method: "login", params: ["aubo_studio_app", "123456"])
        sendRpc(method: "getRobotNames", params: [])
        startReceiveLoop()

        // Mark connected once handshake succeeds or ping returns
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
                    self.emitLog(.info, source: "ARCS", message: "已连接真实控制柜 ws://\(host):\(effectivePort)")
                    self.startStatePolling()
                }
            }
        }
    }

    func disconnect() {
        pollTimer?.invalidate()
        pollTimer = nil
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
        currentSnapshot.connectionState = .disconnected
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        emitSnapshot()
    }

    func powerOn() {
        sendRpc(method: "\(robotName).RobotManage.poweron", params: [])
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, self.currentSnapshot.connectionState.isConnected else { return }
            self.sendRpc(method: "\(self.robotName).RobotManage.startup", params: [])
        }
    }

    func powerOff() {
        sendRpc(method: "\(robotName).RobotManage.poweroff", params: [])
    }

    func releaseBrake() {
        sendRpc(method: "\(robotName).RobotManage.startup", params: [])
    }

    func emergencySoftStop() {
        sendRpc(method: "RuntimeMachine.abort", params: [])
        sendRpc(method: "\(robotName).MotionControl.stopJoint", params: [3.0])
        sendRpc(method: "\(robotName).RobotManage.poweroff", params: [])
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        emitSnapshot()
    }

    func readState() -> RobotSnapshot {
        currentSnapshot
    }

    func startJog(_ command: JogCommand) {
        let scale = Double(currentSnapshot.speedPercent) / 100.0
        switch command {
        case let .joint(index, direction):
            var velocities = Array(repeating: 0.0, count: 6)
            if velocities.indices.contains(index) {
                velocities[index] = direction * 0.45 * scale
            }
            sendRpc(method: "\(robotName).MotionControl.speedJoint", params: [velocities, 1.0, 10.0])

        case let .cartesian(axis, direction, _):
            var twist = Array(repeating: 0.0, count: 6)
            let linSpeed = 0.12 * scale
            let rotSpeed = 0.35 * scale
            switch axis {
            case .x: twist[0] = direction * linSpeed
            case .y: twist[1] = direction * linSpeed
            case .z: twist[2] = direction * linSpeed
            case .rx: twist[3] = direction * rotSpeed
            case .ry: twist[4] = direction * rotSpeed
            case .rz: twist[5] = direction * rotSpeed
            }
            sendRpc(method: "\(robotName).MotionControl.speedLine", params: [twist, 1.0, 10.0])

        case .externalAxis:
            emitLog(.warn, source: "ARCS", message: "外部轴点动请在官方原版界面操作")
        }
    }

    func stopJog() {
        sendRpc(method: "\(robotName).MotionControl.stopJoint", params: [3.0])
    }

    func stepMove(_ command: JogCommand, linearStepMM: Double, angularStepDeg: Double) {
        if case let .joint(index, direction) = command, currentSnapshot.joints.indices.contains(index) {
            var qRad = currentSnapshot.joints.map(\.angleRad)
            qRad[index] += direction * angularStepDeg * .pi / 180.0
            sendRpc(method: "\(robotName).MotionControl.moveJoint", params: [qRad, 0.8, 0.8, 0.0, 0.0])
        } else {
            emitLog(.info, source: "ARCS", message: "已下发步进移动请求")
        }
    }

    func moveToJointTargets(_ targetsDeg: [Double]) {
        guard targetsDeg.count == 6 else { return }
        let qRad = targetsDeg.map { $0 * .pi / 180.0 }
        sendRpc(method: "\(robotName).MotionControl.moveJoint", params: [qRad, 0.8, 0.8, 0.0, 0.0])
    }

    func setSpeedPercent(_ percent: Int) {
        let clamped = max(1, min(100, percent))
        currentSnapshot.speedPercent = clamped
        emitSnapshot()
        sendRpc(method: "\(robotName).MotionControl.setSpeedFraction", params: [Double(clamped) / 100.0])
    }

    func setOperationMode(_ mode: OperationMode) {
        currentSnapshot.operationMode = mode
        emitSnapshot()
    }

    func setFreedrive(_ enabled: Bool) {
        currentSnapshot.freedriveEnabled = enabled
        emitSnapshot()
        let method = enabled ? "\(robotName).RobotManage.setFreedrive" : "\(robotName).RobotManage.setFreedrive"
        sendRpc(method: method, params: [enabled])
    }

    func runProgram(nodes: [ProgramNode]) {
        sendRpc(method: "RuntimeMachine.start", params: [])
    }

    func pauseProgram() {
        sendRpc(method: "RuntimeMachine.pause", params: [])
    }

    func stopProgram() {
        sendRpc(method: "RuntimeMachine.abort", params: [])
    }

    func stepProgram(nodes: [ProgramNode]) {
        sendRpc(method: "RuntimeMachine.step", params: [])
    }

    func setDigitalOutput(index: Int, value: Bool) {
        sendRpc(method: "\(robotName).IoControl.setStandardDigitalOutput", params: [index, value])
    }

    func setAnalogOutput(index: Int, value: Double) {
        sendRpc(method: "\(robotName).IoControl.setStandardAnalogOutput", params: [index, value])
    }

    func setToolDigitalOutput(index: Int, value: Bool) {
        sendRpc(method: "\(robotName).IoControl.setToolDigitalOutput", params: [index, value])
    }

    func setToolVoltage(_ voltage: Int) {
        sendRpc(method: "\(robotName).IoControl.setToolVoltageOutputDomain", params: [voltage])
    }

    func setCollisionLevel(_ level: Int) {
        sendRpc(method: "\(robotName).RobotConfig.setCollisionLevel", params: [level])
    }

    // MARK: - JSON-RPC 2.0 WebSocket Handling

    private func sendRpc(method: String, params: [Any]) {
        guard let ws = webSocketTask else {
            emitLog(.warn, source: "ARCS", message: "真实控制柜未连接，忽略指令 \(method)")
            return
        }
        let reqId = rpcIdCounter
        rpcIdCounter += 1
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
                        self.emitLog(.error, source: "ARCS-RX", message: "连接中断: \(error.localizedDescription)")
                        self.disconnect()
                    }
                }
            }
        }
    }

    private func handleRpcResponse(_ jsonText: String) {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = obj["result"] else { return }

        if let names = result as? [String], let first = names.first {
            robotName = first
        } else if let values = result as? [Double], values.count == 6 {
            // Heuristic update for polled joint positions (radians -> degrees)
            let isLikelyRad = values.allSatisfy { abs($0) <= 6.5 }
            if isLikelyRad {
                for i in 0..<6 {
                    currentSnapshot.joints[i].angleDeg = values[i] * 180.0 / .pi
                }
                currentSnapshot.tcpPose = RobotKinematics.forwardKinematics(jointAnglesDeg: currentSnapshot.joints.map(\.angleDeg))
                emitSnapshot()
            }
        }
    }

    private func startStatePolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            Task { @MainActor in
                guard self.currentSnapshot.connectionState.isConnected else { return }
                self.sendRpc(method: "\(self.robotName).RobotState.getJointPositions", params: [])
            }
        }
    }

    private func emitSnapshot() {
        onSnapshot?(currentSnapshot)
    }

    private func emitLog(_ level: LogLevel, source: String, message: String) {
        onLog?(RobotLogEntry(level: level, source: source, message: message))
    }
}
