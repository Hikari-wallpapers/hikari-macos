import AppKit
import Carbon
import SwiftUI

struct HotkeyRecorderButton: View {
    let binding: HotkeyBinding
    let onRecord: (HotkeyBinding) -> Void
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording { stopRecording() } else { startRecording() }
        } label: {
            Text(isRecording ? L10n.t("Нажмите клавиши…", "Press shortcut…") : binding.displayString)
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(isRecording ? Color.accentColor : .primary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(
                    isRecording ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.15),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isRecording ? Color.accentColor : .clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels
                stopRecording()
                return nil
            }
            var mods: UInt32 = 0
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains(.control) { mods |= 0x1000 }
            if flags.contains(.option) { mods |= 0x0800 }
            if flags.contains(.shift) { mods |= 0x0200 }
            if flags.contains(.command) { mods |= 0x0100 }
            guard mods != 0 else { return nil } // Require at least one modifier
            let newBinding = HotkeyBinding(keyCode: UInt32(event.keyCode), modifiers: mods, enabled: binding.enabled)
            onRecord(newBinding)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

struct SystemSettingsView: View {
    @ObservedObject var manager: WallpaperManager
    @ObservedObject var metrics: ResourceMetricsService
    let onShowOnboarding: () -> Void

    @State private var newExcludedBundleID = ""
    @State private var newProfileName = ""
    @State private var showSaveProfileAlert = false
    @State private var hotkeyError: String? = nil
    @State private var showUpdateNotice = false
    @State private var guardPolicy: PerformanceGuardPolicy = .balanced
    @State private var healthSummary: String? = nil

    var body: some View {
        Form {
            Section(L10n.t("Состояние движка и ресурсов", "Engine & Resource Telemetry")) {
                if manager.didRecoverFromSafeMode {
                    HStack(spacing: 8) {
                        Image(systemName: "shield.lefthalf.filled").foregroundStyle(.orange)
                        Text(L10n.t("Восстановлено через Safe Mode после некорректного завершения.", "Recovered via Safe Mode after an unclean exit."))
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                HStack(spacing: 12) {
                    metricPill(title: "CPU", value: String(format: "%.1f%%", metrics.snapshot.cpuPercent), subtitle: metrics.snapshot.thermalStateText, icon: "cpu")
                    metricPill(title: "RAM", value: String(format: "%.0f MB", metrics.snapshot.memoryMB), subtitle: "\(manager.activeDecoderCount) GPU", icon: "memorychip")
                    metricPill(
                        title: L10n.t("Питание", "Power"),
                        value: manager.powerSnapshot.isOnBattery ? L10n.t("Батарея", "Battery") : L10n.t("От сети", "AC"),
                        subtitle: manager.powerSnapshot.isLowPowerMode ? L10n.t("Энергосбережение", "Low Power") : L10n.t("Обычный", "Normal"),
                        icon: manager.powerSnapshot.isOnBattery ? "battery.75" : "bolt.fill"
                    )
                    metricPill(
                        title: L10n.t("Статус", "Status"),
                        value: manager.isEffectivelyPaused ? L10n.t("Пауза", "Paused") : L10n.t("Активно", "Active"),
                        subtitle: manager.autoPauseReason ?? (manager.isManuallyPaused ? L10n.t("Ручная пауза", "Manual pause") : L10n.t("Плавный цикл", "Looping")),
                        icon: manager.isEffectivelyPaused ? "pause.circle" : "play.circle"
                    )
                }
                .padding(.vertical, 4)

                if metrics.cpuHistory.count >= 2 {
                    CPUHistorySparkline(values: metrics.cpuHistory)
                        .frame(height: 36)
                        .padding(.top, 2)
                }
            }

            Section(L10n.t("Интеграция с macOS, обновления и язык", "macOS Integration, Updates & Language")) {
                Picker(L10n.t("Язык интерфейса", "Interface Language"), selection: $manager.settings.appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in Text(lang.title).tag(lang) }
                }
                Toggle(L10n.t("Полный захват системных обоев (все Spaces)", "Sync static macOS wallpaper (all Spaces)"), isOn: $manager.settings.syncSystemWallpaper)
                Toggle(L10n.t("Возвращать исходные обои при выходе", "Restore original wallpaper on quit"), isOn: $manager.settings.restoreWallpaperOnQuit)
                    .disabled(!manager.settings.syncSystemWallpaper)
                Toggle(L10n.t("Запускать Hikari при входе в систему", "Launch Hikari at login"), isOn: Binding(
                    get: { manager.settings.launchAtLogin },
                    set: { manager.setLaunchAtLogin($0) }
                ))

                if manager.sparkleUpdater.isConfigured {
                    Toggle(L10n.t("Автоматически проверять обновления (Sparkle 2)", "Automatically check for updates (Sparkle 2)"), isOn: Binding(
                        get: { manager.sparkleUpdater.automaticallyChecksForUpdates },
                        set: { manager.sparkleUpdater.automaticallyChecksForUpdates = $0 }
                    ))
                }

                HStack {
                    if manager.settings.syncSystemWallpaper {
                        Button(L10n.t("Восстановить обои macOS сейчас", "Restore macOS wallpaper now")) {
                            manager.restoreOriginalSystemWallpaperNow()
                        }
                        .controlSize(.small)
                    }
                    Button(L10n.t("Показать приветствие", "Show Onboarding")) {
                        onShowOnboarding()
                    }
                    .controlSize(.small)
                    Button(L10n.t("Проверить обновления…", "Check for Updates…")) {
                        if manager.sparkleUpdater.isConfigured {
                            manager.sparkleUpdater.checkForUpdates()
                        } else {
                            showUpdateNotice = true
                        }
                    }
                    .controlSize(.small)
                }
            }

            Section(L10n.t("Профили расположения мониторов", "Monitor Layout Profiles")) {
                Toggle(L10n.t("Автоматически переключать профиль при смене мониторов", "Auto-switch profile when monitors change"), isOn: $manager.settings.autoSwitchMonitorProfiles)
                HStack {
                    Text(L10n.t("Текущая конфигурация: \(manager.connectedScreens.count) экр.", "Current setup: \(manager.connectedScreens.count) display(s)"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.t("Сохранить профиль…", "Save Profile…")) {
                        newProfileName = ""
                        showSaveProfileAlert = true
                    }
                    .controlSize(.small)
                }
                ForEach(manager.settings.monitorProfiles) { profile in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.name).font(.subheadline.weight(.medium))
                            Text(profile.layoutSignature).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button(L10n.t("Применить", "Apply")) {
                            manager.applyMonitorProfile(profile)
                        }
                        .controlSize(.small)
                        Button(role: .destructive) {
                            manager.deleteMonitorProfile(profile)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            Section(L10n.t("Глобальные горячие клавиши", "Global Hotkeys")) {
                ForEach(HotkeyAction.allCases) { action in
                    let binding = manager.settings.binding(for: action)
                    HStack {
                        Toggle(isOn: Binding(
                            get: { binding.enabled },
                            set: { enabled in
                                var b = binding
                                b.enabled = enabled
                                manager.updateHotkey(action: action, binding: b)
                            }
                        )) {
                            Text(action.title)
                        }
                        Spacer()
                        HotkeyRecorderButton(binding: binding) { newBinding in
                            if let conflict = manager.settings.hotkeyConflict(for: newBinding, excluding: action) {
                                hotkeyError = L10n.t(
                                    "Комбинация \(newBinding.displayString) уже занята: «\(conflict.title)»",
                                    "Shortcut \(newBinding.displayString) is already used by \"\(conflict.title)\""
                                )
                            } else {
                                hotkeyError = nil
                                manager.updateHotkey(action: action, binding: newBinding)
                            }
                        }
                        Button {
                            hotkeyError = nil
                            manager.updateHotkey(action: action, binding: action.defaultBinding)
                        } label: {
                            Image(systemName: "arrow.counterclockwise").font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.t("Сбросить по умолчанию", "Reset to default"))
                    }
                }
                if let hotkeyError {
                    Text(hotkeyError).font(.caption).foregroundStyle(.orange)
                }
                Text(L10n.t("Нажмите на комбинацию клавиш, чтобы записать новую (Esc — отмена).", "Click a shortcut badge to record a new combo (Esc to cancel)."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L10n.t("Синхронизация со светлой / тёмной темой macOS", "Light / Dark Appearance Sync")) {
                Toggle(L10n.t("Автоматически менять обои при смене темы", "Switch wallpaper on theme change"), isOn: Binding(
                    get: { manager.settings.themeSync.enabled },
                    set: { newVal in
                        manager.settings.themeSync.enabled = newVal
                        if newVal { manager.applyThemeSyncIfNeeded() }
                    }
                ))
                if manager.settings.themeSync.enabled {
                    Picker(L10n.t("Для светлой темы", "Light mode"), selection: $manager.settings.themeSync.lightModeWallpaperID) {
                        Text(L10n.t("Не выбрано", "None")).tag(Optional<UUID>.none)
                        ForEach(manager.wallpapers) { item in Text(item.name).tag(Optional(item.id)) }
                    }
                    Picker(L10n.t("Для тёмной темы", "Dark mode"), selection: $manager.settings.themeSync.darkModeWallpaperID) {
                        Text(L10n.t("Не выбрано", "None")).tag(Optional<UUID>.none)
                        ForEach(manager.wallpapers) { item in Text(item.name).tag(Optional(item.id)) }
                    }
                }
            }

            Section(L10n.t("Энергосбережение и автопауза", "Energy & Auto-Pause")) {
                Toggle(L10n.t("Пауза в режиме энергосбережения macOS", "Pause on Low Power Mode"), isOn: $manager.settings.pauseOnLowPowerMode)
                Toggle(L10n.t("Пауза при работе от аккумулятора", "Pause on battery power"), isOn: $manager.settings.pauseOnBattery)
                Toggle(L10n.t("Отключать Core Image фильтры на батарее", "Disable Core Image filters on battery"), isOn: $manager.settings.disableEffectsOnBattery)
                Toggle(L10n.t("Пауза при перегреве Mac (Thermal State)", "Pause on serious thermal state"), isOn: $manager.settings.pauseOnThermalState)
                Toggle(L10n.t("Per-display автопауза для перекрытого экрана", "Per-display fullscreen occlusion pause"), isOn: $manager.settings.pauseWhenOccluded)

                Divider()

                let guardBudget = PerformanceGuardService.currentBudget(
                    policy: guardPolicy,
                    isOnBattery: manager.powerSnapshot.isOnBattery,
                    batteryLevelPercent: manager.powerSnapshot.batteryLevelPercent,
                    appCPUUsagePercent: metrics.snapshot.cpuPercent
                )
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.t("Performance Guard (политика)", "Performance Guard policy"))
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Picker("", selection: $guardPolicy) {
                            ForEach(PerformanceGuardPolicy.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 140)
                    }
                    Text(
                        guardBudget.shouldPause
                            ? L10n.t("Рекомендация: пауза (\(guardBudget.reason))", "Recommended: Pause (\(guardBudget.reason))")
                            : L10n.t(
                                "Бюджет: до \(guardBudget.maxFPS) fps • масштаб \(Int(guardBudget.resolutionScale * 100))% • частицы: \(guardBudget.allowParticles ? "вкл" : "выкл")",
                                "Budget: up to \(guardBudget.maxFPS) fps • scale \(Int(guardBudget.resolutionScale * 100))% • particles: \(guardBudget.allowParticles ? "on" : "off")"
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(guardBudget.shouldPause ? .orange : .secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("Приложения-исключения (автопауза при фокусе):", "Excluded apps (auto-pause when active):"))
                        .font(.subheadline.weight(.medium))

                    ForEach(manager.settings.pauseAppBundleIDs, id: \.self) { bid in
                        HStack {
                            Text(bid).font(.caption.monospaced())
                            Spacer()
                            Button {
                                manager.settings.pauseAppBundleIDs.removeAll { $0 == bid }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        Menu(L10n.t("+ Из запущенных…", "+ From running apps…")) {
                            let apps = NSWorkspace.shared.runningApplications
                                .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
                            ForEach(apps, id: \.processIdentifier) { app in
                                if let bid = app.bundleIdentifier {
                                    Button(app.localizedName ?? bid) {
                                        if !manager.settings.pauseAppBundleIDs.contains(bid) {
                                            manager.settings.pauseAppBundleIDs.append(bid)
                                        }
                                    }
                                }
                            }
                        }
                        TextField("com.apple.dt.Xcode", text: $newExcludedBundleID)
                            .textFieldStyle(.roundedBorder).font(.caption)
                        Button(L10n.t("Добавить", "Add")) {
                            let trimmed = newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty && !manager.settings.pauseAppBundleIDs.contains(trimmed) {
                                manager.settings.pauseAppBundleIDs.append(trimmed)
                                newExcludedBundleID = ""
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section(L10n.t("Хранилище, импорт и резервные копии", "Storage, Import & Backups")) {
                Picker(L10n.t("Режим импорта файлов", "Import mode"), selection: $manager.settings.importCopyMode) {
                    ForEach(ImportCopyMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                HStack {
                    Text(L10n.t("Лимит LRU-кэша", "LRU cache limit"))
                    Spacer()
                    Picker("", selection: $manager.settings.maxCacheSizeMB) {
                        Text("128 MB").tag(128)
                        Text("256 MB").tag(256)
                        Text("512 MB").tag(512)
                        Text("1 GB").tag(1024)
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }
                Toggle(L10n.t("iCloud Drive синхронизация конфигов (опционально)", "iCloud Drive config sync (optional)"), isOn: $manager.settings.iCloudSyncEnabled)
                Toggle(L10n.t("Показывать всплывающий HUD при смене обоев", "Show Switch HUD on wallpaper change"), isOn: $manager.settings.showSwitchHUD)
                HStack {
                    if manager.settings.iCloudSyncEnabled {
                        Button(L10n.t("Синхронизировать iCloud сейчас", "Sync iCloud Now")) {
                            manager.syncWithiCloudNow()
                        }
                        .controlSize(.small)
                    }
                    Button(L10n.t("Копировать диагностику (Issue)", "Copy Diagnostics Report")) {
                        let report = DiagnosticsService.buildMarkdownReport(
                            screenCount: manager.connectedScreens.count,
                            activeDecoderCount: manager.activeDecoderCount,
                            wallpaperCount: manager.wallpapers.count,
                            playlistCount: manager.playlists.count,
                            activeRulesCount: manager.activeRuleNames.count,
                            cacheLimitMB: manager.settings.maxCacheSizeMB,
                            isOnBattery: manager.powerSnapshot.isOnBattery,
                            batteryPercent: manager.powerSnapshot.batteryLevelPercent,
                            thermalState: ProcessInfo.processInfo.thermalState,
                            cpuPercent: metrics.snapshot.cpuPercent,
                            memoryMB: metrics.snapshot.memoryMB
                        )
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report, forType: .string)
                        manager.showStatus(L10n.t("Диагностика скопирована в буфер обмена", "Diagnostics copied to clipboard"))
                    }
                    .controlSize(.small)
                }
                HStack {
                    Text(L10n.t("Обоев в библиотеке", "Wallpapers"))
                    Spacer()
                    Text("\(manager.wallpapers.count)").foregroundStyle(.secondary)
                }
                HStack {
                    Text(L10n.t("Занято на диске", "Disk usage"))
                    Spacer()
                    Text(manager.storageSizeText).foregroundStyle(.secondary)
                }
                HStack {
                    Button(L10n.t("Открыть папку в Finder", "Open in Finder")) { manager.openLibraryInFinder() }
                    Button(L10n.t("Очистить кэш", "Clear Cache")) { manager.clearCaches() }
                    Button(L10n.t("Проверить здоровье", "Scan Health")) {
                        let mediaDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                            .appendingPathComponent("Hikari/Wallpapers", isDirectory: true)
                        let report = LibraryIntegrityService.scan(items: manager.wallpapers, mediaDirectory: mediaDir)
                        if report.isHealthy {
                            healthSummary = L10n.t(
                                "Библиотека здорова: \(report.scannedCount) элементов, дубликатов и потерь нет.",
                                "Library healthy: \(report.scannedCount) items, no missing files or duplicates."
                            )
                        } else {
                            healthSummary = L10n.t(
                                "Отсутствует: \(report.missingItemIDs.count) • дубликатов: \(report.duplicateGroups.count) (\(report.formattedReclaimable)) • сирот: \(report.orphanFiles.count)",
                                "Missing: \(report.missingItemIDs.count) • duplicates: \(report.duplicateGroups.count) (\(report.formattedReclaimable)) • orphans: \(report.orphanFiles.count)"
                            )
                        }
                    }
                    Spacer()
                    Button(L10n.t("Экспорт бэкапа…", "Export Backup…")) { manager.exportBackupViaPanel() }
                    Button(L10n.t("Импорт бэкапа…", "Import Backup…")) { manager.importBackupViaPanel() }
                }
                if let healthSummary {
                    Text(healthSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.t("macOS Shortcuts и URL-схема hikari://", "Shortcuts & hikari:// URL Scheme")) {
                Text("hikari://next  •  hikari://pause  •  hikari://resume  •  hikari://shuffle  •  hikari://preset?name=night  •  hikari://clean")
                    .font(.caption.monospaced()).textSelection(.enabled).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.t("Система и энергия", "System & Power"))
        .onAppear { metrics.startMonitoring() }
        .onDisappear { metrics.stopMonitoring() }
        .alert(L10n.t("Сохранить профиль мониторов", "Save Monitor Profile"), isPresented: $showSaveProfileAlert) {
            TextField(L10n.t("Например: Дом 4K / В дороге", "e.g. Home 4K / Laptop"), text: $newProfileName)
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) {}
            Button(L10n.t("Сохранить", "Save")) { manager.saveCurrentMonitorProfile(name: newProfileName) }
        }
        .alert("Hikari 3.5.0", isPresented: $showUpdateNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(L10n.t(
                "Sparkle 2 встроен в Hikari! Чтобы включить автоматические обновления, задайте SPARKLE_FEED_URL (ссылка на appcast.xml) и SPARKLE_PUBLIC_KEY (EdDSA) при сборке через scripts/build-app.sh.",
                "Sparkle 2 is integrated! Set SPARKLE_FEED_URL (your hosted appcast.xml) and SPARKLE_PUBLIC_KEY (EdDSA) when building via scripts/build-app.sh to enable live auto-updates."
            ))
        }
    }

    private func metricPill(title: String, value: String, subtitle: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption).foregroundStyle(Color.accentColor)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Text(value).font(.headline).monospacedDigit()
            Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct CPUHistorySparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let maxVal = max(10.0, values.max() ?? 10.0)
            Path { path in
                for (i, v) in values.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(max(1, values.count - 1))
                    let y = geo.size.height * (1.0 - CGFloat(min(v, maxVal) / maxVal))
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
    }
}
