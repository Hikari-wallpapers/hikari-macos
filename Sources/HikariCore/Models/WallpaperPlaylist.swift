import Foundation

enum PlaylistOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case sequential
    case shuffle

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .sequential: return L10n.t("По порядку", "Sequential")
        case .shuffle: return L10n.t("Случайно", "Shuffle")
        }
    }

    var icon: String {
        switch self {
        case .sequential: return "repeat"
        case .shuffle: return "shuffle"
        }
    }
}

struct WallpaperPlaylist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var wallpaperIDs: [UUID]
    var intervalMinutes: Double
    var order: PlaylistOrder
    var changeOnWake: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        wallpaperIDs: [UUID] = [],
        intervalMinutes: Double = 15,
        order: PlaylistOrder = .sequential,
        changeOnWake: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.wallpaperIDs = wallpaperIDs
        self.intervalMinutes = intervalMinutes
        self.order = order
        self.changeOnWake = changeOnWake
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, wallpaperIDs, intervalMinutes, order, changeOnWake, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        wallpaperIDs = try c.decodeIfPresent([UUID].self, forKey: .wallpaperIDs) ?? []
        intervalMinutes = try c.decodeIfPresent(Double.self, forKey: .intervalMinutes) ?? 15
        order = try c.decodeIfPresent(PlaylistOrder.self, forKey: .order) ?? .sequential
        changeOnWake = try c.decodeIfPresent(Bool.self, forKey: .changeOnWake) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    var intervalSeconds: TimeInterval {
        max(10.0, intervalMinutes * 60.0)
    }

    var formattedInterval: String {
        if intervalMinutes < 1 {
            return "\(Int((intervalMinutes * 60).rounded())) сек"
        } else if intervalMinutes < 60 {
            let rounded = (intervalMinutes * 10).rounded() / 10
            if rounded == floor(rounded) {
                return "\(Int(rounded)) мин"
            }
            return String(format: "%.1f мин", rounded)
        } else {
            let hours = intervalMinutes / 60.0
            if hours == floor(hours) {
                return "\(Int(hours)) ч"
            }
            return String(format: "%.1f ч", hours)
        }
    }
}
