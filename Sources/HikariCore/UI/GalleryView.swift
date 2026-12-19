import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct ShimmerPlaceholder: View {
    @State private var phase: CGFloat = -0.6

    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.16))
            .overlay(
                LinearGradient(
                    colors: [.clear, .white.opacity(0.18), .clear],
                    startPoint: UnitPoint(x: phase, y: 0),
                    endPoint: UnitPoint(x: phase + 0.5, y: 1)
                )
            )
            .onAppear {
                withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                    phase = 1.2
                }
            }
    }
}

struct AVPlayerHoverSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        context.coordinator.layer = layer
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.layer?.frame = nsView.bounds
        if context.coordinator.layer?.player !== player {
            context.coordinator.layer?.player = player
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var layer: AVPlayerLayer?
    }
}

struct GalleryView: View {
    @ObservedObject var manager: WallpaperManager
    @State private var searchText: String = ""
    @State private var favoritesOnly: Bool = false
    @State private var selectedTag: String? = nil
    @State private var selectedKind: WallpaperKind? = nil
    @State private var toneFilter: WallpaperToneFilter = .all
    @State private var sortOrder: WallpaperSortOrder = .newest
    @State private var selectedScreenID: String?
    @State private var isDropTargeted: Bool = false

    @State private var renamingItem: WallpaperItem?
    @State private var renameText: String = ""
    @State private var editingItem: WallpaperItem?
    @State private var trimmingItem: WallpaperItem?
    @State private var showingAddWebSheet = false
    @State private var showingCustomShaderSheet = false

    // Multi-select bulk actions
    @State private var isSelectionMode = false
    @State private var selectedIDs: Set<UUID> = []

    private let columns = [
        GridItem(.adaptive(minimum: 225, maximum: 290), spacing: 16)
    ]

    private var filteredWallpapers: [WallpaperItem] {
        let filtered = manager.wallpapers.filter { item in
            if favoritesOnly && !item.isFavorite { return false }
            if let tag = selectedTag, !item.tags.contains(tag) { return false }
            if let kind = selectedKind, item.kind != kind { return false }
            if toneFilter == .dark && item.isDarkTone == false { return false }
            if toneFilter == .light && item.isDarkTone != false { return false }
            if !searchText.isEmpty {
                let q = searchText
                let matchName = item.name.localizedCaseInsensitiveContains(q)
                let matchTag = item.tags.contains { $0.localizedCaseInsensitiveContains(q) }
                if !matchName && !matchTag { return false }
            }
            return true
        }
        switch sortOrder {
        case .newest:
            return filtered.sorted { $0.addedAt > $1.addedAt }
        case .name:
            return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .duration:
            return filtered.sorted { ($0.duration ?? 0) > ($1.duration ?? 0) }
        }
    }

