import AVFoundation
import Foundation

enum VideoScalingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fill
    case fit
    case stretch

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .fill: return L10n.t("Заполнить экран", "Fill Screen")
        case .fit: return L10n.t("Вместить целиком", "Fit Entire Frame")
        case .stretch: return L10n.t("Растянуть", "Stretch")
        }
    }

    @MainActor
    var subtitle: String {
        switch self {
        case .fill: return L10n.t("Без чёрных полос, с обрезкой краёв", "No black bars, crops edges")
        case .fit: return L10n.t("Полный кадр с сохранением пропорций", "Full frame preserving aspect ratio")
        case .stretch: return L10n.t("Растянуть точно по размеру монитора", "Stretch to exact display dimensions")
        }
    }

    var videoGravity: AVLayerVideoGravity {
        switch self {
        case .fill: return .resizeAspectFill
        case .fit: return .resizeAspect
        case .stretch: return .resize
        }
    }
}

enum DisplayAssignmentMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case allDisplays
    case perDisplay

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .allDisplays: return L10n.t("Одинаковые на всех экранах", "Same on All Displays")
        case .perDisplay: return L10n.t("Отдельно для каждого экрана", "Per Display")
        }
    }
}

enum TransitionStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case crossfade
    case dipToBlack
    case zoomBlur
    case slide
    case wipe
    case none

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .crossfade: return "Crossfade"
        case .dipToBlack: return "Dip to Black"
        case .zoomBlur: return "Zoom Blur"
        case .slide: return L10n.t("Сдвиг (Slide)", "Slide")
        case .wipe: return L10n.t("Шторка (Wipe)", "Wipe")
        case .none: return L10n.t("Мгновенно", "Instant")
        }
    }
}

enum ImportCopyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case copyIntoLibrary
    case linkByBookmark

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .copyIntoLibrary: return L10n.t("Копировать в библиотеку Hikari", "Copy into Hikari library")
        case .linkByBookmark: return L10n.t("Хранить ссылку без копирования (Bookmarks)", "Link without copying (Bookmarks)")
        }
    }
}

enum AudioCaptureSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemAudio
    case microphone

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .systemAudio: return L10n.t("Системный звук (ScreenCaptureKit)", "System Audio (ScreenCaptureKit)")
        case .microphone: return L10n.t("Микрофон / аудиовход", "Microphone / Input")
        }
    }
}

struct VisualEffectsSettings: Codable, Equatable, Hashable, Sendable {
    var dimmingOpacity: Double = 0.0
    var blurRadius: Double = 0.0
    var saturation: Double = 1.0
    var brightness: Double = 0.0
    var contrast: Double = 1.0
    var vignette: Double = 0.0
    var temperature: Double = 6500.0
    var hue: Double = 0.0
    var tintHex: String = "#5E5CE6"
    var tintOpacity: Double = 0.0
    var lutFilePath: String? = nil

    var needsCoreImageFilters: Bool {
        blurRadius > 0.1
            || abs(saturation - 1.0) > 0.01
            || abs(brightness) > 0.01
            || abs(contrast - 1.0) > 0.01
            || vignette > 0.02
            || abs(temperature - 6500.0) > 50.0
            || abs(hue) > 0.02
            || (lutFilePath != nil && !(lutFilePath?.isEmpty ?? true))
    }

    var isDefault: Bool {
        dimmingOpacity < 0.005 && tintOpacity < 0.005 && !needsCoreImageFilters
    }

    var effectSignature: String {
        String(
            format: "d%.2f_b%.1f_s%.2f_br%.2f_c%.2f_v%.2f_t%.0f_h%.2f_th%@_to%.2f",
            dimmingOpacity, blurRadius, saturation, brightness, contrast,
            vignette, temperature, hue, tintHex, tintOpacity
        )
    }

    init(
        dimmingOpacity: Double = 0.0,
        blurRadius: Double = 0.0,
        saturation: Double = 1.0,
        brightness: Double = 0.0,
        contrast: Double = 1.0,
        vignette: Double = 0.0,
        temperature: Double = 6500.0,
        hue: Double = 0.0,
        tintHex: String = "#5E5CE6",
        tintOpacity: Double = 0.0,
        lutFilePath: String? = nil
    ) {
        self.dimmingOpacity = dimmingOpacity
        self.blurRadius = blurRadius
        self.saturation = saturation
        self.brightness = brightness
        self.contrast = contrast
        self.vignette = vignette
        self.temperature = temperature
        self.hue = hue
        self.tintHex = tintHex
        self.tintOpacity = tintOpacity
        self.lutFilePath = lutFilePath
    }

