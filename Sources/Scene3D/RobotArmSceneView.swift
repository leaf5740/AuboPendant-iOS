import SwiftUI
import SceneKit
import UIKit

/// Procedural 6-axis articulated AUBO robot arm rendered natively with SceneKit.
/// Zero external 3D asset files required; driven in real time by J1–J6 joint angles.
struct RobotArmSceneView: UIViewRepresentable {
    let jointAnglesDeg: [Double]
    var isPowered: Bool = true
    var showGrid: Bool = true

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView()
        scnView.backgroundColor = UIColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1.0)
        scnView.antialiasingMode = .multisampling4X
        scnView.allowsCameraControl = true
        scnView.autoenablesDefaultLighting = false
        scnView.showsStatistics = false

        let scene = SCNScene()
        scnView.scene = scene

        setupLighting(in: scene)
        setupCamera(in: scene)
        if showGrid {
            setupFloorAndAxes(in: scene)
        }
        context.coordinator.buildRobotHierarchy(in: scene)
        context.coordinator.updateJoints(anglesDeg: jointAnglesDeg, isPowered: isPowered, animated: false)

        return scnView
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.updateJoints(anglesDeg: jointAnglesDeg, isPowered: isPowered, animated: true)
    }

    private func setupLighting(in scene: SCNScene) {
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 650
        ambient.light?.color = UIColor(white: 0.96, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 900
        keyLight.light?.color = UIColor.white
        keyLight.position = SCNVector3(1.5, 2.5, 2.0)
        keyLight.look(at: SCNVector3(0, 0.45, 0))
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.intensity = 400
        fillLight.light?.color = UIColor(red: 0.92, green: 0.95, blue: 1.0, alpha: 1.0)
        fillLight.position = SCNVector3(-1.8, 1.2, -1.5)
        fillLight.look(at: SCNVector3(0, 0.4, 0))
        scene.rootNode.addChildNode(fillLight)
    }

    private func setupCamera(in scene: SCNScene) {
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 38
        cameraNode.camera?.zNear = 0.05
        cameraNode.camera?.zFar = 20.0
        cameraNode.position = SCNVector3(1.25, 0.98, 1.45)
        cameraNode.look(at: SCNVector3(0.0, 0.42, 0.0))
        scene.rootNode.addChildNode(cameraNode)
    }

    private func setupFloorAndAxes(in scene: SCNScene) {
        // Subtle circular studio pedestal platform
        let platformGeo = SCNCylinder(radius: 0.68, height: 0.012)
        platformGeo.radialSegmentCount = 48
        let platformMat = SCNMaterial()
        platformMat.diffuse.contents = UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1.0)
        platformMat.roughness.contents = 0.85
        platformGeo.materials = [platformMat]
        let platformNode = SCNNode(geometry: platformGeo)
        platformNode.position = SCNVector3(0, -0.006, 0)
        scene.rootNode.addChildNode(platformNode)

        // Concentric reference ring
        let ringGeo = SCNTorus(ringRadius: 0.50, pipeRadius: 0.003)
        let ringMat = SCNMaterial()
        ringMat.diffuse.contents = UIColor(red: 0.82, green: 0.85, blue: 0.89, alpha: 1.0)
        ringGeo.materials = [ringMat]
        let ringNode = SCNNode(geometry: ringGeo)
        ringNode.position = SCNVector3(0, 0.001, 0)
        scene.rootNode.addChildNode(ringNode)

        // Base coordinate triad (X=Red, Y=Green, Z=Blue in robotics convention)
        let triadRoot = SCNNode()
        triadRoot.eulerAngles.x = -.pi / 2
        triadRoot.position = SCNVector3(0, 0.004, 0)
        addAxisArrow(to: triadRoot, axis: .x, length: 0.22, color: UIColor(red: 0.88, green: 0.22, blue: 0.22, alpha: 0.85))
        addAxisArrow(to: triadRoot, axis: .y, length: 0.22, color: UIColor(red: 0.14, green: 0.68, blue: 0.34, alpha: 0.85))
        addAxisArrow(to: triadRoot, axis: .z, length: 0.22, color: UIColor(red: 0.16, green: 0.45, blue: 0.92, alpha: 0.85))
        scene.rootNode.addChildNode(triadRoot)
    }

    private enum AxisDir { case x, y, z }

    private func addAxisArrow(to parent: SCNNode, axis: AxisDir, length: Float, color: UIColor) {
        let rod = SCNCylinder(radius: 0.0035, height: CGFloat(length))
        let mat = SCNMaterial()
        mat.diffuse.contents = color
        rod.materials = [mat]
        let node = SCNNode(geometry: rod)
        switch axis {
        case .x:
            node.eulerAngles.z = -.pi / 2
            node.position = SCNVector3(length / 2, 0, 0)
        case .y:
            node.position = SCNVector3(0, length / 2, 0)
        case .z:
            node.eulerAngles.x = .pi / 2
            node.position = SCNVector3(0, 0, length / 2)
        }
        parent.addChildNode(node)
    }

    final class Coordinator {
        private var jointNodes: [SCNNode] = []
        private var statusRingMaterial: SCNMaterial?

        // Materials matching AUBO official light-silver + dark-charcoal + brand-orange livery
        private lazy var orangeMat: SCNMaterial = {
            let m = SCNMaterial()
            m.diffuse.contents = UIColor(red: 0.976, green: 0.451, blue: 0.086, alpha: 1.0)
            m.roughness.contents = 0.35
            m.metalness.contents = 0.15
            return m
        }()

        private lazy var bodySilverMat: SCNMaterial = {
            let m = SCNMaterial()
            m.diffuse.contents = UIColor(red: 0.92, green: 0.94, blue: 0.96, alpha: 1.0)
            m.roughness.contents = 0.3
            m.metalness.contents = 0.25
            return m
        }()

        private lazy var darkAlloyMat: SCNMaterial = {
            let m = SCNMaterial()
            m.diffuse.contents = UIColor(red: 0.22, green: 0.26, blue: 0.31, alpha: 1.0)
            m.roughness.contents = 0.42
            m.metalness.contents = 0.55
            return m
        }()

        private lazy var flangeMat: SCNMaterial = {
            let m = SCNMaterial()
            m.diffuse.contents = UIColor(red: 0.72, green: 0.75, blue: 0.79, alpha: 1.0)
            m.roughness.contents = 0.25
            m.metalness.contents = 0.75
            return m
        }()

        func buildRobotHierarchy(in scene: SCNScene) {
            jointNodes.removeAll()

            // Convert robotics Z-up into SceneKit Y-up so joint coordinates match RobotKinematics 1:1
            let robotRoot = SCNNode()
            robotRoot.eulerAngles.x = -.pi / 2
            scene.rootNode.addChildNode(robotRoot)

            // Link dimensions in meters (mm / 1000)
            let d1 = Float(RobotKinematics.baseHeight / 1000.0)
            let y2 = Float(RobotKinematics.shoulderOffsetY / 1000.0)
            let a2 = Float(RobotKinematics.upperArmLength / 1000.0)
            let a3 = Float(RobotKinematics.forearmLength / 1000.0)
            let y4 = Float(RobotKinematics.wrist1OffsetY / 1000.0)
            let z5 = Float(RobotKinematics.wrist2LengthZ / 1000.0)
            let y6 = Float(RobotKinematics.flangeLengthY / 1000.0)

            // Base Pedestal (fixed)
            let baseCylinder = makeCylinderZ(radius: 0.088, length: d1 * 0.72, material: darkAlloyMat)
            baseCylinder.position = SCNVector3(0, 0, d1 * 0.36)
            robotRoot.addChildNode(baseCylinder)

            let statusRing = SCNTorus(ringRadius: 0.089, pipeRadius: 0.008)
            let ringMat = SCNMaterial()
            ringMat.diffuse.contents = UIColor(red: 0.976, green: 0.451, blue: 0.086, alpha: 1.0)
            ringMat.emission.contents = UIColor(red: 0.976, green: 0.451, blue: 0.086, alpha: 0.35)
            statusRing.materials = [ringMat]
            self.statusRingMaterial = ringMat
            let ringNode = SCNNode(geometry: statusRing)
            ringNode.eulerAngles.x = .pi / 2
            ringNode.position = SCNVector3(0, 0, d1 * 0.72)
            robotRoot.addChildNode(ringNode)

            // J1 Node (rotates around local Z)
            let j1Node = SCNNode()
            j1Node.position = SCNVector3(0, 0, d1)
            robotRoot.addChildNode(j1Node)
            let j1Hub = makeCylinderZ(radius: 0.068, length: 0.11, material: bodySilverMat)
            j1Node.addChildNode(j1Hub)
            let j1Cap = makeCylinderZ(radius: 0.056, length: 0.016, material: orangeMat)
            j1Cap.position = SCNVector3(0, 0, 0.058)
            j1Node.addChildNode(j1Cap)

            // Shoulder connector from J1 to J2 along +Y
            let shoulderBridge = makeCylinderY(radius: 0.048, length: y2, material: darkAlloyMat)
            shoulderBridge.position = SCNVector3(0, y2 * 0.5, 0)
            j1Node.addChildNode(shoulderBridge)

            // J2 Node (rotates around local Y)
            let j2Node = SCNNode()
            j2Node.position = SCNVector3(0, y2, 0)
            j1Node.addChildNode(j2Node)
            j2Node.addChildNode(makeJointDrumY(radius: 0.066, width: 0.115))

            // Upper Arm tube along +Z
            let upperArm = makeCylinderZ(radius: 0.046, length: a2, material: bodySilverMat)
            upperArm.position = SCNVector3(0, 0, a2 * 0.5)
            j2Node.addChildNode(upperArm)

            // Orange decorative stripe on upper arm
            let upperStripe = makeCylinderZ(radius: 0.048, length: 0.032, material: orangeMat)
            upperStripe.position = SCNVector3(0, 0, a2 * 0.5)
            j2Node.addChildNode(upperStripe)

            // J3 Node (Elbow, rotates around local Y)
            let j3Node = SCNNode()
            j3Node.position = SCNVector3(0, 0, a2)
            j2Node.addChildNode(j3Node)
            j3Node.addChildNode(makeJointDrumY(radius: 0.056, width: 0.10))

            // Forearm tube along +Z
            let forearm = makeCylinderZ(radius: 0.038, length: a3, material: bodySilverMat)
            forearm.position = SCNVector3(0, 0, a3 * 0.5)
            j3Node.addChildNode(forearm)

            // J4 Node (Wrist 1, rotates around local Y)
            let j4Node = SCNNode()
            j4Node.position = SCNVector3(0, 0, a3)
            j3Node.addChildNode(j4Node)
            j4Node.addChildNode(makeJointDrumY(radius: 0.046, width: 0.088))

            let wrist1Link = makeCylinderY(radius: 0.034, length: y4, material: bodySilverMat)
            wrist1Link.position = SCNVector3(0, y4 * 0.5, 0)
            j4Node.addChildNode(wrist1Link)

            // J5 Node (Wrist 2, rotates around local Z)
            let j5Node = SCNNode()
            j5Node.position = SCNVector3(0, y4, 0)
            j4Node.addChildNode(j5Node)
            j5Node.addChildNode(makeJointDrumZ(radius: 0.043, width: 0.084))

            let wrist2Link = makeCylinderZ(radius: 0.032, length: z5, material: bodySilverMat)
            wrist2Link.position = SCNVector3(0, 0, z5 * 0.5)
            j5Node.addChildNode(wrist2Link)

            // J6 Node (Wrist 3 / Tool Flange, rotates around local Y)
            let j6Node = SCNNode()
            j6Node.position = SCNVector3(0, 0, z5)
            j5Node.addChildNode(j6Node)
            j6Node.addChildNode(makeJointDrumY(radius: 0.040, width: 0.072))

            let flangeNeck = makeCylinderY(radius: 0.028, length: y6 * 0.78, material: darkAlloyMat)
            flangeNeck.position = SCNVector3(0, y6 * 0.39, 0)
            j6Node.addChildNode(flangeNeck)

            let flangePlate = makeCylinderY(radius: 0.038, length: 0.018, material: flangeMat)
            flangePlate.position = SCNVector3(0, y6 * 0.9, 0)
            j6Node.addChildNode(flangePlate)

            // TCP Coordinate Triad at Flange Tip
            let tcpNode = SCNNode()
            tcpNode.position = SCNVector3(0, y6, 0)
            addMiniTcpTriad(to: tcpNode)
            j6Node.addChildNode(tcpNode)

            jointNodes = [j1Node, j2Node, j3Node, j4Node, j5Node, j6Node]
        }

        func updateJoints(anglesDeg: [Double], isPowered: Bool, animated: Bool) {
            guard jointNodes.count == 6, anglesDeg.count == 6 else { return }
            let rad = anglesDeg.map { Float($0 * .pi / 180.0) }

            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.035 : 0.0
            jointNodes[0].eulerAngles = SCNVector3(0, 0, rad[0]) // J1: Z
            jointNodes[1].eulerAngles = SCNVector3(0, rad[1], 0) // J2: Y
            jointNodes[2].eulerAngles = SCNVector3(0, rad[2], 0) // J3: Y
            jointNodes[3].eulerAngles = SCNVector3(0, rad[3], 0) // J4: Y
            jointNodes[4].eulerAngles = SCNVector3(0, 0, rad[4]) // J5: Z
            jointNodes[5].eulerAngles = SCNVector3(0, rad[5], 0) // J6: Y
            SCNTransaction.commit()

            if let ringMat = statusRingMaterial {
                ringMat.diffuse.contents = isPowered
                    ? UIColor(red: 0.09, green: 0.64, blue: 0.29, alpha: 1.0)
                    : UIColor(red: 0.976, green: 0.451, blue: 0.086, alpha: 1.0)
                ringMat.emission.contents = isPowered
                    ? UIColor(red: 0.09, green: 0.64, blue: 0.29, alpha: 0.35)
                    : UIColor(red: 0.976, green: 0.451, blue: 0.086, alpha: 0.2)
            }
        }

        private func makeCylinderY(radius: Float, length: Float, material: SCNMaterial) -> SCNNode {
            let cyl = SCNCylinder(radius: CGFloat(radius), height: CGFloat(length))
            cyl.radialSegmentCount = 28
            cyl.materials = [material]
            return SCNNode(geometry: cyl)
        }

        private func makeCylinderZ(radius: Float, length: Float, material: SCNMaterial) -> SCNNode {
            let node = makeCylinderY(radius: radius, length: length, material: material)
            node.eulerAngles.x = .pi / 2
            return node
        }

        private func makeJointDrumY(radius: Float, width: Float) -> SCNNode {
            let container = SCNNode()
            let core = makeCylinderY(radius: radius, length: width, material: darkAlloyMat)
            container.addChildNode(core)
            let capPos = makeCylinderY(radius: radius * 0.82, length: 0.012, material: orangeMat)
            capPos.position = SCNVector3(0, width * 0.5 + 0.005, 0)
            container.addChildNode(capPos)
            let capNeg = makeCylinderY(radius: radius * 0.82, length: 0.012, material: orangeMat)
            capNeg.position = SCNVector3(0, -(width * 0.5 + 0.005), 0)
            container.addChildNode(capNeg)
            return container
        }

        private func makeJointDrumZ(radius: Float, width: Float) -> SCNNode {
            let node = makeJointDrumY(radius: radius, width: width)
            node.eulerAngles.x = .pi / 2
            return node
        }

        private func addMiniTcpTriad(to parent: SCNNode) {
            let len: Float = 0.085
            let xRod = makeCylinderY(radius: 0.003, length: len, material: solidColorMat(.systemRed))
            xRod.eulerAngles.z = -.pi / 2
            xRod.position = SCNVector3(len / 2, 0, 0)
            parent.addChildNode(xRod)

            let yRod = makeCylinderY(radius: 0.003, length: len, material: solidColorMat(.systemGreen))
            yRod.position = SCNVector3(0, len / 2, 0)
            parent.addChildNode(yRod)

            let zRod = makeCylinderY(radius: 0.003, length: len, material: solidColorMat(.systemBlue))
            zRod.eulerAngles.x = .pi / 2
            zRod.position = SCNVector3(0, 0, len / 2)
            parent.addChildNode(zRod)

            let tip = SCNSphere(radius: 0.009)
            tip.materials = [orangeMat]
            parent.addChildNode(SCNNode(geometry: tip))
        }

        private func solidColorMat(_ color: UIColor) -> SCNMaterial {
            let m = SCNMaterial()
            m.diffuse.contents = color
            return m
        }
    }
}
