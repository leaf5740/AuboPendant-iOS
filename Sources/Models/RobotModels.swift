import Foundation

enum PrimaryTab: String, CaseIterable, Identifiable {
    case home = "主页"
    case programming = "编程"
    case configuration = "配置"
    case move = "移动"
    case io = "I/O"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .home: return "house.fill"
        case .programming: return "doc.text.fill"
        case .configuration: return "slider.horizontal.3"
        case .move: return "move.3d"
        case .io: return "bolt.horizontal.circle.fill"
        }
    }
}

enum RobotSeries: String, CaseIterable, Identifiable {
    case iSeries = "i 系列 (经典协作)"
    case iSSeries = "iS 系列 (工业重载)"
    case cSeries = "C 系列 (轻量化)"
    case eSeries = "E 系列 (科教智研)"
    case sSeries = "S 系列 (行业高性能)"

    var id: String { rawValue }
}

enum ControllerSystemType: String, CaseIterable, Identifiable {
    case simulation = "仿真 (Mock)"
    case arcs = "新系统 ARCS (9012)"
    case peLegacy = "旧系统 AuboPE (8899)"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .simulation: return "仿真: 开"
        case .arcs: return "ARCS 新系统"
        case .peLegacy: return "PE 旧系统"
        }
    }

    var defaultPort: Int {
        switch self {
        case .simulation: return 30000
        case .arcs: return 9012
        case .peLegacy: return 8899
        }
    }
}

enum RobotArmModel: String, CaseIterable, Identifiable {
    // i 系列（支持旧系统 PE 与新系统 ARCS）
    case auboI3 = "AUBO-i3"
    case auboI5 = "AUBO-i5"
    case auboI7 = "AUBO-i7"
    case auboI10 = "AUBO-i10"
    case auboI12 = "AUBO-i12"
    case auboI16 = "AUBO-i16"
    case auboI20 = "AUBO-i20"

    // iS 系列（新系统 ARCS 为主）
    case auboIS5 = "AUBO-iS5"
    case auboIS7 = "AUBO-iS7"
    case auboIS10 = "AUBO-iS10"
    case auboIS20 = "AUBO-iS20"
    case auboIS35 = "AUBO-iS35"

    // C 系列
    case auboC3 = "AUBO-C3"
    case auboC5 = "AUBO-C5"

    // E 系列
    case auboE3 = "AUBO-E3"
    case auboE5 = "AUBO-E5"
    case auboE10 = "AUBO-E10"

    // S 系列
    case auboS3 = "AUBO-S3"
    case auboS5 = "AUBO-S5"
    case auboS10 = "AUBO-S10"
    case auboS20 = "AUBO-S20"
    case auboS30 = "AUBO-S30"

    var id: String { rawValue }

    var series: RobotSeries {
        switch self {
        case .auboI3, .auboI5, .auboI7, .auboI10, .auboI12, .auboI16, .auboI20: return .iSeries
        case .auboIS5, .auboIS7, .auboIS10, .auboIS20, .auboIS35: return .iSSeries
        case .auboC3, .auboC5: return .cSeries
        case .auboE3, .auboE5, .auboE10: return .eSeries
        case .auboS3, .auboS5, .auboS10, .auboS20, .auboS30: return .sSeries
        }
    }

    var payloadKg: Double {
        switch self {
        case .auboI3, .auboC3, .auboE3, .auboS3: return 3.0
        case .auboI5, .auboIS5, .auboC5, .auboE5, .auboS5: return 5.0
        case .auboI7, .auboIS7: return 7.0
        case .auboI10, .auboIS10, .auboE10, .auboS10: return 10.0
        case .auboI12: return 12.0
        case .auboI16: return 16.0
        case .auboI20, .auboIS20, .auboS20: return 20.0
        case .auboS30: return 30.0
        case .auboIS35: return 35.0
        }
    }

    var reachMM: Int {
        switch self {
        case .auboI3, .auboC3, .auboE3, .auboS3: return 625
        case .auboI5, .auboIS5, .auboC5, .auboE5, .auboS5: return 886
        case .auboI7, .auboIS7: return 886
        case .auboI10, .auboIS10, .auboE10, .auboS10: return 1350
        case .auboI12: return 1200
        case .auboI16: return 967
        case .auboI20, .auboIS20, .auboS20: return 1650
        case .auboS30, .auboIS35: return 1700
        }
    }

    var supportedSystemsLabel: String {
        switch series {
        case .iSeries: return "ARCS / PE"
        default: return "ARCS"
        }
    }

    static func models(in series: RobotSeries) -> [RobotArmModel] {
        allCases.filter { $0.series == series }
    }
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case failed(String)

