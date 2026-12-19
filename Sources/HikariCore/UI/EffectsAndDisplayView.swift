import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

private struct LiveVideoPreviewSurface: NSViewRepresentable {
    let url: URL
    let speed: Double

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        let item = AVPlayerItem(url: url)
        let looper = AVPlayerLooper(player: player, templateItem: item)
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        context.coordinator.player = player
        context.coordinator.looper = looper
        context.coordinator.layer = layer
        context.coordinator.loadedURL = url
        player.playImmediately(atRate: Float(speed))
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.layer?.frame = nsView.bounds
        if context.coordinator.loadedURL != url {
            context.coordinator.looper?.disableLooping()
            context.coordinator.player?.removeAllItems()
            let item = AVPlayerItem(url: url)
            if let player = context.coordinator.player {
                context.coordinator.looper = AVPlayerLooper(player: player, templateItem: item)
                player.playImmediately(atRate: Float(speed))
            }
            context.coordinator.loadedURL = url
        } else if let player = context.coordinator.player, abs(Double(player.rate) - speed) > 0.05 {
            player.playImmediately(atRate: Float(speed))
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.looper?.disableLooping()
        coordinator.player?.removeAllItems()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var layer: AVPlayerLayer?
        var loadedURL: URL?
    }
}

struct EffectsAndDisplayView: View {
    @ObservedObject var manager: WallpaperManager
    @State private var enableSplitCompare = false
    @State private var splitPosition: CGFloat = 0.5
    @State private var liveAnimatedPreview = false
    @State private var selectedScreenID: String?
    @State private var showingSavePresetAlert = false
    @State private var newPresetName = ""

    private var builtInPresets: [(String, String, String, VisualEffectsSettings)] {
        [
            (L10n.t("Оригинал", "Original"), L10n.t("0% доп. GPU", "0% extra GPU"), "sparkles", .original),
            (L10n.t("Фокус", "Focus"), L10n.t("Мягкий Blur", "Soft Blur"), "eye", .calmFocus),
            (L10n.t("Ночной", "Night"), L10n.t("Комфорт глазам", "Eye Comfort"), "moon.stars", .nightMode),
            (L10n.t("Кино", "Cinema"), L10n.t("Сочные цвета", "Vivid Colors"), "film", .vividCinema),
            (L10n.t("Ретро", "Retro"), L10n.t("Тёплая плёнка", "Warm Film"), "camera.filters", .retroWarm)
        ]
    }

