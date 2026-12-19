import SwiftUI
import UniformTypeIdentifiers

struct PlaylistsView: View {
    @ObservedObject var manager: WallpaperManager
    @State private var selectedPlaylistID: UUID?
    @State private var showingCreateAlert: Bool = false
    @State private var newPlaylistName: String = ""
    @State private var renamingPlaylist: WallpaperPlaylist?
    @State private var renamePlaylistText: String = ""
    @State private var customIntervalMinutes: String = "15"
    @State private var draggedWallpaperID: UUID?

    private let intervalPresets: [(String, Double)] = [
        ("30 сек", 0.5),
        ("1 мин", 1),
        ("5 мин", 5),
        ("15 мин", 15),
        ("30 мин", 30),
        ("1 час", 60),
        ("3 часа", 180)
    ]

    private var selectedPlaylistIndex: Int? {
        guard let id = selectedPlaylistID else { return nil }
        return manager.playlists.firstIndex(where: { $0.id == id })
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text(L10n.t("Плейлисты", "Playlists"))
                        .font(.headline)
                    Spacer()
                    Button {
                        newPlaylistName = ""
                        showingCreateAlert = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.t("Создать плейлист", "Create playlist"))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider()

                if manager.playlists.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "play.square.stack")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                        Text(L10n.t("Нет плейлистов", "No playlists"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("Создайте плейлист, чтобы обои сменялись по таймеру или при пробуждении Mac.", "Create a playlist to cycle wallpapers by timer or on wake."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                        Button(L10n.t("Создать плейлист", "Create Playlist")) {
                            newPlaylistName = ""
                            showingCreateAlert = true
                        }
                        .buttonStyle(.borderedProminent)
                        Spacer()
                    }
                } else {
                    List(manager.playlists, selection: $selectedPlaylistID) { playlist in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(playlist.name)
                                        .font(.subheadline.weight(.medium))
                                    if manager.settings.activePlaylistID == playlist.id {
                                        Image(systemName: "play.circle.fill")
                                            .foregroundStyle(.green)
                                            .font(.caption)
                                    }
                                }
                                Text("\(playlist.wallpaperIDs.count) • \(playlist.formattedInterval)\(playlist.changeOnWake ? " • wake" : "")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .tag(playlist.id)
                        .contextMenu {
                            if manager.settings.activePlaylistID == playlist.id {
                                Button(L10n.t("Остановить", "Stop")) { manager.stopPlaylist() }
                            } else {
                                Button(L10n.t("Запустить", "Start")) { manager.startPlaylist(playlist) }
                            }
                            Button(L10n.t("Переименовать…", "Rename…")) {
                                renamingPlaylist = playlist
                                renamePlaylistText = playlist.name
                            }
                            Divider()
                            Button(L10n.t("Удалить", "Delete"), role: .destructive) {
                                if selectedPlaylistID == playlist.id { selectedPlaylistID = nil }
                                manager.deletePlaylist(playlist)
                            }
                        }
                    }
                    .listStyle(.inset)
                }
            }
            .frame(minWidth: 210, idealWidth: 235, maxWidth: 270)

            ScrollView {
                VStack(spacing: 20) {
                    if let idx = selectedPlaylistIndex {
                        playlistEditor(index: idx)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "play.square.stack")
                                .font(.system(size: 38))
                                .foregroundStyle(.secondary)
                            Text(L10n.t("Выберите плейлист слева или настройте расписание дня ниже", "Select a playlist on the left or configure the day schedule below"))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 48)
                    }

                    Divider().padding(.horizontal, 20)

