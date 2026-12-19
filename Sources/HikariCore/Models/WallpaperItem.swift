import Foundation

enum WallpaperSortOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case newest
    case name
    case duration

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .newest: return L10n.t("Сначала новые", "Newest First")
        case .name: return L10n.t("По названию", "By Name")
        case .duration: return L10n.t("По длительности", "By Duration")
        }
    }
}

enum WallpaperToneFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case dark
    case light

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .all: return L10n.t("Любой тон", "Any Tone")
        case .dark: return L10n.t("Тёмные", "Dark")
        case .light: return L10n.t("Светлые", "Light")
        }
    }
}

enum WallpaperKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case video
    case image
    case shader
    case web

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .video: return L10n.t("Видео", "Video")
        case .image: return L10n.t("Фото (Ken Burns)", "Photo (Ken Burns)")
        case .shader: return L10n.t("Metal-шейдер", "Metal Shader")
        case .web: return "Web / HTML5"
        }
    }

    var icon: String {
        switch self {
        case .video: return "film"
        case .image: return "photo"
        case .shader: return "sparkles"
        case .web: return "globe"
        }
    }
}

enum ShaderPresetType: String, Codable, CaseIterable, Identifiable, Sendable {
    case aurora
    case liquidGradient
    case starfield
    case nebula
    case rainOnGlass
    case oceanCaustics
    case fireflies
    case cyberGrid
    case minimalWaves

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .aurora: return L10n.t("Северное сияние", "Aurora Borealis")
        case .liquidGradient: return L10n.t("Жидкий градиент", "Liquid Gradient")
        case .starfield: return L10n.t("Звёздное поле", "Starfield")
        case .nebula: return L10n.t("Туманность", "Nebula Drift")
        case .rainOnGlass: return L10n.t("Дождь по стеклу", "Rain on Glass")
        case .oceanCaustics: return L10n.t("Каустика воды", "Ocean Caustics")
        case .fireflies: return L10n.t("Светлячки", "Fireflies")
        case .cyberGrid: return L10n.t("Кибер-сетка", "Cyber Grid")
        case .minimalWaves: return L10n.t("Минимал-волны", "Minimal Waves")
        }
    }
}

struct ShaderWallpaperConfig: Codable, Equatable, Hashable, Sendable {
    var shaderType: ShaderPresetType = .aurora
    var speed: Double = 1.0
    var primaryHex: String = "#1D2671"
    var secondaryHex: String = "#33D1C6"
    var accentHex: String = "#C33764"
    var customMetalSource: String? = nil
}

struct WallpaperOverrides: Codable, Equatable, Hashable, Sendable {
    var enabled: Bool = false
    var playbackSpeed: Double? = nil
    var isMuted: Bool? = nil
    var volume: Double? = nil
    var scalingMode: VideoScalingMode? = nil
    var effects: VisualEffectsSettings? = nil

    var hasAnyOverride: Bool {
        enabled && (playbackSpeed != nil || isMuted != nil || volume != nil || scalingMode != nil || effects != nil)
    }
}