    var label: String {
        switch self {
        case .disconnected: return "未连接"
        case .connecting: return "连接中..."
        case .connected: return "已连接"
        case .failed(let reason): return "连接失败(\(reason))"
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

enum OperationMode: String, CaseIterable, Identifiable {
    case manual = "手动"
    case auto = "自动"
    case linkage = "联动"
    case local = "本地"

    var id: String { rawValue }
}

enum RobotMode: String, CaseIterable, Identifiable {
    case powerOff = "断电"
    case poweringOn = "上电中"
    case poweredOn = "上电"
    case idle = "空闲"
    case brakeReleased = "刹车释放"
    case running = "运行"

    var id: String { rawValue }

    var isPowered: Bool {
        switch self {
        case .powerOff, .poweringOn:
            return false
        case .poweredOn, .idle, .brakeReleased, .running:
            return true
        }
    }

    var canMove: Bool {
        switch self {
        case .idle, .brakeReleased, .running:
            return true
        default:
            return false
        }
    }
}

enum SafetyMode: String, CaseIterable, Identifiable {
    case undefined = "未定义"
    case normal = "正常"

    var id: String { rawValue }
}

enum ProgramExecutionState: String {
    case stopped = "已停止"
    case running = "运行中"
    case paused = "已暂停"
}

struct CartesianPose: Equatable {
    var x: Double
    var y: Double
    var z: Double
    var rx: Double
    var ry: Double
    var rz: Double

    static let zero = CartesianPose(x: 0, y: 0, z: 0, rx: 0, ry: 0, rz: 0)
}

struct JointState: Identifiable, Equatable {
    let id: Int
    let name: String
    var angleDeg: Double
    var velocityDegPerSec: Double
    var currentAmp: Double
    var temperatureC: Double
    let minDeg: Double
    let maxDeg: Double

    var angleRad: Double {
        angleDeg * .pi / 180.0
    }
}

struct ExternalAxisState: Identifiable, Equatable {
    let id: Int
    let name: String
    var position: Double
    let unit: String
    let minVal: Double
    let maxVal: Double
}

struct MonitorMetrics: Equatable {
    var mainVoltageV: Double
    var averagePowerW: Double
    var robotCurrentA: Double
    var ioCurrentA: Double
    var toolCurrentMA: Double
    var collisionLevel: Int
    var uptimeSeconds: Int

    var uptimeComponents: (days: Int, hours: Int, minutes: Int, seconds: Int) {
        let days = uptimeSeconds / 86400
        let hours = (uptimeSeconds % 86400) / 3600
        let minutes = (uptimeSeconds % 3600) / 60
        let seconds = uptimeSeconds % 60
        return (days, hours, minutes, seconds)
    }

    static let initial = MonitorMetrics(
        mainVoltageV: 48.2,
        averagePowerW: 42.5,
        robotCurrentA: 0.88,
        ioCurrentA: 0.14,
        toolCurrentMA: 118.0,
        collisionLevel: 6,
        uptimeSeconds: 184_520
    )
}

struct IOState: Equatable {
    var digitalInputs: [Bool]
    var digitalOutputs: [Bool]
    var analogInputs: [Double]
    var analogOutputs: [Double]
    var toolDigitalInputs: [Bool]
    var toolDigitalOutputs: [Bool]
    var toolAnalogInputs: [Double]
    var toolVoltage: Int

    static let initial = IOState(
        digitalInputs: [true, false, true, false, false, false, true, false, false, false, false, false, false, false, false, false],
        digitalOutputs: [false, true, false, false, false, false, false, false, false, false, false, false, false, false, false, false],
        analogInputs: [2.45, 5.10, 0.00, 1.25],
        analogOutputs: [0.00, 3.30, 0.00, 0.00],
        toolDigitalInputs: [true, false, false, false],
        toolDigitalOutputs: [false, false, false, false],
        toolAnalogInputs: [1.82, 0.05],
        toolVoltage: 24
    )
}

struct LinkageIOMapping: Identifiable, Equatable {
    let id: UUID
    var direction: String
    var pinName: String
    var functionName: String
    var enabled: Bool

    init(id: UUID = UUID(), direction: String, pinName: String, functionName: String, enabled: Bool) {
        self.id = id
        self.direction = direction
        self.pinName = pinName
        self.functionName = functionName
        self.enabled = enabled
    }
}

struct ModbusSignal: Identifiable, Equatable {
    let id: UUID
    var name: String
    var ipAddress: String
    var port: Int
    var slaveId: Int
    var signalType: String
    var address: Int
    var value: Int
    var connected: Bool

    init(
        id: UUID = UUID(),
        name: String,
        ipAddress: String = "127.0.0.1",
        port: Int = 502,
        slaveId: Int = 1,
        signalType: String,
        address: Int,
        value: Int,
        connected: Bool = true
    ) {
        self.id = id
        self.name = name
        self.ipAddress = ipAddress
        self.port = port
        self.slaveId = slaveId
        self.signalType = signalType
        self.address = address
        self.value = value
        self.connected = connected
    }
}

struct RobotVariable: Identifiable, Equatable {
    let id: UUID
    var name: String
    var typeName: String
    var value: String
    var scope: String

    init(id: UUID = UUID(), name: String, typeName: String, value: String, scope: String = "全局") {
        self.id = id
        self.name = name
        self.typeName = typeName
        self.value = value
        self.scope = scope
    }
}

enum LogLevel: String, CaseIterable {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERROR"
}

struct RobotLogEntry: Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let level: LogLevel
    let source: String
    let message: String

    init(id: UUID = UUID(), timestamp: Date = Date(), level: LogLevel, source: String, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.source = source
        self.message = message
    }
}

enum ProgramNodeCategory: String, CaseIterable, Identifiable {
    case basic = "基础"
    case advanced = "高级"
    case template = "模板"

    var id: String { rawValue }
}

enum ProgramNodeKind: String, CaseIterable, Identifiable {
    case moveJ = "关节移动 (MoveJ)"
    case moveL = "直线移动 (MoveL)"
    case waypoint = "路点 (Waypoint)"
    case wait = "等待 (Wait)"
    case setDO = "设置 I/O (Set)"
    case popup = "弹窗提示 (Popup)"
    case loop = "循环 (Loop)"
    case condition = "条件分支 (If)"
    case subprogram = "子程序 (SubProgram)"
    case forceControl = "力控模式 (Force)"
    case palletTemplate = "码垛模板 (Pallet)"
    case visionPickTemplate = "视觉抓取模板 (Vision)"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .moveJ: return "MoveJ"
        case .moveL: return "MoveL"
        case .waypoint: return "路点"
        case .wait: return "等待"
        case .setDO: return "设置 I/O"
        case .popup: return "弹窗"
        case .loop: return "循环"
        case .condition: return "条件 If"
        case .subprogram: return "子程序"
        case .forceControl: return "力控"
        case .palletTemplate: return "码垛模板"
        case .visionPickTemplate: return "视觉抓取"
        }
    }

