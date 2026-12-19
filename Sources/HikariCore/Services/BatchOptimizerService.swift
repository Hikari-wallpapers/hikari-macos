import Foundation

/// Scans the video library for heavy non-HEVC files and estimates disk savings from batch HEVC compression.
enum BatchOptimizerService {
    struct Candidate: Identifiable, Sendable {
        let id: UUID
        let name: String
        let currentBytes: Int64
        var estimatedSavingsBytes: Int64 {
            Int64(Double(currentBytes) * 0.45)
        }
    }

    static func findCandidates(in wallpapers: [WallpaperItem], minBytes: Int64 = 50 * 1024 * 1024) -> [Candidate] {
        wallpapers.compactMap { item in
            guard item.kind == .video,
                  !item.isBuiltIn,
                  !item.tags.contains("HEVC"),
                  let bytes = item.fileSizeBytes,
                  bytes >= minBytes else {
                return nil
            }
            return Candidate(id: item.id, name: item.name, currentBytes: bytes)
        }
    }

    static func totalEstimatedSavings(for candidates: [Candidate]) -> Int64 {
        candidates.reduce(0) { $0 + $1.estimatedSavingsBytes }
    }
}
