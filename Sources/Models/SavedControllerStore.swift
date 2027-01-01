import Foundation

struct SavedRobotController: Identifiable, Codable, Equatable {
    let id: UUID
    var alias: String
    var ip: String
    var port: Int
    var systemTypeRaw: String
    var isFavorite: Bool
    var lastConnectedAt: Date

    var systemType: ControllerSystemType {
        ControllerSystemType(rawValue: systemTypeRaw) ?? .arcs
    }

    init(
        id: UUID = UUID(),
        alias: String,
        ip: String,
        port: Int = 9012,
        systemType: ControllerSystemType = .arcs,
        isFavorite: Bool = false,
        lastConnectedAt: Date = Date()
    ) {
        self.id = id
        self.alias = alias
        self.ip = ip
        self.port = port
        self.systemTypeRaw = systemType.rawValue
        self.isFavorite = isFavorite
        self.lastConnectedAt = lastConnectedAt
    }
}

/// Persists favorite and recently connected AUBO robot controllers in `UserDefaults`.
@MainActor
final class SavedControllerStore: ObservableObject {
    static let shared = SavedControllerStore()

    @Published private(set) var items: [SavedRobotController] = []

    private let storageKey = "aubo_saved_controllers_v1"

    private init() {
        load()
    }

    var sortedItems: [SavedRobotController] {
        items.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite {
                return lhs.isFavorite && !rhs.isFavorite
            }
            return lhs.lastConnectedAt > rhs.lastConnectedAt
        }
    }

    func recordConnection(ip: String, port: Int, systemType: ControllerSystemType) {
        let trimmed = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "127.0.0.1" else { return }

        if let idx = items.firstIndex(where: { $0.ip == trimmed }) {
            items[idx].port = port
            items[idx].systemTypeRaw = systemType.rawValue
            items[idx].lastConnectedAt = Date()
        } else {
            items.insert(
                SavedRobotController(
                    alias: trimmed,
                    ip: trimmed,
                    port: port,
                    systemType: systemType,
                    isFavorite: false,
                    lastConnectedAt: Date()
                ),
                at: 0
            )
        }
        trimIfNeeded()
        persist()
    }

    func saveFavorite(alias: String, ip: String, port: Int, systemType: ControllerSystemType) {
        let trimmedIP = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedIP.isEmpty else { return }
        let finalAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? trimmedIP : alias.trimmingCharacters(in: .whitespacesAndNewlines)

        if let idx = items.firstIndex(where: { $0.ip == trimmedIP }) {
            items[idx].alias = finalAlias
            items[idx].port = port
            items[idx].systemTypeRaw = systemType.rawValue
            items[idx].isFavorite = true
            items[idx].lastConnectedAt = Date()
        } else {
            items.insert(
                SavedRobotController(
                    alias: finalAlias,
                    ip: trimmedIP,
                    port: port,
                    systemType: systemType,
                    isFavorite: true,
                    lastConnectedAt: Date()
                ),
                at: 0
            )
        }
        persist()
    }

    func toggleFavorite(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isFavorite.toggle()
        persist()
    }

    func delete(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    private func trimIfNeeded() {
        let favorites = items.filter(\.isFavorite)
        let recents = items.filter { !$0.isFavorite }.prefix(10)
        items = favorites + recents
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SavedRobotController].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
