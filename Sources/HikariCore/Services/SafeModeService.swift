import Foundation

/// Detects unclean exits during startup via a sentinel file and triggers Safe Mode recovery.
@MainActor
final class SafeModeService {
    private let sentinelURL: URL
    private(set) var enteredSafeMode: Bool = false

    init(appSupportURL: URL) {
        self.sentinelURL = appSupportURL.appendingPathComponent("launch_in_progress.flag")
    }

    /// Returns true if the previous launch never finished cleanly (crash during startup).
    @discardableResult
    func beginLaunchCheck() -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: sentinelURL.path) {
            enteredSafeMode = true
        }
        try? Data(Date().description.utf8).write(to: sentinelURL, options: .atomic)
        return enteredSafeMode
    }

    /// Marks the launch as healthy, removing the sentinel so next launch starts normally.
    func markLaunchHealthy() {
        try? FileManager.default.removeItem(at: sentinelURL)
    }
}