    enum CodingKeys: String, CodingKey {
        case dimmingOpacity, blurRadius, saturation, brightness, contrast
        case vignette, temperature, hue, tintHex, tintOpacity, lutFilePath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dimmingOpacity = try c.decodeIfPresent(Double.self, forKey: .dimmingOpacity) ?? 0.0
        blurRadius = try c.decodeIfPresent(Double.self, forKey: .blurRadius) ?? 0.0
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1.0
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0.0
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1.0
        vignette = try c.decodeIfPresent(Double.self, forKey: .vignette) ?? 0.0
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 6500.0
        hue = try c.decodeIfPresent(Double.self, forKey: .hue) ?? 0.0
        tintHex = try c.decodeIfPresent(String.self, forKey: .tintHex) ?? "#5E5CE6"
        tintOpacity = try c.decodeIfPresent(Double.self, forKey: .tintOpacity) ?? 0.0
        lutFilePath = try c.decodeIfPresent(String.self, forKey: .lutFilePath)
    }

    static let original = VisualEffectsSettings()
    static let calmFocus = VisualEffectsSettings(dimmingOpacity: 0.2, blurRadius: 6.0, saturation: 0.9, brightness: -0.04, contrast: 1.0, vignette: 0.4)
    static let nightMode = VisualEffectsSettings(dimmingOpacity: 0.4, blurRadius: 0.0, saturation: 0.85, brightness: -0.1, contrast: 1.08, vignette: 0.6, temperature: 5200.0)
    static let vividCinema = VisualEffectsSettings(dimmingOpacity: 0.0, blurRadius: 0.0, saturation: 1.25, brightness: 0.02, contrast: 1.12, vignette: 0.35)
    static let retroWarm = VisualEffectsSettings(dimmingOpacity: 0.12, blurRadius: 0.0, saturation: 0.92, brightness: 0.01, contrast: 1.06, vignette: 0.85, temperature: 4700.0, tintHex: "#FF9F0A", tintOpacity: 0.06)
}

struct CustomEffectsPreset: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var effects: VisualEffectsSettings

    init(id: UUID = UUID(), name: String, effects: VisualEffectsSettings) {
        self.id = id
        self.name = name
        self.effects = effects
    }
}

struct ThemeSyncSettings: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var lightModeWallpaperID: UUID? = nil
    var darkModeWallpaperID: UUID? = nil
}

enum ClockStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case minimal
    case bold
    case mono
    case editorial

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .minimal: return L10n.t("Минимализм", "Minimal")
        case .bold: return L10n.t("Крупные", "Bold")
        case .mono: return L10n.t("Моноширинный", "Monospace")
        case .editorial: return L10n.t("Классика", "Editorial")
        }
    }
}

enum OverlayPosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case center
    case topCenter
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .center: return L10n.t("По центру", "Center")
        case .topCenter: return L10n.t("Сверху по центру", "Top Center")
        case .topLeft: return L10n.t("Сверху слева", "Top Left")
        case .topRight: return L10n.t("Сверху справа", "Top Right")
        case .bottomLeft: return L10n.t("Снизу слева", "Bottom Left")
        case .bottomRight: return L10n.t("Снизу справа", "Bottom Right")
        }
    }
}

struct ClockOverlaySettings: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var style: ClockStyle = .minimal
    var position: OverlayPosition = .topCenter
    var fontSize: Double = 72.0
    var opacity: Double = 0.9
    var showDate: Bool = true
    var showSeconds: Bool = false
    var use24Hour: Bool = true
    var autoContrast: Bool = true
    var textHex: String = "#FFFFFF"
}

enum AudioVisualizerStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case bars
    case wave
    case pulseGlow

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .bars: return L10n.t("Столбцы", "Bars")
        case .wave: return L10n.t("Волна", "Wave")
        case .pulseGlow: return L10n.t("Пульсация яркости", "Pulse Glow")
        }
    }
}

