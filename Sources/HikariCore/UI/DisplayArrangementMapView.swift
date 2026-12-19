import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Proportional interactive arrangement map of connected monitors with live wallpaper thumbnails
/// and drag-and-drop wallpaper assignment.
struct DisplayArrangementMapView: View {
    @ObservedObject var manager: WallpaperManager
    @Binding var selectedScreenID: String?
    var height: CGFloat = 130

    @State private var dropHoverScreenID: String?

    var body: some View {
        let screens = manager.connectedScreens
        GeometryReader { geo in
            if screens.isEmpty {
                EmptyView()
            } else {
                let bounds = screens.reduce(screens[0].frame) { $0.union($1.frame) }
                let pad: CGFloat = 12
                let availW = max(1, geo.size.width - pad * 2)
                let availH = max(1, geo.size.height - pad * 2)
                let scale = min(availW / max(1, bounds.width), availH / max(1, bounds.height))
                let totalW = bounds.width * scale
                let totalH = bounds.height * scale
                let originX = (geo.size.width - totalW) * 0.5
                let originY = (geo.size.height - totalH) * 0.5

                ZStack(alignment: .topLeading) {
                    ForEach(Array(screens.enumerated()), id: \.offset) { index, screen in
                        let id = screen.hikariDisplayID
                        let w = screen.frame.width * scale
                        let h = screen.frame.height * scale
                        let x = originX + (screen.frame.minX - bounds.minX) * scale
                        // Flip Y axis (AppKit bottom-left -> SwiftUI top-left)
                        let y = originY + (bounds.maxY - screen.frame.maxY) * scale
                        let item = manager.wallpaperForScreen(screen)
                        let activePlaylistID = manager.settings.displayMode == .perDisplay
                            ? manager.settings.perDisplayPlaylistIDs[id]
                            : manager.settings.activePlaylistID
                        let activePlaylist = activePlaylistID.flatMap { pid in
                            manager.playlists.first(where: { $0.id == pid })
                        }
                        let isSelected = (selectedScreenID == id) || (selectedScreenID == nil && index == 0)
                        let isDrop = dropHoverScreenID == id

                        ZStack {
                            if let item, let thumb = manager.thumbnailService.thumbnail(for: item) {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } else {
                                Color.black.opacity(0.45)
                            }

                            LinearGradient(
                                colors: [.clear, .black.opacity(0.65)],
                                startPoint: .top,
                                endPoint: .bottom
                            )

                            VStack(spacing: 2) {
                                HStack(spacing: 4) {
                                    Text("\(index + 1)")
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.ultraThinMaterial, in: Capsule())
                                        .foregroundStyle(.white)
                                    if let pl = activePlaylist {
                                        Label(pl.formattedInterval, systemImage: "play.fill")
                                            .font(.system(size: 8, weight: .semibold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.75), in: Capsule())
                                            .foregroundStyle(.white)
                                    }
                                }
                                Text(screen.localizedName)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("\(Int(screen.frame.width))×\(Int(screen.frame.height))")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.8))
                                    .lineLimit(1)
                            }
                            .padding(6)
                        }
                        .frame(width: max(56, w - 4), height: max(40, h - 4))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(
                                    isDrop ? Color.green : (isSelected ? Color.accentColor : Color.white.opacity(0.28)),
                                    lineWidth: (isDrop || isSelected) ? 2.5 : 1
                                )
                        )
                        .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                        .position(x: x + w * 0.5, y: y + h * 0.5)
                        .onTapGesture {
                            selectedScreenID = id
                        }
                        .onDrop(of: [.text], isTargeted: Binding(
                            get: { dropHoverScreenID == id },
                            set: { targeted in
                                if targeted { dropHoverScreenID = id }
                                else if dropHoverScreenID == id { dropHoverScreenID = nil }
                            }
                        )) { providers in
                            for provider in providers {
                                _ = provider.loadObject(ofClass: String.self) { str, _ in
                                    guard let str, let uuid = UUID(uuidString: str) else { return }
                                    Task { @MainActor in
                                        if let dropped = manager.wallpapers.first(where: { $0.id == uuid }) {
                                            manager.settings.displayMode = .perDisplay
                                            manager.selectWallpaper(dropped, forScreenID: id)
                                            manager.showStatus(L10n.t("Назначено на \(screen.localizedName)", "Assigned to \(screen.localizedName)"))
                                        }
                                    }
                                }
                            }
                            return true
                        }
                    }
                }
            }
        }
        .frame(height: height)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
    }
}