    var body: some View {
        Form {
            Section {
                livePreviewCard
            } header: {
                HStack(spacing: 10) {
                    Text(L10n.t("Интерактивный Live Preview 2.0", "Interactive Live Preview 2.0"))
                    Spacer()
                    Toggle(L10n.t("Живой рендер", "Live"), isOn: $liveAnimatedPreview)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    Button {
                        enableSplitCompare.toggle()
                    } label: {
                        Label(
                            enableSplitCompare ? L10n.t("Скрыть шторку", "Hide Split") : L10n.t("До / После", "Before / After"),
                            systemImage: "slider.horizontal.below.rectangle"
                        )
                        .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 10)], spacing: 10) {
                    ForEach(builtInPresets, id: \.0) { name, subtitle, icon, preset in
                        presetButton(name: name, subtitle: subtitle, icon: icon, preset: preset, deletable: nil)
                    }
                    ForEach(manager.settings.customPresets) { custom in
                        presetButton(name: custom.name, subtitle: L10n.t("Пользовательский", "Custom"), icon: "slider.horizontal.3", preset: custom.effects, deletable: custom)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                HStack {
                    Text(L10n.t("Пресеты эффектов", "Effects Presets"))
                    Spacer()
                    Button(L10n.t("+ Сохранить текущий", "+ Save Current")) {
                        newPresetName = ""
                        showingSavePresetAlert = true
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    Text(manager.settings.effects.needsCoreImageFilters ? L10n.t("Core Image активен", "Core Image Active") : L10n.t("0% доп. GPU", "0% extra GPU"))
                        .font(.caption2)
                        .foregroundStyle(manager.settings.effects.needsCoreImageFilters ? .orange : .green)
                }
            }

            Section {
                effectSlider(title: L10n.t("Затемнение", "Dimming"), value: $manager.settings.effects.dimmingOpacity, range: 0...0.7, step: 0.02, display: "\(Int((manager.settings.effects.dimmingOpacity * 100).rounded()))%")
                effectSlider(title: L10n.t("Размытие (Blur)", "Blur"), value: $manager.settings.effects.blurRadius, range: 0...20, step: 1, display: "\(Int(manager.settings.effects.blurRadius.rounded())) px")
                effectSlider(title: L10n.t("Насыщенность", "Saturation"), value: $manager.settings.effects.saturation, range: 0...2.0, step: 0.05, display: "\(Int((manager.settings.effects.saturation * 100).rounded()))%")
                effectSlider(title: L10n.t("Яркость", "Brightness"), value: $manager.settings.effects.brightness, range: -0.4...0.4, step: 0.02, display: String(format: "%+.0f%%", manager.settings.effects.brightness * 100))
                effectSlider(title: L10n.t("Контраст", "Contrast"), value: $manager.settings.effects.contrast, range: 0.5...1.5, step: 0.05, display: "\(Int((manager.settings.effects.contrast * 100).rounded()))%")
                effectSlider(title: L10n.t("Виньетка", "Vignette"), value: $manager.settings.effects.vignette, range: 0...2.0, step: 0.05, display: String(format: "%.2f", manager.settings.effects.vignette))
                effectSlider(title: L10n.t("Теплота (температура)", "Temperature"), value: $manager.settings.effects.temperature, range: 3500...9500, step: 100, display: "\(Int(manager.settings.effects.temperature.rounded())) K")
                effectSlider(title: L10n.t("Оттенок (Hue)", "Hue Shift"), value: $manager.settings.effects.hue, range: -3.14...3.14, step: 0.05, display: String(format: "%.0f°", manager.settings.effects.hue * 180 / .pi))
                HStack {
                    Text(L10n.t("Цветовой оверлей (Tint)", "Tint Overlay"))
                    Spacer()
                    ColorPicker("", selection: Binding(
                        get: { Color.fromHex(manager.settings.effects.tintHex) },
                        set: { manager.settings.effects.tintHex = NSColor($0).hexString }
                    ))
                    .labelsHidden()
                    Slider(value: $manager.settings.effects.tintOpacity, in: 0...0.45, step: 0.01)
                        .frame(width: 140)
                    Text("\(Int((manager.settings.effects.tintOpacity * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
                HStack {
                    Text(L10n.t("3D LUT (.cube)", "3D LUT (.cube)"))
                    Spacer()
                    if let path = manager.settings.effects.lutFilePath, !path.isEmpty {
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Button {
                            manager.settings.effects.lutFilePath = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Button(L10n.t("Выбрать…", "Choose…")) {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .data]
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            manager.settings.effects.lutFilePath = url.path
                        }
                    }
                    .controlSize(.small)
                }
            } header: {
                HStack {
                    Text(L10n.t("Тонкая настройка изображения", "Fine Image Adjustments"))
                    Spacer()
                    if !manager.settings.effects.isDefault {
                        Button(L10n.t("Сбросить всё", "Reset All")) {
                            manager.resetVisualEffects()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
            }

            Section(L10n.t("Переходы при смене обоев", "Transitions")) {
                Picker(L10n.t("Стиль перехода", "Transition style"), selection: $manager.settings.transitionStyle) {
                    ForEach(TransitionStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                effectSlider(
                    title: L10n.t("Длительность перехода", "Transition duration"),
                    value: $manager.settings.transitionDuration,
                    range: 0.2...2.0,
                    step: 0.05,
                    display: String(format: L10n.t("%.2f с", "%.2f s"), manager.settings.transitionDuration)
                )
            }

            Section(L10n.t("Оверлей часов и даты на рабочем столе", "Desktop Clock Overlay")) {
                Toggle(L10n.t("Показывать часы поверх обоев", "Show clock overlay"), isOn: $manager.settings.clockOverlay.enabled)
                if manager.settings.clockOverlay.enabled {
                    Picker(L10n.t("Стиль шрифта", "Style"), selection: $manager.settings.clockOverlay.style) {
                        ForEach(ClockStyle.allCases) { s in Text(s.title).tag(s) }
                    }
                    Picker(L10n.t("Позиция", "Position"), selection: $manager.settings.clockOverlay.position) {
                        ForEach(OverlayPosition.allCases) { p in Text(p.title).tag(p) }
                    }
                    effectSlider(title: L10n.t("Размер шрифта", "Font size"), value: $manager.settings.clockOverlay.fontSize, range: 36...140, step: 2, display: "\(Int(manager.settings.clockOverlay.fontSize)) pt")
                    effectSlider(title: L10n.t("Прозрачность", "Opacity"), value: $manager.settings.clockOverlay.opacity, range: 0.2...1.0, step: 0.05, display: "\(Int((manager.settings.clockOverlay.opacity * 100).rounded()))%")
                    Toggle(L10n.t("Показывать дату", "Show date"), isOn: $manager.settings.clockOverlay.showDate)
                    Toggle(L10n.t("Показывать секунды", "Show seconds"), isOn: $manager.settings.clockOverlay.showSeconds)
                    Toggle(L10n.t("Автоконтраст по тону обоев", "Auto contrast"), isOn: $manager.settings.clockOverlay.autoContrast)
                }
                Divider()
                Toggle(L10n.t("Мини-виджет: системные метрики (CPU / RAM)", "Desktop widget: CPU / RAM metrics"), isOn: $manager.settings.desktopWidgets.showSystemMetrics)
                Toggle(L10n.t("Мини-виджет: погода (Open-Meteo)", "Desktop widget: Weather (Open-Meteo)"), isOn: $manager.settings.desktopWidgets.showWeather)
                Toggle(L10n.t("Мини-виджет: текущий трек (Music / Spotify)", "Desktop widget: Now Playing"), isOn: $manager.settings.desktopWidgets.showNowPlaying)
                if manager.settings.desktopWidgets.hasAnyEnabled {
                    Picker(L10n.t("Позиция виджетов", "Widgets position"), selection: $manager.settings.desktopWidgets.position) {
                        ForEach(OverlayPosition.allCases) { p in Text(p.title).tag(p) }
                    }
                }
            }

            Section(L10n.t("Интерактив (частицы, параллакс и звук)", "Interactivity (Particles, Parallax & Audio)")) {
                Picker(L10n.t("Атмосферные частицы", "Atmospheric particles"), selection: $manager.settings.particles.style) {
                    ForEach(AtmosphericParticleStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                if manager.settings.particles.style != .none {
                    effectSlider(title: L10n.t("Плотность частиц", "Particle density"), value: $manager.settings.particles.intensity, range: 0.1...1.0, step: 0.05, display: "\(Int((manager.settings.particles.intensity * 100).rounded()))%")
                    effectSlider(title: L10n.t("Скорость частиц", "Particle speed"), value: $manager.settings.particles.speed, range: 0.3...2.0, step: 0.1, display: String(format: "%.1f×", manager.settings.particles.speed))
                }

                Divider()

                Picker(L10n.t("FPS шейдеров от сети", "Shader FPS (AC power)"), selection: $manager.settings.shaderFPSOnAC) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                    Text("120 fps").tag(120)
                }
                Picker(L10n.t("FPS шейдеров на батарее", "Shader FPS (Battery)"), selection: $manager.settings.shaderFPSOnBattery) {
                    Text("24 fps").tag(24)
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }

                Divider()

                Toggle(L10n.t("Мягкий параллакс от курсора мыши", "Cursor parallax effect"), isOn: $manager.settings.parallaxEnabled)
                if manager.settings.parallaxEnabled {
                    effectSlider(title: L10n.t("Интенсивность параллакса", "Parallax intensity"), value: $manager.settings.parallaxIntensity, range: 0.1...1.0, step: 0.05, display: "\(Int((manager.settings.parallaxIntensity * 100).rounded()))%")
                }
                Toggle(L10n.t("Аудио-визуализатор в такт звуку", "Audio visualizer"), isOn: $manager.settings.audioVisualizer.enabled)
                if manager.settings.audioVisualizer.enabled {
                    Picker(L10n.t("Источник аудио", "Audio source"), selection: $manager.settings.audioVisualizer.source) {
                        ForEach(AudioCaptureSource.allCases) { s in Text(s.title).tag(s) }
                    }
                    Picker(L10n.t("Стиль визуализатора", "Visualizer style"), selection: $manager.settings.audioVisualizer.style) {
                        ForEach(AudioVisualizerStyle.allCases) { s in Text(s.title).tag(s) }
                    }
                    effectSlider(title: L10n.t("Чувствительность", "Sensitivity"), value: $manager.settings.audioVisualizer.sensitivity, range: 0.3...2.5, step: 0.1, display: String(format: "%.1f×", manager.settings.audioVisualizer.sensitivity))
                    Toggle(L10n.t("Адаптивный цвет от обоев", "Adaptive wallpaper color"), isOn: $manager.settings.audioVisualizer.useAdaptiveColor)
                }
            }

            Section(L10n.t("Экран и масштабирование", "Display & Scaling")) {
                DisplayArrangementMapView(manager: manager, selectedScreenID: $selectedScreenID, height: 138)
                    .padding(.vertical, 4)

                Picker(L10n.t("Масштабирование видео", "Video scaling"), selection: $manager.settings.scalingMode) {
                    ForEach(VideoScalingMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Text(manager.settings.scalingMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker(L10n.t("Режим нескольких экранов", "Multi-display mode"), selection: $manager.settings.displayMode) {
                    ForEach(DisplayAssignmentMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }

            Section(L10n.t("Скорость и звук", "Speed & Audio")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.t("Скорость воспроизведения", "Playback speed"))
                        Spacer()
                        Text(String(format: "%.2f×", manager.settings.playbackSpeed))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        if abs(manager.settings.playbackSpeed - 1.0) > 0.01 {
                            Button("1.0×") { manager.settings.playbackSpeed = 1.0 }
                                .buttonStyle(.borderless)
                                .font(.caption)
                        }
                    }
                    Slider(value: $manager.settings.playbackSpeed, in: 0.25...2.0, step: 0.05)
                }

                Toggle(L10n.t("Отключить звук", "Mute"), isOn: $manager.settings.isMuted)
                if !manager.settings.isMuted {
                    HStack {
                        Text(L10n.t("Громкость", "Volume"))
                        Slider(value: $manager.settings.volume, in: 0...1, step: 0.05)
                        Text("\(Int((manager.settings.volume * 100).rounded()))%")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.t("Эффекты и экран", "Effects & Display"))
        .alert(L10n.t("Сохранить пресет", "Save Preset"), isPresented: $showingSavePresetAlert) {
            TextField(L10n.t("Название пресета", "Preset name"), text: $newPresetName)
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) {}
            Button(L10n.t("Сохранить", "Save")) {
                manager.saveCustomPreset(name: newPresetName)
            }
        }
    }

    private var livePreviewCard: some View {
        let active = manager.activeWallpaper
        let thumb = active.flatMap { manager.thumbnailService.thumbnail(for: $0) }
        let fx = manager.settings.effects
        let tempShift = (fx.temperature - 6500.0) / 3000.0 // -1 warm ... +1 cool

        return GeometryReader { geo in
            ZStack {
                // Processed layer ("After")
                previewMedia(active: active, thumb: thumb, fx: fx, tempShift: tempShift)

                if manager.settings.clockOverlay.enabled {
                    DesktopClockOverlayView(
                        settings: ClockOverlaySettings(
                            enabled: true,
                            style: manager.settings.clockOverlay.style,
                            position: manager.settings.clockOverlay.position,
                            fontSize: manager.settings.clockOverlay.fontSize * 0.42,
                            opacity: manager.settings.clockOverlay.opacity,
                            showDate: manager.settings.clockOverlay.showDate,
                            showSeconds: manager.settings.clockOverlay.showSeconds,
                            use24Hour: manager.settings.clockOverlay.use24Hour,
                            autoContrast: manager.settings.clockOverlay.autoContrast,
                            textHex: manager.settings.clockOverlay.textHex
                        ),
                        isDarkWallpaper: active?.isDarkTone ?? true,
                        isPaused: true
                    )
                }

                // Split-screen "Before" mask overlay
                if enableSplitCompare {
                    previewMedia(active: active, thumb: thumb, fx: .original, tempShift: 0)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle().frame(width: max(0, geo.size.width * splitPosition))
                                Spacer(minLength: 0)
                            }
                        )

                    // Draggable handle line
                    let handleX = max(12, min(geo.size.width - 12, geo.size.width * splitPosition))
                    ZStack {
                        Rectangle().fill(Color.white.opacity(0.9)).frame(width: 2)
                        Circle()
                            .fill(.ultraThinMaterial)
                            .frame(width: 24, height: 24)
                            .overlay(Image(systemName: "arrow.left.and.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                    }
                    .position(x: handleX, y: geo.size.height * 0.5)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                splitPosition = max(0.05, min(0.95, value.location.x / max(1, geo.size.width)))
                            }
                    )

                    HStack {
                        Text(L10n.t("ДО", "BEFORE"))
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.55), in: Capsule())
                            .foregroundStyle(.white)
                        Spacer()
                        Text(L10n.t("ПОСЛЕ", "AFTER"))
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.55), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .padding(10)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }

                // Mockup macOS Menu Bar + Dock
                VStack {
                    HStack(spacing: 8) {
                        Circle().fill(.white.opacity(0.65)).frame(width: 6, height: 6)
                        Text("Finder  File  Edit").font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Text("9:41").font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 16)
                    .background(.black.opacity(0.32))
                    Spacer()
                    HStack(spacing: 6) {
                        ForEach(0..<6, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(.white.opacity(0.55))
                                .frame(width: 14, height: 14)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 6)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(height: 205)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
    }

    @ViewBuilder
    private func previewMedia(active: WallpaperItem?, thumb: NSImage?, fx: VisualEffectsSettings, tempShift: Double) -> some View {
        ZStack {
            if liveAnimatedPreview, let active, active.kind == .shader {
                LiveShaderMiniPreview(config: active.shaderConfig ?? ShaderWallpaperConfig())
            } else if liveAnimatedPreview, let active, active.kind == .video, let url = manager.storage.videoURL(for: active) {
                LiveVideoPreviewSurface(url: url, speed: manager.settings.playbackSpeed)
                    .blur(radius: fx.blurRadius * 0.65)
                    .saturation(fx.saturation)
                    .brightness(fx.brightness)
                    .contrast(fx.contrast)
                    .hueRotation(.radians(fx.hue))
            } else if let thumb {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: fx.blurRadius * 0.65)
                    .saturation(fx.saturation)
                    .brightness(fx.brightness)
                    .contrast(fx.contrast)
                    .hueRotation(.radians(fx.hue))
            } else {
                Color.black.opacity(0.6)
            }

            // Approximate Core Image temperature warmth/coolness in SwiftUI live preview
            if abs(tempShift) > 0.03 {
                (tempShift < 0 ? Color.orange : Color.cyan)
                    .opacity(min(0.24, abs(tempShift) * 0.22))
                    .blendMode(.softLight)
            }
            if fx.tintOpacity > 0.005 {
                Color.fromHex(fx.tintHex).opacity(fx.tintOpacity)
            }
            if fx.vignette > 0.02 {
                RadialGradient(
                    colors: [.clear, .black.opacity(min(0.8, fx.vignette * 0.42))],
                    center: .center,
                    startRadius: 50,
                    endRadius: 260
                )
            }
            if fx.dimmingOpacity > 0.005 {
                Color.black.opacity(fx.dimmingOpacity)
            }
        }
    }

    private func presetButton(name: String, subtitle: String, icon: String, preset: VisualEffectsSettings, deletable: CustomEffectsPreset?) -> some View {
        let isSelected = manager.settings.effects == preset
        return Button {
            manager.applyEffectsPreset(preset, name: name)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let deletable {
                Button(L10n.t("Удалить пресет", "Delete Preset"), role: .destructive) {
                    manager.deleteCustomPreset(deletable)
                }
            }
        }
    }

    private func effectSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, display: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(display).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
    }
}
