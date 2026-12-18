import AppIntents
import Foundation

public struct NextWallpaperIntent: AppIntent {
    public static var title: LocalizedStringResource = "Следующие обои в Hikari"
    public static var description = IntentDescription("Переключает живые обои на следующие в списке или плейлисте.")
    public static var openAppWhenRun: Bool = false

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        WallpaperManager.shared?.nextWallpaper()
        return .result()
    }
}

public struct TogglePauseIntent: AppIntent {
    public static var title: LocalizedStringResource = "Пауза / Возобновить Hikari"
    public static var description = IntentDescription("Переключает воспроизведение живых обоев.")
    public static var openAppWhenRun: Bool = false

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        WallpaperManager.shared?.togglePlayPause()
        return .result()
    }
}

public struct SetWallpaperByNameIntent: AppIntent {
    public static var title: LocalizedStringResource = "Выбрать обои в Hikari"
    public static var description = IntentDescription("Устанавливает обои по названию из библиотеки Hikari.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Название обоев")
    public var name: String

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        if let mgr = WallpaperManager.shared,
           let item = mgr.wallpapers.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
            mgr.selectWallpaper(item)
        }
        return .result()
    }
}

public struct StartPlaylistByNameIntent: AppIntent {
    public static var title: LocalizedStringResource = "Запустить плейлист в Hikari"
    public static var description = IntentDescription("Запускает плейлист обоев по названию.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Название плейлиста")
    public var name: String

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        if let mgr = WallpaperManager.shared,
           let pl = mgr.playlists.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
            mgr.startPlaylist(pl)
        }
        return .result()
    }
}

public struct ApplyEffectsPresetIntent: AppIntent {
    public static var title: LocalizedStringResource = "Применить пресет эффектов Hikari"
    public static var description = IntentDescription("Применяет пресет: original, focus, night, cinema.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Пресет (original/focus/night/cinema)")
    public var preset: String

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        guard let mgr = WallpaperManager.shared else { return .result() }
        switch preset.lowercased() {
        case "original": mgr.applyEffectsPreset(.original, name: "Оригинал")
        case "focus": mgr.applyEffectsPreset(.calmFocus, name: "Фокус")
        case "night": mgr.applyEffectsPreset(.nightMode, name: "Ночной")
        case "cinema": mgr.applyEffectsPreset(.vividCinema, name: "Кино")
        default: break
        }
        return .result()
    }
}

public struct HikariShortcutsProvider: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextWallpaperIntent(),
            phrases: ["Следующие обои в \(.applicationName)", "Next wallpaper in \(.applicationName)"],
            shortTitle: "Следующие обои",
            systemImageName: "forward.end.fill"
        )
        AppShortcut(
            intent: TogglePauseIntent(),
            phrases: ["Пауза в \(.applicationName)", "Toggle pause in \(.applicationName)"],
            shortTitle: "Пауза / Плей",
            systemImageName: "pause.circle"
        )
    }
}