struct AudioVisualizerSettings: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var source: AudioCaptureSource = .systemAudio
    var style: AudioVisualizerStyle = .bars
    var sensitivity: Double = 1.0
    var opacity: Double = 0.55
    var accentHex: String = "#7C9CFF"
    var useAdaptiveColor: Bool = true

    init(
        enabled: Bool = false,
        source: AudioCaptureSource = .systemAudio,
        style: AudioVisualizerStyle = .bars,
        sensitivity: Double = 1.0,
        opacity: Double = 0.55,
        accentHex: String = "#7C9CFF",
        useAdaptiveColor: Bool = true
    ) {
        self.enabled = enabled
        self.source = source
        self.style = style
        self.sensitivity = sensitivity
        self.opacity = opacity
        self.accentHex = accentHex
        self.useAdaptiveColor = useAdaptiveColor
    }

    enum CodingKeys: String, CodingKey {
        case enabled, source, style, sensitivity, opacity, accentHex, useAdaptiveColor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        source = try c.decodeIfPresent(AudioCaptureSource.self, forKey: .source) ?? .systemAudio
        style = try c.decodeIfPresent(AudioVisualizerStyle.self, forKey: .style) ?? .bars
        sensitivity = try c.decodeIfPresent(Double.self, forKey: .sensitivity) ?? 1.0
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 0.55
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? "#7C9CFF"
        useAdaptiveColor = try c.decodeIfPresent(Bool.self, forKey: .useAdaptiveColor) ?? true
    }
}

enum DayPeriod: String, Codable, CaseIterable, Identifiable, Sendable {
    case morning
    case day
    case sunset
    case night

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .morning: return L10n.t("Утро", "Morning")
        case .day: return L10n.t("День", "Day")
        case .sunset: return L10n.t("Закат", "Sunset")
        case .night: return L10n.t("Ночь", "Night")
        }
    }

    var icon: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .day: return "sun.max.fill"
        case .sunset: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }
}

struct DayScheduleSettings: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var useSolarEstimate: Bool = false
    var latitude: Double = 55.7558
    var morningHour: Int = 6
    var dayHour: Int = 11
    var sunsetHour: Int = 18
    var nightHour: Int = 21
    var morningWallpaperID: UUID? = nil
    var dayWallpaperID: UUID? = nil
    var sunsetWallpaperID: UUID? = nil
    var nightWallpaperID: UUID? = nil
    var autoDimAtNight: Bool = false
    var sunInterpolationEnabled: Bool = false
    var nightExtraDimming: Double = 0.25

    func period(for date: Date = Date(), calendar: Calendar = .current) -> DayPeriod {
        let hour = calendar.component(.hour, from: date)
        let (m, d, s, n) = resolvedHours(for: date, calendar: calendar)
        if hour >= m && hour < d { return .morning }
        if hour >= d && hour < s { return .day }
        if hour >= s && hour < n { return .sunset }
        return .night
    }

    func resolvedHours(for date: Date = Date(), calendar: Calendar = .current) -> (Int, Int, Int, Int) {
        guard useSolarEstimate else {
            return (morningHour, dayHour, sunsetHour, nightHour)
        }
        let dayOfYear = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 172)
        let seasonal = cos((dayOfYear - 172.0) * 2.0 * .pi / 365.0)
        let latFactor = min(max(abs(latitude) / 66.5, 0.0), 0.9)
        let sunrise = Int((6.5 - seasonal * 2.5 * latFactor).rounded())
        let sunset = Int((18.5 + seasonal * 2.5 * latFactor).rounded())
        let morning = min(max(sunrise, 3), 10)
        let day = min(max(morning + 4, 9), 14)
        let dusk = min(max(sunset - 1, 15), 21)
        let night = min(max(sunset + 1, dusk + 1), 23)
        return (morning, day, dusk, night)
    }

    func wallpaperID(for period: DayPeriod) -> UUID? {
        switch period {
        case .morning: return morningWallpaperID
        case .day: return dayWallpaperID
        case .sunset: return sunsetWallpaperID
        case .night: return nightWallpaperID
        }
    }

    mutating func setWallpaperID(_ id: UUID?, for period: DayPeriod) {
        switch period {
        case .morning: morningWallpaperID = id
        case .day: dayWallpaperID = id
        case .sunset: sunsetWallpaperID = id
        case .night: nightWallpaperID = id
        }
    }
}

