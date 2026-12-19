import Foundation

// MARK: - Multi-Layer Scenes

struct HikariScene: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var wallpaperID: UUID?
    var effects: VisualEffectsSettings
    var particles: ParticlesOverlaySettings
    var clockOverlay: ClockOverlaySettings
    var audioVisualizer: AudioVisualizerSettings
    var widgets: DesktopWidgetsSettings
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        wallpaperID: UUID? = nil,
        effects: VisualEffectsSettings = .original,
        particles: ParticlesOverlaySettings = ParticlesOverlaySettings(),
        clockOverlay: ClockOverlaySettings = ClockOverlaySettings(),
        audioVisualizer: AudioVisualizerSettings = AudioVisualizerSettings(),
        widgets: DesktopWidgetsSettings = DesktopWidgetsSettings(),
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.wallpaperID = wallpaperID
        self.effects = effects
        self.particles = particles
        self.clockOverlay = clockOverlay
        self.audioVisualizer = audioVisualizer
        self.widgets = widgets
        self.createdAt = createdAt
    }
}

// MARK: - Desktop Mini-Widgets

struct DesktopWidgetsSettings: Codable, Equatable, Sendable {
    var showSystemMetrics: Bool = false
    var showWeather: Bool = false
    var showNowPlaying: Bool = false
    var weatherLatitude: Double = 55.7558
    var weatherLongitude: Double = 37.6173
    var position: OverlayPosition = .bottomLeft
    var opacity: Double = 0.85

    var hasAnyEnabled: Bool {
        showSystemMetrics || showWeather || showNowPlaying
    }
}

// MARK: - Rules Engine

enum RuleConditionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case onBattery
    case onAC
    case batteryBelow30
    case nightTime
    case externalDisplayConnected
    case appActive

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .onBattery: return L10n.t("Работа от батареи", "On battery power")
        case .onAC: return L10n.t("Подключена зарядка", "On AC power")
        case .batteryBelow30: return L10n.t("Заряд ниже 30%", "Battery below 30%")
        case .nightTime: return L10n.t("Ночное время", "Night time")
        case .externalDisplayConnected: return L10n.t("Подключён внешний монитор", "External display connected")
        case .appActive: return L10n.t("Активно приложение (bundle ID)", "App active (bundle ID)")
        }
    }
}

enum RuleActionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case pausePlayback
    case setDimming40
    case setShaderFPS24
    case switchToWallpaper
    case applyPresetFocus
    case applyPresetNight

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .pausePlayback: return L10n.t("Поставить на паузу", "Pause playback")
        case .setDimming40: return L10n.t("Затемнение 40%", "Set dimming to 40%")
        case .setShaderFPS24: return L10n.t("Снизить FPS шейдеров до 24", "Throttle shaders to 24 fps")
        case .switchToWallpaper: return L10n.t("Включить обои", "Switch wallpaper")
        case .applyPresetFocus: return L10n.t("Применить пресет «Фокус»", "Apply Focus preset")
        case .applyPresetNight: return L10n.t("Применить пресет «Ночной»", "Apply Night preset")
        }
    }
}

struct AutomationRule: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var enabled: Bool
    var condition: RuleConditionKind
    var matchBundleID: String?
    var action: RuleActionKind
    var targetWallpaperID: UUID?

    init(
        id: UUID = UUID(),
        name: String,
        enabled: Bool = true,
        condition: RuleConditionKind,
        matchBundleID: String? = nil,
        action: RuleActionKind,
        targetWallpaperID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.condition = condition
        self.matchBundleID = matchBundleID
        self.action = action
        self.targetWallpaperID = targetWallpaperID
    }
}

struct RuleEvaluationContext: Sendable {
    var isOnBattery: Bool
    var batteryLevelPercent: Int?
    var isNightTime: Bool
    var screenCount: Int
    var frontmostBundleID: String?
}

struct RuleEvaluationResult: Equatable, Sendable {
    var shouldPause: Bool = false
    var extraDimming: Double? = nil
    var forcedShaderFPS: Int? = nil
    var targetWallpaperID: UUID? = nil
    var forcedPreset: VisualEffectsSettings? = nil
    var matchedRuleNames: [String] = []
}

enum RulesEngine {
    static func evaluate(rules: [AutomationRule], context: RuleEvaluationContext) -> RuleEvaluationResult {
        var result = RuleEvaluationResult()
        for rule in rules where rule.enabled {
            let matches: Bool
            switch rule.condition {
            case .onBattery:
                matches = context.isOnBattery
            case .onAC:
                matches = !context.isOnBattery
            case .batteryBelow30:
                if let pct = context.batteryLevelPercent {
                    matches = context.isOnBattery && pct < 30
                } else {
                    matches = false
                }
            case .nightTime:
                matches = context.isNightTime
            case .externalDisplayConnected:
                matches = context.screenCount > 1
            case .appActive:
                if let bid = rule.matchBundleID, !bid.isEmpty {
                    matches = context.frontmostBundleID == bid
                } else {
                    matches = false
                }
            }

            guard matches else { continue }
            result.matchedRuleNames.append(rule.name)

            switch rule.action {
            case .pausePlayback:
                result.shouldPause = true
            case .setDimming40:
                result.extraDimming = max(result.extraDimming ?? 0, 0.4)
            case .setShaderFPS24:
                result.forcedShaderFPS = min(result.forcedShaderFPS ?? 24, 24)
            case .switchToWallpaper:
                if let wid = rule.targetWallpaperID {
                    result.targetWallpaperID = wid
                }
            case .applyPresetFocus:
                result.forcedPreset = .calmFocus
            case .applyPresetNight:
                result.forcedPreset = .nightMode
            }
        }
        return result
    }
}

// MARK: - Sun Interpolation

extension DayScheduleSettings {
    /// Returns a smooth dimming & warmth blend factor (0.0 = bright midday, 1.0 = deep night).
    func sunDarknessFactor(for date: Date = Date(), calendar: Calendar = .current) -> Double {
        let hour = Double(calendar.component(.hour, from: date))
            + Double(calendar.component(.minute, from: date)) / 60.0
        let (m, d, s, n) = resolvedHours(for: date, calendar: calendar)
        let morning = Double(m)
        let day = Double(d)
        let sunset = Double(s)
        let night = Double(n)

        if hour >= day && hour <= sunset { return 0.0 }
        if hour > sunset && hour < night {
            return (hour - sunset) / max(0.5, night - sunset)
        }
        if hour >= morning && hour < day {
            return 1.0 - (hour - morning) / max(0.5, day - morning)
        }
        return 1.0
    }
}
