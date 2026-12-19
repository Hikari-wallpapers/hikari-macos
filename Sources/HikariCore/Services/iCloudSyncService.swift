import Foundation

struct SyncConfigEnvelope: Codable, Sendable {
    var updatedAt: Date
    var deviceName: String
    var settings: AppSettings
    var playlists: [WallpaperPlaylist]
}

/// Syncs lightweight Hikari configs (settings, playlists, presets, scenes, rules)
/// via iCloud Drive/HikariSync/ without uploading large video files.
enum iCloudSyncService {
    static var defaultSyncDirectory: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let cloudDocs = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/HikariSync", isDirectory: true)
        guard FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs").path) else {
            return nil
        }
        return cloudDocs
    }

    static func resolveConflict(local: SyncConfigEnvelope, remote: SyncConfigEnvelope) -> SyncConfigEnvelope {
        remote.updatedAt > local.updatedAt ? remote : local
    }

    @discardableResult
    static func push(settings: AppSettings, playlists: [WallpaperPlaylist], to directory: URL? = defaultSyncDirectory) -> Bool {
        guard let dir = directory else { return false }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let envelope = SyncConfigEnvelope(
            updatedAt: Date(),
            deviceName: Host.current().localizedName ?? "Mac",
            settings: settings,
            playlists: playlists
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(envelope) else { return false }
        let fileURL = dir.appendingPathComponent("hikari_sync_state.json")
        do {
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func pull(from directory: URL? = defaultSyncDirectory) -> SyncConfigEnvelope? {
        guard let dir = directory else { return nil }
        let fileURL = dir.appendingPathComponent("hikari_sync_state.json")
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SyncConfigEnvelope.self, from: data)
    }
}
