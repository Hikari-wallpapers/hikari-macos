import Foundation
import XCTest
@testable import HikariCore

final class HikariCoreTests: XCTestCase {
    func testAppSettingsBackwardCompatibilityDecode() throws {
        let legacyJSON = """
        {
          "playbackSpeed": 1.25,
          "isMuted": false,
          "volume": 0.6,
          "scalingMode": "fit",
          "displayMode": "perDisplay",
          "syncSystemWallpaper": true,
          "restoreWallpaperOnQuit": true,
          "pauseOnBattery": true,
          "pauseOnLowPowerMode": true,
          "pauseWhenOccluded": true,
          "launchAtLogin": false,
          "effects": {
            "dimmingOpacity": 0.2,
            "blurRadius": 4.0,
            "saturation": 1.1,
            "brightness": 0.0,
            "contrast": 1.0
          },
          "themeSync": { "enabled": false },
          "perDisplayWallpaperIDs": {}
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.playbackSpeed, 1.25, accuracy: 0.001)
        XCTAssertFalse(decoded.isMuted)
        XCTAssertEqual(decoded.scalingMode, .fit)
        XCTAssertEqual(decoded.displayMode, .perDisplay)
        XCTAssertEqual(decoded.transitionStyle, .crossfade)
        XCTAssertEqual(decoded.effects.temperature, 6500.0, accuracy: 0.1)
        XCTAssertEqual(decoded.audioVisualizer.source, .systemAudio)
        XCTAssertFalse(decoded.autoSwitchMonitorProfiles)
        XCTAssertTrue(decoded.monitorProfiles.isEmpty)
        XCTAssertEqual(decoded.importCopyMode, .copyIntoLibrary)
        XCTAssertFalse(decoded.hasCompletedOnboarding)
    }

    func testWallpaperItemBackwardCompatibilityDecode() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-4111-8111-111111111111",
          "name": "Legacy Clip",
          "fileName": "legacy.mp4",
          "isBuiltIn": false,
          "isFavorite": true
        }
        """.data(using: .utf8)!

        let item = try JSONDecoder().decode(WallpaperItem.self, from: legacyJSON)
        XCTAssertEqual(item.name, "Legacy Clip")
        XCTAssertEqual(item.kind, .video)
        XCTAssertTrue(item.tags.isEmpty)
        XCTAssertNil(item.overrides)
    }

    func testVisualEffectsSignatureAndCoreImageDetection() {
        var fx = VisualEffectsSettings.original
        XCTAssertTrue(fx.isDefault)
        XCTAssertFalse(fx.needsCoreImageFilters)

        fx.dimmingOpacity = 0.25
        XCTAssertFalse(fx.isDefault)
        XCTAssertFalse(fx.needsCoreImageFilters)

        let sig1 = fx.effectSignature
        fx.vignette = 0.75
        XCTAssertTrue(fx.needsCoreImageFilters)
        XCTAssertNotEqual(sig1, fx.effectSignature)
    }

