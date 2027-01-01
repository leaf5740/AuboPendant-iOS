import Foundation
import Darwin
import Network
import SwiftUI
import UIKit

struct DiscoveredRobotController: Identifiable, Equatable {
    let id: String
    let ip: String
    let latencyMs: Int
    let robotInfo: String
    let systemType: ControllerSystemType
    let isArcsHttpReady: Bool
}

enum LocalNetworkInspector {
    /// Returns the device's active Wi-Fi (en0) or Ethernet IPv4 address using POSIX `getifaddrs`.
    static func currentWiFiIPv4() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallbackIP: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && isRunning && !isLoopback,
               let sa = current.pointee.ifa_addr,
               sa.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(
                    sa,
                    socklen_t(sa.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                ) == 0 {
                    let ip = String(cString: hostname)
                    let name = String(cString: current.pointee.ifa_name)
                    if name == "en0" {
                        address = ip
                        break
                    } else if fallbackIP == nil {
                        fallbackIP = ip
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return address ?? fallbackIP
    }
}

/// Scans the local Wi-Fi `/24` subnet for real AUBO ARCS controllers
/// by concurrently probing `/api/health` (official AuboStudio discovery endpoint)
/// and port `9012` (ARCS JSON-RPC WebSocket).
@MainActor
final class LanRobotScanner: ObservableObject {
    @Published var localIP: String = LocalNetworkInspector.currentWiFiIPv4() ?? "未连接 Wi-Fi"
    @Published var subnetPrefix: String = ""
    @Published var isScanning: Bool = false
    @Published var progress: Double = 0
    @Published var discoveredControllers: [DiscoveredRobotController] = []

    private var scanTask: Task<Void, Never>?

    init() {
        if let ip = LocalNetworkInspector.currentWiFiIPv4() {
            localIP = ip
            subnetPrefix = ip.split(separator: ".").prefix(3).joined(separator: ".")
        } else {
            subnetPrefix = "192.168.1"
        }
    }

    func startScan() {
        stopScan()
        if let ip = LocalNetworkInspector.currentWiFiIPv4() {
            localIP = ip
            if subnetPrefix.isEmpty {
                subnetPrefix = ip.split(separator: ".").prefix(3).joined(separator: ".")
            }
        }
        let prefix = subnetPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard prefix.split(separator: ".").count == 3 else { return }

        discoveredControllers = []
        isScanning = true
        progress = 0

        scanTask = Task { [weak self] in
            guard let self else { return }
            let hosts = (1...254).map { "\(prefix).\($0)" }
            let total = Double(hosts.count)
            var completed = 0.0

            // Scan in batches of 32 concurrent probes for speed (~1.5-2.5s total) without exhausting sockets
            let batchSize = 32
            for batchStart in stride(from: 0, to: hosts.count, by: batchSize) {
                if Task.isCancelled { break }
                let batch = Array(hosts[batchStart..<min(batchStart + batchSize, hosts.count)])
                let foundInBatch = await withTaskGroup(of: DiscoveredRobotController?.self) { group in
                    for ip in batch {
                        group.addTask {
                            await Self.probeController(ip: ip)
                        }
                    }
                    var results: [DiscoveredRobotController] = []
                    for await res in group {
                        if let controller = res {
                            results.append(controller)
                        }
                    }
                    return results
                }

                if Task.isCancelled { break }
                completed += Double(batch.count)
                self.progress = min(1.0, completed / total)
                if !foundInBatch.isEmpty {
                    for item in foundInBatch where !self.discoveredControllers.contains(where: { $0.ip == item.ip }) {
                        self.discoveredControllers.append(item)
                    }
                    self.discoveredControllers.sort { $0.ip.localizedStandardCompare($1.ip) == .orderedAscending }
                }
            }
            self.isScanning = false
        }
    }

    func stopScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    private static func probeController(ip: String) async -> DiscoveredRobotController? {
        let start = Date()

        // 1. Probe official ARCS `/api/health` HTTP endpoint (same endpoint Android AuboStudio uses)
        if let url = URL(string: "http://\(ip)/api/health") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 0.55
            req.httpMethod = "GET"
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 0.55
            cfg.timeoutIntervalForResource = 0.65
            let session = URLSession(configuration: cfg)
            defer { session.invalidateAndCancel() }
            if let (_, response) = try? await session.data(for: req),
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode) {
                let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
                return DiscoveredRobotController(
                    id: ip,
                    ip: ip,
                    latencyMs: ms,
                    robotInfo: "新系统 ARCS 控制柜 (HTTP /api/health + WS 9012)",
                    systemType: .arcs,
                    isArcsHttpReady: true
                )
            }
        }

        // 2. Probe ARCS JSON-RPC WebSocket port 9012
        let open9012 = await probeTCP(host: ip, port: 9012, timeoutSeconds: 0.42)
        if open9012 {
            let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return DiscoveredRobotController(
                id: ip,
                ip: ip,
                latencyMs: ms,
                robotInfo: "新系统 ARCS 控制柜 (JSON-RPC 9012 在线)",
                systemType: .arcs,
                isArcsHttpReady: false
            )
        }

        // 3. Probe legacy AuboPE (V4.x / CB4) TCP port 8899
        let open8899 = await probeTCP(host: ip, port: 8899, timeoutSeconds: 0.35)
        if open8899 {
            let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return DiscoveredRobotController(
                id: ip,
                ip: ip,
                latencyMs: ms,
                robotInfo: "旧系统 AuboPE 控制柜 (TCP 8899 在线)",
                systemType: .peLegacy,
                isArcsHttpReady: false
            )
        }
        return nil
    }

