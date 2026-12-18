import Foundation

struct CatalogWallpaperEntry: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let category: String
    let tags: [String]
    let previewURLString: String?
    let videoURLString: String
    let resolution: String
    let fileSizeBytes: Int64?
    let license: String
    let dominantHex: String?
    let author: String?

    var previewURL: URL? {
        guard let s = previewURLString, !s.isEmpty else { return nil }
        return URL(string: s)
    }

    var videoURL: URL? {
        URL(string: videoURLString)
    }

    var formattedSize: String? {
        guard let bytes = fileSizeBytes, bytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct CatalogManifest: Codable, Sendable {
    let version: Int
    let updatedAt: String?
    let items: [CatalogWallpaperEntry]
}

extension NSColorHexHelper {
    // kept in Color+Hex.swift
}

enum NSColorHexHelper {}
