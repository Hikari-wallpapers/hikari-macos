import Foundation

/// Enforces an LRU disk budget across cache directories (Thumbnails & StaticFrames).
enum CacheEvictionService {
    @discardableResult
    static func evictIfNeeded(in directories: [URL], maxBytes: Int64) -> Int64 {
        guard maxBytes > 0 else { return 0 }
        let fm = FileManager.default
        struct Entry {
            let url: URL
            let size: Int64
            let accessDate: Date
        }

        var entries: [Entry] = []
        var totalSize: Int64 = 0

        for dir in directories {
            guard let urls = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in urls {
                guard let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                      let size = vals.fileSize else { continue }
                let s = Int64(size)
                totalSize += s
                entries.append(Entry(
                    url: url,
                    size: s,
                    accessDate: vals.contentModificationDate ?? .distantPast
                ))
            }
        }

        guard totalSize > maxBytes else { return 0 }
        entries.sort { $0.accessDate < $1.accessDate } // oldest first

        var freed: Int64 = 0
        for entry in entries {
            guard totalSize - freed > maxBytes else { break }
            if (try? fm.removeItem(at: entry.url)) != nil {
                freed += entry.size
            }
        }
        return freed
    }
}
