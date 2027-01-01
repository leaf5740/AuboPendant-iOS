import Foundation

/// Unified robot controller communication abstraction.
/// Default implementation: `MockRobotTransport` (local 6-DOF simulator).
/// Hardware controller skeleton: `ArcsTransport` (Apple `Network` framework).
@MainActor
protocol RobotTransport: AnyObject {
    var displayName: String { get }
    var currentSnapshot: RobotSnapshot { get }
    var onSnapshot: ((RobotSnapshot) -> Void)? { get set }
    var onLog: ((RobotLogEntry) -> Void)? { get set }

    func connect(host: String, port: Int)
    func disconnect()

    func powerOn()
    func powerOff()
    func releaseBrake()
    func emergencySoftStop()

    func readState() -> RobotSnapshot

    func startJog(_ command: JogCommand)
    func stopJog()
    func stepMove(_ command: JogCommand, linearStepMM: Double, angularStepDeg: Double)
    func moveToJointTargets(_ targetsDeg: [Double])

    func setSpeedPercent(_ percent: Int)
    func setOperationMode(_ mode: OperationMode)
    func setFreedrive(_ enabled: Bool)

    func runProgram(nodes: [ProgramNode])
    func pauseProgram()
    func stopProgram()
    func stepProgram(nodes: [ProgramNode])

    func setDigitalOutput(index: Int, value: Bool)
    func setAnalogOutput(index: Int, value: Double)
    func setToolDigitalOutput(index: Int, value: Bool)
    func setToolVoltage(_ voltage: Int)
    func setCollisionLevel(_ level: Int)
}
