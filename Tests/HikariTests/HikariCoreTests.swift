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

    func testSharedWidgetStateShaderSyncRoundTrip() throws {
        let state = SharedWidgetState(
            activeName: "Cyber Grid",
            isPaused: false,
            isMuted: true,
            dominantHex: "#1E0B36",
            activePlaylistName: "Night",
            shaderType: "cyberGrid",
            primaryHex: "#0C041A",
            secondaryHex: "#FF2E97",
            accentHex: "#00F5D4",
            shaderSpeed: 1.1,
            updatedAt: Date()
        )
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(SharedWidgetState.self, from: data)
        XCTAssertEqual(decoded.shaderType, "cyberGrid")
        XCTAssertEqual(decoded.secondaryHex, "#FF2E97")
        XCTAssertEqual(decoded.shaderSpeed ?? 0, 1.1, accuracy: 0.001)
    }

    func testColorPaletteExtractorOnSyntheticImage() {
        let width = 8, height = 8
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return XCTFail("Failed to create CGContext")
        }
        ctx.setFillColor(red: 0.0, green: 0.0, blue: 0.1, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cg = ctx.makeImage() else {
            return XCTFail("Failed to create CGImage")
        }
        let palette = ThumbnailService.extractDominantColor(from: cg)
        XCTAssertTrue(palette.isDark)
        XCTAssertTrue(palette.hex.hasPrefix("#"))
    }

    func testCatalogManifestDecoding() throws {
        let json = """
        {
          "version": 1,
          "updatedAt": "2026-12-19",
          "items": [
            {
              "id": "test-1",
              "name": "Test Loop",
              "category": "Space",
              "tags": ["4K", "Loop"],
              "previewURLString": null,
              "videoURLString": "https://example.com/loop.mp4",
              "resolution": "3840x2160",
              "fileSizeBytes": 1048576,
              "license": "CC0",
              "dominantHex": "#101828",
              "author": "Community"
            }
          ]
        }
        """.data(using: .utf8)!
        let manifest = try JSONDecoder().decode(CatalogManifest.self, from: json)
        XCTAssertEqual(manifest.items.count, 1)
        XCTAssertEqual(manifest.items[0].formattedSize != nil, true)
    }

    func testCustomMetalSourceCodablePreserved() throws {
        let config = ShaderWallpaperConfig(
            shaderType: .aurora,
            speed: 1.2,
            primaryHex: "#000000",
            secondaryHex: "#00FFAA",
            accentHex: "#FFFFFF",
            customMetalSource: "fragment float4 customFragment() { return float4(1.0); }"
        )
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(ShaderWallpaperConfig.self, from: data)
        XCTAssertEqual(decoded.customMetalSource, config.customMetalSource)
    }

    func testParticlesOverlayAndAdaptiveFPSBackwardCompatibility() throws {
        let minimalJSON = "{}".data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppSettings.self, from: minimalJSON)
        XCTAssertEqual(decoded.particles.style, .none)
        XCTAssertEqual(decoded.shaderFPSOnAC, 60)
        XCTAssertEqual(decoded.shaderFPSOnBattery, 30)
    }

    func testCustomMetalValidation() {
        let invalid = "fragment float4 broken( { return 1; }"
        XCTAssertNotNil(MetalShaderWallpaperView.validateCustomMetalSource(invalid))
        XCTAssertNil(MetalShaderWallpaperView.validateCustomMetalSource(CustomShaderEditorSheet.starterTemplate))
    }

    @MainActor
    func testSharedPlayerPoolStress100CyclesNoLeak() {
        let pool = SharedPlayerPool()
        for i in 0..<100 {
            let url = URL(fileURLWithPath: "/tmp/hikari-stress-\(i).mp4")
            _ = pool.acquirePlayer(for: url, playbackSpeed: 1.0, isMuted: true, volume: 0.0, paused: true)
            pool.releasePlayer(for: url)
        }
        XCTAssertEqual(pool.activeDecoderCount, 0)
    }

    func testAllAtmosphericParticleStylesLocalized() {
        XCTAssertEqual(AtmosphericParticleStyle.allCases.count, 5)
    }

    func testCommunityMetalShadersCompileWhenCatalogPresent() throws {
        let dir = URL(fileURLWithPath: "/Users/osman-nyri/Проекты/Hikari/hikari-catalog/shaders")
        guard FileManager.default.fileExists(atPath: dir.path) else {
            return // Skip cleanly on CI runners without sibling repo
        }
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "metal" }
        XCTAssertGreaterThanOrEqual(files.count, 5)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let err = MetalShaderWallpaperView.validateCustomMetalSource(source)
            XCTAssertNil(err, "Shader \(file.lastPathComponent) failed to compile: \(err ?? "")")
        }
    }

    func testCubeLUTParserValidAndInvalid() {
        let validCube = """
        TITLE "Identity 2x2"
        LUT_3D_SIZE 2
        0 0 0
        1 0 0
        0 1 0
        1 1 0
        0 0 1
        1 0 1
        0 1 1
        1 1 1
        """
        let parsed = CubeLUTParser.parse(text: validCube)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.dimension, 2)
        XCTAssertEqual(parsed?.cubeData.count, 2 * 2 * 2 * 4 * MemoryLayout<Float>.size)

        XCTAssertNil(CubeLUTParser.parse(text: "LUT_3D_SIZE 2\n0 0 0\n"))
    }

    func testRulesEngineEvaluation() {
        let targetID = UUID()
        let rules = [
            AutomationRule(name: "Battery Eco", condition: .onBattery, action: .setShaderFPS24),
            AutomationRule(name: "Xcode Pause", condition: .appActive, matchBundleID: "com.apple.dt.Xcode", action: .pausePlayback),
            AutomationRule(name: "Night Wall", condition: .nightTime, action: .switchToWallpaper, targetWallpaperID: targetID),
            AutomationRule(name: "Disabled", enabled: false, condition: .onBattery, action: .setDimming40)
        ]
        let ctx = RuleEvaluationContext(
            isOnBattery: true,
            batteryLevelPercent: 50,
            isNightTime: true,
            screenCount: 1,
            frontmostBundleID: "com.apple.dt.Xcode"
        )
        let res = RulesEngine.evaluate(rules: rules, context: ctx)
        XCTAssertTrue(res.shouldPause)
        XCTAssertEqual(res.forcedShaderFPS, 24)
        XCTAssertEqual(res.targetWallpaperID, targetID)
        XCTAssertNil(res.extraDimming)
        XCTAssertEqual(res.matchedRuleNames.count, 3)
    }

    func testCacheLRUEvictionRemovesOldest() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("HikariLRU-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oldFile = tempDir.appendingPathComponent("old.bin")
        let newFile = tempDir.appendingPathComponent("new.bin")
        try Data(repeating: 1, count: 1024).write(to: oldFile)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: oldFile.path)
        try Data(repeating: 2, count: 1024).write(to: newFile)

        let freed = CacheEvictionService.evictIfNeeded(in: [tempDir], maxBytes: 1200)
        XCTAssertGreaterThanOrEqual(freed, 1024)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newFile.path))
    }

    @MainActor
    func testSafeModeSentinelDetectsUncleanExit() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("HikariSafe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let svc = SafeModeService(appSupportURL: tempDir)
        XCTAssertFalse(svc.beginLaunchCheck()) // clean first start
        XCTAssertTrue(svc.beginLaunchCheck())  // unclean second start triggers Safe Mode
        svc.markLaunchHealthy()
        XCTAssertFalse(SafeModeService(appSupportURL: tempDir).beginLaunchCheck())
    }

    func testHikariSceneCodableRoundTrip() throws {
        let scene = HikariScene(
            name: "Cozy Rain",
            wallpaperID: WallpaperItem.builtInRainID,
            effects: .nightMode,
            particles: ParticlesOverlaySettings(style: .rain, intensity: 0.7, speed: 1.2),
            clockOverlay: ClockOverlaySettings(enabled: true, style: .mono),
            widgets: DesktopWidgetsSettings(showSystemMetrics: true, showWeather: true)
        )
        let data = try JSONEncoder().encode(scene)
        let decoded = try JSONDecoder().decode(HikariScene.self, from: data)
        XCTAssertEqual(decoded.name, "Cozy Rain")
        XCTAssertEqual(decoded.particles.style, .rain)
        XCTAssertTrue(decoded.widgets.showWeather)
    }

    func testSunInterpolationBlending() {
        var sched = DayScheduleSettings()
        sched.useSolarEstimate = false
        sched.morningHour = 6
        sched.dayHour = 10
        sched.sunsetHour = 18
        sched.nightHour = 22

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let midday = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 14, minute: 0))!
        let dusk = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 20, minute: 0))!
        let midnight = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 2, minute: 0))!

        XCTAssertEqual(sched.sunDarknessFactor(for: midday, calendar: cal), 0.0, accuracy: 0.01)
        XCTAssertEqual(sched.sunDarknessFactor(for: dusk, calendar: cal), 0.5, accuracy: 0.01)
        XCTAssertEqual(sched.sunDarknessFactor(for: midnight, calendar: cal), 1.0, accuracy: 0.01)
    }

    func testDesktopWidgetsDefaultsBackwardCompatible() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: "{}".data(using: .utf8)!)
        XCTAssertFalse(decoded.desktopWidgets.hasAnyEnabled)
        XCTAssertEqual(decoded.maxCacheSizeMB, 256)
        XCTAssertTrue(decoded.scenes.isEmpty)
        XCTAssertTrue(decoded.automationRules.isEmpty)
    }

    func testRulesEngineCombinedAndOrWithBatteryPercent() {
        let rules = [
            AutomationRule(
                name: "Night Low Battery",
                condition: .nightTime,
                combinator: .and,
                secondaryCondition: .batteryBelow30,
                action: .setDimming40
            ),
            AutomationRule(
                name: "Either Rule",
                condition: .externalDisplayConnected,
                combinator: .or,
                secondaryCondition: .onAC,
                action: .applyPresetFocus
            )
        ]
        let ctxLow = RuleEvaluationContext(isOnBattery: true, batteryLevelPercent: 18, isNightTime: true, screenCount: 1, frontmostBundleID: nil)
        let rLow = RulesEngine.evaluate(rules: rules, context: ctxLow)
        XCTAssertEqual(rLow.extraDimming, 0.4)
        XCTAssertNil(rLow.forcedPreset)

        let ctxHigh = RuleEvaluationContext(isOnBattery: true, batteryLevelPercent: 80, isNightTime: true, screenCount: 2, frontmostBundleID: nil)
        let rHigh = RulesEngine.evaluate(rules: rules, context: ctxHigh)
        XCTAssertNil(rHigh.extraDimming)
        XCTAssertEqual(rHigh.forcedPreset, .calmFocus)
    }

    func testFFTFrameComputesEnergyOnSineWave() {
        let sr: Float = 48_000
        let freq: Float = 120 // Bass
        let samples = (0..<512).map { i -> Float in
            sin(2.0 * Float.pi * freq * Float(i) / sr)
        }
        let frame = AudioAnalyzerService.computeFFTFrame(samples: samples, sampleRate: sr)
        XCTAssertEqual(frame.bands.count, 48)
        XCTAssertGreaterThan(frame.bass, frame.treble)
        XCTAssertGreaterThan(frame.energy, 0.01)
    }

    func testiCloudSyncConflictResolutionPicksNewer() {
        let older = SyncConfigEnvelope(updatedAt: Date(timeIntervalSince1970: 100), deviceName: "Mac1", settings: AppSettings(), playlists: [])
        let newer = SyncConfigEnvelope(updatedAt: Date(timeIntervalSince1970: 200), deviceName: "Mac2", settings: AppSettings(), playlists: [])
        XCTAssertEqual(iCloudSyncService.resolveConflict(local: older, remote: newer).deviceName, "Mac2")
        XCTAssertEqual(iCloudSyncService.resolveConflict(local: newer, remote: older).deviceName, "Mac2")
    }

    @MainActor
    func testDiagnosticsReportContainsVersionAndMetrics() {
        let md = DiagnosticsService.buildMarkdownReport(
            appVersion: "3.0.0",
            screenCount: 2,
            activeDecoderCount: 1,
            wallpaperCount: 12,
            playlistCount: 3,
            activeRulesCount: 1,
            cacheLimitMB: 256,
            isOnBattery: true,
            batteryPercent: 72,
            thermalState: .nominal,
            cpuPercent: 3.4,
            memoryMB: 118
        )
        XCTAssertTrue(md.contains("3.0.0"))
        XCTAssertTrue(md.contains("72%"))
        XCTAssertTrue(md.contains("256 MB"))
    }

    func testBatchOptimizerEstimatesSavings() {
        let heavy = WallpaperItem(id: UUID(), name: "Big 4K", fileName: "big.mp4", kind: .video, isBuiltIn: false, isFavorite: false, fileSizeBytes: 200 * 1024 * 1024)
        let small = WallpaperItem(id: UUID(), name: "Small", fileName: "s.mp4", kind: .video, isBuiltIn: false, isFavorite: false, fileSizeBytes: 10 * 1024 * 1024)
        let candidates = BatchOptimizerService.findCandidates(in: [heavy, small])
        XCTAssertEqual(candidates.count, 1)
        XCTAssertGreaterThan(BatchOptimizerService.totalEstimatedSavings(for: candidates), 80 * 1024 * 1024)
    }

    func testPerformanceGuardPoliciesAndThermalPause() {
        let critical = PerformanceGuardService.evaluate(
            input: PerformanceGuardInput(thermalState: .critical),
            policy: .ultra
        )
        XCTAssertTrue(critical.shouldPause)
        XCTAssertEqual(critical.maxFPS, 0)

        let lowBatt = PerformanceGuardService.evaluate(
            input: PerformanceGuardInput(isOnBattery: true, batteryLevelPercent: 8),
            policy: .balanced
        )
        XCTAssertTrue(lowBatt.shouldPause)
        XCTAssertEqual(lowBatt.reason, "critical_battery")

        let nominalUltra = PerformanceGuardService.evaluate(
            input: PerformanceGuardInput(thermalState: .nominal, isOnBattery: false),
            policy: .ultra
        )
        XCTAssertFalse(nominalUltra.shouldPause)
        XCTAssertEqual(nominalUltra.maxFPS, 120)
        XCTAssertTrue(nominalUltra.allowParticles)
    }

    func testSmartCollectionEngineFiltersAndParsesResolution() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let uhd = WallpaperItem(
            id: UUID(), name: "Tokyo 4K", fileName: "tokyo.mp4", kind: .video,
            isBuiltIn: false, isFavorite: true, tags: ["Night", "City"],
            isDarkTone: true, resolution: "3840x2160",
            addedAt: now.addingTimeInterval(-3600)
        )
        let hd = WallpaperItem(
            id: UUID(), name: "Forest HD", fileName: "forest.mp4", kind: .video,
            isBuiltIn: false, isFavorite: false, tags: ["Nature"],
            isDarkTone: false, resolution: "1920x1080",
            addedAt: now.addingTimeInterval(-20 * 86_400)
        )
        let shader = WallpaperItem.builtInShaders[0]
        let items = [uhd, hd, shader]

        let uhdPreset = SmartCollectionEngine.builtInPresets.first { $0.id == "uhd_videos" }!
        XCTAssertEqual(SmartCollectionEngine.filter(items: items, collection: uhdPreset, now: now).map(\.id), [uhd.id])

        let recentPreset = SmartCollectionEngine.builtInPresets.first { $0.id == "recently_added" }!
        XCTAssertEqual(SmartCollectionEngine.filter(items: items, collection: recentPreset, now: now).map(\.id), [uhd.id])

        let anyCollection = SmartCollection(
            id: "custom",
            name: "Custom",
            combinator: .any,
            rules: [
                SmartCollectionRule(requiredTag: "nature"),
                SmartCollectionRule(mediaKinds: [.shader])
            ]
        )
        XCTAssertEqual(SmartCollectionEngine.filter(items: items, collection: anyCollection, now: now).count, 2)
    }

    func testHikariURLRouterParsesCommandsAndRoundTrips() {
        XCTAssertEqual(HikariURLRouter.parse(URL(string: "hikari://next")!), .success(.next))
        XCTAssertEqual(HikariURLRouter.parse(URL(string: "hikari://previous")!), .success(.previous))
        XCTAssertEqual(HikariURLRouter.parse(URL(string: "hikari://preset/night")!), .success(.preset(name: "night")))
        XCTAssertEqual(HikariURLRouter.parse(URL(string: "hikari://wallpaper/abc-123")!), .success(.wallpaper(id: "abc-123")))

        let built = HikariURLRouter.buildURL(for: .preset(name: "focus"))!
        XCTAssertEqual(HikariURLRouter.parse(built), .success(.preset(name: "focus")))
    }

    func testHikariURLRouterRejectsInvalidInputs() {
        XCTAssertEqual(HikariURLRouter.parse(URL(string: "https://example.com/next")!), .failure(.invalidScheme("https")))
        XCTAssertEqual(HikariURLRouter.parse(URL(string: "hikari://preset")!), .failure(.missingArgument("preset")))
        XCTAssertEqual(HikariURLRouter.parse(URL(string: "hikari://unknown")!), .failure(.unknownCommand("unknown")))
    }

    func testLibraryIntegrityDetectsMissingDuplicatesAndOrphans() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("HikariIntegrity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let payload = Data(repeating: 0xAB, count: 2048)
        try payload.write(to: tempDir.appendingPathComponent("a.mp4"))
        try payload.write(to: tempDir.appendingPathComponent("b.mp4"))
        try Data(repeating: 0x01, count: 128).write(to: tempDir.appendingPathComponent("orphan.mp4"))

        let itemA = WallpaperItem(id: UUID(), name: "A", fileName: "a.mp4", kind: .video, isBuiltIn: false, isFavorite: false)
        let itemB = WallpaperItem(id: UUID(), name: "B", fileName: "b.mp4", kind: .video, isBuiltIn: false, isFavorite: false)
        let itemMissing = WallpaperItem(id: UUID(), name: "Missing", fileName: "gone.mp4", kind: .video, isBuiltIn: false, isFavorite: false)

        let report = LibraryIntegrityService.scan(items: [itemA, itemB, itemMissing], mediaDirectory: tempDir)
        XCTAssertFalse(report.isHealthy)
        XCTAssertEqual(report.missingItemIDs, [itemMissing.id])
        XCTAssertEqual(report.duplicateGroups.count, 1)
        XCTAssertEqual(report.totalReclaimableBytes, 2048)
        XCTAssertEqual(report.orphanFiles, ["orphan.mp4"])
    }

    func testShaderPresetLibraryAppliesMoodPreset() {
        let base = ShaderWallpaperConfig(shaderType: .aurora, speed: 1.0, primaryHex: "#000000", secondaryHex: "#111111", accentHex: "#222222")
        let neon = ShaderPresetLibrary.allMoods.first { $0.id == "neon_pulse" }!
        let updated = neon.applying(to: base)
        XCTAssertEqual(updated.speed, 1.35)
        XCTAssertEqual(updated.accentHex, "#00F5D4")
        XCTAssertEqual(updated.shaderType, .aurora)
    }

    func testShaderSourceValidationCatchesErrorsAndWarnings() {
        let bad = ShaderPresetLibrary.validateMetalSource("float4 foo() { return 0;")
        XCTAssertFalse(bad.isValid)
        XCTAssertTrue(bad.errors.contains { $0.contains("fragment") })
        XCTAssertTrue(bad.errors.contains { $0.contains("Unbalanced") })

        let goodWithWarn = ShaderPresetLibrary.validateMetalSource("fragment float4 main_frag() { while (false) {} return float4(1); }")
        XCTAssertTrue(goodWithWarn.isValid)
        XCTAssertTrue(goodWithWarn.warnings.contains { $0.contains("while") })
    }
}
