import Foundation
import simd

/// Lightweight 6-DOF kinematics aligned with the SceneKit AUBO-i5 articulated arm model.
/// All linear units in millimeters (mm), angles in degrees (deg).
enum RobotKinematics {
    // Link geometry in mm (matching visual SceneKit proportions scaled 1000 mm = 1.0 SceneKit unit)
    static let baseHeight: Double = 122.0
    static let shoulderOffsetY: Double = 121.5
    static let upperArmLength: Double = 408.0
    static let forearmLength: Double = 376.0
    static let wrist1OffsetY: Double = 102.5
    static let wrist2LengthZ: Double = 102.5
    static let flangeLengthY: Double = 94.0

    static func forwardKinematics(jointAnglesDeg q: [Double]) -> CartesianPose {
        guard q.count == 6 else { return .zero }
        let m = forwardTransform(jointAnglesDeg: q)

        let x = Double(m.columns.3.x)
        let y = Double(m.columns.3.y)
        let z = Double(m.columns.3.z)

        // Extract XYZ intrinsic / ZYX extrinsic Euler angles in degrees
        let r00 = Double(m.columns.0.x)
        let r10 = Double(m.columns.0.y)
        let r20 = Double(m.columns.0.z)
        let r21 = Double(m.columns.1.z)
        let r22 = Double(m.columns.2.z)

        let sy = sqrt(r00 * r00 + r10 * r10)
        let rx: Double
        let ry: Double
        let rz: Double

        if sy > 1e-6 {
            rx = atan2(r21, r22)
            ry = atan2(-r20, sy)
            rz = atan2(r10, r00)
        } else {
            let r12 = Double(m.columns.2.y)
            let r11 = Double(m.columns.1.y)
            rx = atan2(-r12, r11)
            ry = atan2(-r20, sy)
            rz = 0
        }

        return CartesianPose(
            x: x,
            y: y,
            z: z,
            rx: rx * 180.0 / .pi,
            ry: ry * 180.0 / .pi,
            rz: rz * 180.0 / .pi
        )
    }

    static func forwardTransform(jointAnglesDeg q: [Double]) -> simd_double4x4 {
        let r = q.map { $0 * .pi / 180.0 }
        var t = matrix_identity_double4x4

        // Base to J1 (rotate around Z)
        t = t * translate(0, 0, baseHeight)
        t = t * rotateZ(r[0])

        // Shoulder J2 (offset along Y, rotate around Y)
        t = t * translate(0, shoulderOffsetY, 0)
        t = t * rotateY(r[1])

        // Upper arm to J3 (along +Z, rotate around Y)
        t = t * translate(0, 0, upperArmLength)
        t = t * rotateY(r[2])

        // Forearm to J4 (along +Z, rotate around Y)
        t = t * translate(0, 0, forearmLength)
        t = t * rotateY(r[3])

        // Wrist 1 to J5 (offset along Y, rotate around Z)
        t = t * translate(0, wrist1OffsetY, 0)
        t = t * rotateZ(r[4])

        // Wrist 2 to J6 (offset along +Z, rotate around Y)
        t = t * translate(0, 0, wrist2LengthZ)
        t = t * rotateY(r[5])

        // Flange TCP
        t = t * translate(0, flangeLengthY, 0)
        return t
    }