    private var targetScreenID: String? {
        guard manager.settings.displayMode == .perDisplay else { return nil }
        return selectedScreenID ?? manager.connectedScreens.first?.hikariDisplayID
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            filterChipBar
            Divider()

            if manager.isImporting, let progress = manager.importProgress {
                importProgressBar(current: progress.current, total: progress.total)
                Divider()
            }

            if isSelectionMode {
                bulkActionBar
                Divider()
            }

            if manager.settings.displayMode == .perDisplay && manager.connectedScreens.count > 1 {
                DisplayArrangementMapView(manager: manager, selectedScreenID: $selectedScreenID, height: 112)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                Divider()
            }

            if filteredWallpapers.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(filteredWallpapers) { item in
                            WallpaperCardView(
                                item: item,
                                thumbnail: manager.thumbnailService.thumbnail(for: item),
                                isActive: isItemActive(item),
                                isSelected: selectedIDs.contains(item.id),
                                isSelectionMode: isSelectionMode,
                                isHoverPlaying: manager.hoverPreviewManager.activeItemID == item.id,
                                hoverPlayer: manager.hoverPreviewManager.player,
                                playlists: manager.playlists,
                                onAppear: {
                                    manager.requestThumbnail(for: item)
                                },
                                onHoverChanged: { hovering in
                                    guard item.kind == .video, !isSelectionMode, !item.isMissingOnDisk else {
                                        if !hovering { manager.hoverPreviewManager.stopPreview(itemID: item.id) }
                                        return
                                    }
                                    if hovering, let url = manager.storage.videoURL(for: item) {
                                        manager.hoverPreviewManager.requestPreview(itemID: item.id, videoURL: url)
                                    } else {
                                        manager.hoverPreviewManager.stopPreview(itemID: item.id)
                                    }
                                },
                                onSelect: {
                                    if isSelectionMode || NSEvent.modifierFlags.contains(.command) {
                                        isSelectionMode = true
                                        if selectedIDs.contains(item.id) { selectedIDs.remove(item.id) }
                                        else { selectedIDs.insert(item.id) }
                                    } else {
                                        manager.selectWallpaper(item, forScreenID: targetScreenID)
                                    }
                                },
                                onToggleFavorite: { manager.toggleFavorite(item) },
                                onTogglePlaylist: { playlistID in
                                    manager.toggleWallpaper(item.id, inPlaylist: playlistID)
                                },
                                onEditOverrides: { editingItem = item },
                                onTrimVideo: { trimmingItem = item },
                                onRelink: { manager.relinkWallpaper(item) },
                                onRename: {
                                    renamingItem = item
                                    renameText = item.name
                                },
                                onDelete: { manager.deleteWallpaper(item) }
                            )
                            .onDrag {
                                NSItemProvider(object: item.id.uuidString as NSString)
                            }
                        }

                        if !isSelectionMode && searchText.isEmpty && selectedTag == nil && !favoritesOnly {
                            addCardButton
                        }
                    }
                    .padding(20)
                }
                .onDisappear {
                    manager.hoverPreviewManager.stopPreview()
                }
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .background(Color.accentColor.opacity(0.08).clipShape(RoundedRectangle(cornerRadius: 16)))
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 36))
                            Text(L10n.t("Отпустите видео, фото, GIF, HTML или папку", "Drop videos, images, GIFs, HTML or folder"))
                                .font(.headline)
                        }
                        .foregroundStyle(Color.accentColor)
                    }
                    .padding(12)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .alert(L10n.t("Переименовать обои", "Rename wallpaper"), isPresented: Binding(
            get: { renamingItem != nil },
            set: { if !$0 { renamingItem = nil } }
        )) {
            TextField(L10n.t("Название", "Name"), text: $renameText)
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) { renamingItem = nil }
            Button(L10n.t("Сохранить", "Save")) {
                if let item = renamingItem {
                    manager.renameWallpaper(item, newName: renameText)
                }
                renamingItem = nil
            }
        }
        .sheet(item: $editingItem) { item in
            PerWallpaperOverridesSheet(manager: manager, item: item)
        }
        .sheet(item: $trimmingItem) { item in
            VideoTrimmerSheet(manager: manager, item: item)
        }
        .sheet(isPresented: $showingAddWebSheet) {
            AddWebWallpaperSheet(manager: manager)
        }
        .sheet(isPresented: $showingCustomShaderSheet) {
            CustomShaderEditorSheet(manager: manager)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("Галерея обоев", "Wallpaper Gallery"))
                    .font(.title2.weight(.semibold))
                Text(L10n.t("MP4/MOV, фото (Ken Burns), GIF/WebP, Metal-шейдеры и HTML5", "MP4/MOV, photos (Ken Burns), GIF/WebP, Metal shaders & HTML5"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            TextField(L10n.t("Поиск или тег…", "Search or tag…"), text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)

            Picker("", selection: $sortOrder) {
                ForEach(WallpaperSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .labelsHidden()
            .frame(width: 126)

            Toggle(isOn: $favoritesOnly) {
                Image(systemName: favoritesOnly ? "star.fill" : "star")
                    .foregroundStyle(favoritesOnly ? .yellow : .secondary)
            }
            .toggleStyle(.button)
            .help(L10n.t("Только избранные", "Favorites only"))

            Toggle(isOn: $isSelectionMode) {
                Image(systemName: isSelectionMode ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .toggleStyle(.button)
            .help(L10n.t("Множественный выбор", "Multi-select"))

            Button {
                manager.shuffleOnce()
            } label: {
                Image(systemName: "shuffle")
            }
            .help(L10n.t("Случайные обои", "Random wallpaper"))
            .disabled(manager.wallpapers.count < 2)

            Menu {
                Button(L10n.t("Видео, фото, GIF или папку…", "Videos, images, GIFs or folder…")) {
                    manager.importWallpapersViaPanel()
                }
                Button(L10n.t("Web / HTML5 по ссылке…", "Web / HTML5 URL…")) {
                    showingAddWebSheet = true
                }
                Button(L10n.t("Импорт пакета .hikaripack…", "Import .hikaripack…")) {
                    manager.importWallpaperPackViaPanel()
                }
                Button(L10n.t("Создать / импорт .metal шейдер…", "Create / import .metal shader…")) {
                    showingCustomShaderSheet = true
                }
            } label: {
                Label(L10n.t("Добавить", "Add"), systemImage: "plus")
            } primaryAction: {
                manager.importWallpapersViaPanel()
            }
            .menuStyle(.borderedButton)
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var filterChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Picker("", selection: $toneFilter) {
                    ForEach(WallpaperToneFilter.allCases) { tone in
                        Text(tone.title).tag(tone)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                .controlSize(.small)

                Divider().frame(height: 16)

                chipButton(title: L10n.t("Все типы", "All types"), isSelected: selectedKind == nil) {
                    selectedKind = nil
                }
                ForEach(WallpaperKind.allCases) { kind in
                    chipButton(title: kind.title, isSelected: selectedKind == kind) {
                        selectedKind = (selectedKind == kind) ? nil : kind
                    }
                }

                if !manager.allTags.isEmpty {
                    Divider().frame(height: 16)
                    ForEach(manager.allTags, id: \.self) { tag in
                        chipButton(title: "#\(tag)", isSelected: selectedTag == tag) {
                            selectedTag = (selectedTag == tag) ? nil : tag
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
    }

    private func chipButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    isSelected ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
    }

    private var bulkActionBar: some View {
        HStack(spacing: 12) {
            Text(L10n.t("Выбрано: \(selectedIDs.count)", "Selected: \(selectedIDs.count)"))
                .font(.subheadline.weight(.medium))
            Button(L10n.t("Выбрать все", "Select all")) {
                selectedIDs = Set(filteredWallpapers.map(\.id))
            }
            .buttonStyle(.borderless)
            Spacer()
            if !manager.playlists.isEmpty {
                Menu(L10n.t("В плейлист…", "Add to playlist…")) {
                    ForEach(manager.playlists) { pl in
                        Button(pl.name) {
                            manager.addWallpapers(selectedIDs, toPlaylist: pl.id)
                        }
                    }
                }
                .disabled(selectedIDs.isEmpty)
            }
            Button(L10n.t("Удалить выбранные", "Delete selected"), role: .destructive) {
                manager.deleteWallpapers(ids: selectedIDs)
                selectedIDs.removeAll()
            }
            .disabled(selectedIDs.isEmpty)
            Button(L10n.t("Готово", "Done")) {
                selectedIDs.removeAll()
                isSelectionMode = false
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.08))
    }

    private func importProgressBar(current: Int, total: Int) -> some View {
        HStack(spacing: 10) {
            ProgressView(value: Double(current), total: Double(max(1, total)))
                .frame(maxWidth: 240)
            Text(L10n.t("Импорт \(current) из \(total)…", "Importing \(current) of \(total)…"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: favoritesOnly ? "star.slash" : "magnifyingglass")
                .font(.system(size: 38))
                .foregroundStyle(.secondary)
            Text(L10n.t("Ничего не найдено", "Nothing found"))
                .font(.title3.weight(.semibold))
            Text(L10n.t("Попробуйте сбросить фильтры поиска, тона или тегов.", "Try clearing search, tone or tag filters."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(L10n.t("Сбросить фильтры", "Reset Filters")) {
                searchText = ""
                favoritesOnly = false
                selectedTag = nil
                selectedKind = nil
                toneFilter = .all
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var addCardButton: some View {
        Button {
            manager.importWallpapersViaPanel()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus.circle.dashed")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                Text(L10n.t("Добавить свои обои", "Add your wallpapers"))
                    .font(.subheadline.weight(.medium))
                Text("MP4, MOV, GIF, WebP, PNG, HTML")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 186)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6]))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func isItemActive(_ item: WallpaperItem) -> Bool {
        if let screenID = targetScreenID {
            return manager.settings.perDisplayWallpaperIDs[screenID] == item.id
                || (manager.settings.perDisplayWallpaperIDs[screenID] == nil && manager.activeWallpaper?.id == item.id)
        }
        return manager.activeWallpaper?.id == item.id
    }

    /// Batches all dropped URLs into a single importVideos(from:) call (fixes multi-toast / race bug).
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var collectedURLs: [URL] = []

        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                defer { group.leave() }
                guard let urlData = data as? Data,
                      let url = URL(dataRepresentation: urlData, relativeTo: nil) else { return }
                lock.lock()
                collectedURLs.append(url)
                lock.unlock()
            }
        }

        group.notify(queue: .main) {
            let urls = collectedURLs
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                manager.importVideos(from: urls)
            }
        }
        return true
    }
}

struct WallpaperCardView: View {
    let item: WallpaperItem
    let thumbnail: NSImage?
    let isActive: Bool
    let isSelected: Bool
    let isSelectionMode: Bool
    let isHoverPlaying: Bool
    let hoverPlayer: AVPlayer
    let playlists: [WallpaperPlaylist]
    let onAppear: () -> Void
    let onHoverChanged: (Bool) -> Void
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void
    let onTogglePlaylist: (UUID) -> Void
    let onEditOverrides: () -> Void
    let onTrimVideo: () -> Void
    let onRelink: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                GeometryReader { geo in
                    ZStack {
                        if let thumbnail {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: geo.size.width, height: geo.size.height)
                        } else if item.kind == .web {
                            LinearGradient(colors: [.indigo.opacity(0.6), .cyan.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                .overlay {
                                    Image(systemName: "globe")
                                        .font(.title)
                                        .foregroundStyle(.white.opacity(0.85))
                                }
                        } else {
                            ShimmerPlaceholder()
                        }

                        if isHoverPlaying && item.kind == .video {
                            AVPlayerHoverSurface(player: hoverPlayer)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .transition(.opacity)
                        }
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .animation(.easeInOut(duration: 0.25), value: isHoverPlaying)

                // Subtle top scrim so badges are crisp on bright frames
                LinearGradient(
                    colors: [.black.opacity(0.42), .clear],
                    startPoint: .top,
                    endPoint: .center
                )
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .allowsHitTesting(false)

                if isHovering && !isActive && !isSelectionMode && !isHoverPlaying {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.black.opacity(0.22))
                        .overlay {
                            Label(L10n.t("Применить", "Apply"), systemImage: "play.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                                .foregroundStyle(.white)
                        }
                }

                HStack(spacing: 6) {
                    if isSelectionMode {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? Color.accentColor : .white)
                            .shadow(radius: 2)
                    } else if isActive {
                        Label(L10n.t("Активно", "Active"), systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.white)
                    } else if item.isMissingOnDisk {
                        Label(L10n.t("Файл утерян", "Missing"), systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.85), in: Capsule())
                            .foregroundStyle(.white)
                    } else if item.kind != .video {
                        Label(item.kind.title, systemImage: item.kind.icon)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.white)
                    }

                    Spacer()

                    if item.overrides?.hasAnyOverride == true {
                        Image(systemName: "slider.horizontal.3")
                            .font(.caption2)
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(.ultraThinMaterial, in: Circle())
                    }

                    Button(action: onToggleFavorite) {
                        Image(systemName: item.isFavorite ? "star.fill" : "star")
                            .font(.caption)
                            .foregroundStyle(item.isFavorite ? .yellow : .white)
                            .padding(6)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(
                        isSelected ? Color.accentColor : (isActive ? Color.accentColor : (isHovering ? Color.secondary.opacity(0.45) : Color.clear)),
                        lineWidth: (isActive || isSelected) ? 2.5 : 1
                    )
            )

            HStack(spacing: 6) {
                if let hex = item.dominantHex {
                    Circle()
                        .fill(Color.fromHex(hex))
                        .frame(width: 8, height: 8)
                        .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        if let res = item.resolution { Text(res) }
                        if item.duration != nil {
                            Text("•")
                            Text(item.formattedDuration)
                        }
                        if let size = item.formattedFileSize {
                            Text("•")
                            Text(size)
                        } else if item.isBuiltIn {
                            Text("• \(L10n.t("Встроенные", "Built-in"))")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer()
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .scaleEffect(isHovering ? 1.012 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
            onHoverChanged(hovering)
        }
        .onAppear(perform: onAppear)
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button(L10n.t("Применить", "Apply"), action: onSelect)
            Button(item.isFavorite ? L10n.t("Убрать из избранного", "Remove Favorite") : L10n.t("В избранное", "Add to Favorites"), action: onToggleFavorite)
            Button(L10n.t("Параметры, теги и профиль…", "Settings, Tags & Overrides…"), action: onEditOverrides)
            if item.kind == .video && !item.isMissingOnDisk {
                Button(L10n.t("Обрезать / Seamless Loop / HEVC…", "Trim / Seamless Loop / HEVC…"), action: onTrimVideo)
            }
            if item.isMissingOnDisk {
                Button(L10n.t("Указать новый путь к файлу…", "Relink File…"), action: onRelink)
            }
            if !playlists.isEmpty {
                Menu(L10n.t("Добавить в плейлист", "Add to Playlist")) {
                    ForEach(playlists) { playlist in
                        let inPlaylist = playlist.wallpaperIDs.contains(item.id)
                        Button {
                            onTogglePlaylist(playlist.id)
                        } label: {
                            Label(playlist.name, systemImage: inPlaylist ? "checkmark" : "plus")
                        }
                    }
                }
            }
            Button(L10n.t("Переименовать…", "Rename…"), action: onRename)
            if !item.isBuiltIn {
                Divider()
                Button(L10n.t("Удалить", "Delete"), role: .destructive, action: onDelete)
            }
        }
    }
}