    func testDaySchedulePeriods() {
        var schedule = DayScheduleSettings()
        schedule.enabled = true
        schedule.useSolarEstimate = false
        schedule.morningHour = 6
        schedule.dayHour = 11
        schedule.sunsetHour = 18
        schedule.nightHour = 21

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        func dateAt(hour: Int) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: hour, minute: 0))!
        }

        XCTAssertEqual(schedule.period(for: dateAt(hour: 7), calendar: cal), .morning)
        XCTAssertEqual(schedule.period(for: dateAt(hour: 13), calendar: cal), .day)
        XCTAssertEqual(schedule.period(for: dateAt(hour: 19), calendar: cal), .sunset)
        XCTAssertEqual(schedule.period(for: dateAt(hour: 23), calendar: cal), .night)
        XCTAssertEqual(schedule.period(for: dateAt(hour: 2), calendar: cal), .night)
    }

    func testWallpaperPlaylistIntervalFormatting() {
        let p1 = WallpaperPlaylist(name: "Fast", intervalMinutes: 0.5)
        XCTAssertEqual(p1.formattedInterval, "30 сек")
        XCTAssertEqual(p1.intervalSeconds, 30.0, accuracy: 0.01)

        let p2 = WallpaperPlaylist(name: "Mid", intervalMinutes: 15)
        XCTAssertEqual(p2.formattedInterval, "15 мин")

        let p3 = WallpaperPlaylist(name: "Slow", intervalMinutes: 120)
        XCTAssertEqual(p3.formattedInterval, "2 ч")

        let p4 = WallpaperPlaylist(name: "MinClamp", intervalMinutes: 0.05)
        XCTAssertEqual(p4.intervalSeconds, 10.0, accuracy: 0.01)
    }

    @MainActor
    func testStorageBackupRoundTripAndSHA256() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("HikariTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let storage = StorageService(customRootURL: tempRoot)
        let sampleFile = tempRoot.appendingPathComponent("sample.bin")
        try Data("hikari-test-content".utf8).write(to: sampleFile)
        let hash = StorageService.sha256(of: sampleFile)
        XCTAssertNotNil(hash)
        XCTAssertEqual(hash?.count, 64)

        var settings = AppSettings()
        settings.transitionStyle = .zoomBlur
        settings.clockOverlay.enabled = true
        let playlists = [WallpaperPlaylist(name: "Night", wallpaperIDs: [WallpaperItem.builtInAuroraID], intervalMinutes: 30, changeOnWake: true)]
        let backupURL = tempRoot.appendingPathComponent("backup.hikaribackup")

        try storage.exportBackup(to: backupURL, settings: settings, playlists: playlists, wallpapers: [.builtInStarlight])
        let loaded = try storage.importBackup(from: backupURL)

        XCTAssertEqual(loaded.settings.transitionStyle, .zoomBlur)
        XCTAssertTrue(loaded.settings.clockOverlay.enabled)
        XCTAssertEqual(loaded.playlists.first?.name, "Night")
        XCTAssertTrue(loaded.playlists.first?.changeOnWake == true)
    }

    @MainActor
    func testWallpaperPackRoundTrip() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("HikariPackTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let storage = StorageService(customRootURL: tempRoot)
        let mediaName = "test-clip.mp4"
        let mediaURL = storage.wallpapersDir.appendingPathComponent(mediaName)
        let payloadBytes = Data("fake-mp4-bytes-12345".utf8)
        try payloadBytes.write(to: mediaURL)

        let item = WallpaperItem(
            id: UUID(),
            name: "Ocean Pack",
            fileName: mediaName,
            kind: .video,
            isBuiltIn: false,
            isFavorite: true,
            tags: ["Nature", "4K"],
            overrides: WallpaperOverrides(enabled: true, playbackSpeed: 0.75, isMuted: true),
            addedAt: Date()
        )
        let packURL = tempRoot.appendingPathComponent("ocean.hikaripack")
        try storage.exportWallpaperPack(item: item, to: packURL)

        let imported = try storage.importWallpaperPack(from: packURL)
        XCTAssertNotEqual(imported.id, item.id)
        XCTAssertEqual(imported.name, "Ocean Pack")
        XCTAssertEqual(imported.tags, ["Nature", "4K"])
        XCTAssertEqual(imported.overrides?.playbackSpeed, 0.75)
        XCTAssertEqual(imported.fileSizeBytes, Int64(payloadBytes.count))
    }

    func testAllNineBuiltInShadersPresent() {
        XCTAssertEqual(ShaderPresetType.allCases.count, 9)
        XCTAssertEqual(WallpaperItem.builtInShaders.count, 9)
    }

    func testHotkeyConflictDetection() {
        var settings = AppSettings()
        let nextDefault = settings.binding(for: .nextWallpaper)
        XCTAssertEqual(settings.hotkeyConflict(for: nextDefault, excluding: .togglePlayPause), .nextWallpaper)
        let unique = HotkeyBinding(keyCode: 18, modifiers: 0x1000 | 0x0800) // ⌃⌥1
        XCTAssertNil(settings.hotkeyConflict(for: unique, excluding: .togglePlayPause))
        settings.setBinding(unique, for: .togglePlayPause)
        XCTAssertEqual(settings.binding(for: .togglePlayPause).displayString, "⌃⌥1")
    }

    @MainActor
    func testLocalizedEnumsSwitchBetweenRUAndEN() {
        let prev = L10n.currentLanguage
        defer { L10n.currentLanguage = prev }

        L10n.currentLanguage = .ru
        XCTAssertEqual(VideoScalingMode.fill.title, "Заполнить экран")
        XCTAssertEqual(ClockStyle.minimal.title, "Минимализм")

        L10n.currentLanguage = .en
        XCTAssertEqual(VideoScalingMode.fill.title, "Fill Screen")
        XCTAssertEqual(ClockStyle.minimal.title, "Minimal")
    }

    @MainActor
    func testSharedPlayerPoolRefCounting() {
        let pool = SharedPlayerPool()
        let fakeURL = URL(fileURLWithPath: "/tmp/nonexistent-hikari-test.mp4")

        _ = pool.acquirePlayer(for: fakeURL, playbackSpeed: 1.0, isMuted: true, volume: 0.5, paused: true)
        XCTAssertEqual(pool.activeDecoderCount, 1)
        XCTAssertEqual(pool.refCount(for: fakeURL), 1)

        _ = pool.acquirePlayer(for: fakeURL, playbackSpeed: 1.0, isMuted: true, volume: 0.5, paused: true)
        XCTAssertEqual(pool.activeDecoderCount, 1)
        XCTAssertEqual(pool.refCount(for: fakeURL), 2)

        pool.releasePlayer(for: fakeURL)
        XCTAssertEqual(pool.activeDecoderCount, 1)
        XCTAssertEqual(pool.refCount(for: fakeURL), 1)

        pool.releasePlayer(for: fakeURL)
        XCTAssertEqual(pool.activeDecoderCount, 0)
    }

    func testColorHexRoundTrip() {
        let color = NSColor.fromHex("#33D1C6")
        XCTAssertEqual(color.hexString, "#33D1C6")
        XCTAssertGreaterThan(color.relativeLuminance, 0.4)
        XCTAssertLessThan(NSColor.fromHex("#080B18").relativeLuminance, 0.1)
    }
}
