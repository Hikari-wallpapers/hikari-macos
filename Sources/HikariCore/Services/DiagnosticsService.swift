import AppKit
import Foundation

/// Generates a privacy-safe Markdown diagnostic summary suitable for GitHub Issues (no secrets/paths).
enum DiagnosticsService {
    @MainActor
    static func buildMarkdownReport(
        appVersion: String = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "3.0.0",
        screenCount: Int,
        activeDecoderCount: Int,
        wallpaperCount: Int,
        playlistCount: Int,
        activeRulesCount: Int,
        cacheLimitMB: Int,
        isOnBattery: Bool,
        batteryPercent: Int?,
        thermalState: ProcessInfo.ThermalState,
        cpuPercent: Double,
        memoryMB: Double
    ) -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let thermalStr: String = {
            switch thermalState {
            case .nominal: return "nominal"
            case .fair: return "fair"
            case .serious: return "serious"
            case .critical: return "critical"
            @unknown default: return "unknown"
            }
        }()
        let batt = batteryPercent.map { "\($0)%" } ?? "n/a"
        return """
        ### Hikari Diagnostics
        - **Version:** `\(appVersion)`
        - **macOS:** `\(os)`
        - **Displays:** `\(screenCount)`
        - **Active GPU Decoders:** `\(activeDecoderCount)`
        - **Library:** `\(wallpaperCount)` wallpapers, `\(playlistCount)` playlists
        - **Active Rules:** `\(activeRulesCount)`
        - **Cache Limit:** `\(cacheLimitMB) MB`
        - **Power:** `\(isOnBattery ? "Battery" : "AC")` (\(batt))
        - **Thermal State:** `\(thermalStr)`
        - **CPU / RAM:** `\(String(format: "%.1f%%", cpuPercent))` / `\(String(format: "%.0f MB", memoryMB))`
        """
    }
}
