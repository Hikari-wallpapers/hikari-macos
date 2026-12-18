import AppKit
import SwiftUI

public struct MenuBarPopoverView: View {
    @ObservedObject var manager: WallpaperManager
    let onOpenMain: () -> Void
    let onQuit: () -> Void

    public init(manager: WallpaperManager, onOpenMain: @escaping () -> Void, onQuit: @escaping () -> Void) {
        self.manager = manager
        self.onOpenMain = onOpenMain
        self.onQuit = onQuit
    }

    private var favorites: [WallpaperItem] {
        Array(manager.wallpapers.filter(\.isFavorite).prefix(6))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Active cover header
            ZStack(alignment: .bottomLeading) {
                if let active = manager.activeWallpaper,
                   let thumb = manager.thumbnailService.thumbnail(for: active) {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 286, height: 112)
                        .clipped()
                } else {
                    LinearGradient(colors: [.indigo.opacity(0.65), .black.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(width: 286, height: 112)
                }

                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(manager.isEffectivelyPaused ? Color.orange : Color.green)
                                .frame(width: 7, height: 7)
                            Text(manager.activeWallpaper?.name ?? "Hikari")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        if let reason = manager.autoPauseReason, manager.isAutoPaused {
                            Text(reason)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        } else if let pl = manager.activePlaylist {
                            Text("\(pl.name) • \(pl.formattedInterval)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.8))
                        } else {
                            Text("\(manager.activeDecoderCount) GPU • \(manager.powerSnapshot.isOnBattery ? L10n.t("Батарея", "Battery") : L10n.t("От сети", "AC"))")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    Spacer()
                }
                .padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))

            // Transport controls
            HStack(spacing: 6) {
                Button {
                    manager.togglePlayPause()
                } label: {
                    Image(systemName: manager.isManuallyPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("\(HotkeyAction.togglePlayPause.title) (\(manager.settings.binding(for: .togglePlayPause).displayString))")

                Button { manager.nextWallpaper() } label: {
                    Image(systemName: "forward.end.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(manager.wallpapers.count < 2)
                .help("\(HotkeyAction.nextWallpaper.title) (\(manager.settings.binding(for: .nextWallpaper).displayString))")

                Button { manager.shuffleOnce() } label: {
                    Image(systemName: "shuffle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(manager.wallpapers.count < 2)
                .help("\(HotkeyAction.shuffleWallpaper.title) (\(manager.settings.binding(for: .shuffleWallpaper).displayString))")

                Button { manager.toggleMute() } label: {
                    Image(systemName: manager.settings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("\(HotkeyAction.toggleMute.title) (\(manager.settings.binding(for: .toggleMute).displayString))")

                Button { manager.toggleCleanDesktop() } label: {
                    Image(systemName: "rectangle.dashed")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("\(HotkeyAction.toggleCleanDesktop.title) (\(manager.settings.binding(for: .toggleCleanDesktop).displayString))")
            }

            // Quick sliders
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "sun.min.fill").font(.caption2).foregroundStyle(.secondary).frame(width: 14)
                    Slider(value: $manager.settings.effects.dimmingOpacity, in: 0...0.7, step: 0.02)
                    Text("\(Int((manager.settings.effects.dimmingOpacity * 100).rounded()))%")
                        .font(.caption2).monospacedDigit().foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                }
                if !manager.settings.isMuted {
                    HStack(spacing: 8) {
                        Image(systemName: "speaker.wave.2.fill").font(.caption2).foregroundStyle(.secondary).frame(width: 14)
                        Slider(value: $manager.settings.volume, in: 0...1, step: 0.05)
                        Text("\(Int((manager.settings.volume * 100).rounded()))%")
                            .font(.caption2).monospacedDigit().foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                    }
                }
            }

            // Quick presets
            HStack(spacing: 5) {
                quickPreset(L10n.t("Ориг.", "Orig."), .original)
                quickPreset(L10n.t("Фокус", "Focus"), .calmFocus)
                quickPreset(L10n.t("Ночь", "Night"), .nightMode)
                quickPreset(L10n.t("Кино", "Cinema"), .vividCinema)
            }

            // Favorites strip
            if !favorites.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t("Избранное", "Favorites"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(favorites) { item in
                                let isActive = manager.activeWallpaper?.id == item.id
                                Button {
                                    manager.selectWallpaper(item)
                                } label: {
                                    Group {
                                        if let thumb = manager.thumbnailService.thumbnail(for: item) {
                                            Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                                        } else {
                                            Color.secondary.opacity(0.25)
                                        }
                                    }
                                    .frame(width: 68, height: 40)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(isActive ? Color.accentColor : Color.clear, lineWidth: 2)
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(item.name)
                            }
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button(L10n.t("Открыть Hikari…", "Open Hikari…"), action: onOpenMain)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    manager.importWallpapersViaPanel()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.t("Добавить обои", "Add wallpapers"))
                Spacer()
                Button(L10n.t("Выход", "Quit"), action: onQuit)
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: 310)
    }

    private func quickPreset(_ title: String, _ preset: VisualEffectsSettings) -> some View {
        let isSelected = manager.settings.effects == preset
        return Button {
            manager.applyEffectsPreset(preset, name: title)
        } label: {
            Text(title)
                .font(.caption2.weight(isSelected ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(isSelected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}
