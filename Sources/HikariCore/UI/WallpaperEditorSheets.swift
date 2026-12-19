import AVFoundation
import CoreImage
import SwiftUI

struct LiveShaderMiniPreview: NSViewRepresentable {
    let config: ShaderWallpaperConfig

    func makeNSView(context: Context) -> MetalShaderWallpaperView {
        MetalShaderWallpaperView(frame: NSRect(x: 0, y: 0, width: 320, height: 150), config: config)
    }

    func updateNSView(_ nsView: MetalShaderWallpaperView, context: Context) {
        nsView.updateConfig(config)
    }
}

struct PerWallpaperOverridesSheet: View {
    @ObservedObject var manager: WallpaperManager
    @State var item: WallpaperItem
    @State private var tagsText: String
    @State private var previewTime: Double
    @State private var useOverrides: Bool
    @State private var customSpeed: Double
    @State private var customMuted: Bool
    @State private var customVolume: Double
    @State private var customScaling: VideoScalingMode
    @State private var customEffects: VisualEffectsSettings
    @State private var shaderConfig: ShaderWallpaperConfig
    @Environment(\.dismiss) private var dismiss

    init(manager: WallpaperManager, item: WallpaperItem) {
        self.manager = manager
        _item = State(initialValue: item)
        _tagsText = State(initialValue: item.tags.joined(separator: ", "))
        _previewTime = State(initialValue: item.previewTimestamp ?? 0.5)
        let ov = item.overrides
        _useOverrides = State(initialValue: ov?.enabled ?? false)
        _customSpeed = State(initialValue: ov?.playbackSpeed ?? manager.settings.playbackSpeed)
        _customMuted = State(initialValue: ov?.isMuted ?? manager.settings.isMuted)
        _customVolume = State(initialValue: ov?.volume ?? manager.settings.volume)
        _customScaling = State(initialValue: ov?.scalingMode ?? manager.settings.scalingMode)
        _customEffects = State(initialValue: ov?.effects ?? manager.settings.effects)
        _shaderConfig = State(initialValue: item.shaderConfig ?? ShaderWallpaperConfig())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.t("Параметры: \(item.name)", "Settings: \(item.name)"))
                    .font(.headline)
                Spacer()
                Button(L10n.t("Закрыть", "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            Form {
                Section(L10n.t("Метаданные и теги", "Metadata & Tags")) {
                    TextField(L10n.t("Название", "Name"), text: $item.name)
                    TextField(L10n.t("Теги (через запятую)", "Tags (comma-separated)"), text: $tagsText)
                    if item.kind == .video, let duration = item.duration, duration > 0.5 {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(L10n.t("Кадр обложки / Mission Control", "Cover / Mission Control frame"))
                                Spacer()
                                Text(String(format: L10n.t("%.1f сек", "%.1f s"), previewTime))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $previewTime, in: 0...max(0.5, duration - 0.1), step: 0.2)
                        }
                    }
                }

                if item.kind == .shader {
                    Section(L10n.t("Настройки Metal-шейдера", "Metal Shader Settings")) {
                        LiveShaderMiniPreview(config: shaderConfig)
                            .frame(height: 130)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))

