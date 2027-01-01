import Foundation
import Network

/// Legacy AUBO PE (V4.x / CB4 controller) transport over TCP port `8899`.
///
/// Important compatibility note:
/// - Official AUBO Android AuboStudio only targets the newer ARCS OS (WebSocket JSON-RPC `9012` / RTDE `9013`).
/// - Legacy AuboPE (V4.x) controllers expose TCP port `8899` using the classic C++/libpyauboi5 binary/service protocol.
/// - This transport establishes a real TCP session to port `8899` using Apple's native `Network` framework,
///   verifies controller reachability & logs received frames without hardcoding unverified proprietary binary packets.
@MainActor
final class PeLegacyTransport: RobotTransport {
    let displayName = "AuboPE 旧系统控制柜 (TCP 8899)"

    var onSnapshot: ((RobotSnapshot) -> Void)?
    var onLog: ((RobotLogEntry) -> Void)?

    private(set) var currentSnapshot: RobotSnapshot

    private var connection: NWConnection?
    private let networkQueue = DispatchQueue(label: "com.local.aubopendant.pe8899")
    private var connectedHost: String = "192.168.1.100"
    private var connectedPort: Int = 8899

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
        let effectivePort = (port == 30000 || port == 9012) ? 8899 : port
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: effectivePort)), effectivePort > 0 else {
            currentSnapshot.connectionState = .failed("端口无效")
            emitSnapshot()
            return
        }

        connectedHost = host
        connectedPort = effectivePort
        currentSnapshot.connectionState = .connecting
        emitSnapshot()
        emitLog(.info, source: "PE-8899", message: "正在连接旧系统 AuboPE 控制柜 \(host):\(effectivePort)...")

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        self.connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                self?.handleState(state)
            }
        }
        conn.start(queue: networkQueue)
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
        currentSnapshot.connectionState = .disconnected
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        emitSnapshot()
    }

    func powerOn() {
        logLegacyUnsupported("robot_startup (上电/释放抱闸)")
    }

    func powerOff() {
        logLegacyUnsupported("robot_shutdown (断电)")
    }

    func releaseBrake() {
        logLegacyUnsupported("robot_startup (释放抱闸)")
    }

    func emergencySoftStop() {
        logLegacyUnsupported("robot_fast_stop / shutdown")
        currentSnapshot.robotMode = .powerOff
        currentSnapshot.safetyMode = .undefined
        currentSnapshot.safetyChecksum = "? ? ? ?"
        emitSnapshot()
    }

    func readState() -> RobotSnapshot { currentSnapshot }
    func startJog(_ command: JogCommand) { logLegacyUnsupported("jog(\(command))") }
    func stopJog() { logLegacyUnsupported("stop_jog") }
    func stepMove(_ command: JogCommand, linearStepMM: Double, angularStepDeg: Double) { logLegacyUnsupported("step_move") }
    func moveToJointTargets(_ targetsDeg: [Double]) { logLegacyUnsupported("movej") }

    func setSpeedPercent(_ percent: Int) {
        currentSnapshot.speedPercent = max(1, min(100, percent))
        emitSnapshot()
    }

    func setOperationMode(_ mode: OperationMode) {
        currentSnapshot.operationMode = mode
        emitSnapshot()
    }

    func setFreedrive(_ enabled: Bool) { logLegacyUnsupported("freedrive(\(enabled))") }
    func runProgram(nodes: [ProgramNode]) { logLegacyUnsupported("program_start") }
    func pauseProgram() { logLegacyUnsupported("program_pause") }
    func stopProgram() { logLegacyUnsupported("program_stop") }
    func stepProgram(nodes: [ProgramNode]) { logLegacyUnsupported("program_step") }
    func setDigitalOutput(index: Int, value: Bool) { logLegacyUnsupported("set_board_io_status(DO_\(index), \(value))") }
    func setAnalogOutput(index: Int, value: Double) { logLegacyUnsupported("set_analog_io(AO_\(index))") }
    func setToolDigitalOutput(index: Int, value: Bool) { logLegacyUnsupported("set_tool_digital_io(TDO_\(index))") }
    func setToolVoltage(_ voltage: Int) { logLegacyUnsupported("set_tool_power_type(\(voltage)V)") }
    func setCollisionLevel(_ level: Int) { logLegacyUnsupported("set_collision_class(\(level))") }

    private func handleState(_ state: NWConnection.State) {
        switch state {
        case .ready:
            currentSnapshot.connectionState = .connected
            emitSnapshot()
            emitLog(
                .info,
                source: "PE-8899",
                message: "已建立旧系统 AuboPE TCP 通道 \(connectedHost):\(connectedPort)。提示：官方安卓 AuboStudio 仅完整支持新系统 ARCS (9012/9013)；旧系统 PE 控制柜请通过官方 PE-to-ARCS 升级或部署 8899 网关后实现全量示教控制。"
            )
            startReceiveLoop()
        case .failed(let error):
            currentSnapshot.connectionState = .failed("连接失败")
            emitSnapshot()
            emitLog(.error, source: "PE-8899", message: "旧系统 8899 连接失败: \(error.localizedDescription)")
        case .waiting(let error):
            currentSnapshot.connectionState = .failed("等待网络")
            emitSnapshot()
            emitLog(.warn, source: "PE-8899", message: "旧系统 8899 等待网络: \(error.localizedDescription)")
        case .cancelled:
            currentSnapshot.connectionState = .disconnected
            emitSnapshot()
        default:
            break
        }
    }

    private func startReceiveLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let data, !data.isEmpty {
                    self.emitLog(.info, source: "PE-8899", message: "收到 PE 控制柜原始数据 \(data.count) 字节")
                }
                if !isComplete {
                    self.startReceiveLoop()
                }
            }
        }
    }

    private func logLegacyUnsupported(_ action: String) {
        emitLog(.warn, source: "PE-8899", message: "旧系统 AuboPE (8899) 私有二进制协议未开放明文指令 [\(action)]；建议升级至 ARCS 新系统以获得与安卓端一致的完整无线示教功能。")
    }

    private func emitSnapshot() { onSnapshot?(currentSnapshot) }
    private func emitLog(_ level: LogLevel, source: String, message: String) {
        onLog?(RobotLogEntry(level: level, source: source, message: message))
    }
}