    /// Damped least-squares differential IK: maps small Cartesian pose delta (mm / deg)
    /// into smooth joint angle deltas (deg), safely damped near singularities.
    static func computeJointDelta(
        currentJointsDeg q: [Double],
        axis: CartesianAxis,
        delta: Double,
        frame: CoordinateFrame
    ) -> [Double] {
        guard q.count == 6 else { return Array(repeating: 0, count: 6) }

        let baseTransform = forwardTransform(jointAnglesDeg: q)

        // Desired 6D spatial twist in base frame: [vx, vy, vz (mm), wx, wy, wz (rad)]
        var desiredTwist = Array(repeating: 0.0, count: 6)
        let angleDeltaRad = delta * .pi / 180.0

        var localLin = SIMD3<Double>(0, 0, 0)
        var localAng = SIMD3<Double>(0, 0, 0)
        switch axis {
        case .x: localLin.x = delta
        case .y: localLin.y = delta
        case .z: localLin.z = delta
        case .rx: localAng.x = angleDeltaRad
        case .ry: localAng.y = angleDeltaRad
        case .rz: localAng.z = angleDeltaRad
        }

        if frame == .tool {
            let rot = simd_double3x3(
                SIMD3<Double>(baseTransform.columns.0.x, baseTransform.columns.0.y, baseTransform.columns.0.z),
                SIMD3<Double>(baseTransform.columns.1.x, baseTransform.columns.1.y, baseTransform.columns.1.z),
                SIMD3<Double>(baseTransform.columns.2.x, baseTransform.columns.2.y, baseTransform.columns.2.z)
            )
            localLin = rot * localLin
            localAng = rot * localAng
        }

        // Scale rotational part so mm and rad are balanced in damping
        let rotWeight = 300.0
        desiredTwist[0] = localLin.x
        desiredTwist[1] = localLin.y
        desiredTwist[2] = localLin.z
        desiredTwist[3] = localAng.x * rotWeight
        desiredTwist[4] = localAng.y * rotWeight
        desiredTwist[5] = localAng.z * rotWeight

        // Numerical 6x6 Jacobian (columns = joints in rad)
        let epsDeg = 0.05
        let epsRad = epsDeg * .pi / 180.0
        let p0 = SIMD3<Double>(baseTransform.columns.3.x, baseTransform.columns.3.y, baseTransform.columns.3.z)
        let r0 = simd_double3x3(
            SIMD3<Double>(baseTransform.columns.0.x, baseTransform.columns.0.y, baseTransform.columns.0.z),
            SIMD3<Double>(baseTransform.columns.1.x, baseTransform.columns.1.y, baseTransform.columns.1.z),
            SIMD3<Double>(baseTransform.columns.2.x, baseTransform.columns.2.y, baseTransform.columns.2.z)
        )
        let r0T = r0.transpose

        var jac = Array(repeating: Array(repeating: 0.0, count: 6), count: 6)

        for j in 0..<6 {
            var qPerturbed = q
            qPerturbed[j] += epsDeg
            let t1 = forwardTransform(jointAnglesDeg: qPerturbed)
            let p1 = SIMD3<Double>(t1.columns.3.x, t1.columns.3.y, t1.columns.3.z)
            let dp = (p1 - p0) / epsRad

            let r1 = simd_double3x3(
                SIMD3<Double>(t1.columns.0.x, t1.columns.0.y, t1.columns.0.z),
                SIMD3<Double>(t1.columns.1.x, t1.columns.1.y, t1.columns.1.z),
                SIMD3<Double>(t1.columns.2.x, t1.columns.2.y, t1.columns.2.z)
            )
            // Skew matrix of angular velocity in base frame: (R1 - R0) * R0^T / eps
            let dR = (r1 - r0) * r0T
            let wx = (dR[1][2] - dR[2][1]) * 0.5 / epsRad
            let wy = (dR[2][0] - dR[0][2]) * 0.5 / epsRad
            let wz = (dR[0][1] - dR[1][0]) * 0.5 / epsRad

            jac[0][j] = dp.x
            jac[1][j] = dp.y
            jac[2][j] = dp.z
            jac[3][j] = wx * rotWeight
            jac[4][j] = wy * rotWeight
            jac[5][j] = wz * rotWeight
        }

        // Solve (J * J^T + lambda^2 * I) * y = desiredTwist, then dq = J^T * y
        let lambdaSq = 25.0 * 25.0
        var a = Array(repeating: Array(repeating: 0.0, count: 6), count: 6)
        for row in 0..<6 {
            for col in 0..<6 {
                var sum = 0.0
                for k in 0..<6 {
                    sum += jac[row][k] * jac[col][k]
                }
                if row == col {
                    sum += lambdaSq
                }
                a[row][col] = sum
            }
        }

        guard let y = solveLinearSystem6x6(a, desiredTwist) else {
            return Array(repeating: 0, count: 6)
        }

        var dqDeg = Array(repeating: 0.0, count: 6)
        for j in 0..<6 {
            var sumRad = 0.0
            for row in 0..<6 {
                sumRad += jac[row][j] * y[row]
            }
            // Clamp per-step joint jump to prevent sudden flips
            let deg = sumRad * 180.0 / .pi
            dqDeg[j] = max(-8.0, min(8.0, deg))
        }
        return dqDeg
    }

    private static func solveLinearSystem6x6(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        var a = matrix
        var b = rhs
        let n = 6

        for i in 0..<n {
            var pivotRow = i
            var maxVal = abs(a[i][i])
            for r in (i + 1)..<n {
                if abs(a[r][i]) > maxVal {
                    maxVal = abs(a[r][i])
                    pivotRow = r
                }
            }
            if maxVal < 1e-9 { return nil }
            if pivotRow != i {
                a.swapAt(i, pivotRow)
                b.swapAt(i, pivotRow)
            }

            let pivot = a[i][i]
            for c in i..<n { a[i][c] /= pivot }
            b[i] /= pivot

            for r in 0..<n where r != i {
                let factor = a[r][i]
                for c in i..<n {
                    a[r][c] -= factor * a[i][c]
                }
                b[r] -= factor * b[i]
            }
        }
        return b
    }

    private static func translate(_ x: Double, _ y: Double, _ z: Double) -> simd_double4x4 {
        var m = matrix_identity_double4x4
        m.columns.3 = SIMD4<Double>(x, y, z, 1)
        return m
    }

    private static func rotateY(_ angle: Double) -> simd_double4x4 {
        let c = cos(angle)
        let s = sin(angle)
        return simd_double4x4(
            SIMD4<Double>(c, 0, -s, 0),
            SIMD4<Double>(0, 1, 0, 0),
            SIMD4<Double>(s, 0, c, 0),
            SIMD4<Double>(0, 0, 0, 1)
        )
    }

    private static func rotateZ(_ angle: Double) -> simd_double4x4 {
        let c = cos(angle)
        let s = sin(angle)
        return simd_double4x4(
            SIMD4<Double>(c, s, 0, 0),
            SIMD4<Double>(-s, c, 0, 0),
            SIMD4<Double>(0, 0, 1, 0),
            SIMD4<Double>(0, 0, 0, 1)
        )
    }
}