struct MonitorLayoutProfile: Identifiable, Codable, Equatable, Sendable {
    var id: String { layoutSignature }
    var name: String
    var layoutSignature: String
    var displayMode: DisplayAssignmentMode
    var activeWallpaperID: UUID?
    var perDisplayWallpaperIDs: [String: UUID]
    var activePlaylistID: UUID?
    var perDisplayPlaylistIDs: [String: UUID]
    var savedAt: Date
}

struct HotkeyBinding: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32
    var enabled: Bool = true

    var displayString: String {
        var parts: [String] = []
        if (modifiers & 0x1000) != 0 { parts.append("⌃") }
        if (modifiers & 0x0800) != 0 { parts.append("⌥") }
        if (modifiers & 0x0200) != 0 { parts.append("⇧") }
        if (modifiers & 0x0100) != 0 { parts.append("⌘") }
        parts.append(Self.keyName(for: keyCode))
        return parts.joined()
    }

    static func keyName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 25: return "9"
        case 26: return "7"
        case 28: return "8"
        case 29: return "0"
        case 31: return "O"
        case 32: return "U"
        case 34: return "I"
        case 35: return "P"
        case 37: return "L"
        case 38: return "J"
        case 40: return "K"
        case 45: return "N"
        case 46: return "M"
        case 49: return "Space"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "Key\(keyCode)"
        }
    }
}

enum HotkeyAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case togglePlayPause
    case nextWallpaper
    case shuffleWallpaper
    case toggleMute
    case toggleCleanDesktop

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .togglePlayPause: return L10n.t("Пауза / Возобновить", "Pause / Resume")
        case .nextWallpaper: return L10n.t("Следующие обои", "Next Wallpaper")
        case .shuffleWallpaper: return L10n.t("Случайные обои", "Random Wallpaper")
        case .toggleMute: return L10n.t("Вкл / Выкл звук", "Toggle Mute")
        case .toggleCleanDesktop: return L10n.t("Режим «Чистый рабочий стол»", "Clean Desktop Mode")
        }
    }

    var defaultBinding: HotkeyBinding {
        let mods: UInt32 = 0x1000 | 0x0800
        switch self {
        case .togglePlayPause: return HotkeyBinding(keyCode: 35, modifiers: mods)
        case .nextWallpaper: return HotkeyBinding(keyCode: 124, modifiers: mods)
        case .shuffleWallpaper: return HotkeyBinding(keyCode: 15, modifiers: mods)
        case .toggleMute: return HotkeyBinding(keyCode: 46, modifiers: mods)
        case .toggleCleanDesktop: return HotkeyBinding(keyCode: 2, modifiers: mods)
        }
    }
}

enum AtmosphericParticleStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case snow
    case rain
    case fireflies
    case bokeh

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .none: return L10n.t("Выкл", "Off")
        case .snow: return L10n.t("Снег", "Snow")
        case .rain: return L10n.t("Дождь", "Rain")
        case .fireflies: return L10n.t("Светлячки", "Fireflies")
        case .bokeh: return L10n.t("Боке / пыль", "Bokeh / Dust")
        }
    }
}

struct ParticlesOverlaySettings: Codable, Equatable, Sendable {
    var style: AtmosphericParticleStyle = .none
    var intensity: Double = 0.5 // 0.1 ... 1.0
    var speed: Double = 1.0     // 0.3 ... 2.0
}