    var category: ProgramNodeCategory {
        switch self {
        case .moveJ, .moveL, .waypoint, .wait, .setDO, .popup:
            return .basic
        case .loop, .condition, .subprogram, .forceControl:
            return .advanced
        case .palletTemplate, .visionPickTemplate:
            return .template
        }
    }

    var iconName: String {
        switch self {
        case .moveJ: return "arrow.triangle.turn.up.right.diamond"
        case .moveL: return "arrow.up.right"
        case .waypoint: return "mappin.circle"
        case .wait: return "clock"
        case .setDO: return "switch.2"
        case .popup: return "text.bubble"
        case .loop: return "repeat"
        case .condition: return "arrow.triangle.branch"
        case .subprogram: return "square.stack.3d.up"
        case .forceControl: return "gauge.with.needle"
        case .palletTemplate: return "square.grid.3x3"
        case .visionPickTemplate: return "camera.viewfinder"
        }
    }
}

struct ProgramNode: Identifiable, Equatable {
    let id: UUID
    var kind: ProgramNodeKind
    var title: String
    var indentLevel: Int
    var isReady: Bool
    var isSuppressed: Bool
    var hasBreakpoint: Bool
    var waypointJoints: [Double]
    var waitSeconds: Double
    var ioPort: Int
    var ioValue: Bool
    var loopCount: Int
    var moveSpeedPercent: Int
    var blendRadiusMM: Double
    var comment: String

    init(
        id: UUID = UUID(),
        kind: ProgramNodeKind,
        title: String,
        indentLevel: Int = 0,
        isReady: Bool = true,
        isSuppressed: Bool = false,
        hasBreakpoint: Bool = false,
        waypointJoints: [Double] = [0, -15, 75, 0, 90, 0],
        waitSeconds: Double = 1.0,
        ioPort: Int = 0,
        ioValue: Bool = true,
        loopCount: Int = 3,
        moveSpeedPercent: Int = 50,
        blendRadiusMM: Double = 0.0,
        comment: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.indentLevel = indentLevel
        self.isReady = isReady
        self.isSuppressed = isSuppressed
        self.hasBreakpoint = hasBreakpoint
        self.waypointJoints = waypointJoints
        self.waitSeconds = waitSeconds
        self.ioPort = ioPort
        self.ioValue = ioValue
        self.loopCount = loopCount
        self.moveSpeedPercent = moveSpeedPercent
        self.blendRadiusMM = blendRadiusMM
        self.comment = comment
    }

