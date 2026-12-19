import AppKit
import SwiftUI

public enum SidebarTab: String, CaseIterable, Identifiable {
    case gallery
    case playlists
    case scenes
    case discover
    case effects
    case system

    public var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .gallery: return L10n.t("Галерея", "Gallery")
        case .playlists: return L10n.t("Плейлисты", "Playlists")
        case .scenes: return L10n.t("Сцены и правила", "Scenes & Rules")
        case .discover: return L10n.t("Каталог", "Discover")
        case .effects: return L10n.t("Эффекты и экран", "Effects & Display")
        case .system: return L10n.t("Система и энергия", "System & Power")
        }
    }

    var icon: String {
        switch self {
        case .gallery: return "photo.on.rectangle.angled"
        case .playlists: return "play.square.stack"
        case .scenes: return "square.stack.3d.up"
        case .discover: return "safari"
        case .effects: return "sparkles"
        case .system: return "bolt.shield"
        }
    }
}

public struct MainWindowView: View {
    @ObservedObject var manager: WallpaperManager
    @State private var selectedTab: SidebarTab = .gallery
    @State private var showingOnboarding = false

    public init(manager: WallpaperManager) {
        self.manager = manager
    }

    private var ambientColor: Color {
        Color.fromHex(manager.activeWallpaper?.dominantHex ?? "#5E5CE6", default: .accentColor)
    }

    public var body: some View {
        NavigationSplitView {
            List(SidebarTab.allCases, selection: $selectedTab) { tab in
                HStack {
                    Label(tab.title, systemImage: tab.icon)
                    Spacer()
                    if let badge = badgeText(for: tab) {
                        Text(badge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                }
                .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 215, ideal: 235, max: 270)
            .safeAreaInset(edge: .bottom) {
                nowPlayingSidebarCard
            }
        } detail: {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    switch selectedTab {
                    case .gallery:
                        GalleryView(manager: manager)
                    case .playlists:
                        PlaylistsView(manager: manager)
                    case .scenes:
                        ScenesAndRulesView(manager: manager)
                    case .discover:
                        DiscoverView(manager: manager, catalog: manager.catalogService)
                    case .effects:
                        EffectsAndDisplayView(manager: manager)
                    case .system:
                        SystemSettingsView(
                            manager: manager,
                            metrics: manager.metricsService,
                            onShowOnboarding: { showingOnboarding = true }
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let message = manager.statusMessage {
                    statusToast(message)
                        .padding(18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: manager.statusMessage)
        }
        .frame(minWidth: 900, minHeight: 600)
        .onAppear {
            if !manager.settings.hasCompletedOnboarding {
                showingOnboarding = true
            }
        }
        .sheet(isPresented: $showingOnboarding) {
            OnboardingView(manager: manager)
        }
    }

    private func badgeText(for tab: SidebarTab) -> String? {
        switch tab {
        case .gallery: return "\(manager.wallpapers.count)"
        case .playlists: return manager.playlists.isEmpty ? nil : "\(manager.playlists.count)"
        case .scenes: return (manager.settings.scenes.isEmpty && manager.settings.automationRules.isEmpty) ? nil : "\(manager.settings.scenes.count + manager.settings.automationRules.count)"
        case .discover: return "\(manager.catalogService.entries.count)"
        case .effects: return manager.settings.effects.isDefault ? nil : "•"
        case .system: return nil
        }
    }

    private var nowPlayingSidebarCard: some View {
        VStack(spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        if let active = manager.activeWallpaper,
                           let thumb = manager.thumbnailService.thumbnail(for: active) {
                            Image(nsImage: thumb)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            Color.black.opacity(0.3)
                            Image(systemName: "sparkles.tv")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 54, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(manager.isEffectivelyPaused ? Color.orange : Color.green)
                                .frame(width: 7, height: 7)
                            Text(manager.activeWallpaper?.name ?? L10n.t("Нет обоев", "No wallpaper"))
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        if let playlist = manager.activePlaylist {
                            Text("\(L10n.t("Плейлист", "Playlist")): \(playlist.name)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else if let reason = manager.autoPauseReason, manager.isAutoPaused {
                            Text(reason)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                        } else {
                            Text(manager.isManuallyPaused ? L10n.t("На паузе", "Paused") : L10n.t("Активно", "Active"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture { selectedTab = .gallery }

                HStack(spacing: 6) {
                    Button { manager.togglePlayPause() } label: {
                        Image(systemName: manager.isManuallyPaused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button { manager.nextWallpaper() } label: {
                        Image(systemName: "forward.end.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(manager.wallpapers.count < 2)

                    Button { manager.toggleMute() } label: {
                        Image(systemName: manager.settings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(
                LinearGradient(
                    colors: [ambientColor.opacity(0.18), .clear],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
            )
        }
    }

    private func statusToast(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text(message)
                .font(.caption.weight(.medium))
            Button {
                manager.statusMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}