struct AppSettings: Codable, Equatable, Sendable {
    var playbackSpeed: Double = 1.0
    var isMuted: Bool = true
    var volume: Double = 0.3
    var scalingMode: VideoScalingMode = .fill
    var displayMode: DisplayAssignmentMode = .allDisplays
    var syncSystemWallpaper: Bool = true
    var restoreWallpaperOnQuit: Bool = true
    var pauseOnBattery: Bool = false
    var pauseOnLowPowerMode: Bool = true
    var pauseWhenOccluded: Bool = true
    var pauseOnThermalState: Bool = true
    var disableEffectsOnBattery: Bool = false
    var pauseAppBundleIDs: [String] = []
    var launchAtLogin: Bool = false
    var effects: VisualEffectsSettings = VisualEffectsSettings()
    var customPresets: [CustomEffectsPreset] = []
    var transitionStyle: TransitionStyle = .crossfade
    var transitionDuration: Double = 0.55
    var clockOverlay: ClockOverlaySettings = ClockOverlaySettings()
    var parallaxEnabled: Bool = false
    var parallaxIntensity: Double = 0.5
    var particles: ParticlesOverlaySettings = ParticlesOverlaySettings()
    var shaderFPSOnAC: Int = 60
    var shaderFPSOnBattery: Int = 30
    var audioVisualizer: AudioVisualizerSettings = AudioVisualizerSettings()
    var themeSync: ThemeSyncSettings = ThemeSyncSettings()
    var daySchedule: DayScheduleSettings = DayScheduleSettings()
    var importCopyMode: ImportCopyMode = .copyIntoLibrary
    var hotkeys: [String: HotkeyBinding] = [:]
    var hasCompletedOnboarding: Bool = false
    var appLanguage: AppLanguage = .system
    var catalogURLString: String = "https://raw.githubusercontent.com/Hikari-wallpapers/hikari-catalog/main/catalog.json"
    var autoSwitchMonitorProfiles: Bool = false
    var monitorProfiles: [MonitorLayoutProfile] = []
    var scenes: [HikariScene] = []
    var automationRules: [AutomationRule] = []
    var desktopWidgets: DesktopWidgetsSettings = DesktopWidgetsSettings()
    var maxCacheSizeMB: Int = 256
    var iCloudSyncEnabled: Bool = false
    var showSwitchHUD: Bool = false
    var activeWallpaperID: UUID? = WallpaperItem.builtInStarlightID
    var activePlaylistID: UUID? = nil
    var perDisplayWallpaperIDs: [String: UUID] = [:]
    var perDisplayPlaylistIDs: [String: UUID] = [:]

    init() {}

    func binding(for action: HotkeyAction) -> HotkeyBinding {
        hotkeys[action.rawValue] ?? action.defaultBinding
    }

    mutating func setBinding(_ binding: HotkeyBinding, for action: HotkeyAction) {
        hotkeys[action.rawValue] = binding
    }