    var summaryText: String {
        switch kind {
        case .moveJ, .moveL:
            return "速度 \(moveSpeedPercent)% | 交融 \(String(format: "%.0f", blendRadiusMM))mm"
        case .waypoint:
            if !isReady { return "未示教目标路点（请点击设当前位姿）" }
            let vals = waypointJoints.prefix(3).map { String(format: "%.1f°", $0) }.joined(separator: ", ")
            return "J1..J3: [\(vals)]"
        case .wait:
            return "延时 \(String(format: "%.1f", waitSeconds)) s"
        case .setDO:
            return "DO_\(String(format: "%02d", ioPort)) = \(ioValue ? "HIGH(1)" : "LOW(0)")"
        case .popup:
            return comment.isEmpty ? "操作员确认提示" : comment
        case .loop:
            return "循环次数: \(loopCount) 次"
        case .condition:
            return "DI_\(String(format: "%02d", ioPort)) == \(ioValue ? "1" : "0")"
        case .subprogram:
            return isReady ? "调用子程序: sub_pick.aubo" : "未指定子程序路径"
        case .forceControl:
            return isReady ? "Z轴恒力 15.0 N" : "未标定力传感器零点"
        case .palletTemplate:
            return isReady ? "3×3 矩阵码垛" : "待示教基准角点"
        case .visionPickTemplate:
            return isReady ? "相机 TCP 触发抓取" : "未绑定视觉坐标系"
        }
    }
}

struct RobotConfiguration: Equatable {
    var fileName: String = "default.config"
    var isDirty: Bool = false

    // General
    var tcpName: String = "Default_Flange"
    var tcpX: Double = 0.0
    var tcpY: Double = 0.0
    var tcpZ: Double = 120.0
    var tcpRX: Double = 0.0
    var tcpRY: Double = 0.0
    var tcpRZ: Double = 0.0
    var payloadMassKg: Double = 2.5
    var comX: Double = 0.0
    var comY: Double = 0.0
    var comZ: Double = 45.0
    var mountTiltDeg: Double = 0.0
    var startupProgram: String = "demo_pick_place.aubo"

    // Safety
    var maxJointSpeedDegPerSec: Double = 180.0
    var maxTcpSpeedMMPerSec: Double = 1000.0
    var maxPowerW: Double = 300.0
    var maxForceN: Double = 150.0
    var collisionLevel: Int = 6
    var safetyPlaneEnabled: Bool = true
    var safetyPlaneZMM: Double = -50.0

    // Fieldbus
    var modbusServerEnabled: Bool = true
    var modbusPort: Int = 502
    var profinetEnabled: Bool = false
    var profinetStationName: String = "aubo-i5-station"
    var ethernetIPEnabled: Bool = false
}

enum MoveControlMode: String, CaseIterable, Identifiable {
    case basic = "基础模式"
    case step = "步进模式"
    case freedrive = "拖动示教"

    var id: String { rawValue }
}

enum MoveAxisGroup: String, CaseIterable, Identifiable {
    case robot = "机器人"
    case external = "外部轴"

    var id: String { rawValue }
}

enum CoordinateFrame: String, CaseIterable, Identifiable {
    case base = "基座标"
    case tool = "工具坐标"
    case user = "用户坐标"

    var id: String { rawValue }
}

enum CartesianAxis: String, CaseIterable, Identifiable {
    case x = "X"
    case y = "Y"
    case z = "Z"
    case rx = "RX"
    case ry = "RY"
    case rz = "RZ"

    var id: String { rawValue }

    var isLinear: Bool {
        switch self {
        case .x, .y, .z: return true
        case .rx, .ry, .rz: return false
        }
    }
}

enum JogCommand: Equatable {
    case joint(index: Int, direction: Double)
    case cartesian(axis: CartesianAxis, direction: Double, frame: CoordinateFrame)
    case externalAxis(index: Int, direction: Double)
}

struct RobotSnapshot: Equatable {
    var connectionState: ConnectionState
    var isSimulation: Bool
    var operationMode: OperationMode
    var robotMode: RobotMode
    var safetyMode: SafetyMode
    var programState: ProgramExecutionState
    var safetyChecksum: String
    var speedPercent: Int
    var tcpSpeedMMPerSec: Double
    var joints: [JointState]
    var externalAxes: [ExternalAxisState]
    var tcpPose: CartesianPose
    var metrics: MonitorMetrics
    var ioState: IOState
    var freedriveEnabled: Bool
    var activeProgramLineIndex: Int?
}