                    dayScheduleCard
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
            }
        }
        .onAppear {
            if selectedPlaylistID == nil {
                selectedPlaylistID = manager.settings.activePlaylistID ?? manager.playlists.first?.id
            }
        }
        .alert(L10n.t("Новый плейлист", "New Playlist"), isPresented: $showingCreateAlert) {
            TextField(L10n.t("Например: Ночной чилл", "e.g. Night Chill"), text: $newPlaylistName)
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) {}
            Button(L10n.t("Создать", "Create")) {
                let created = manager.createPlaylist(
                    name: newPlaylistName,
                    wallpaperIDs: manager.wallpapers.map(\.id)
                )
                selectedPlaylistID = created.id
                customIntervalMinutes = String(format: "%.0f", created.intervalMinutes)
            }
        }
        .alert(L10n.t("Переименовать плейлист", "Rename Playlist"), isPresented: Binding(
            get: { renamingPlaylist != nil },
            set: { if !$0 { renamingPlaylist = nil } }
        )) {
            TextField(L10n.t("Название", "Name"), text: $renamePlaylistText)
            Button(L10n.t("Отмена", "Cancel"), role: .cancel) { renamingPlaylist = nil }
            Button(L10n.t("Сохранить", "Save")) {
                if var pl = renamingPlaylist {
                    let trimmed = renamePlaylistText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        pl.name = trimmed
                        manager.updatePlaylist(pl)
                    }
                }
                renamingPlaylist = nil
            }
        }
    }

    @ViewBuilder
    private func playlistEditor(index: Int) -> some View {
        let playlist = manager.playlists[index]
        let isRunning = manager.settings.activePlaylistID == playlist.id
        let orderedItems = manager.wallpapersInPlaylist(playlist)

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name)
                        .font(.title2.weight(.semibold))
                    HStack(spacing: 6) {
                        Text("\(playlist.wallpaperIDs.count) / \(manager.wallpapers.count) • \(playlist.formattedInterval)")
                        if isRunning, let nextDate = manager.nextPlaylistSwitchDate {
                            Text("•")
                            Text(nextDate, style: .relative).monospacedDigit()
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()

                if manager.settings.displayMode == .perDisplay && manager.connectedScreens.count > 1 {
                    Menu(L10n.t("Запустить на экране…", "Start on display…")) {
                        ForEach(Array(manager.connectedScreens.enumerated()), id: \.offset) { idx, screen in
                            Button("\(idx + 1). \(screen.localizedName)") {
                                manager.startPlaylist(playlist, forScreenID: screen.hikariDisplayID)
                            }
                        }
                    }
                }

                if isRunning {
                    Button {
                        manager.stopPlaylist()
                    } label: {
                        Label(L10n.t("Остановить", "Stop"), systemImage: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                } else {
                    Button {
                        manager.startPlaylist(playlist)
                    } label: {
                        Label(L10n.t("Запустить", "Start"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(playlist.wallpaperIDs.isEmpty)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.t("Расписание и порядок", "Schedule & Order"))
                        .font(.headline)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text(L10n.t("Интервал:", "Interval:"))
                                .foregroundStyle(.secondary)
                            ForEach(intervalPresets, id: \.1) { title, minutes in
                                let isSelected = abs(playlist.intervalMinutes - minutes) < 0.01
                                Button(title) {
                                    var updated = playlist
                                    updated.intervalMinutes = minutes
                                    manager.updatePlaylist(updated)
                                    customIntervalMinutes = minutes < 1 ? String(format: "%.1f", minutes) : String(format: "%.0f", minutes)
                                }
                                .buttonStyle(.bordered)
                                .tint(isSelected ? .accentColor : .secondary)
                                .controlSize(.small)
                            }
                            TextField("мин", text: $customIntervalMinutes)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 56)
                                .onSubmit {
                                    if let val = Double(customIntervalMinutes.replacingOccurrences(of: ",", with: ".")), val >= 0.16 {
                                        var updated = playlist
                                        updated.intervalMinutes = val
                                        manager.updatePlaylist(updated)
                                    }
                                }
                        }
                    }

                    HStack(spacing: 18) {
                        Picker(L10n.t("Порядок", "Order"), selection: Binding(
                            get: { playlist.order },
                            set: { newOrder in
                                var updated = playlist
                                updated.order = newOrder
                                manager.updatePlaylist(updated)
                            }
                        )) {
                            ForEach(PlaylistOrder.allCases) { order in
                                Label(order.title, systemImage: order.icon).tag(order)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 280)

                        Toggle(L10n.t("Переключать при выходе из сна", "Advance on Mac wake"), isOn: Binding(
                            get: { playlist.changeOnWake },
                            set: { newVal in
                                var updated = playlist
                                updated.changeOnWake = newVal
                                manager.updatePlaylist(updated)
                            }
                        ))
                    }
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))

                // Drag-and-Drop reorderable queue
                if !orderedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.t("Порядок воспроизведения (перетащите карточки)", "Playback Order (drag to reorder)"))
                            .font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(orderedItems.enumerated()), id: \.element.id) { orderIdx, item in
                                    HStack(spacing: 8) {
                                        Text("\(orderIdx + 1)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.secondary)
                                        Group {
                                            if let thumb = manager.thumbnailService.thumbnail(for: item) {
                                                Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                                            } else {
                                                Color.secondary.opacity(0.25)
                                            }
                                        }
                                        .frame(width: 44, height: 26)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                        Text(item.name)
                                            .font(.caption)
                                            .lineLimit(1)
                                            .frame(maxWidth: 96, alignment: .leading)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1))
                                    .onDrag {
                                        draggedWallpaperID = item.id
                                        return NSItemProvider(object: item.id.uuidString as NSString)
                                    }
                                    .onDrop(of: [.text], delegate: PlaylistReorderDropDelegate(
                                        targetID: item.id,
                                        draggedID: $draggedWallpaperID,
                                        playlist: playlist,
                                        onUpdate: { updated in manager.updatePlaylist(updated) }
                                    ))
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L10n.t("Обои в плейлисте", "Wallpapers in Playlist"))
                            .font(.headline)
                        Spacer()
                        Button(L10n.t("Выбрать все", "Select all")) {
                            var updated = playlist
                            updated.wallpaperIDs = manager.wallpapers.map(\.id)
                            manager.updatePlaylist(updated)
                        }
                        .buttonStyle(.borderless).font(.caption)
                        Button(L10n.t("Очистить", "Clear")) {
                            var updated = playlist
                            updated.wallpaperIDs = []
                            manager.updatePlaylist(updated)
                        }
                        .buttonStyle(.borderless).font(.caption)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 210), spacing: 12)], spacing: 12) {
                        ForEach(manager.wallpapers) { item in
                            let included = playlist.wallpaperIDs.contains(item.id)
                            Button {
                                manager.toggleWallpaper(item.id, inPlaylist: playlist.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack(alignment: .topTrailing) {
                                        Group {
                                            if let thumb = manager.thumbnailService.thumbnail(for: item) {
                                                Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                                            } else {
                                                Rectangle().fill(Color.black.opacity(0.25))
                                            }
                                        }
                                        .frame(height: 92)
                                        .frame(maxWidth: .infinity)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .opacity(included ? 1.0 : 0.45)

                                        Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(included ? Color.accentColor : Color.white)
                                            .padding(6)
                                    }
                                    Text(item.name)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .foregroundStyle(included ? .primary : .secondary)
                                }
                                .padding(6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(included ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: included ? 2 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear { manager.requestThumbnail(for: item) }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var dayScheduleCard: some View {
        let resolved = manager.settings.daySchedule.resolvedHours()
        let currentPeriod = manager.settings.daySchedule.period()

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(L10n.t("Расписание по времени суток", "Time-of-Day Schedule"), systemImage: "sun.and.horizon.fill")
                    .font(.headline)
                Spacer()
                Toggle("", isOn: $manager.settings.daySchedule.enabled)
                    .labelsHidden()
            }

            if manager.settings.daySchedule.enabled {
                Toggle(L10n.t("Авто-расчёт восхода/заката по широте", "Auto sunrise/sunset estimate"), isOn: $manager.settings.daySchedule.useSolarEstimate)
                Toggle(L10n.t("Автоматически затемнять обои ночью", "Auto-dim wallpapers at night"), isOn: $manager.settings.daySchedule.autoDimAtNight)
                if manager.settings.daySchedule.autoDimAtNight {
                    Toggle(L10n.t("Плавная солнечная интерполяция (закат → ночь)", "Smooth sun interpolation (sunset → night)"), isOn: $manager.settings.daySchedule.sunInterpolationEnabled)
                }

                // Visual 4-slot timeline
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                    ForEach(DayPeriod.allCases) { period in
                        let hourLabel: String = {
                            switch period {
                            case .morning: return "\(resolved.0):00"
                            case .day: return "\(resolved.1):00"
                            case .sunset: return "\(resolved.2):00"
                            case .night: return "\(resolved.3):00"
                            }
                        }()
                        let isNow = currentPeriod == period
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: period.icon)
                                    .foregroundStyle(isNow ? Color.accentColor : .secondary)
                                Text("\(period.title) (\(hourLabel))")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                if isNow {
                                    Text(L10n.t("Сейчас", "Now"))
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.2), in: Capsule())
                                }
                            }
                            Picker("", selection: Binding(
                                get: { manager.settings.daySchedule.wallpaperID(for: period) },
                                set: { manager.settings.daySchedule.setWallpaperID($0, for: period) }
                            )) {
                                Text(L10n.t("Не выбрано", "None")).tag(Optional<UUID>.none)
                                ForEach(manager.wallpapers) { item in
                                    Text(item.name).tag(Optional(item.id))
                                }
                            }
                            .labelsHidden()
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(isNow ? Color.accentColor.opacity(0.1) : Color(nsColor: .windowBackgroundColor).opacity(0.6))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(isNow ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: 1)
                        )
                    }
                }
            } else {
                Text(L10n.t("Автоматически меняйте обои утром, днём, на закате и ночью.", "Automatically switch wallpapers for morning, day, sunset, and night."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct PlaylistReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggedID: UUID?
    let playlist: WallpaperPlaylist
    let onUpdate: (WallpaperPlaylist) -> Void

    func performDrop(info: DropInfo) -> Bool {
        draggedID = nil
        return true
    }

    func dropEntered(info: DropInfo) {
        guard let draggedID,
              draggedID != targetID,
              let from = playlist.wallpaperIDs.firstIndex(of: draggedID),
              let to = playlist.wallpaperIDs.firstIndex(of: targetID) else { return }
        var updated = playlist
        let moved = updated.wallpaperIDs.remove(at: from)
        updated.wallpaperIDs.insert(moved, at: to)
        onUpdate(updated)
    }
}