                        Picker(L10n.t("Тип шейдера", "Shader type"), selection: $shaderConfig.shaderType) {
                            ForEach(ShaderPresetType.allCases) { type in
                                Text(type.title).tag(type)
                            }
                        }
                        HStack {
                            Text(L10n.t("Скорость анимации", "Animation speed"))
                            Slider(value: $shaderConfig.speed, in: 0.2...2.5, step: 0.05)
                            Text(String(format: "%.2f×", shaderConfig.speed))
                                .monospacedDigit()
                                .frame(width: 44, alignment: .trailing)
                        }
                        HStack(spacing: 16) {
                            ColorPicker(L10n.t("Фон", "Primary"), selection: Binding(
                                get: { Color.fromHex(shaderConfig.primaryHex) },
                                set: { shaderConfig.primaryHex = NSColor($0).hexString }
                            ))
                            ColorPicker(L10n.t("Основной", "Secondary"), selection: Binding(
                                get: { Color.fromHex(shaderConfig.secondaryHex) },
                                set: { shaderConfig.secondaryHex = NSColor($0).hexString }
                            ))
                            ColorPicker(L10n.t("Акцент", "Accent"), selection: Binding(
                                get: { Color.fromHex(shaderConfig.accentHex) },
                                set: { shaderConfig.accentHex = NSColor($0).hexString }
                            ))
                        }
                    }
                }

                Section(L10n.t("Индивидуальный профиль (Overrides)", "Per-Wallpaper Overrides")) {
                    Toggle(L10n.t("Переопределять глобальные настройки", "Override global settings"), isOn: $useOverrides)
                    if useOverrides {
                        Picker(L10n.t("Масштаб", "Scaling"), selection: $customScaling) {
                            ForEach(VideoScalingMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        HStack {
                            Text(L10n.t("Скорость", "Speed"))
                            Slider(value: $customSpeed, in: 0.25...2.0, step: 0.05)
                            Text(String(format: "%.2f×", customSpeed)).monospacedDigit().frame(width: 44)
                        }
                        Toggle(L10n.t("Без звука", "Mute"), isOn: $customMuted)
                        if !customMuted {
                            HStack {
                                Text(L10n.t("Громкость", "Volume"))
                                Slider(value: $customVolume, in: 0...1, step: 0.05)
                                Text("\(Int((customVolume * 100).rounded()))%").monospacedDigit().frame(width: 44)
                            }
                        }
                        HStack {
                            Text(L10n.t("Затемнение", "Dimming"))
                            Slider(value: $customEffects.dimmingOpacity, in: 0...0.7, step: 0.05)
                            Text("\(Int((customEffects.dimmingOpacity * 100).rounded()))%").monospacedDigit().frame(width: 44)
                        }
                        HStack {
                            Text("Blur")
                            Slider(value: $customEffects.blurRadius, in: 0...20, step: 1)
                            Text("\(Int(customEffects.blurRadius.rounded())) px").monospacedDigit().frame(width: 44)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if item.kind != .shader && !item.isMissingOnDisk {
                    Button(L10n.t("Экспорт .hikaripack…", "Export .hikaripack…")) {
                        manager.exportWallpaperPackViaPanel(item)
                    }
                }
                Spacer()
                Button(L10n.t("Отмена", "Cancel")) { dismiss() }
                Button(L10n.t("Сохранить", "Save")) {
                    var updated = item
                    updated.tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    updated.previewTimestamp = previewTime
                    if item.kind == .shader {
                        updated.shaderConfig = shaderConfig
                    }
                    if useOverrides {
                        updated.overrides = WallpaperOverrides(
                            enabled: true,
                            playbackSpeed: customSpeed,
                            isMuted: customMuted,
                            volume: customVolume,
                            scalingMode: customScaling,
                            effects: customEffects
                        )
                    } else {
                        updated.overrides = nil
                    }
                    manager.updateWallpaper(updated)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
        }
        .frame(width: 500, height: 590)
    }
}

struct VideoTrimmerSheet: View {
    @ObservedObject var manager: WallpaperManager
    let item: WallpaperItem
    @State private var startSec: Double = 0
    @State private var endSec: Double
    @State private var crossfadeSec: Double = 1.0
    @State private var optimizeHEVC: Bool = true
    @State private var isExporting: Bool = false
    @State private var errorMessage: String? = nil
    @State private var previewPlayer: AVPlayer?
    @State private var filmstrip: [NSImage] = []
    @State private var seamObserver: Any?
    @State private var isPreviewingSeam: Bool = false
    @Environment(\.dismiss) private var dismiss

    private var maxDuration: Double {
        max(1.0, item.duration ?? 30.0)
    }

    init(manager: WallpaperManager, item: WallpaperItem) {
        self.manager = manager
        self.item = item
        _endSec = State(initialValue: max(1.0, item.duration ?? 30.0))
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Обрезка и Seamless Loop 2.0", "Trim & Seamless Loop 2.0"))
                        .font(.headline)
                    Text(item.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("Закрыть", "Close")) { dismiss() }
                    .disabled(isExporting)
            }

            // Live scrub preview
            ZStack {
                if let player = previewPlayer {
                    AVPlayerHoverSurface(player: player)
                } else if let thumb = manager.thumbnailService.thumbnail(for: item) {
                    Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Color.black.opacity(0.4)
                }
            }
            .frame(height: 170)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            // Filmstrip timeline with selected range overlay
            if !filmstrip.isEmpty {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        HStack(spacing: 0) {
                            ForEach(Array(filmstrip.enumerated()), id: \.offset) { _, frame in
                                Image(nsImage: frame)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: geo.size.width / CGFloat(filmstrip.count), height: 40)
                                    .clipped()
                            }
                        }
                        let startX = geo.size.width * CGFloat(startSec / maxDuration)
                        let endX = geo.size.width * CGFloat(endSec / maxDuration)
                        Rectangle()
                            .fill(Color.black.opacity(0.55))
                            .frame(width: max(0, startX), height: 40)
                        Rectangle()
                            .fill(Color.black.opacity(0.55))
                            .frame(width: max(0, geo.size.width - endX), height: 40)
                            .offset(x: endX)
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .frame(width: max(4, endX - startX), height: 40)
                            .offset(x: startX)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .frame(height: 40)
            }

            Form {
                HStack {
                    Text(L10n.t("Начало", "Start"))
                    Slider(value: $startSec, in: 0...max(0.5, endSec - 0.5), step: 0.1) { _ in
                        seekPreview(to: startSec)
                    }
                    Text(String(format: "%.1fs", startSec)).monospacedDigit().frame(width: 48)
                }
                HStack {
                    Text(L10n.t("Конец", "End"))
                    Slider(value: $endSec, in: min(maxDuration, startSec + 0.5)...maxDuration, step: 0.1) { _ in
                        seekPreview(to: endSec)
                    }
                    Text(String(format: "%.1fs", endSec)).monospacedDigit().frame(width: 48)
                }
                HStack {
                    Text(L10n.t("Кроссфейд стыка петли", "Loop crossfade"))
                    Slider(value: $crossfadeSec, in: 0...3.0, step: 0.25)
                    Text(crossfadeSec < 0.25 ? L10n.t("Выкл", "Off") : String(format: "%.2fs", crossfadeSec))
                        .monospacedDigit()
                        .frame(width: 48)
                }
                Toggle(L10n.t("Оптимизировать в аппаратный HEVC", "Optimize to hardware HEVC"), isOn: $optimizeHEVC)
            }
            .formStyle(.grouped)
            .frame(height: 185)

            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }

            HStack {
                if isExporting {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("Экспорт копии…", "Exporting copy…"))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Button {
                        toggleSeamPreview()
                    } label: {
                        Label(
                            isPreviewingSeam ? L10n.t("Стоп стыка", "Stop Seam") : L10n.t("Проверить стык", "Preview Seam"),
                            systemImage: isPreviewingSeam ? "stop.circle" : "repeat.circle"
                        )
                    }
                    .controlSize(.small)
                    .disabled(previewPlayer == nil || endSec - startSec < 1.0)
                }
                Spacer()
                Button(L10n.t("Отмена", "Cancel")) { dismiss() }.disabled(isExporting)
                Button(L10n.t("Создать копию", "Export Copy")) {
                    isExporting = true
                    errorMessage = nil
                    Task {
                        do {
                            _ = try await manager.exportTrimmedCopy(
                                from: item, start: startSec, end: endSec, crossfade: crossfadeSec, optimizeHEVC: optimizeHEVC
                            )
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                            isExporting = false
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting || endSec - startSec < 0.5)
            }
        }
        .padding(18)
        .frame(width: 520)
        .onAppear {
            if let url = manager.storage.videoURL(for: item) {
                let p = AVPlayer(url: url)
                p.isMuted = true
                previewPlayer = p
                loadFilmstrip(from: url)
            }
        }
        .onDisappear {
            stopSeamPreview()
            previewPlayer?.pause()
            previewPlayer = nil
        }
    }

    private func toggleSeamPreview() {
        guard let player = previewPlayer else { return }
        if isPreviewingSeam {
            stopSeamPreview()
            return
        }
        isPreviewingSeam = true
        let leadIn = max(startSec, endSec - 2.0)
        player.seek(to: CMTime(seconds: leadIn, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        let endTime = CMTime(seconds: endSec, preferredTimescale: 600)
        seamObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: endTime)], queue: .main) { [weak player] in
            Task { @MainActor in
                player?.seek(to: CMTime(seconds: startSec, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                player?.play()
            }
        }
    }

    private func stopSeamPreview() {
        if let obs = seamObserver, let player = previewPlayer {
            player.removeTimeObserver(obs)
        }
        seamObserver = nil
        isPreviewingSeam = false
        previewPlayer?.pause()
    }

    private func seekPreview(to seconds: Double) {
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        previewPlayer?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func loadFilmstrip(from url: URL) {
        let duration = maxDuration
        Task.detached(priority: .utility) {
            let asset = AVURLAsset(url: url)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 140, height: 80)
            var frames: [NSImage] = []
            let count = 10
            for i in 0..<count {
                let t = CMTime(seconds: duration * Double(i) / Double(count), preferredTimescale: 600)
                if let cg = try? gen.copyCGImage(at: t, actualTime: nil) {
                    frames.append(NSImage(cgImage: cg, size: CGSize(width: 70, height: 40)))
                }
            }
            let resultFrames = frames
            await MainActor.run {
                self.filmstrip = resultFrames
            }
        }
    }
}

struct AddWebWallpaperSheet: View {
    @ObservedObject var manager: WallpaperManager
    @State private var name = ""
    @State private var urlString = "https://"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("Добавить Web / HTML5 обои", "Add Web / HTML5 Wallpaper"))
                .font(.headline)
            Text(L10n.t("Поддерживаются URL или локальные HTML5/Three.js страницы (через кнопку «Добавить»).", "Supports URLs or local HTML5/Three.js files (via Add button)."))
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(L10n.t("Название", "Name"), text: $name)
                .textFieldStyle(.roundedBorder)
            TextField("https://example.com/scene.html", text: $urlString)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(L10n.t("Отмена", "Cancel")) { dismiss() }
                Button(L10n.t("Добавить", "Add")) {
                    manager.addWebWallpaper(name: name, urlString: urlString)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(urlString.trimmingCharacters(in: .whitespacesAndNewlines).count < 8)
            }
        }
        .padding(18)
        .frame(width: 420)
    }
}