struct WallpaperItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var fileName: String
    var kind: WallpaperKind
    var isBuiltIn: Bool
    var isFavorite: Bool
    var tags: [String]
    var contentHash: String?
    var bookmarkData: Data?
    var previewTimestamp: Double?
    var dominantHex: String?
    var isDarkTone: Bool?
    var shaderConfig: ShaderWallpaperConfig?
    var webURLString: String?
    var overrides: WallpaperOverrides?
    var duration: Double?
    var resolution: String?
    var fileSizeBytes: Int64?
    var addedAt: Date
    var isMissingOnDisk: Bool

    init(
        id: UUID,
        name: String,
        fileName: String,
        kind: WallpaperKind = .video,
        isBuiltIn: Bool,
        isFavorite: Bool,
        tags: [String] = [],
        contentHash: String? = nil,
        bookmarkData: Data? = nil,
        previewTimestamp: Double? = nil,
        dominantHex: String? = nil,
        isDarkTone: Bool? = nil,
        shaderConfig: ShaderWallpaperConfig? = nil,
        webURLString: String? = nil,
        overrides: WallpaperOverrides? = nil,
        duration: Double? = nil,
        resolution: String? = nil,
        fileSizeBytes: Int64? = nil,
        addedAt: Date = Date(),
        isMissingOnDisk: Bool = false
    ) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.kind = kind
        self.isBuiltIn = isBuiltIn
        self.isFavorite = isFavorite
        self.tags = tags
        self.contentHash = contentHash
        self.bookmarkData = bookmarkData
        self.previewTimestamp = previewTimestamp
        self.dominantHex = dominantHex
        self.isDarkTone = isDarkTone
        self.shaderConfig = shaderConfig
        self.webURLString = webURLString
        self.overrides = overrides
        self.duration = duration
        self.resolution = resolution
        self.fileSizeBytes = fileSizeBytes
        self.addedAt = addedAt
        self.isMissingOnDisk = isMissingOnDisk
    }

    enum CodingKeys: String, CodingKey {
        case id, name, fileName, kind, isBuiltIn, isFavorite, tags, contentHash
        case bookmarkData, previewTimestamp, dominantHex, isDarkTone
        case shaderConfig, webURLString, overrides, duration, resolution
        case fileSizeBytes, addedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? ""
        kind = try c.decodeIfPresent(WallpaperKind.self, forKey: .kind) ?? .video
        isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        contentHash = try c.decodeIfPresent(String.self, forKey: .contentHash)
        bookmarkData = try c.decodeIfPresent(Data.self, forKey: .bookmarkData)
        previewTimestamp = try c.decodeIfPresent(Double.self, forKey: .previewTimestamp)
        dominantHex = try c.decodeIfPresent(String.self, forKey: .dominantHex)
        isDarkTone = try c.decodeIfPresent(Bool.self, forKey: .isDarkTone)
        shaderConfig = try c.decodeIfPresent(ShaderWallpaperConfig.self, forKey: .shaderConfig)
        webURLString = try c.decodeIfPresent(String.self, forKey: .webURLString)
        overrides = try c.decodeIfPresent(WallpaperOverrides.self, forKey: .overrides)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        resolution = try c.decodeIfPresent(String.self, forKey: .resolution)
        fileSizeBytes = try c.decodeIfPresent(Int64.self, forKey: .fileSizeBytes)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date(timeIntervalSince1970: 0)
        isMissingOnDisk = false
    }

    static let builtInStarlightID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    static let builtInAuroraID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    static let builtInLiquidID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    static let builtInStarfieldID = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
    static let builtInNebulaID = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!
    static let builtInRainID = UUID(uuidString: "00000000-0000-4000-8000-000000000006")!
    static let builtInCausticsID = UUID(uuidString: "00000000-0000-4000-8000-000000000007")!
    static let builtInFirefliesID = UUID(uuidString: "00000000-0000-4000-8000-000000000008")!
    static let builtInCyberGridID = UUID(uuidString: "00000000-0000-4000-8000-000000000009")!
    static let builtInMinimalWavesID = UUID(uuidString: "00000000-0000-4000-8000-000000000010")!

    static var builtInStarlight: WallpaperItem {
        WallpaperItem(
            id: builtInStarlightID,
            name: "Мерцание",
            fileName: "Starlight.mp4",
            kind: .video,
            isBuiltIn: true,
            isFavorite: true,
            tags: ["Встроенные", "Космос", "Тёмные"],
            dominantHex: "#191E3A",
            isDarkTone: true,
            addedAt: Date(timeIntervalSince1970: 100)
        )
    }

    static var builtInShaders: [WallpaperItem] {
        [
            WallpaperItem(
                id: builtInAuroraID, name: "Aurora (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: true,
                tags: ["Шейдер", "Тёмные", "120fps"], dominantHex: "#12384A", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .aurora, speed: 1.0, primaryHex: "#0B132B", secondaryHex: "#31E981", accentHex: "#5BC0BE"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 95)
            ),
            WallpaperItem(
                id: builtInLiquidID, name: "Liquid Silk (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: false,
                tags: ["Шейдер", "Абстракция", "120fps"], dominantHex: "#2F1B52", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .liquidGradient, speed: 0.9, primaryHex: "#1A1038", secondaryHex: "#6E44FF", accentHex: "#FF6B9D"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 90)
            ),
            WallpaperItem(
                id: builtInStarfieldID, name: "Starfield (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: false,
                tags: ["Шейдер", "Космос", "Тёмные"], dominantHex: "#080B18", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .starfield, speed: 0.85, primaryHex: "#050712", secondaryHex: "#7FB3FF", accentHex: "#FFFFFF"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 85)
            ),
            WallpaperItem(
                id: builtInNebulaID, name: "Nebula Drift (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: false,
                tags: ["Шейдер", "Космос", "Неон"], dominantHex: "#2B1055", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .nebula, speed: 0.75, primaryHex: "#090418", secondaryHex: "#7597DE", accentHex: "#E05297"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 80)
            ),
            WallpaperItem(
                id: builtInRainID, name: "Rain on Glass (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: true,
                tags: ["Шейдер", "Природа", "Уют"], dominantHex: "#162433", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .rainOnGlass, speed: 1.0, primaryHex: "#0C1824", secondaryHex: "#4EA8DE", accentHex: "#E0FBFC"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 75)
            ),
            WallpaperItem(
                id: builtInCausticsID, name: "Ocean Caustics (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: false,
                tags: ["Шейдер", "Природа", "Вода"], dominantHex: "#0A3A52", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .oceanCaustics, speed: 0.9, primaryHex: "#021B2B", secondaryHex: "#0096C7", accentHex: "#90E0EF"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 70)
            ),
            WallpaperItem(
                id: builtInFirefliesID, name: "Midnight Fireflies (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: false,
                tags: ["Шейдер", "Ночь", "Тёмные"], dominantHex: "#0F1D1A", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .fireflies, speed: 0.85, primaryHex: "#07110E", secondaryHex: "#2D6A4F", accentHex: "#FFD166"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 65)
            ),
            WallpaperItem(
                id: builtInCyberGridID, name: "Cyber Grid (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: false,
                tags: ["Шейдер", "Неон", "Киберпанк"], dominantHex: "#1E0B36", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .cyberGrid, speed: 1.1, primaryHex: "#0C041A", secondaryHex: "#FF2E97", accentHex: "#00F5D4"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 60)
            ),
            WallpaperItem(
                id: builtInMinimalWavesID, name: "Minimal Waves (Metal)", fileName: "", kind: .shader, isBuiltIn: true, isFavorite: false,
                tags: ["Шейдер", "Минимализм", "120fps"], dominantHex: "#1C2541", isDarkTone: true,
                shaderConfig: ShaderWallpaperConfig(shaderType: .minimalWaves, speed: 0.8, primaryHex: "#101626", secondaryHex: "#3A506B", accentHex: "#6FFFE9"),
                resolution: "Metal 120fps", addedAt: Date(timeIntervalSince1970: 55)
            )
        ]
    }

    var formattedDuration: String {
        guard let duration, duration.isFinite, duration > 0 else { return "—" }
        let totalSeconds = Int(duration.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var formattedFileSize: String? {
        guard let bytes = fileSizeBytes, bytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
