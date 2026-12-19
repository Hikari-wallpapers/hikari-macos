import SwiftUI

struct DiscoverView: View {
    @ObservedObject var manager: WallpaperManager
    @ObservedObject var catalog: CatalogService
    @State private var searchText = ""
    @State private var selectedCategory = "Все"

    private var categories: [String] {
        var set = Set(catalog.entries.map(\.category))
        set.insert("Все")
        return ["Все"] + set.filter { $0 != "Все" }.sorted()
    }

    private var filteredEntries: [CatalogWallpaperEntry] {
        catalog.entries.filter { entry in
            if selectedCategory != "Все" && entry.category != selectedCategory { return false }
            if !searchText.isEmpty {
                let m1 = entry.name.localizedCaseInsensitiveContains(searchText)
                let m2 = entry.tags.contains { $0.localizedCaseInsensitiveContains(searchText) }
                if !m1 && !m2 { return false }
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Каталог обоев", "Discover Wallpapers"))
                        .font(.title2.weight(.semibold))
                    Text(L10n.t("Встроенные Metal-шейдеры и загрузка JSON-каталога в 1 клик", "Built-in Metal shaders & 1-click JSON catalog downloads"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField(L10n.t("Поиск…", "Search…"), text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                Button {
                    Task { await catalog.refresh(manifestURLString: manager.settings.catalogURLString) }
                } label: {
                    Label(L10n.t("Обновить", "Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(catalog.isLoading)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { cat in
                    Button {
                        selectedCategory = cat
                    } label: {
                        Text(cat)
                            .font(.caption.weight(selectedCategory == cat ? .semibold : .regular))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(selectedCategory == cat ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                TextField(L10n.t("URL JSON-каталога (опционально)", "JSON catalog URL (optional)"), text: $manager.settings.catalogURLString)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .frame(width: 240)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            Divider()

            if let err = catalog.lastError {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(err).font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.1))
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 300), spacing: 16)], spacing: 16) {
                    ForEach(filteredEntries) { entry in
                        catalogCard(entry)
                    }
                }
                .padding(20)
            }
        }
    }

    private func catalogCard(_ entry: CatalogWallpaperEntry) -> some View {
        let progress = catalog.activeDownloadProgress[entry.id]
        let isBuiltInShader = entry.videoURLString.hasPrefix("hikari://builtin/")
        let isRemoteMetal = entry.videoURLString.lowercased().hasSuffix(".metal")

        return VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let url = entry.previewURL {
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        ShimmerPlaceholder()
                    }
                } else {
                    LinearGradient(
                        colors: [Color.fromHex(entry.dominantHex ?? "#1E2A4A"), Color.fromHex(entry.dominantHex ?? "#1E2A4A").opacity(0.45), .cyan.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay {
                        Image(systemName: isBuiltInShader ? "sparkles" : "play.tv")
                            .font(.system(size: 32))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
            .frame(height: 138)
            .frame(maxWidth: .infinity)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text([entry.category, entry.resolution, entry.formattedSize].compactMap { $0 }.joined(separator: " • "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack {
                Text(entry.license)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if let progress {
                    ProgressView(value: progress)
                        .frame(width: 80)
                    Button(L10n.t("Отмена", "Cancel")) {
                        catalog.cancelDownload(id: entry.id)
                    }
                    .controlSize(.mini)
                } else {
                    Button(isBuiltInShader ? L10n.t("Применить", "Apply") : (isRemoteMetal ? L10n.t("Добавить шейдер", "Add Shader") : L10n.t("Скачать", "Download"))) {
                        manager.downloadCatalogEntry(entry)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
    }
}