    func hotkeyConflict(for candidate: HotkeyBinding, excluding action: HotkeyAction) -> HotkeyAction? {
        for other in HotkeyAction.allCases where other != action {
            let b = binding(for: other)
            if b.enabled && b.keyCode == candidate.keyCode && b.modifiers == candidate.modifiers {
                return other
            }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case playbackSpeed, isMuted, volume, scalingMode, displayMode
        case syncSystemWallpaper, restoreWallpaperOnQuit
        case pauseOnBattery, pauseOnLowPowerMode, pauseWhenOccluded
        case pauseOnThermalState, disableEffectsOnBattery, pauseAppBundleIDs
        case launchAtLogin, effects, customPresets
        case transitionStyle, transitionDuration, clockOverlay
        case parallaxEnabled, parallaxIntensity, particles, shaderFPSOnAC, shaderFPSOnBattery, audioVisualizer
        case themeSync, daySchedule, importCopyMode, hotkeys
        case hasCompletedOnboarding, appLanguage, catalogURLString
        case autoSwitchMonitorProfiles, monitorProfiles
        case scenes, automationRules, desktopWidgets, maxCacheSizeMB, iCloudSyncEnabled, showSwitchHUD
        case activeWallpaperID, activePlaylistID
        case perDisplayWallpaperIDs, perDisplayPlaylistIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        playbackSpeed = try c.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 1.0
        isMuted = try c.decodeIfPresent(Bool.self, forKey: .isMuted) ?? true
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 0.3
        scalingMode = try c.decodeIfPresent(VideoScalingMode.self, forKey: .scalingMode) ?? .fill
        displayMode = try c.decodeIfPresent(DisplayAssignmentMode.self, forKey: .displayMode) ?? .allDisplays
        syncSystemWallpaper = try c.decodeIfPresent(Bool.self, forKey: .syncSystemWallpaper) ?? true
        restoreWallpaperOnQuit = try c.decodeIfPresent(Bool.self, forKey: .restoreWallpaperOnQuit) ?? true
        pauseOnBattery = try c.decodeIfPresent(Bool.self, forKey: .pauseOnBattery) ?? false
        pauseOnLowPowerMode = try c.decodeIfPresent(Bool.self, forKey: .pauseOnLowPowerMode) ?? true
        pauseWhenOccluded = try c.decodeIfPresent(Bool.self, forKey: .pauseWhenOccluded) ?? true
        pauseOnThermalState = try c.decodeIfPresent(Bool.self, forKey: .pauseOnThermalState) ?? true
        disableEffectsOnBattery = try c.decodeIfPresent(Bool.self, forKey: .disableEffectsOnBattery) ?? false
        pauseAppBundleIDs = try c.decodeIfPresent([String].self, forKey: .pauseAppBundleIDs) ?? []
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        effects = try c.decodeIfPresent(VisualEffectsSettings.self, forKey: .effects) ?? VisualEffectsSettings()
        customPresets = try c.decodeIfPresent([CustomEffectsPreset].self, forKey: .customPresets) ?? []
        transitionStyle = try c.decodeIfPresent(TransitionStyle.self, forKey: .transitionStyle) ?? .crossfade
        transitionDuration = try c.decodeIfPresent(Double.self, forKey: .transitionDuration) ?? 0.55
        clockOverlay = try c.decodeIfPresent(ClockOverlaySettings.self, forKey: .clockOverlay) ?? ClockOverlaySettings()
        parallaxEnabled = try c.decodeIfPresent(Bool.self, forKey: .parallaxEnabled) ?? false
        parallaxIntensity = try c.decodeIfPresent(Double.self, forKey: .parallaxIntensity) ?? 0.5
        particles = try c.decodeIfPresent(ParticlesOverlaySettings.self, forKey: .particles) ?? ParticlesOverlaySettings()
        shaderFPSOnAC = try c.decodeIfPresent(Int.self, forKey: .shaderFPSOnAC) ?? 60
        shaderFPSOnBattery = try c.decodeIfPresent(Int.self, forKey: .shaderFPSOnBattery) ?? 30
        audioVisualizer = try c.decodeIfPresent(AudioVisualizerSettings.self, forKey: .audioVisualizer) ?? AudioVisualizerSettings()
        themeSync = try c.decodeIfPresent(ThemeSyncSettings.self, forKey: .themeSync) ?? ThemeSyncSettings()
        daySchedule = try c.decodeIfPresent(DayScheduleSettings.self, forKey: .daySchedule) ?? DayScheduleSettings()
        importCopyMode = try c.decodeIfPresent(ImportCopyMode.self, forKey: .importCopyMode) ?? .copyIntoLibrary
        hotkeys = try c.decodeIfPresent([String: HotkeyBinding].self, forKey: .hotkeys) ?? [:]
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        appLanguage = try c.decodeIfPresent(AppLanguage.self, forKey: .appLanguage) ?? .system
        catalogURLString = try c.decodeIfPresent(String.self, forKey: .catalogURLString)
            ?? "https://raw.githubusercontent.com/Hikari-wallpapers/hikari-catalog/main/catalog.json"
        autoSwitchMonitorProfiles = try c.decodeIfPresent(Bool.self, forKey: .autoSwitchMonitorProfiles) ?? false
        monitorProfiles = try c.decodeIfPresent([MonitorLayoutProfile].self, forKey: .monitorProfiles) ?? []
        scenes = try c.decodeIfPresent([HikariScene].self, forKey: .scenes) ?? []
        automationRules = try c.decodeIfPresent([AutomationRule].self, forKey: .automationRules) ?? []
        desktopWidgets = try c.decodeIfPresent(DesktopWidgetsSettings.self, forKey: .desktopWidgets) ?? DesktopWidgetsSettings()
        maxCacheSizeMB = try c.decodeIfPresent(Int.self, forKey: .maxCacheSizeMB) ?? 256
        iCloudSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .iCloudSyncEnabled) ?? false
        showSwitchHUD = try c.decodeIfPresent(Bool.self, forKey: .showSwitchHUD) ?? false
        activeWallpaperID = try c.decodeIfPresent(UUID.self, forKey: .activeWallpaperID) ?? WallpaperItem.builtInStarlightID
        activePlaylistID = try c.decodeIfPresent(UUID.self, forKey: .activePlaylistID)
        perDisplayWallpaperIDs = try c.decodeIfPresent([String: UUID].self, forKey: .perDisplayWallpaperIDs) ?? [:]
        perDisplayPlaylistIDs = try c.decodeIfPresent([String: UUID].self, forKey: .perDisplayPlaylistIDs) ?? [:]
    }
}
