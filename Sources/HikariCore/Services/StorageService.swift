import AppKit
import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ImportReport: Sendable {
    var imported: [WallpaperItem] = []
    var duplicates: [String] = []
    var failed: [String] = []
}

struct HikariBackupPayload: Codable, Sendable {
    var version: Int = 1
    var exportedAt: Date = Date()
    var settings: AppSettings
    var playlists: [WallpaperPlaylist]
    var wallpaperMetadata: [WallpaperItem]
}

struct HikariWallpaperPack: Codable, Sendable {
    var version: Int = 1
    var item: WallpaperItem
    var mediaFileExtension: String?
    var mediaBase64: String?
}

struct SharedWidgetState: Codable, Sendable {
    var activeName: String
    var isPaused: Bool
    var isMuted: Bool
    var dominantHex: String?
    var activePlaylistName: String?
    var shaderType: String? = nil
    var primaryHex: String? = nil
    var secondaryHex: String? = nil
    var accentHex: String? = nil
    var shaderSpeed: Double? = nil
    var updatedAt: Date
}

@MainActor
final class StorageService {
    let appSupportURL: URL
    let wallpapersDir: URL
    let thumbnailsDir: URL
    let staticFramesDir: URL
    let webDir: URL
    let cacheDir: URL

    private let libraryFileURL: URL
    private let playlistsFileURL: URL
    private let settingsFileURL: URL
    private let originalWallpapersFileURL: URL
    private let catalogCacheFileURL: URL

    private var settingsSaveWorkItem: DispatchWorkItem?
    private var activeScopedURLs: [UUID: URL] = [:]

    nonisolated static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    nonisolated static let animatedImageExtensions: Set<String> = ["gif", "webp", "apng"]
    nonisolated static let staticImageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic"]
    nonisolated static let webExtensions: Set<String> = ["html", "htm", "hikariweb"]

    nonisolated static var allSupportedExtensions: Set<String> {
        videoExtensions
            .union(animatedImageExtensions)
            .union(staticImageExtensions)
            .union(webExtensions)
    }

