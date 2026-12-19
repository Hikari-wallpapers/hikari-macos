import CryptoKit
import Foundation

/// A group of library items sharing identical file content.
struct DuplicateWallpaperGroup: Equatable, Sendable {
    let sha256: String
    let fileSizeBytes: Int64
    let itemIDs: [UUID]

    var reclaimableBytes: Int64 {
        guard itemIDs.count > 1 else { return 0 }
        return fileSizeBytes * Int64(itemIDs.count - 1)
    }
}

/// Summary report of library disk health and potential cleanup savings.
struct LibraryIntegrityReport: Equatable, Sendable {
    let scannedCount: Int
    let missingItemIDs: [UUID]
    let duplicateGroups: [DuplicateWallpaperGroup]
    let orphanFiles: [String]

    var totalReclaimableBytes: Int64 {
        duplicateGroups.reduce(0) { $0 + $1.reclaimableBytes }
    }

    var isHealthy: Bool {
        missingItemIDs.isEmpty && duplicateGroups.isEmpty && orphanFiles.isEmpty
    }

    var formattedReclaimable: String {
        ByteCountFormatter.string(fromByteCount: totalReclaimableBytes, countStyle: .file)
    }
}

/// Scans a wallpaper library directory for missing files, exact duplicates, and orphans.
enum LibraryIntegrityService {
    static func scan(
        items: [WallpaperItem],
        mediaDirectory: URL,
        fileManager: FileManager = .default
    ) -> LibraryIntegrityReport {
        var missingIDs: [UUID] = []
        var referencedFiles = Set<String>()
        var filesBySize: [Int64: [(UUID, URL)]] = [:]

        for item in items where !item.isBuiltIn && (item.kind == .video || item.kind == .image) {
            let fileName = item.fileName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fileName.isEmpty else {
                missingIDs.append(item.id)
                continue
            }
            referencedFiles.insert(fileName)
            let fileURL = mediaDirectory.appendingPathComponent(fileName)
            guard fileManager.fileExists(atPath: fileURL.path) else {
                missingIDs.append(item.id)
                continue
            }
            if let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
               let size = attrs[.size] as? Int64, size > 0 {
                filesBySize[size, default: []].append((item.id, fileURL))
            }
        }

        // Only hash files whose byte size collides — fast O(n) for unique files.
        var duplicateGroups: [DuplicateWallpaperGroup] = []
        for (size, candidates) in filesBySize where candidates.count > 1 {
            var byHash: [String: [UUID]] = [:]
            for (id, url) in candidates {
                if let hash = sha256(for: url) {
                    byHash[hash, default: []].append(id)
                }
            }
            for (hash, ids) in byHash where ids.count > 1 {
                duplicateGroups.append(
                    DuplicateWallpaperGroup(
                        sha256: hash,
                        fileSizeBytes: size,
                        itemIDs: ids
                    )
                )
            }
        }
        duplicateGroups.sort { $0.reclaimableBytes > $1.reclaimableBytes }

        var orphans: [String] = []
        if let dirContents = try? fileManager.contentsOfDirectory(atPath: mediaDirectory.path) {
            for entry in dirContents where !entry.hasPrefix(".") && !referencedFiles.contains(entry) {
                orphans.append(entry)
            }
            orphans.sort()
        }

        return LibraryIntegrityReport(
            scannedCount: items.count,
            missingItemIDs: missingIDs,
            duplicateGroups: duplicateGroups,
            orphanFiles: orphans
        )
    }

    static func sha256(for url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 64 * 1024)
            guard !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
