import AppKit
import Combine
import Foundation
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
public final class WallpaperManager: ObservableObject {
    public static weak var shared: WallpaperManager?

    @Published var wallpapers: [WallpaperItem] = []
    @Published var playlists: [WallpaperPlaylist] = []
    @Published var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            handleSettingsChanged(from: oldValue, to: settings)
        }
    }
    @Published var isManuallyPaused: Bool = false {
        didSet { updatePlaybackState() }
    }
    @Published private(set) var isAutoPaused: Bool = false
    @Published private(set) var autoPauseReason: String?
    @Published private(set) var connectedScreens: [NSScreen] = NSScreen.screens
    @Published private(set) var activeDecoderCount: Int = 0
    @Published private(set) var storageSizeText: String = "…"
    @Published private(set) var nextPlaylistSwitchDate: Date?
    @Published private(set) var isImporting: Bool = false
    @Published private(set) var importProgress: (current: Int, total: Int)? = nil
    @Published private(set) var isCleanDesktopActive: Bool = false
    @Published var statusMessage: String?

    let storage: StorageService
    let thumbnailService: ThumbnailService
    let catalogService: CatalogService
    let metricsService: ResourceMetricsService
    let hoverPreviewManager: HoverPreviewPlayerManager
    let sparkleUpdater: SparkleUpdaterService
    let weatherService: WeatherService
    let nowPlayingService: NowPlayingService
    let safeModeService: SafeModeService
    let switchHUD = SwitchHUDWindow()
    @Published private(set) var activeRuleNames: [String] = []
    @Published private(set) var didRecoverFromSafeMode: Bool = false
    @Published private(set) var ruleForcesPause: Bool = false
    @Published private(set) var ruleExtraDimming: Double = 0.0
    @Published private(set) var ruleForcedPreset: VisualEffectsSettings? = nil

    private let powerMonitor: PowerMonitorService
    private let systemSync: SystemWallpaperSync
    private let playerPool: SharedPlayerPool
    private let hotkeyService: GlobalHotkeyService
    private let audioAnalyzer: AudioAnalyzerService

    private var windows: [String: DesktopWallpaperWindow] = [:]
    private var playlistTimer: Timer?
    private var perDisplayPlaylistTimers: [String: Timer] = [:]
    private var dayScheduleTimer: Timer?
    private var spaceSyncWorkItem: DispatchWorkItem?
    private var statusDismissWorkItem: DispatchWorkItem?
    private var mouseMonitor: Any?
    private var lastParallaxUpdate = Date.distantPast
    private var cancellables: Set<AnyCancellable> = []

    public init() {
        let storage = StorageService()
        self.storage = storage
        self.thumbnailService = ThumbnailService(storage: storage)
        self.catalogService = CatalogService(storage: storage)
        self.metricsService = ResourceMetricsService()
        self.hoverPreviewManager = HoverPreviewPlayerManager()
        self.sparkleUpdater = SparkleUpdaterService()
        self.weatherService = WeatherService()
        self.nowPlayingService = NowPlayingService()
        self.safeModeService = SafeModeService(appSupportURL: storage.appSupportURL)
        self.powerMonitor = PowerMonitorService()
        self.systemSync = SystemWallpaperSync(storage: storage)
        self.playerPool = SharedPlayerPool()
        self.hotkeyService = GlobalHotkeyService()
        self.audioAnalyzer = AudioAnalyzerService()

        let loadedSettings = storage.loadSettings()
        L10n.currentLanguage = loadedSettings.appLanguage
        self.settings = loadedSettings
        self.wallpapers = storage.loadLibrary()
        self.playlists = storage.loadPlaylists()

        if safeModeService.beginLaunchCheck() {
            self.didRecoverFromSafeMode = true
            self.settings.activeWallpaperID = WallpaperItem.builtInStarlightID
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            self?.safeModeService.markLaunchHealthy()
        }

        // Enforce LRU disk cache budget
        let maxBytes = Int64(max(32, loadedSettings.maxCacheSizeMB)) * 1024 * 1024
        CacheEvictionService.evictIfNeeded(in: [storage.thumbnailsDir, storage.staticFramesDir], maxBytes: maxBytes)

        Self.shared = self
        ensureBuiltInsPresent()
        verifyLibraryFilesExist()
        bindServices()
        registerHotkeys()
        configureParallaxMonitor()
        configureAudioAnalyzer()
        refreshStorageSize()
        preloadVisibleThumbnails()
        rebuildWindows()
        evaluatePowerState(powerMonitor.snapshot)
        applyThemeSyncIfNeeded()
        applyDayScheduleIfNeeded()
        schedulePlaylistTimer()
        schedulePerDisplayPlaylistTimers()
        scheduleDayScheduleTimer()
    }

    // MARK: - Computed Properties

    var activeWallpaper: WallpaperItem? {
        if let id = settings.activeWallpaperID,
           let item = wallpapers.first(where: { $0.id == id }) {
            return item
        }
        return wallpapers.first
    }

    var activePlaylist: WallpaperPlaylist? {
        guard let id = settings.activePlaylistID else { return nil }
        return playlists.first(where: { $0.id == id })
    }

    var isEffectivelyPaused: Bool {
        let snap = powerMonitor.snapshot
        return isManuallyPaused || isAutoPaused || ruleForcesPause || snap.isScreenAsleep || snap.isSessionInactive
    }

    var powerSnapshot: PowerStateSnapshot {
        powerMonitor.snapshot
    }

    var allTags: [String] {
        var set = Set<String>()
        for item in wallpapers {
            for tag in item.tags where !tag.isEmpty {
                set.insert(tag)
            }
        }
        return set.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func effectiveSettings(for item: WallpaperItem) -> (
        speed: Double,
        isMuted: Bool,
        volume: Double,
        scalingMode: VideoScalingMode,
        effects: VisualEffectsSettings
    ) {
        let ov = (item.overrides?.enabled == true) ? item.overrides : nil
        let speed = ov?.playbackSpeed ?? settings.playbackSpeed
        let muted = ov?.isMuted ?? settings.isMuted
        let volume = ov?.volume ?? settings.volume
        let scaling = ov?.scalingMode ?? settings.scalingMode
        var effects = ov?.effects ?? ruleForcedPreset ?? settings.effects
        if ruleExtraDimming > 0 {
            effects.dimmingOpacity = min(0.75, effects.dimmingOpacity + ruleExtraDimming)
        }

        if settings.disableEffectsOnBattery && powerMonitor.snapshot.isOnBattery {
            effects.blurRadius = 0
            effects.vignette = 0
            effects.hue = 0
            effects.temperature = 6500
            effects.saturation = 1.0
            effects.brightness = 0.0
            effects.contrast = 1.0
        }

        if settings.daySchedule.enabled && settings.daySchedule.autoDimAtNight {
            if settings.daySchedule.sunInterpolationEnabled {
                let darkness = settings.daySchedule.sunDarknessFactor()
                effects.dimmingOpacity = min(0.75, effects.dimmingOpacity + settings.daySchedule.nightExtraDimming * darkness)
                effects.temperature = max(4200, effects.temperature - 1100.0 * darkness)
            } else if settings.daySchedule.period() == .night {
                effects.dimmingOpacity = min(0.75, effects.dimmingOpacity + settings.daySchedule.nightExtraDimming)
            }
        }

        return (speed, muted, volume, scaling, effects)
    }

    // MARK: - Wallpaper Actions

    func selectWallpaper(_ item: WallpaperItem, forScreenID screenID: String? = nil, stopPlaylist: Bool = true) {
        if stopPlaylist && screenID == nil && settings.activePlaylistID != nil {
            settings.activePlaylistID = nil
            stopPlaylistTimer()
        }
        if let screenID, settings.displayMode == .perDisplay {
            settings.perDisplayWallpaperIDs[screenID] = item.id
        } else {
            settings.activeWallpaperID = item.id
        }
        if settings.showSwitchHUD {
            switchHUD.show(
                title: item.name,
                subtitle: activePlaylist?.name,
                thumbnail: thumbnailService.thumbnail(for: item)
            )
        }
    }

    func nextWallpaper() {
        if let playlist = activePlaylist {
            advancePlaylist(playlist, screenID: nil)
            return
        }
        guard !wallpapers.isEmpty else { return }
        if let currentID = settings.activeWallpaperID,
           let idx = wallpapers.firstIndex(where: { $0.id == currentID }) {
            let nextIdx = (idx + 1) % wallpapers.count
            selectWallpaper(wallpapers[nextIdx], stopPlaylist: false)
        } else {
            selectWallpaper(wallpapers[0], stopPlaylist: false)
        }
    }

    func shuffleOnce() {
        let candidates = wallpapers.filter { $0.id != settings.activeWallpaperID }
        guard let picked = candidates.randomElement() ?? wallpapers.first else { return }
        selectWallpaper(picked, stopPlaylist: false)
    }

    func togglePlayPause() {
        isManuallyPaused.toggle()
    }

    func toggleMute() {
        settings.isMuted.toggle()
    }

    func toggleCleanDesktop() {
        isCleanDesktopActive.toggle()
        if isCleanDesktopActive {
            NSApp.hideOtherApplications(nil)
            showStatus(L10n.t("Режим «Чистый рабочий стол» включён", "Clean Desktop enabled"))
        } else {
            NSApp.unhideAllApplications(nil)
            showStatus(L10n.t("Окна возвращены", "Windows restored"))
        }
    }

    func toggleFavorite(_ item: WallpaperItem) {
        guard let idx = wallpapers.firstIndex(where: { $0.id == item.id }) else { return }
        wallpapers[idx].isFavorite.toggle()
        storage.saveLibrary(wallpapers)
    }

    func renameWallpaper(_ item: WallpaperItem, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = wallpapers.firstIndex(where: { $0.id == item.id }) else { return }
        wallpapers[idx].name = trimmed
        storage.saveLibrary(wallpapers)
    }

    func updateWallpaper(_ updated: WallpaperItem) {
        guard let idx = wallpapers.firstIndex(where: { $0.id == updated.id }) else { return }
        let old = wallpapers[idx]
        wallpapers[idx] = updated
        storage.saveLibrary(wallpapers)

        if old.previewTimestamp != updated.previewTimestamp {
            requestThumbnail(for: updated, forceRefresh: true)
            storage.removeStaticFrames(for: updated.id)
            syncSystemWallpaperForCurrentScreens()
        }
        if old.shaderConfig != updated.shaderConfig {
            requestThumbnail(for: updated, forceRefresh: true)
        }
        if old.overrides != updated.overrides || old.shaderConfig != updated.shaderConfig {
            applyWallpapersToScreens(syncSystem: false)
        }
    }

    func updateTags(for item: WallpaperItem, tags: [String]) {
        guard let idx = wallpapers.firstIndex(where: { $0.id == item.id }) else { return }
        let cleaned = Array(Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        wallpapers[idx].tags = cleaned
        storage.saveLibrary(wallpapers)
    }

    func deleteWallpaper(_ item: WallpaperItem) {
        guard !item.isBuiltIn else { return }
        hoverPreviewManager.stopPreview(itemID: item.id)
        wallpapers.removeAll { $0.id == item.id }
        storage.deleteFiles(for: item)
        thumbnailService.removeCached(for: item.id)

        for i in playlists.indices {
            playlists[i].wallpaperIDs.removeAll { $0 == item.id }
        }
        storage.savePlaylists(playlists)

        if settings.activeWallpaperID == item.id {
            settings.activeWallpaperID = wallpapers.first?.id
        }
        for (key, value) in settings.perDisplayWallpaperIDs where value == item.id {
            settings.perDisplayWallpaperIDs[key] = wallpapers.first?.id
        }
        storage.saveLibrary(wallpapers)
        refreshStorageSize()
    }

    func deleteWallpapers(ids: Set<UUID>) {
        let targets = wallpapers.filter { ids.contains($0.id) && !$0.isBuiltIn }
        for item in targets {
            deleteWallpaper(item)
        }
        if !targets.isEmpty {
            showStatus(L10n.t("Удалено обоев: \(targets.count)", "Deleted \(targets.count) wallpapers"))
        }
    }

    func addWebWallpaper(name: String, urlString: String) {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard URL(string: trimmedURL) != nil else {
            showStatus(L10n.t("Некорректный URL", "Invalid URL"))
            return
        }
        let item = WallpaperItem(
            id: UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Web Wallpaper" : name,
            fileName: "",
            kind: .web,
            isBuiltIn: false,
            isFavorite: false,
            tags: ["Web"],
            webURLString: trimmedURL,
            resolution: "HTML5",
            addedAt: Date()
        )
        wallpapers.append(item)
        storage.saveLibrary(wallpapers)
        selectWallpaper(item)
        showStatus(L10n.t("Добавлены web-обои «\(item.name)»", "Added web wallpaper \"\(item.name)\""))
    }

    func addCustomMetalShader(name: String, config: ShaderWallpaperConfig) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = WallpaperItem(
            id: UUID(),
            name: trimmedName.isEmpty ? "Custom Metal Shader" : trimmedName,
            fileName: "",
            kind: .shader,
            isBuiltIn: false,
            isFavorite: false,
            tags: ["Metal", "Custom"],
            dominantHex: config.primaryHex,
            isDarkTone: NSColor.fromHex(config.primaryHex).relativeLuminance < 0.55,
            shaderConfig: config,
            resolution: "Metal Custom",
            addedAt: Date()
        )
        wallpapers.append(item)
        storage.saveLibrary(wallpapers)
        requestThumbnail(for: item, forceRefresh: true)
        selectWallpaper(item)
        showStatus(L10n.t("Добавлен шейдер «\(item.name)»", "Added shader \"\(item.name)\""))
    }

    func relinkWallpaper(_ item: WallpaperItem) {
        let panel = NSOpenPanel()
        panel.title = L10n.t("Укажите новый путь к файлу «\(item.name)»", "Locate file for \"\(item.name)\"")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url,
           let idx = wallpapers.firstIndex(where: { $0.id == item.id }) {
            wallpapers[idx] = storage.relinkFile(for: item, newURL: url)
            storage.saveLibrary(wallpapers)
            requestThumbnail(for: wallpapers[idx], forceRefresh: true)
            applyWallpapersToScreens(syncSystem: settings.syncSystemWallpaper)
            showStatus(L10n.t("Файл перепривязан", "File relinked"))
        }
    }

    func requestThumbnail(for item: WallpaperItem, forceRefresh: Bool = false) {
        let itemID = item.id
        let url = storage.videoURL(for: item)
        thumbnailService.loadThumbnailAndMetadata(for: item, videoURL: url, forceRefresh: forceRefresh) { [weak self] meta in
            guard let self, let idx = self.wallpapers.firstIndex(where: { $0.id == itemID }) else { return }
            var changed = false
            if let d = meta.duration, self.wallpapers[idx].duration != d {
                self.wallpapers[idx].duration = d
                changed = true
            }
            if let r = meta.resolution, self.wallpapers[idx].resolution != r {
                self.wallpapers[idx].resolution = r
                changed = true
            }
            if let s = meta.fileSizeBytes, self.wallpapers[idx].fileSizeBytes != s {
                self.wallpapers[idx].fileSizeBytes = s
                changed = true
            }
            if let hex = meta.dominantHex, self.wallpapers[idx].dominantHex != hex {
                self.wallpapers[idx].dominantHex = hex
                changed = true
            }
            if let isDark = meta.isDarkTone, self.wallpapers[idx].isDarkTone != isDark {
                self.wallpapers[idx].isDarkTone = isDark
                changed = true
            }
            if changed {
                self.storage.saveLibrary(self.wallpapers)
            }
        }
    }

    func exportTrimmedCopy(
        from item: WallpaperItem,
        start: Double,
        end: Double,
        crossfade: Double,
        optimizeHEVC: Bool
    ) async throws -> WallpaperItem {
        guard let sourceURL = storage.videoURL(for: item) else {
            throw NSError(domain: "Hikari", code: 404, userInfo: [NSLocalizedDescriptionKey: "Файл не найден"])
        }
        let id = UUID()
        let outName = "\(id.uuidString).mp4"
        let outURL = storage.wallpapersDir.appendingPathComponent(outName)
        let exportedURL = try await MediaProcessingService.exportTrimmedVideo(
            sourceURL: sourceURL,
            startSeconds: start,
            endSeconds: end,
            seamlessCrossfadeSeconds: crossfade,
            optimizeHEVC: optimizeHEVC,
            outputURL: outURL
        )
        let size = (try? exportedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
        let suffix = optimizeHEVC ? " (HEVC)" : (crossfade > 0 ? " (Loop)" : " (Trim)")
        let newItem = WallpaperItem(
            id: id,
            name: item.name + suffix,
            fileName: outName,
            kind: .video,
            isBuiltIn: false,
            isFavorite: false,
            tags: Array(Set(item.tags + (optimizeHEVC ? ["HEVC"] : []))),
            contentHash: StorageService.sha256(of: exportedURL),
            fileSizeBytes: size,
            addedAt: Date()
        )
        wallpapers.append(newItem)
        storage.saveLibrary(wallpapers)
        requestThumbnail(for: newItem, forceRefresh: true)
        refreshStorageSize()
        showStatus(L10n.t("Сохранено: «\(newItem.name)»", "Saved: \"\(newItem.name)\""))
        return newItem
    }

    // MARK: - Playlist Actions

    @discardableResult
    func createPlaylist(
        name: String,
        wallpaperIDs: [UUID] = [],
        intervalMinutes: Double = 15,
        order: PlaylistOrder = .sequential
    ) -> WallpaperPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = WallpaperPlaylist(
            name: trimmed.isEmpty ? L10n.t("Новый плейлист", "New Playlist") : trimmed,
            wallpaperIDs: wallpaperIDs,
            intervalMinutes: intervalMinutes,
            order: order
        )
        playlists.append(playlist)
        storage.savePlaylists(playlists)
        return playlist
    }

    func updatePlaylist(_ playlist: WallpaperPlaylist) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[idx] = playlist
        storage.savePlaylists(playlists)
        if settings.activePlaylistID == playlist.id {
            schedulePlaylistTimer()
        }
        if settings.perDisplayPlaylistIDs.values.contains(playlist.id) {
            schedulePerDisplayPlaylistTimers()
        }
    }

    func deletePlaylist(_ playlist: WallpaperPlaylist) {
        if settings.activePlaylistID == playlist.id {
            stopPlaylist()
        }
        for (screenID, pid) in settings.perDisplayPlaylistIDs where pid == playlist.id {
            settings.perDisplayPlaylistIDs.removeValue(forKey: screenID)
        }
        playlists.removeAll { $0.id == playlist.id }
        storage.savePlaylists(playlists)
        schedulePerDisplayPlaylistTimers()
    }

    func toggleWallpaper(_ wallpaperID: UUID, inPlaylist playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        if let existingIdx = playlists[idx].wallpaperIDs.firstIndex(of: wallpaperID) {
            playlists[idx].wallpaperIDs.remove(at: existingIdx)
        } else {
            playlists[idx].wallpaperIDs.append(wallpaperID)
        }
        storage.savePlaylists(playlists)
        if settings.activePlaylistID == playlistID {
            schedulePlaylistTimer()
        }
    }

    func addWallpapers(_ ids: Set<UUID>, toPlaylist playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        var added = 0
        for id in ids where !playlists[idx].wallpaperIDs.contains(id) {
            playlists[idx].wallpaperIDs.append(id)
            added += 1
        }
        storage.savePlaylists(playlists)
        showStatus(L10n.t("Добавлено в плейлист: \(added)", "Added to playlist: \(added)"))
    }

    func startPlaylist(_ playlist: WallpaperPlaylist, forScreenID screenID: String? = nil) {
        let validItems = wallpapersInPlaylist(playlist)
        guard !validItems.isEmpty else {
            showStatus(L10n.t("Добавьте хотя бы одни обои в плейлист «\(playlist.name)»", "Add at least one wallpaper to \"\(playlist.name)\""))
            return
        }
        if let screenID, settings.displayMode == .perDisplay {
            settings.perDisplayPlaylistIDs[screenID] = playlist.id
            let first = playlist.order == .shuffle ? (validItems.randomElement() ?? validItems[0]) : validItems[0]
            selectWallpaper(first, forScreenID: screenID, stopPlaylist: false)
            schedulePerDisplayPlaylistTimers()
            showStatus(L10n.t("Плейлист «\(playlist.name)» запущен на экране", "Playlist \"\(playlist.name)\" started on display"))
            return
        }

        settings.activePlaylistID = playlist.id
        if let currentID = settings.activeWallpaperID,
           !validItems.contains(where: { $0.id == currentID }) {
            let first = playlist.order == .shuffle ? (validItems.randomElement() ?? validItems[0]) : validItems[0]
            selectWallpaper(first, stopPlaylist: false)
        }
        schedulePlaylistTimer()
        showStatus(L10n.t("Запущен плейлист «\(playlist.name)» (\(playlist.formattedInterval))", "Started \"\(playlist.name)\" (\(playlist.formattedInterval))"))
    }

    func stopPlaylist(forScreenID screenID: String? = nil) {
        if let screenID {
            settings.perDisplayPlaylistIDs.removeValue(forKey: screenID)
            schedulePerDisplayPlaylistTimers()
            return
        }
        settings.activePlaylistID = nil
        stopPlaylistTimer()
    }

    func wallpapersInPlaylist(_ playlist: WallpaperPlaylist) -> [WallpaperItem] {
        playlist.wallpaperIDs.compactMap { id in
            wallpapers.first(where: { $0.id == id })
        }
    }

    // MARK: - Import, Effects, Backup & System

    func importWallpapersViaPanel() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("Выберите видео, фото, GIF, HTML или папку для Hikari", "Choose videos, images, GIFs, HTML or folder for Hikari")
        var types: [UTType] = [.mpeg4Movie, .quickTimeMovie, .gif, .png, .jpeg, .heic, .html]
        if let m4v = UTType(filenameExtension: "m4v") { types.append(m4v) }
        if let webp = UTType(filenameExtension: "webp") { types.append(webp) }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true

        if panel.runModal() == .OK {
            importVideos(from: panel.urls)
        }
    }

    func importVideos(from urls: [URL]) {
        guard !urls.isEmpty else { return }
        isImporting = true
        importProgress = (0, urls.count)
        let copyMode = settings.importCopyMode
        let existingHashes = Set(wallpapers.compactMap(\.contentHash))

        Task { [weak self] in
            guard let self else { return }
            let report = await self.storage.importWallpapers(
                from: urls,
                copyMode: copyMode,
                existingHashes: existingHashes
            ) { current, total in
                self.importProgress = (current, total)
            }
            self.isImporting = false
            self.importProgress = nil

            if !report.imported.isEmpty {
                self.wallpapers.append(contentsOf: report.imported)
                self.storage.saveLibrary(self.wallpapers)
                for item in report.imported {
                    self.requestThumbnail(for: item)
                }
                if let first = report.imported.first {
                    self.selectWallpaper(first)
                }
                self.refreshStorageSize()
                var msg = report.imported.count == 1
                    ? L10n.t("Добавлены обои «\(report.imported[0].name)»", "Added \"\(report.imported[0].name)\"")
                    : L10n.t("Добавлено обоев: \(report.imported.count)", "Added \(report.imported.count) wallpapers")
                if !report.duplicates.isEmpty {
                    msg += L10n.t(" (пропущено дубликатов: \(report.duplicates.count))", " (skipped duplicates: \(report.duplicates.count))")
                }
                self.showStatus(msg)
            } else if !report.duplicates.isEmpty {
                self.showStatus(L10n.t("Дубликаты пропущены: \(report.duplicates.count)", "Duplicates skipped: \(report.duplicates.count)"))
            } else if !report.failed.isEmpty {
                self.showStatus(L10n.t("Не удалось импортировать: \(report.failed.joined(separator: ", "))", "Failed to import: \(report.failed.joined(separator: ", "))"))
            }
        }
    }

    func downloadCatalogEntry(_ entry: CatalogWallpaperEntry) {
        if entry.videoURLString.hasPrefix("hikari://builtin/") {
            let suffix = entry.videoURLString.replacingOccurrences(of: "hikari://builtin/", with: "")
            let targetID: UUID? = {
                switch suffix {
                case "aurora": return WallpaperItem.builtInAuroraID
                case "liquid": return WallpaperItem.builtInLiquidID
                case "starfield": return WallpaperItem.builtInStarfieldID
                case "nebula": return WallpaperItem.builtInNebulaID
                case "rain": return WallpaperItem.builtInRainID
                case "caustics": return WallpaperItem.builtInCausticsID
                case "fireflies": return WallpaperItem.builtInFirefliesID
                case "cybergrid": return WallpaperItem.builtInCyberGridID
                case "waves": return WallpaperItem.builtInMinimalWavesID
                default: return nil
                }
            }()
            if let targetID, let item = wallpapers.first(where: { $0.id == targetID }) {
                selectWallpaper(item)
                showStatus(L10n.t("Применён шейдер «\(item.name)»", "Applied shader \"\(item.name)\""))
            }
            return
        }

        if entry.videoURLString.lowercased().hasSuffix(".metal"), let url = entry.videoURL {
            Task { [weak self] in
                guard let self else { return }
                do {
                    let (data, _) = try await URLSession.shared.data(from: url)
                    guard let source = String(data: data, encoding: .utf8) else {
                        self.showStatus(L10n.t("Не удалось прочитать файл шейдера", "Failed to read shader file"))
                        return
                    }
                    if let err = MetalShaderWallpaperView.validateCustomMetalSource(source) {
                        self.showStatus(L10n.t("Ошибка компиляции шейдера: \(err)", "Shader compile error: \(err)"))
                        return
                    }
                    let cfg = ShaderWallpaperConfig(
                        shaderType: .aurora,
                        speed: 1.0,
                        primaryHex: entry.dominantHex ?? "#0B132B",
                        secondaryHex: "#31E981",
                        accentHex: "#7C9CFF",
                        customMetalSource: source
                    )
                    self.addCustomMetalShader(name: entry.name.replacingOccurrences(of: " (.metal)", with: ""), config: cfg)
                } catch {
                    self.showStatus(L10n.t("Ошибка загрузки шейдера: \(error.localizedDescription)", "Shader download failed: \(error.localizedDescription)"))
                }
            }
            return
        }

        catalogService.download(entry: entry) { [weak self] item in
            guard let self else { return }
            if let item {
                self.wallpapers.append(item)
                self.storage.saveLibrary(self.wallpapers)
                self.requestThumbnail(for: item, forceRefresh: true)
                self.selectWallpaper(item)
                self.refreshStorageSize()
                self.showStatus(L10n.t("Загружено: «\(item.name)»", "Downloaded: \"\(item.name)\""))
            } else if let err = self.catalogService.lastError {
                self.showStatus(L10n.t("Ошибка загрузки: \(err)", "Download failed: \(err)"))
            }
        }
    }

    func saveCustomPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = CustomEffectsPreset(name: trimmed, effects: settings.effects)
        settings.customPresets.append(preset)
        showStatus(L10n.t("Пресет «\(trimmed)» сохранён", "Preset \"\(trimmed)\" saved"))
    }

    func deleteCustomPreset(_ preset: CustomEffectsPreset) {
        settings.customPresets.removeAll { $0.id == preset.id }
    }

    func exportWallpaperPackViaPanel(_ item: WallpaperItem) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(item.name).hikaripack"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try storage.exportWallpaperPack(item: item, to: url)
                showStatus(L10n.t("Пакет .hikaripack экспортирован", "Exported .hikaripack"))
            } catch {
                showStatus(L10n.t("Ошибка экспорта пака: \(error.localizedDescription)", "Pack export failed: \(error.localizedDescription)"))
            }
        }
    }

    func importWallpaperPackViaPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "hikaripack") ?? .json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let imported = try storage.importWallpaperPack(from: url)
                wallpapers.append(imported)
                storage.saveLibrary(wallpapers)
                requestThumbnail(for: imported, forceRefresh: true)
                selectWallpaper(imported)
                refreshStorageSize()
                showStatus(L10n.t("Импортирован пак «\(imported.name)»", "Imported pack \"\(imported.name)\""))
            } catch {
                showStatus(L10n.t("Ошибка импорта пака: \(error.localizedDescription)", "Pack import failed: \(error.localizedDescription)"))
            }
        }
    }

    var currentLayoutSignature: String {
        connectedScreens
            .map { "\($0.hikariDisplayID):\(Int($0.frame.width))x\(Int($0.frame.height))" }
            .sorted()
            .joined(separator: "|")
    }

    func saveCurrentMonitorProfile(name: String) {
        let sig = currentLayoutSignature
        guard !sig.isEmpty else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = MonitorLayoutProfile(
            name: trimmed.isEmpty ? L10n.t("Профиль (\(connectedScreens.count) экр.)", "Setup (\(connectedScreens.count) disp.)") : trimmed,
            layoutSignature: sig,
            displayMode: settings.displayMode,
            activeWallpaperID: settings.activeWallpaperID,
            perDisplayWallpaperIDs: settings.perDisplayWallpaperIDs,
            activePlaylistID: settings.activePlaylistID,
            perDisplayPlaylistIDs: settings.perDisplayPlaylistIDs,
            savedAt: Date()
        )
        settings.monitorProfiles.removeAll { $0.layoutSignature == sig }
        settings.monitorProfiles.append(profile)
        showStatus(L10n.t("Профиль мониторов «\(profile.name)» сохранён", "Saved monitor profile \"\(profile.name)\""))
    }

    func applyMonitorProfile(_ profile: MonitorLayoutProfile) {
        settings.displayMode = profile.displayMode
        if let wid = profile.activeWallpaperID {
            settings.activeWallpaperID = wid
        }
        settings.perDisplayWallpaperIDs = profile.perDisplayWallpaperIDs
        settings.activePlaylistID = profile.activePlaylistID
        settings.perDisplayPlaylistIDs = profile.perDisplayPlaylistIDs
        schedulePlaylistTimer()
        schedulePerDisplayPlaylistTimers()
        applyWallpapersToScreens(syncSystem: settings.syncSystemWallpaper)
        showStatus(L10n.t("Применён профиль «\(profile.name)»", "Applied profile \"\(profile.name)\""))
    }

    func deleteMonitorProfile(_ profile: MonitorLayoutProfile) {
        settings.monitorProfiles.removeAll { $0.layoutSignature == profile.layoutSignature }
    }

    func saveCurrentScene(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let scene = HikariScene(
            name: trimmed.isEmpty ? L10n.t("Новая сцена", "New Scene") : trimmed,
            wallpaperID: settings.activeWallpaperID,
            effects: settings.effects,
            particles: settings.particles,
            clockOverlay: settings.clockOverlay,
            audioVisualizer: settings.audioVisualizer,
            widgets: settings.desktopWidgets
        )
        settings.scenes.append(scene)
        showStatus(L10n.t("Сцена «\(scene.name)» сохранена", "Saved scene \"\(scene.name)\""))
    }

    func applyScene(_ scene: HikariScene) {
        if let wid = scene.wallpaperID, let item = wallpapers.first(where: { $0.id == wid }) {
            selectWallpaper(item)
        }
        settings.effects = scene.effects
        settings.particles = scene.particles
        settings.clockOverlay = scene.clockOverlay
        settings.audioVisualizer = scene.audioVisualizer
        settings.desktopWidgets = scene.widgets
        showStatus(L10n.t("Применена сцена «\(scene.name)»", "Applied scene \"\(scene.name)\""))
    }

    func deleteScene(_ scene: HikariScene) {
        settings.scenes.removeAll { $0.id == scene.id }
    }

    func addRule(_ rule: AutomationRule) {
        settings.automationRules.append(rule)
        evaluateRules()
    }

    func toggleRule(_ ruleID: UUID) {
        guard let idx = settings.automationRules.firstIndex(where: { $0.id == ruleID }) else { return }
        settings.automationRules[idx].enabled.toggle()
        evaluateRules()
    }

    func deleteRule(_ rule: AutomationRule) {
        settings.automationRules.removeAll { $0.id == rule.id }
        evaluateRules()
    }

    func evaluateRules() {
        guard !settings.automationRules.isEmpty else {
            if !activeRuleNames.isEmpty { activeRuleNames = [] }
            ruleForcesPause = false
            ruleExtraDimming = 0.0
            ruleForcedPreset = nil
            return
        }
        let ctx = RuleEvaluationContext(
            isOnBattery: powerMonitor.snapshot.isOnBattery,
            batteryLevelPercent: powerMonitor.snapshot.batteryLevelPercent,
            isNightTime: settings.daySchedule.period() == .night,
            screenCount: connectedScreens.count,
            frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        )
        let eval = RulesEngine.evaluate(rules: settings.automationRules, context: ctx)
        activeRuleNames = eval.matchedRuleNames
        ruleForcesPause = eval.shouldPause
        ruleExtraDimming = eval.extraDimming ?? 0.0
        ruleForcedPreset = eval.forcedPreset
        if let fps = eval.forcedShaderFPS {
            for window in windows.values { window.applyShaderPreferredFPS(fps) }
        }
        if let wid = eval.targetWallpaperID,
           wid != settings.activeWallpaperID,
           let item = wallpapers.first(where: { $0.id == wid }) {
            selectWallpaper(item, stopPlaylist: false)
        }
        applyVisualParametersToAllWindows()
        updatePlaybackState()
    }

    func syncWithiCloudNow() {
        if let remote = iCloudSyncService.pull() {
            let local = SyncConfigEnvelope(updatedAt: Date.distantPast, deviceName: Host.current().localizedName ?? "Mac", settings: settings, playlists: playlists)
            let winner = iCloudSyncService.resolveConflict(local: local, remote: remote)
            if winner.updatedAt == remote.updatedAt {
                self.settings = winner.settings
                self.playlists = winner.playlists
                storage.savePlaylists(winner.playlists)
                showStatus(L10n.t("Загружены настройки из iCloud Drive", "Synced settings from iCloud Drive"))
                return
            }
        }
        if iCloudSyncService.push(settings: settings, playlists: playlists) {
            showStatus(L10n.t("Настройки сохранены в iCloud Drive", "Saved settings to iCloud Drive"))
        } else {
            showStatus(L10n.t("iCloud Drive недоступен на этом Mac", "iCloud Drive is unavailable on this Mac"))
        }
    }

    func refreshDesktopWidgets() {
        if settings.desktopWidgets.showWeather {
            weatherService.refreshIfNeeded(
                latitude: settings.desktopWidgets.weatherLatitude,
                longitude: settings.desktopWidgets.weatherLongitude
            )
        }
        for window in windows.values {
            window.applyDesktopWidgets(
                settings: settings.desktopWidgets,
                weather: weatherService.current,
                track: nowPlayingService.track,
                cpuPercent: metricsService.snapshot.cpuPercent,
                memoryMB: metricsService.snapshot.memoryMB
            )
        }
    }

    func exportShaderAsVideo(name: String, config: ShaderWallpaperConfig, duration: Double = 6.0) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(name).mp4"
        panel.allowedContentTypes = [.mpeg4Movie]
        if panel.runModal() == .OK, let url = panel.url {
            showStatus(L10n.t("Рендеринг видео из шейдера…", "Recording shader to MP4…"))
            Task {
                do {
                    _ = try await ShaderRecorderService.recordShader(config: config, outputURL: url, durationSeconds: duration)
                    self.showStatus(L10n.t("Сохранено: \(url.lastPathComponent)", "Saved: \(url.lastPathComponent)"))
                } catch {
                    self.showStatus(L10n.t("Ошибка экспорта: \(error.localizedDescription)", "Export failed: \(error.localizedDescription)"))
                }
            }
        }
    }

    func exportBackupViaPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "hikari-backup.hikaribackup"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try storage.exportBackup(to: url, settings: settings, playlists: playlists, wallpapers: wallpapers)
                showStatus(L10n.t("Резервная копия сохранена", "Backup exported"))
            } catch {
                showStatus(L10n.t("Ошибка экспорта: \(error.localizedDescription)", "Export failed: \(error.localizedDescription)"))
            }
        }
    }

    func importBackupViaPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "hikaribackup") ?? .json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let payload = try storage.importBackup(from: url)
                self.settings = payload.settings
                self.playlists = payload.playlists
                self.storage.savePlaylists(payload.playlists)
                for meta in payload.wallpaperMetadata {
                    if let idx = self.wallpapers.firstIndex(where: { $0.id == meta.id }) {
                        self.wallpapers[idx].tags = meta.tags
                        self.wallpapers[idx].isFavorite = meta.isFavorite
                        self.wallpapers[idx].overrides = meta.overrides
                        self.wallpapers[idx].previewTimestamp = meta.previewTimestamp
                    }
                }
                self.storage.saveLibrary(self.wallpapers)
                self.showStatus(L10n.t("Резервная копия восстановлена", "Backup restored"))
            } catch {
                showStatus(L10n.t("Ошибка импорта: \(error.localizedDescription)", "Import failed: \(error.localizedDescription)"))
            }
        }
    }

    func openLibraryInFinder() {
        storage.openLibraryInFinder()
    }

    func clearCaches() {
        storage.clearCaches()
        thumbnailService.clearMemoryCache()
        systemSync.resetSignatures()
        preloadVisibleThumbnails()
        refreshStorageSize()
        showStatus(L10n.t("Кэш превью и статичных кадров очищен", "Cache cleared"))
    }

    func restoreOriginalSystemWallpaperNow() {
        systemSync.restoreOriginalWallpapers()
        showStatus(L10n.t("Исходные обои macOS восстановлены", "Original macOS wallpapers restored"))
    }

    func resetVisualEffects() {
        settings.effects = .original
    }

    func applyEffectsPreset(_ preset: VisualEffectsSettings, name: String) {
        settings.effects = preset
        showStatus(L10n.t("Применён пресет «\(name)»", "Applied preset \"\(name)\""))
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            showStatus(L10n.t("Автозапуск работает после переноса Hikari.app в «Программы»", "Launch at Login works after moving Hikari.app to Applications"))
        }
    }

    func applyThemeSyncIfNeeded() {
        guard settings.themeSync.enabled else { return }
        let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        let targetID = isDark ? settings.themeSync.darkModeWallpaperID : settings.themeSync.lightModeWallpaperID
        if let targetID,
           targetID != settings.activeWallpaperID,
           let item = wallpapers.first(where: { $0.id == targetID }) {
            selectWallpaper(item, stopPlaylist: false)
        }
    }

    func applyDayScheduleIfNeeded() {
        guard settings.daySchedule.enabled else { return }
        let period = settings.daySchedule.period()
        if let targetID = settings.daySchedule.wallpaperID(for: period),
           targetID != settings.activeWallpaperID,
           let item = wallpapers.first(where: { $0.id == targetID }) {
            selectWallpaper(item, stopPlaylist: false)
        }
    }

    func wallpaperForScreen(_ screen: NSScreen) -> WallpaperItem? {
        if settings.displayMode == .perDisplay,
           let id = settings.perDisplayWallpaperIDs[screen.hikariDisplayID],
           let item = wallpapers.first(where: { $0.id == id }) {
            return item
        }
        return activeWallpaper
    }

    public func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "hikari" else { return }
        let host = (url.host ?? "").lowercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q = Dictionary(uniqueKeysWithValues: (comps?.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })

        switch host {
        case "pause":
            isManuallyPaused = true
        case "resume", "play":
            isManuallyPaused = false
        case "toggle":
            togglePlayPause()
        case "next":
            nextWallpaper()
        case "shuffle":
            shuffleOnce()
        case "mute":
            settings.isMuted = true
        case "unmute":
            settings.isMuted = false
        case "clean":
            toggleCleanDesktop()
        case "set":
            if let name = q["name"],
               let item = wallpapers.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                selectWallpaper(item)
            } else if let idStr = q["id"], let uuid = UUID(uuidString: idStr),
                      let item = wallpapers.first(where: { $0.id == uuid }) {
                selectWallpaper(item)
            }
        case "playlist":
            if let name = q["name"],
               let pl = playlists.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                startPlaylist(pl)
            } else if q["action"] == "stop" {
                stopPlaylist()
            }
        case "preset":
            switch q["name"]?.lowercased() {
            case "original": applyEffectsPreset(.original, name: "Оригинал")
            case "focus": applyEffectsPreset(.calmFocus, name: "Фокус")
            case "night": applyEffectsPreset(.nightMode, name: "Ночной")
            case "cinema": applyEffectsPreset(.vividCinema, name: "Кино")
            default: break
            }
        default:
            break
        }
    }

    public func handleAppTermination() {
        storage.flushSaveSettings(settings)
        stopPlaylistTimer()
        for (_, timer) in perDisplayPlaylistTimers { timer.invalidate() }
        perDisplayPlaylistTimers.removeAll()
        dayScheduleTimer?.invalidate()
        spaceSyncWorkItem?.cancel()
        statusDismissWorkItem?.cancel()
        powerMonitor.stop()
        hotkeyService.shutdown()
        audioAnalyzer.stop()
        nowPlayingService.stop()
        metricsService.stopMonitoring()
        safeModeService.markLaunchHealthy()
        hoverPreviewManager.stopPreview()
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }

        for window in windows.values {
            window.detach { [weak self] url in
                self?.playerPool.releasePlayer(for: url)
            }
            window.orderOut(nil)
        }
        playerPool.stopAll()
        activeDecoderCount = 0

        if settings.restoreWallpaperOnQuit && settings.syncSystemWallpaper {
            systemSync.restoreOriginalWallpapers()
        }
    }

    func showStatus(_ message: String, autoDismissAfter seconds: TimeInterval = 4.5) {
        statusMessage = message
        statusDismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            if self?.statusMessage == message {
                self?.statusMessage = nil
            }
        }
        statusDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func updateHotkey(action: HotkeyAction, binding: HotkeyBinding) {
        settings.setBinding(binding, for: action)
        registerHotkeys()
    }

    // MARK: - Window & Playback Engine Coordination

    func rebuildWindows() {
        connectedScreens = NSScreen.screens
        let activeScreenIDs = Set(connectedScreens.map { $0.hikariDisplayID })

        for (screenID, window) in windows where !activeScreenIDs.contains(screenID) {
            window.detach { [weak self] url in
                self?.playerPool.releasePlayer(for: url)
            }
            window.orderOut(nil)
            windows.removeValue(forKey: screenID)
        }

        for screen in connectedScreens {
            let key = screen.hikariDisplayID
            if let existing = windows[key] {
                existing.updateScreenFrame(screen.frame)
                existing.ensureVisibleAtDesktopLevel()
            } else {
                let window = DesktopWallpaperWindow(screen: screen)
                window.ensureVisibleAtDesktopLevel()
                windows[key] = window
            }
        }

        applyWallpapersToScreens(syncSystem: settings.syncSystemWallpaper)
    }

    private func handleSettingsChanged(from old: AppSettings, to new: AppSettings) {
        storage.scheduleSaveSettings(new)

        if old.appLanguage != new.appLanguage {
            L10n.currentLanguage = new.appLanguage
        }
        if old.pauseWhenOccluded != new.pauseWhenOccluded {
            powerMonitor.setOcclusionCheckEnabled(new.pauseWhenOccluded)
        }
        if old.pauseAppBundleIDs != new.pauseAppBundleIDs {
            powerMonitor.setExcludedAppBundleIDs(new.pauseAppBundleIDs)
        }
        if old.pauseOnBattery != new.pauseOnBattery
            || old.pauseOnLowPowerMode != new.pauseOnLowPowerMode
            || old.pauseWhenOccluded != new.pauseWhenOccluded
            || old.pauseOnThermalState != new.pauseOnThermalState
            || old.disableEffectsOnBattery != new.disableEffectsOnBattery {
            evaluatePowerState(powerMonitor.snapshot)
            applyVisualParametersToAllWindows()
        }
        if old.parallaxEnabled != new.parallaxEnabled || old.parallaxIntensity != new.parallaxIntensity {
            configureParallaxMonitor()
        }
        if old.particles != new.particles {
            for window in windows.values {
                window.applyParticlesOverlay(new.particles)
            }
        }
        if old.shaderFPSOnAC != new.shaderFPSOnAC || old.shaderFPSOnBattery != new.shaderFPSOnBattery {
            applyAdaptiveShaderFPS()
        }
        if old.audioVisualizer != new.audioVisualizer {
            configureAudioAnalyzer()
        }
        if old.clockOverlay != new.clockOverlay {
            for window in windows.values {
                window.applyClockOverlay(new.clockOverlay)
            }
        }
        if old.desktopWidgets != new.desktopWidgets {
            refreshDesktopWidgets()
        }
        if old.automationRules != new.automationRules {
            evaluateRules()
        }
        if old.hotkeys != new.hotkeys {
            registerHotkeys()
        }
        if old.daySchedule != new.daySchedule {
            applyDayScheduleIfNeeded()
        }

        let assignmentChanged = old.activeWallpaperID != new.activeWallpaperID
            || old.displayMode != new.displayMode
            || old.perDisplayWallpaperIDs != new.perDisplayWallpaperIDs
        let scalingChanged = old.scalingMode != new.scalingMode
        let syncToggledOn = !old.syncSystemWallpaper && new.syncSystemWallpaper

        if assignmentChanged || syncToggledOn {
            applyWallpapersToScreens(syncSystem: new.syncSystemWallpaper)
        } else {
            if old.effects != new.effects || scalingChanged {
                applyVisualParametersToAllWindows()
                if new.syncSystemWallpaper {
                    syncSystemWallpaperForCurrentScreens(debounced: true)
                }
            }
            if old.playbackSpeed != new.playbackSpeed
                || old.isMuted != new.isMuted
                || old.volume != new.volume {
                updatePlaybackState()
            }
        }

        if old.themeSync != new.themeSync && new.themeSync.enabled {
            applyThemeSyncIfNeeded()
        }
    }

    private func applyVisualParametersToAllWindows() {
        for screen in connectedScreens {
            guard let window = windows[screen.hikariDisplayID],
                  let item = wallpaperForScreen(screen) else { continue }
            let eff = effectiveSettings(for: item)
            window.applyVisualParameters(scalingMode: eff.scalingMode, effects: eff.effects)
        }
    }

    private func applyWallpapersToScreens(syncSystem: Bool) {
        let globalPaused = isEffectivelyPaused

        for screen in connectedScreens {
            let key = screen.hikariDisplayID
            guard let window = windows[key],
                  var item = wallpaperForScreen(screen) else {
                continue
            }

            // Graceful fallback if the active file was manually deleted from Finder
            let url = storage.videoURL(for: item)
            if (item.kind == .video || item.kind == .image), url == nil {
                if let fallback = wallpapers.first(where: { $0.isBuiltIn }) {
                    item = fallback
                } else {
                    continue
                }
            }

            let eff = effectiveSettings(for: item)
            let screenOccluded = settings.pauseWhenOccluded && powerMonitor.snapshot.occludedScreenIDs.contains(key)
            let screenPaused = globalPaused || screenOccluded

            let content: WallpaperContent
            switch item.kind {
            case .video:
                guard let url else { continue }
                let player = playerPool.acquirePlayer(
                    for: url,
                    playbackSpeed: eff.speed,
                    isMuted: eff.isMuted,
                    volume: eff.volume,
                    paused: screenPaused
                )
                content = .video(url: url, player: player)
            case .image:
                guard let url else { continue }
                content = .image(url: url)
            case .shader:
                content = .shader(id: item.id, config: item.shaderConfig ?? ShaderWallpaperConfig())
            case .web:
                guard let url else { continue }
                content = .web(id: item.id, url: url)
            }

            window.attachContent(
                content,
                scalingMode: eff.scalingMode,
                effects: eff.effects,
                transitionStyle: settings.transitionStyle,
                transitionDuration: settings.transitionDuration,
                dominantHex: item.dominantHex,
                isDarkTone: item.isDarkTone,
                paused: screenPaused
            ) { [weak self] oldURL in
                self?.playerPool.releasePlayer(for: oldURL)
                self?.activeDecoderCount = self?.playerPool.activeDecoderCount ?? 0
            }

            window.applyClockOverlay(settings.clockOverlay)
            window.applyParticlesOverlay(settings.particles)
            window.applyAudioVisualizer(settings.audioVisualizer)
            window.applyShaderPreferredFPS(powerMonitor.snapshot.isOnBattery ? settings.shaderFPSOnBattery : settings.shaderFPSOnAC)
            window.configureParallax(enabled: settings.parallaxEnabled, intensity: settings.parallaxIntensity)
            window.ensureVisibleAtDesktopLevel()

            if syncSystem {
                systemSync.sync(
                    item: item,
                    videoURL: url,
                    for: [screen],
                    scalingMode: eff.scalingMode,
                    effects: eff.effects
                )
            }
        }

        activeDecoderCount = playerPool.activeDecoderCount
        updatePlaybackState()
    }

    private func syncSystemWallpaperForCurrentScreens(debounced: Bool = false) {
        guard settings.syncSystemWallpaper else { return }
        for screen in connectedScreens {
            guard let item = wallpaperForScreen(screen) else { continue }
            let url = storage.videoURL(for: item)
            let eff = effectiveSettings(for: item)
            if debounced {
                systemSync.syncDebounced(
                    item: item,
                    videoURL: url,
                    for: [screen],
                    scalingMode: eff.scalingMode,
                    effects: eff.effects
                )
            } else {
                systemSync.sync(
                    item: item,
                    videoURL: url,
                    for: [screen],
                    scalingMode: eff.scalingMode,
                    effects: eff.effects
                )
            }
        }
    }

    private func updatePlaybackState() {
        let globalPaused = isEffectivelyPaused

        for screen in connectedScreens {
            let key = screen.hikariDisplayID
            guard let window = windows[key], let item = wallpaperForScreen(screen) else { continue }
            let screenOccluded = settings.pauseWhenOccluded && powerMonitor.snapshot.occludedScreenIDs.contains(key)
            let screenPaused = globalPaused || screenOccluded
            let eff = effectiveSettings(for: item)

            window.setPaused(screenPaused)
            if let url = window.currentURL {
                playerPool.applyPlayback(
                    for: url,
                    speed: eff.speed,
                    isMuted: eff.isMuted,
                    volume: eff.volume,
                    paused: screenPaused
                )
            }
        }

        if settings.audioVisualizer.enabled && !globalPaused {
            audioAnalyzer.start(source: settings.audioVisualizer.source)
        } else {
            audioAnalyzer.stop()
        }
        syncSharedWidgetState()
    }

    private func syncSharedWidgetState() {
        let sc = activeWallpaper?.shaderConfig
        let state = SharedWidgetState(
            activeName: activeWallpaper?.name ?? "Hikari",
            isPaused: isEffectivelyPaused,
            isMuted: settings.isMuted,
            dominantHex: activeWallpaper?.dominantHex,
            activePlaylistName: activePlaylist?.name,
            shaderType: sc?.shaderType.rawValue,
            primaryHex: sc?.primaryHex,
            secondaryHex: sc?.secondaryHex,
            accentHex: sc?.accentHex,
            shaderSpeed: sc?.speed,
            updatedAt: Date()
        )
        storage.writeSharedWidgetState(state)
    }

    // MARK: - Service Wiring & Power Rules

    private func bindServices() {
        powerMonitor.setOcclusionCheckEnabled(settings.pauseWhenOccluded)
        powerMonitor.setExcludedAppBundleIDs(settings.pauseAppBundleIDs)

        powerMonitor.onStateChanged = { [weak self] snapshot in
            self?.evaluatePowerState(snapshot)
        }

        powerMonitor.onScreensWake = { [weak self] in
            guard let self else { return }
            self.rebuildWindows()
            self.playerPool.recoverPlaybackIfNeeded(
                speed: self.settings.playbackSpeed,
                paused: self.isEffectivelyPaused
            )
            // Wake-triggered playlists
            if let active = self.activePlaylist, active.changeOnWake {
                self.advancePlaylist(active, screenID: nil)
            }
            for (screenID, pid) in self.settings.perDisplayPlaylistIDs {
                if let pl = self.playlists.first(where: { $0.id == pid }), pl.changeOnWake {
                    self.advancePlaylist(pl, screenID: screenID)
                }
            }
            self.applyDayScheduleIfNeeded()
        }

        powerMonitor.onSpaceChanged = { [weak self] in
            guard let self else { return }
            for window in self.windows.values {
                window.ensureVisibleAtDesktopLevel()
            }
            self.spaceSyncWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.syncSystemWallpaperForCurrentScreens()
            }
            self.spaceSyncWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }

        powerMonitor.onThemeChanged = { [weak self] in
            self?.applyThemeSyncIfNeeded()
        }

        powerMonitor.onScreenParametersChanged = { [weak self] in
            guard let self else { return }
            self.rebuildWindows()
            if self.settings.autoSwitchMonitorProfiles,
               let match = self.settings.monitorProfiles.first(where: { $0.layoutSignature == self.currentLayoutSignature }) {
                self.applyMonitorProfile(match)
            }
        }

        hotkeyService.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .togglePlayPause: self.togglePlayPause()
            case .nextWallpaper: self.nextWallpaper()
            case .shuffleWallpaper: self.shuffleOnce()
            case .toggleMute: self.toggleMute()
            case .toggleCleanDesktop: self.toggleCleanDesktop()
            }
        }

        thumbnailService.$loadedCount
            .debounce(for: .milliseconds(60), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        weatherService.$current
            .sink { [weak self] _ in
                self?.refreshDesktopWidgets()
            }
            .store(in: &cancellables)

        nowPlayingService.$track
            .sink { [weak self] _ in
                self?.refreshDesktopWidgets()
            }
            .store(in: &cancellables)
    }

    private func registerHotkeys() {
        var map: [HotkeyAction: HotkeyBinding] = [:]
        for action in HotkeyAction.allCases {
            map[action] = settings.binding(for: action)
        }
        hotkeyService.register(bindings: map)
    }

    private func configureParallaxMonitor() {
        for window in windows.values {
            window.configureParallax(enabled: settings.parallaxEnabled, intensity: settings.parallaxIntensity)
        }
        if settings.parallaxEnabled {
            if mouseMonitor == nil {
                mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.handleMouseMovedForParallax()
                    }
                }
            }
        } else if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
    }

    private func handleMouseMovedForParallax() {
        guard settings.parallaxEnabled, !isEffectivelyPaused else { return }
        let now = Date()
        guard now.timeIntervalSince(lastParallaxUpdate) >= 0.032 else { return } // ~30 Hz throttle
        lastParallaxUpdate = now
        let mouse = NSEvent.mouseLocation
        for screen in connectedScreens {
            guard let window = windows[screen.hikariDisplayID] else { continue }
            let nx = ((mouse.x - screen.frame.midX) / max(1, screen.frame.width * 0.5))
            let ny = ((mouse.y - screen.frame.midY) / max(1, screen.frame.height * 0.5))
            window.updateParallaxNormalized(CGPoint(x: max(-1, min(1, nx)), y: max(-1, min(1, ny))))
        }
    }

    private func configureAudioAnalyzer() {
        audioAnalyzer.onBandsUpdated = { [weak self] bands, energy in
            guard let self else { return }
            for window in self.windows.values {
                window.updateAudioVisualizer(bands: bands, energy: energy)
            }
        }
        for window in windows.values {
            window.applyAudioVisualizer(settings.audioVisualizer)
        }
        if settings.audioVisualizer.enabled && !isEffectivelyPaused {
            audioAnalyzer.start(source: settings.audioVisualizer.source)
        } else {
            audioAnalyzer.stop()
        }
    }

    private func evaluatePowerState(_ snapshot: PowerStateSnapshot) {
        var reason: String? = nil

        if settings.pauseOnThermalState && snapshot.isThermalThrottled {
            reason = L10n.t("Защита от перегрева Mac", "Thermal protection")
        } else if let appName = snapshot.excludedAppActiveName {
            reason = L10n.t("Активно: \(appName)", "Paused for \(appName)")
        } else if settings.pauseOnLowPowerMode && snapshot.isLowPowerMode {
            reason = L10n.t("Режим энергосбережения", "Low Power Mode")
        } else if settings.pauseOnBattery && snapshot.isOnBattery {
            reason = L10n.t("Работа от аккумулятора", "On battery power")
        } else if settings.pauseWhenOccluded && snapshot.isOccludedByFullscreen {
            reason = L10n.t("Полноэкранное приложение", "Fullscreen app")
        }

        let shouldAutoPause = (reason != nil)
        if isAutoPaused != shouldAutoPause || autoPauseReason != reason {
            isAutoPaused = shouldAutoPause
            autoPauseReason = reason
        }
        applyAdaptiveShaderFPS()
        updatePlaybackState()
    }

    private func applyAdaptiveShaderFPS() {
        let targetFPS = powerMonitor.snapshot.isOnBattery ? settings.shaderFPSOnBattery : settings.shaderFPSOnAC
        for window in windows.values {
            window.applyShaderPreferredFPS(targetFPS)
        }
    }

    // MARK: - Scheduling

    private func schedulePlaylistTimer() {
        stopPlaylistTimer()
        guard let playlist = activePlaylist,
              wallpapersInPlaylist(playlist).count >= 2 else {
            return
        }
        let interval = playlist.intervalSeconds
        nextPlaylistSwitchDate = Date().addingTimeInterval(interval)
        playlistTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let current = self.activePlaylist else { return }
                self.advancePlaylist(current, screenID: nil)
                self.nextPlaylistSwitchDate = Date().addingTimeInterval(interval)
            }
        }
    }

    private func stopPlaylistTimer() {
        playlistTimer?.invalidate()
        playlistTimer = nil
        nextPlaylistSwitchDate = nil
    }

    private func schedulePerDisplayPlaylistTimers() {
        for (_, timer) in perDisplayPlaylistTimers { timer.invalidate() }
        perDisplayPlaylistTimers.removeAll()

        guard settings.displayMode == .perDisplay else { return }
        for (screenID, playlistID) in settings.perDisplayPlaylistIDs {
            guard let pl = playlists.first(where: { $0.id == playlistID }),
                  wallpapersInPlaylist(pl).count >= 2 else { continue }
            let timer = Timer.scheduledTimer(withTimeInterval: pl.intervalSeconds, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self,
                          let current = self.playlists.first(where: { $0.id == playlistID }) else { return }
                    self.advancePlaylist(current, screenID: screenID)
                }
            }
            perDisplayPlaylistTimers[screenID] = timer
        }
    }

    private func scheduleDayScheduleTimer() {
        dayScheduleTimer?.invalidate()
        dayScheduleTimer = Timer.scheduledTimer(withTimeInterval: 60.0 * 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.applyDayScheduleIfNeeded()
                self?.applyVisualParametersToAllWindows()
            }
        }
    }

    private func advancePlaylist(_ playlist: WallpaperPlaylist, screenID: String?) {
        let items = wallpapersInPlaylist(playlist)
        guard !items.isEmpty else { return }
        if items.count == 1 {
            selectWallpaper(items[0], forScreenID: screenID, stopPlaylist: false)
            return
        }

        let currentID = screenID.flatMap { settings.perDisplayWallpaperIDs[$0] } ?? settings.activeWallpaperID
        let nextItem: WallpaperItem
        switch playlist.order {
        case .sequential:
            if let currentID,
               let idx = items.firstIndex(where: { $0.id == currentID }) {
                nextItem = items[(idx + 1) % items.count]
            } else {
                nextItem = items[0]
            }
        case .shuffle:
            let candidates = items.filter { $0.id != currentID }
            nextItem = candidates.randomElement() ?? items[0]
        }
        selectWallpaper(nextItem, forScreenID: screenID, stopPlaylist: false)
    }

    // MARK: - Helpers

    private func ensureBuiltInsPresent() {
        var changed = false
        if !wallpapers.contains(where: { $0.id == WallpaperItem.builtInStarlightID }) {
            wallpapers.insert(.builtInStarlight, at: 0)
            changed = true
        }
        for shader in WallpaperItem.builtInShaders where !wallpapers.contains(where: { $0.id == shader.id }) {
            wallpapers.append(shader)
            changed = true
        }
        if changed {
            storage.saveLibrary(wallpapers)
        }
        if settings.activeWallpaperID == nil {
            settings.activeWallpaperID = WallpaperItem.builtInStarlightID
        }
    }

    private func verifyLibraryFilesExist() {
        for i in wallpapers.indices {
            wallpapers[i].isMissingOnDisk = !storage.fileExists(for: wallpapers[i])
        }
    }

    private func preloadVisibleThumbnails() {
        for item in wallpapers.prefix(32) {
            requestThumbnail(for: item)
        }
    }

    private func refreshStorageSize() {
        Task { [weak self] in
            guard let self else { return }
            self.storageSizeText = await self.storage.calculateStorageSizeFormatted()
        }
    }
}