    init(customRootURL: URL? = nil) {
        let base = customRootURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Hikari", isDirectory: true)
        self.appSupportURL = base
        self.wallpapersDir = appSupportURL.appendingPathComponent("Wallpapers", isDirectory: true)
        self.thumbnailsDir = appSupportURL.appendingPathComponent("Thumbnails", isDirectory: true)
        self.staticFramesDir = appSupportURL.appendingPathComponent("StaticFrames", isDirectory: true)
        self.webDir = appSupportURL.appendingPathComponent("WebWallpapers", isDirectory: true)
        self.cacheDir = appSupportURL.appendingPathComponent("Cache", isDirectory: true)

        self.libraryFileURL = appSupportURL.appendingPathComponent("library.json")
        self.playlistsFileURL = appSupportURL.appendingPathComponent("playlists.json")
        self.settingsFileURL = appSupportURL.appendingPathComponent("settings.json")
        self.originalWallpapersFileURL = appSupportURL.appendingPathComponent("original_wallpapers.json")
        self.catalogCacheFileURL = cacheDir.appendingPathComponent("catalog_manifest.json")

        let fm = FileManager.default
        for dir in [wallpapersDir, thumbnailsDir, staticFramesDir, webDir, cacheDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    // MARK: - Settings

    func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsFileURL),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func scheduleSaveSettings(_ settings: AppSettings) {
        settingsSaveWorkItem?.cancel()
        let item = DispatchWorkItem { [settingsFileURL] in
            if let data = try? JSONEncoder().encode(settings) {
                try? data.write(to: settingsFileURL, options: .atomic)
            }
        }
        settingsSaveWorkItem = item
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    func flushSaveSettings(_ settings: AppSettings) {
        settingsSaveWorkItem?.cancel()
        settingsSaveWorkItem = nil
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }

    // MARK: - Library & Playlists

    func loadLibrary() -> [WallpaperItem] {
        guard let data = try? Data(contentsOf: libraryFileURL),
              let decoded = try? JSONDecoder().decode([WallpaperItem].self, from: data) else {
            return [.builtInStarlight] + WallpaperItem.builtInShaders
        }
        return decoded
    }

    func saveLibrary(_ wallpapers: [WallpaperItem]) {
        let url = libraryFileURL
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(wallpapers) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func saveLibrarySync(_ wallpapers: [WallpaperItem]) {
        if let data = try? JSONEncoder().encode(wallpapers) {
            try? data.write(to: libraryFileURL, options: .atomic)
        }
    }

    func loadPlaylists() -> [WallpaperPlaylist] {
        guard let data = try? Data(contentsOf: playlistsFileURL),
              let decoded = try? JSONDecoder().decode([WallpaperPlaylist].self, from: data) else {
            return []
        }
        return decoded
    }

    func savePlaylists(_ playlists: [WallpaperPlaylist]) {
        let url = playlistsFileURL
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(playlists) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func saveCatalogCache(_ data: Data) {
        try? data.write(to: catalogCacheFileURL, options: .atomic)
    }

    func loadCatalogCache() -> Data? {
        try? Data(contentsOf: catalogCacheFileURL)
    }

    // MARK: - Original Wallpapers Backup

    func loadOriginalWallpapers() -> [String: String] {
        guard let data = try? Data(contentsOf: originalWallpapersFileURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    func saveOriginalWallpapers(_ map: [String: String]) {
        if let data = try? JSONEncoder().encode(map) {
            try? data.write(to: originalWallpapersFileURL, options: .atomic)
        }
    }

    // MARK: - Backup Export / Import

    func exportBackup(to url: URL, settings: AppSettings, playlists: [WallpaperPlaylist], wallpapers: [WallpaperItem]) throws {
        let payload = HikariBackupPayload(
            version: 1,
            exportedAt: Date(),
            settings: settings,
            playlists: playlists,
            wallpaperMetadata: wallpapers
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)
        try data.write(to: url, options: .atomic)
    }

    func importBackup(from url: URL) throws -> HikariBackupPayload {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HikariBackupPayload.self, from: data)
    }

    // MARK: - Portable .hikaripack Export / Import

    func exportWallpaperPack(item: WallpaperItem, to url: URL) throws {
        var mediaExt: String? = nil
        var mediaBase64: String? = nil
        if item.kind != .shader, let source = videoURL(for: item), source.isFileURL {
            let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            // Keep JSON-embedded packs reasonably bounded (<= 120 MB)
            if size > 0 && size <= 120 * 1024 * 1024 {
                mediaExt = source.pathExtension.lowercased()
                mediaBase64 = try Data(contentsOf: source).base64EncodedString()
            }
        }
        let pack = HikariWallpaperPack(
            version: 1,
            item: item,
            mediaFileExtension: mediaExt,
            mediaBase64: mediaBase64
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(pack)
        try data.write(to: url, options: .atomic)
    }

    func importWallpaperPack(from url: URL) throws -> WallpaperItem {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pack = try decoder.decode(HikariWallpaperPack.self, from: data)

        var newItem = WallpaperItem(
            id: UUID(),
            name: pack.item.name,
            fileName: "",
            kind: pack.item.kind,
            isBuiltIn: false,
            isFavorite: pack.item.isFavorite,
            tags: pack.item.tags,
            previewTimestamp: pack.item.previewTimestamp,
            dominantHex: pack.item.dominantHex,
            isDarkTone: pack.item.isDarkTone,
            shaderConfig: pack.item.shaderConfig,
            webURLString: pack.item.webURLString,
            overrides: pack.item.overrides,
            duration: pack.item.duration,
            resolution: pack.item.resolution,
            addedAt: Date()
        )

        if let b64 = pack.mediaBase64,
           let ext = pack.mediaFileExtension,
           let raw = Data(base64Encoded: b64) {
            let destName = "\(newItem.id.uuidString).\(ext)"
            let destURL = wallpapersDir.appendingPathComponent(destName)
            try raw.write(to: destURL, options: .atomic)
            newItem.fileName = destName
            newItem.fileSizeBytes = Int64(raw.count)
            newItem.contentHash = Self.sha256(of: destURL)
        }
        return newItem
    }

    func writeSharedWidgetState(_ state: SharedWidgetState) {
        let url = appSupportURL.appendingPathComponent("shared_widget_state.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(state) {
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: - File Operations

    func videoURL(for item: WallpaperItem) -> URL? {
        switch item.kind {
        case .shader:
            return nil
        case .web:
            if let s = item.webURLString, let remote = URL(string: s), remote.scheme?.hasPrefix("http") == true {
                return remote
            }
            if !item.fileName.isEmpty {
                let local = webDir.appendingPathComponent(item.fileName)
                if FileManager.default.fileExists(atPath: local.path) { return local }
            }
            return resolveBookmark(for: item)
        case .video, .image:
            if item.isBuiltIn {
                if let bundleURL = Bundle.module.url(forResource: "Starlight", withExtension: "mp4") {
                    return bundleURL
                }
                return Bundle.main.url(forResource: "Starlight", withExtension: "mp4")
            }
            if let resolved = resolveBookmark(for: item) {
                return resolved
            }
            guard !item.fileName.isEmpty else { return nil }
            let url = wallpapersDir.appendingPathComponent(item.fileName)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    private func resolveBookmark(for item: WallpaperItem) -> URL? {
        guard let data = item.bookmarkData else { return nil }
        if let existing = activeScopedURLs[item.id] {
            return FileManager.default.fileExists(atPath: existing.path) ? existing : nil
        }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            return nil
        }
        _ = url.startAccessingSecurityScopedResource()
        activeScopedURLs[item.id] = url
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func thumbnailURL(for id: UUID) -> URL {
        thumbnailsDir.appendingPathComponent("\(id.uuidString).jpg")
    }

    func staticFrameURL(for id: UUID, signature: String = "default") -> URL {
        if signature == "default" {
            return staticFramesDir.appendingPathComponent("\(id.uuidString).jpg")
        }
        let digest = SHA256.hash(data: Data(signature.utf8))
        let short = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        return staticFramesDir.appendingPathComponent("\(id.uuidString)_\(short).jpg")
    }

    func fileExists(for item: WallpaperItem) -> Bool {
        switch item.kind {
        case .shader: return true
        case .web:
            if let s = item.webURLString, s.hasPrefix("http") { return true }
            return videoURL(for: item) != nil
        case .video, .image:
            return videoURL(for: item) != nil
        }
    }

    func importWallpapers(
        from urls: [URL],
        copyMode: ImportCopyMode,
        existingHashes: Set<String>,
        onProgress: @escaping @MainActor (Int, Int) -> Void
    ) async -> ImportReport {
        let wallpapersDir = self.wallpapersDir
        let webDir = self.webDir
        let allowed = Self.allSupportedExtensions

        return await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var expandedURLs: [URL] = []

            for url in urls {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    if let indexHTML = Self.findIndexHTML(in: url) {
                        expandedURLs.append(indexHTML)
                    } else if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: nil) {
                        while let fileURL = enumerator.nextObject() as? URL {
                            if allowed.contains(fileURL.pathExtension.lowercased()) {
                                expandedURLs.append(fileURL)
                            }
                        }
                    }
                } else if allowed.contains(url.pathExtension.lowercased()) {
                    expandedURLs.append(url)
                }
            }

            let total = expandedURLs.count
            var report = ImportReport()
            var seenHashes = existingHashes

            for (index, sourceURL) in expandedURLs.enumerated() {
                await onProgress(index + 1, max(1, total))
                let ext = sourceURL.pathExtension.lowercased()
                let baseName = sourceURL.deletingPathExtension().lastPathComponent
                let id = UUID()

                // Deduplicate by SHA-256 content hash
                if let hash = Self.sha256(of: sourceURL) {
                    if seenHashes.contains(hash) {
                        report.duplicates.append(sourceURL.lastPathComponent)
                        continue
                    }
                    seenHashes.insert(hash)

                    if Self.videoExtensions.contains(ext) {
                        if let item = Self.importVideoOrImage(
                            sourceURL: sourceURL,
                            id: id,
                            name: baseName,
                            ext: ext,
                            kind: .video,
                            hash: hash,
                            wallpapersDir: wallpapersDir,
                            copyMode: copyMode
                        ) {
                            report.imported.append(item)
                        } else {
                            report.failed.append(sourceURL.lastPathComponent)
                        }
                    } else if Self.animatedImageExtensions.contains(ext) {
                        let destName = "\(id.uuidString).mp4"
                        let destURL = wallpapersDir.appendingPathComponent(destName)
                        if Self.convertAnimatedImageToMP4(sourceURL: sourceURL, outputURL: destURL) {
                            let size = (try? destURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
                            report.imported.append(WallpaperItem(
                                id: id,
                                name: baseName,
                                fileName: destName,
                                kind: .video,
                                isBuiltIn: false,
                                isFavorite: false,
                                tags: ["GIF/Loop"],
                                contentHash: hash,
                                fileSizeBytes: size,
                                addedAt: Date()
                            ))
                        } else {
                            report.failed.append(sourceURL.lastPathComponent)
                        }
                    } else if Self.staticImageExtensions.contains(ext) {
                        if let item = Self.importVideoOrImage(
                            sourceURL: sourceURL,
                            id: id,
                            name: baseName,
                            ext: ext,
                            kind: .image,
                            hash: hash,
                            wallpapersDir: wallpapersDir,
                            copyMode: copyMode
                        ) {
                            var imgItem = item
                            imgItem.tags = ["Фото"]
                            report.imported.append(imgItem)
                        } else {
                            report.failed.append(sourceURL.lastPathComponent)
                        }
                    } else if Self.webExtensions.contains(ext) {
                        let destDir = webDir.appendingPathComponent(id.uuidString, isDirectory: true)
                        do {
                            try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                            let destFile = destDir.appendingPathComponent(sourceURL.lastPathComponent)
                            try fm.copyItem(at: sourceURL, to: destFile)
                            report.imported.append(WallpaperItem(
                                id: id,
                                name: baseName,
                                fileName: "\(id.uuidString)/\(sourceURL.lastPathComponent)",
                                kind: .web,
                                isBuiltIn: false,
                                isFavorite: false,
                                tags: ["Web"],
                                contentHash: hash,
                                resolution: "HTML5",
                                addedAt: Date()
                            ))
                        } catch {
                            report.failed.append(sourceURL.lastPathComponent)
                        }
                    }
                } else {
                    report.failed.append(sourceURL.lastPathComponent)
                }
            }

            return report
        }.value
    }

    func importDownloadedVideo(from tempURL: URL, name: String, tags: [String], dominantHex: String?) -> WallpaperItem? {
        let id = UUID()
        let ext = tempURL.pathExtension.isEmpty ? "mp4" : tempURL.pathExtension.lowercased()
        let destFileName = "\(id.uuidString).\(ext)"
        let destURL = wallpapersDir.appendingPathComponent(destFileName)
        do {
            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.moveItem(at: tempURL, to: destURL)
            let size = (try? destURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
            let hash = Self.sha256(of: destURL)
            return WallpaperItem(
                id: id,
                name: name,
                fileName: destFileName,
                kind: .video,
                isBuiltIn: false,
                isFavorite: false,
                tags: tags,
                contentHash: hash,
                dominantHex: dominantHex,
                fileSizeBytes: size,
                addedAt: Date()
            )
        } catch {
            return nil
        }
    }

    func relinkFile(for item: WallpaperItem, newURL: URL) -> WallpaperItem {
        var updated = item
        let bookmark = try? newURL.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        updated.bookmarkData = bookmark
        updated.isMissingOnDisk = false
        updated.contentHash = Self.sha256(of: newURL)
        updated.fileSizeBytes = (try? newURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
        return updated
    }

    func deleteFiles(for item: WallpaperItem) {
        let fm = FileManager.default
        if let scoped = activeScopedURLs.removeValue(forKey: item.id) {
            scoped.stopAccessingSecurityScopedResource()
        }
        if item.bookmarkData == nil && !item.fileName.isEmpty {
            if item.kind == .web {
                let folder = item.fileName.components(separatedBy: "/").first ?? item.fileName
                try? fm.removeItem(at: webDir.appendingPathComponent(folder))
            } else {
                try? fm.removeItem(at: wallpapersDir.appendingPathComponent(item.fileName))
            }
        }
        try? fm.removeItem(at: thumbnailURL(for: item.id))
        removeStaticFrames(for: item.id)
    }

    func removeStaticFrames(for id: UUID) {
        let fm = FileManager.default
        let prefix = id.uuidString
        if let files = try? fm.contentsOfDirectory(at: staticFramesDir, includingPropertiesForKeys: nil) {
            for file in files where file.lastPathComponent.hasPrefix(prefix) {
                try? fm.removeItem(at: file)
            }
        }
    }

    func clearCaches() {
        let fm = FileManager.default
        for dir in [thumbnailsDir, staticFramesDir, cacheDir] {
            if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for file in files {
                    try? fm.removeItem(at: file)
                }
            }
        }
    }

    func openLibraryInFinder() {
        NSWorkspace.shared.open(wallpapersDir)
    }

    func calculateStorageSizeFormatted() async -> String {
        let root = appSupportURL
        return await Task.detached(priority: .utility) {
            var totalBytes: Int64 = 0
            if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) {
                while let fileURL = enumerator.nextObject() as? URL {
                    if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                        totalBytes += Int64(size)
                    }
                }
            }
            return ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        }.value
    }

    // MARK: - Nonisolated Helpers

    nonisolated static func sha256(of url: URL) -> String? {
        guard let stream = InputStream(url: url) else { return nil }
        stream.open()
        defer { stream.close() }
        var hasher = SHA256()
        let bufferSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            if read < 0 { return nil }
            if read == 0 { break }
            buffer.withUnsafeBytes { rawBuf in
                hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: rawBuf.prefix(read)))
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func findIndexHTML(in dir: URL) -> URL? {
        let direct = dir.appendingPathComponent("index.html")
        if FileManager.default.fileExists(atPath: direct.path) { return direct }
        return nil
    }

    nonisolated private static func importVideoOrImage(
        sourceURL: URL,
        id: UUID,
        name: String,
        ext: String,
        kind: WallpaperKind,
        hash: String,
        wallpapersDir: URL,
        copyMode: ImportCopyMode
    ) -> WallpaperItem? {
        let fm = FileManager.default
        if copyMode == .linkByBookmark,
           let bookmark = try? sourceURL.bookmarkData(
               options: [.withSecurityScope],
               includingResourceValuesForKeys: nil,
               relativeTo: nil
           ) {
            let size = (try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
            return WallpaperItem(
                id: id,
                name: name,
                fileName: "",
                kind: kind,
                isBuiltIn: false,
                isFavorite: false,
                contentHash: hash,
                bookmarkData: bookmark,
                fileSizeBytes: size,
                addedAt: Date()
            )
        }

        let destFileName = "\(id.uuidString).\(ext)"
        let destURL = wallpapersDir.appendingPathComponent(destFileName)
        do {
            try fm.copyItem(at: sourceURL, to: destURL)
            let size = (try? destURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
            return WallpaperItem(
                id: id,
                name: name,
                fileName: destFileName,
                kind: kind,
                isBuiltIn: false,
                isFavorite: false,
                contentHash: hash,
                fileSizeBytes: size,
                addedAt: Date()
            )
        } catch {
            return nil
        }
    }

    /// Converts animated GIF / WebP / APNG into a smooth hardware-friendly MP4 loop.
    nonisolated static func convertAnimatedImageToMP4(sourceURL: URL, outputURL: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else { return false }
        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 0, let firstCG = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }

        let width = (firstCG.width / 2) * 2
        let height = (firstCG.height / 2) * 2
        guard width >= 2, height >= 2 else { return false }

        try? FileManager.default.removeItem(at: outputURL)
        guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else { return false }

        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)

        let timescale: CMTimeScale = 600
        var currentTime = CMTime.zero

        for i in 0..<frameCount {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
            var frameDuration = 0.08
            if let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [String: Any] {
                if let gif = props[kCGImagePropertyGIFDictionary as String] as? [String: Any] {
                    frameDuration = (gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double)
                        ?? (gif[kCGImagePropertyGIFDelayTime as String] as? Double)
                        ?? 0.08
                } else if let png = props[kCGImagePropertyPNGDictionary as String] as? [String: Any] {
                    frameDuration = (png[kCGImagePropertyAPNGUnclampedDelayTime as String] as? Double)
                        ?? (png[kCGImagePropertyAPNGDelayTime as String] as? Double)
                        ?? 0.08
                } else if let webp = props[kCGImagePropertyWebPDictionary as String] as? [String: Any] {
                    frameDuration = (webp[kCGImagePropertyWebPUnclampedDelayTime as String] as? Double)
                        ?? (webp[kCGImagePropertyWebPDelayTime as String] as? Double)
                        ?? 0.08
                }
            }
            if frameDuration < 0.02 { frameDuration = 0.08 }

            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.005)
            }
            if let pool = adaptor.pixelBufferPool {
                var pixelBufferOut: CVPixelBuffer?
                if CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBufferOut) == kCVReturnSuccess,
                   let buffer = pixelBufferOut {
                    CVPixelBufferLockBaseAddress(buffer, [])
                    if let ctx = CGContext(
                        data: CVPixelBufferGetBaseAddress(buffer),
                        width: width,
                        height: height,
                        bitsPerComponent: 8,
                        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
                    ) {
                        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
                    }
                    CVPixelBufferUnlockBaseAddress(buffer, [])
                    adaptor.append(buffer, withPresentationTime: currentTime)
                }
            }
            currentTime = CMTimeAdd(currentTime, CMTime(seconds: frameDuration, preferredTimescale: timescale))
        }

        input.markAsFinished()
        let sema = DispatchSemaphore(value: 0)
        writer.finishWriting { sema.signal() }
        sema.wait()
        return writer.status == .completed
    }
}
