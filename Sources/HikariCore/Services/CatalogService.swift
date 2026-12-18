import Foundation

@MainActor
final class CatalogService: ObservableObject {
    @Published private(set) var entries: [CatalogWallpaperEntry] = []
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var lastError: String? = nil
    @Published private(set) var activeDownloadProgress: [String: Double] = [:]

    private let storage: StorageService
    private var downloadTasks: [String: URLSessionDownloadTask] = [:]

    static let curatedFallbackItems: [CatalogWallpaperEntry] = [
        CatalogWallpaperEntry(
            id: "shader-aurora-pack",
            name: "Aurora Borealis (Live Metal)",
            category: "Природа",
            tags: ["Шейдер", "Северное сияние", "120fps"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/aurora",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#12384A",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-liquid-pack",
            name: "Liquid Silk Gradient",
            category: "Абстракция",
            tags: ["Шейдер", "Градиент", "120fps"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/liquid",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#2F1B52",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-starfield-pack",
            name: "Deep Space Starfield",
            category: "Космос",
            tags: ["Шейдер", "Космос", "Тёмные"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/starfield",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#080B18",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-nebula-pack",
            name: "Nebula Drift",
            category: "Космос",
            tags: ["Шейдер", "Неон", "Космос"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/nebula",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#2B1055",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-rain-pack",
            name: "Rain on Glass",
            category: "Природа",
            tags: ["Шейдер", "Дождь", "Уют", "120fps"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/rain",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#162433",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-caustics-pack",
            name: "Ocean Caustics",
            category: "Природа",
            tags: ["Шейдер", "Вода", "120fps"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/caustics",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#0A3A52",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-fireflies-pack",
            name: "Midnight Fireflies",
            category: "Природа",
            tags: ["Шейдер", "Ночь", "Тёмные"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/fireflies",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#0F1D1A",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-cybergrid-pack",
            name: "Retro Cyber Grid",
            category: "Киберпанк",
            tags: ["Шейдер", "Неон", "120fps"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/cybergrid",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#1E0B36",
            author: "Hikari Team"
        ),
        CatalogWallpaperEntry(
            id: "shader-waves-pack",
            name: "Minimal Waves",
            category: "Минимализм",
            tags: ["Шейдер", "Минимализм", "120fps"],
            previewURLString: nil,
            videoURLString: "hikari://builtin/waves",
            resolution: "Metal 120fps",
            fileSizeBytes: nil,
            license: "Built-in MIT",
            dominantHex: "#1C2541",
            author: "Hikari Team"
        )
    ]

    init(storage: StorageService) {
        self.storage = storage
        if let cached = storage.loadCatalogCache(),
           let manifest = try? JSONDecoder().decode(CatalogManifest.self, from: cached) {
            self.entries = manifest.items
        } else {
            self.entries = Self.curatedFallbackItems
        }
    }

    func refresh(manifestURLString: String) async {
        let trimmed = manifestURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            entries = Self.curatedFallbackItems
            lastError = nil
            return
        }

        isLoading = true
        lastError = nil
        defer { isLoading = false }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let manifest = try JSONDecoder().decode(CatalogManifest.self, from: data)
            storage.saveCatalogCache(data)
            entries = manifest.items.isEmpty ? Self.curatedFallbackItems : manifest.items
        } catch {
            lastError = error.localizedDescription
            if entries.isEmpty {
                entries = Self.curatedFallbackItems
            }
        }
    }

    func download(entry: CatalogWallpaperEntry, completion: @escaping @MainActor (WallpaperItem?) -> Void) {
        guard let url = entry.videoURL, url.scheme?.hasPrefix("http") == true else {
            completion(nil)
            return
        }
        activeDownloadProgress[entry.id] = 0.01

        let session = URLSession.shared
        let task = session.downloadTask(with: url) { [weak self] tempURL, _, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.downloadTasks.removeValue(forKey: entry.id)
                self.activeDownloadProgress.removeValue(forKey: entry.id)
                guard error == nil, let tempURL else {
                    self.lastError = error?.localizedDescription
                    completion(nil)
                    return
                }
                let item = self.storage.importDownloadedVideo(
                    from: tempURL,
                    name: entry.name,
                    tags: entry.tags,
                    dominantHex: entry.dominantHex
                )
                completion(item)
            }
        }
        downloadTasks[entry.id] = task
        task.resume()
        trackProgress(for: entry.id, task: task)
    }

    func cancelDownload(id: String) {
        downloadTasks[id]?.cancel()
        downloadTasks.removeValue(forKey: id)
        activeDownloadProgress.removeValue(forKey: id)
    }

    private func trackProgress(for id: String, task: URLSessionDownloadTask) {
        Task { @MainActor [weak self] in
            while task.state == .running {
                let total = task.countOfBytesExpectedToReceive
                if total > 0 {
                    let progress = Double(task.countOfBytesReceived) / Double(total)
                    self?.activeDownloadProgress[id] = min(max(progress, 0.01), 0.99)
                }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
    }
}