    private static func probeTCP(host: String, port: UInt16, timeoutSeconds: Double) async -> Bool {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.local.aubopendant.probe.\(host)")
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                continuation.resume(returning: false)
                return
            }
            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            var finished = false
            let lock = NSLock()

            func finish(_ ok: Bool) {
                lock.lock()
                if finished {
                    lock.unlock()
                    return
                }
                finished = true
                lock.unlock()
                conn.cancel()
                continuation.resume(returning: ok)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(true)
                case .failed, .cancelled:
                    finish(false)
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                finish(false)
            }
        }
    }
}

struct LanRobotScannerSheet: View {
    @ObservedObject var scanner: LanRobotScanner
    let onSelectIP: (String) -> Void
    var onSelectController: ((DiscoveredRobotController) -> Void)? = nil
    let onScanQR: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var savedStore = SavedControllerStore.shared

    @State private var manualIP: String = "192.168.1.100"
    @State private var favoriteAliasTarget: DiscoveredRobotController?
    @State private var aliasInput: String = ""
    @State private var showAddFavoriteAlert: Bool = false
    @State private var manualAlias: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                // Local subnet bar
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本机 Wi-Fi IP: \(scanner.localIP)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(AuboTheme.textPrimary)
                        HStack(spacing: 4) {
                            Text("扫描网段:")
                                .font(.system(size: 11))
                                .foregroundColor(AuboTheme.textSecondary)
                            TextField("192.168.1", text: $scanner.subnetPrefix)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 96)
                                .keyboardType(.numbersAndPunctuation)
                            Text(".1–254")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(AuboTheme.textSecondary)
                        }
                    }

                    Spacer()

                    Button {
                        onScanQR()
                    } label: {
                        Label("扫码连接", systemImage: "qrcode.viewfinder")
                    }
                    .buttonStyle(AuboSecondaryButtonStyle())

                    Button {
                        if scanner.isScanning {
                            scanner.stopScan()
                        } else {
                            scanner.startScan()
                        }
                    } label: {
                        Label(scanner.isScanning ? "停止扫描" : "重新扫描", systemImage: scanner.isScanning ? "stop.fill" : "dot.radiowaves.left.and.right")
                    }
                    .buttonStyle(AuboPrimaryCapsuleButtonStyle())
                }
                .auboCard(padding: 10)

                if scanner.isScanning {
                    HStack(spacing: 8) {
                        ProgressView(value: scanner.progress)
                            .tint(AuboTheme.brandOrange)
                        Text("\(Int(scanner.progress * 100))%")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(AuboTheme.brandOrange)
                    }
                    .padding(.horizontal, 4)
                }

                // Saved Favorites & Recent Controllers Strip
                if !savedStore.sortedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Label("常用控制柜收藏与历史", systemImage: "star.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AuboTheme.brandOrange)
                            Spacer()
                            Text("点击一键连接")
                                .font(.system(size: 10))
                                .foregroundColor(AuboTheme.textMuted)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(savedStore.sortedItems) { item in
                                    HStack(spacing: 5) {
                                        Button {
                                            UIPasteboard.general.string = item.ip
                                            savedStore.recordConnection(ip: item.ip, port: item.port, systemType: item.systemType)
                                            if let onSelectController {
                                                onSelectController(
                                                    DiscoveredRobotController(
                                                        id: item.ip,
                                                        ip: item.ip,
                                                        latencyMs: 0,
                                                        robotInfo: item.alias,
                                                        systemType: item.systemType,
                                                        isArcsHttpReady: item.systemType == .arcs
                                                    )
                                                )
                                            } else {
                                                onSelectIP(item.ip)
                                            }
                                            dismiss()
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: item.isFavorite ? "star.fill" : "clock")
                                                    .font(.system(size: 10))
                                                    .foregroundColor(item.isFavorite ? AuboTheme.brandOrange : AuboTheme.textSecondary)
                                                VStack(alignment: .leading, spacing: 0) {
                                                    Text(item.alias)
                                                        .font(.system(size: 11, weight: .bold))
                                                        .foregroundColor(AuboTheme.textPrimary)
                                                    Text("\(item.ip):\(item.port)")
                                                        .font(.system(size: 9.5, design: .monospaced))
                                                        .foregroundColor(AuboTheme.textSecondary)
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            savedStore.toggleFavorite(id: item.id)
                                        } label: {
                                            Image(systemName: item.isFavorite ? "star.slash" : "star")
                                                .font(.system(size: 10))
                                                .foregroundColor(AuboTheme.textMuted)
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            savedStore.delete(id: item.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundColor(AuboTheme.textMuted)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(item.isFavorite ? AuboTheme.softOrangeBg : AuboTheme.canvasBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .stroke(item.isFavorite ? AuboTheme.brandOrange.opacity(0.6) : AuboTheme.borderGray, lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                    .auboCard(padding: 8)
                }

                // Discovered robots list
                if scanner.discoveredControllers.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: scanner.isScanning ? "antenna.radiowaves.left.and.right" : "network.slash")
                            .font(.system(size: 28))
                            .foregroundColor(AuboTheme.brandOrange.opacity(0.75))
                        Text(scanner.isScanning ? "正在扫描局域网内的遨博 ARCS 控制柜..." : "未在当前网段自动扫描到控制柜")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AuboTheme.textPrimary)
                        Text("请确认 iPhone 与控制柜连入同一局域网 Wi-Fi，或在下方直接输入控制柜 IP 连接。")
                            .font(.system(size: 11))
                            .foregroundColor(AuboTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .auboCard(padding: 16)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(scanner.discoveredControllers) { ctrl in
                                Button {
                                    UIPasteboard.general.string = ctrl.ip
                                    if let onSelectController {
                                        onSelectController(ctrl)
                                    } else {
                                        onSelectIP(ctrl.ip)
                                    }
                                    dismiss()
                                } label: {
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(ctrl.systemType == .arcs ? AuboTheme.successGreen : AuboTheme.warningBorder)
                                            .frame(width: 9, height: 9)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(ctrl.ip)
                                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                                    .foregroundColor(AuboTheme.textPrimary)
                                                Text(ctrl.systemType.shortLabel)
                                                    .font(.system(size: 9.5, weight: .bold))
                                                    .foregroundColor(ctrl.systemType == .arcs ? AuboTheme.brandOrange : AuboTheme.warningText)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(ctrl.systemType == .arcs ? AuboTheme.softOrangeBg : AuboTheme.warningBg)
                                                    .clipShape(Capsule())
                                            }
                                            Text(ctrl.robotInfo)
                                                .font(.system(size: 11))
                                                .foregroundColor(AuboTheme.textSecondary)
                                        }
                                        Spacer()
                                        Text("\(ctrl.latencyMs) ms")
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .foregroundColor(AuboTheme.brandOrange)
                                        Button {
                                            favoriteAliasTarget = ctrl
                                            let prefix = ctrl.systemType == .arcs ? "ARCS" : "PE"
                                            let lastOctet = ctrl.ip.components(separatedBy: ".").last ?? ctrl.ip
                                            aliasInput = "\(prefix)-\(lastOctet)"
                                        } label: {
                                            Image(systemName: "star")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(AuboTheme.brandOrange)
                                                .padding(6)
                                                .background(AuboTheme.softOrangeBg)
                                                .clipShape(Circle())
                                        }
                                        .buttonStyle(.plain)
                                        Text("填入连接")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(AuboTheme.brandOrange)
                                            .clipShape(Capsule())
                                    }
                                    .padding(10)
                                    .background(AuboTheme.surfaceWhite)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuboTheme.borderGray, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Quick manual IP bar
                HStack(spacing: 8) {
                    Text("手动指定 IP:")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(AuboTheme.textSecondary)
                    TextField("例如 192.168.1.100", text: $manualIP)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .keyboardType(.numbersAndPunctuation)
                    Button("收藏") {
                        let ip = manualIP.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !ip.isEmpty else { return }
                        let lastOctet = ip.components(separatedBy: ".").last ?? ip
                        manualAlias = "工位-\(lastOctet)"
                        showAddFavoriteAlert = true
                    }
                    .buttonStyle(AuboNeutralButtonStyle())

                    Button("使用此 IP") {
                        let ip = manualIP.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !ip.isEmpty else { return }
                        UIPasteboard.general.string = ip
                        savedStore.recordConnection(ip: ip, port: 9012, systemType: .arcs)
                        onSelectIP(ip)
                        dismiss()
                    }
                    .buttonStyle(AuboSecondaryButtonStyle())
                }
                .auboCard(padding: 8)
            }
            .padding(10)
            .background(AuboTheme.canvasBackground)
            .navigationTitle("扫描局域网遨博控制柜")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        scanner.stopScan()
                        dismiss()
                    }
                    .foregroundColor(AuboTheme.brandOrange)
                }
            }
        }
        .preferredColorScheme(.light)
        .alert("收藏常用控制柜", isPresented: Binding(
            get: { favoriteAliasTarget != nil },
            set: { if !$0 { favoriteAliasTarget = nil } }
        )) {
            TextField("工位备注名（如 1号装配位 i5）", text: $aliasInput)
            Button("取消", role: .cancel) { favoriteAliasTarget = nil }
            Button("保存收藏") {
                if let target = favoriteAliasTarget {
                    savedStore.saveFavorite(
                        alias: aliasInput,
                        ip: target.ip,
                        port: target.systemType.defaultPort,
                        systemType: target.systemType
                    )
                }
                favoriteAliasTarget = nil
            }
        }
        .alert("收藏手动 IP", isPresented: $showAddFavoriteAlert) {
            TextField("工位备注名（如 实验室 i5）", text: $manualAlias)
            Button("取消", role: .cancel) {}
            Button("保存收藏") {
                let ip = manualIP.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ip.isEmpty {
                    savedStore.saveFavorite(alias: manualAlias, ip: ip, port: 9012, systemType: .arcs)
                }
            }
        }
        .onAppear {
            if scanner.discoveredControllers.isEmpty && !scanner.isScanning {
                scanner.startScan()
            }
        }
        .onDisappear {
            scanner.stopScan()
        }
    }
}
