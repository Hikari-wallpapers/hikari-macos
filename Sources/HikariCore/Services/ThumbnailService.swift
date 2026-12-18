import AppKit
import AVFoundation
import CoreImage
import Foundation

struct VideoMetadata: Sendable {
    let duration: Double?
    let resolution: String?
    let fileSizeBytes: Int64?
    let dominantHex: String?
    let isDarkTone: Bool?
}

@MainActor
final class ThumbnailService: ObservableObject {
    @Published private(set) var loadedCount: Int = 0

    private let cache = NSCache<NSUUID, NSImage>()
    private var inFlight: Set<UUID> = []
    private let storage: StorageService

    init(storage: StorageService) {
        self.storage = storage
        self.cache.countLimit = 100
        self.cache.totalCostLimit = 80 * 1024 * 1024
    }

    func thumbnail(for item: WallpaperItem) -> NSImage? {
        if let cached = cache.object(forKey: item.id as NSUUID) {
            return cached
        }
        if item.kind == .shader {
            let cfg = item.shaderConfig ?? ShaderWallpaperConfig()
            let img = MetalShaderWallpaperView.renderPreviewImage(config: cfg, size: CGSize(width: 480, height: 270))
            cache.setObject(img, forKey: item.id as NSUUID)
            return img
        }
        let diskURL = storage.thumbnailURL(for: item.id)
        if let diskImage = NSImage(contentsOf: diskURL) {
            cache.setObject(diskImage, forKey: item.id as NSUUID)
            return diskImage
        }
        return nil
    }

    func thumbnail(for id: UUID) -> NSImage? {
        if let cached = cache.object(forKey: id as NSUUID) {
            return cached
        }
        let diskURL = storage.thumbnailURL(for: id)
        if let diskImage = NSImage(contentsOf: diskURL) {
            cache.setObject(diskImage, forKey: id as NSUUID)
            return diskImage
        }
        return nil
    }

    func loadThumbnailAndMetadata(
        for item: WallpaperItem,
        videoURL: URL?,
        forceRefresh: Bool = false,
        onMetadata: @escaping (VideoMetadata) -> Void
    ) {
        let itemID = item.id
        if item.kind == .shader {
            if forceRefresh || cache.object(forKey: itemID as NSUUID) == nil {
                let cfg = item.shaderConfig ?? ShaderWallpaperConfig()
                let img = MetalShaderWallpaperView.renderPreviewImage(config: cfg, size: CGSize(width: 480, height: 270))
                cache.setObject(img, forKey: itemID as NSUUID)
                loadedCount &+= 1
            }
            return
        }

        guard let videoURL else { return }
        if forceRefresh {
            cache.removeObject(forKey: itemID as NSUUID)
            try? FileManager.default.removeItem(at: storage.thumbnailURL(for: itemID))
        }

        let hasThumb = !forceRefresh && thumbnail(for: itemID) != nil
        let needsMeta = forceRefresh
            || item.duration == nil
            || item.resolution == nil
            || item.fileSizeBytes == nil
            || item.dominantHex == nil

        guard (!hasThumb || needsMeta), !inFlight.contains(itemID) else { return }
        inFlight.insert(itemID)

        let thumbURL = storage.thumbnailURL(for: itemID)
        let timestamp = item.previewTimestamp ?? 0.5
        let kind = item.kind

        Task { [weak self] in
            let result = await Task.detached(priority: .utility) { () -> (Data?, VideoMetadata) in
                if kind == .image {
                    let fileSize = (try? videoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
                    var thumbData: Data? = nil
                    var resStr: String? = nil
                    var domHex: String? = nil
                    var isDark: Bool? = nil

                    if let nsImg = NSImage(contentsOf: videoURL),
                       let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        resStr = "\(cgImg.width)×\(cgImg.height)"
                        let palette = Self.extractDominantColor(from: cgImg)
                        domHex = palette.hex
                        isDark = palette.isDark
                        if !hasThumb, let resized = Self.resizeCGImage(cgImg, maxSize: CGSize(width: 480, height: 270)) {
                            let rep = NSBitmapImageRep(cgImage: resized)
                            if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84]) {
                                try? data.write(to: thumbURL, options: .atomic)
                                thumbData = data
                            }
                        }
                    }
                    return (thumbData, VideoMetadata(duration: nil, resolution: resStr, fileSizeBytes: fileSize, dominantHex: domHex, isDarkTone: isDark))
                }

                let asset = AVURLAsset(url: videoURL)
                let durationSeconds = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) }
                let fileSize = (try? videoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }

                var resolutionStr: String? = nil
                if let tracks = try? await asset.loadTracks(withMediaType: .video),
                   let track = tracks.first,
                   let size = try? await track.load(.naturalSize),
                   let transform = try? await track.load(.preferredTransform) {
                    let transformed = size.applying(transform)
                    let w = Int(abs(transformed.width).rounded())
                    let h = Int(abs(transformed.height).rounded())
                    if w > 0 && h > 0 {
                        resolutionStr = "\(w)×\(h)"
                    }
                }

                var thumbData: Data? = nil
                var domHex: String? = nil
                var isDark: Bool? = nil

                if !hasThumb, let existing = try? Data(contentsOf: thumbURL), !forceRefresh {
                    thumbData = existing
                    if let existingImg = NSImage(data: existing)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        let palette = Self.extractDominantColor(from: existingImg)
                        domHex = palette.hex
                        isDark = palette.isDark
                    }
                } else {
                    let generator = AVAssetImageGenerator(asset: asset)
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: 480, height: 270)
                    let clampedTime = max(0, min(timestamp, max(0, (durationSeconds ?? 1) - 0.1)))
                    let time = CMTime(seconds: clampedTime, preferredTimescale: 600)
                    if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
                        let palette = Self.extractDominantColor(from: cgImage)
                        domHex = palette.hex
                        isDark = palette.isDark
                        if !hasThumb {
                            let rep = NSBitmapImageRep(cgImage: cgImage)
                            if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84]) {
                                try? data.write(to: thumbURL, options: .atomic)
                                thumbData = data
                            }
                        }
                    }
                }

                let meta = VideoMetadata(
                    duration: (durationSeconds?.isFinite == true && (durationSeconds ?? 0) > 0) ? durationSeconds : nil,
                    resolution: resolutionStr,
                    fileSizeBytes: fileSize,
                    dominantHex: domHex,
                    isDarkTone: isDark
                )
                return (thumbData, meta)
            }.value

            guard let self else { return }
            self.inFlight.remove(itemID)
            if let data = result.0, let image = NSImage(data: data) {
                self.cache.setObject(image, forKey: itemID as NSUUID)
                self.loadedCount &+= 1
            }
            onMetadata(result.1)
        }
    }

    func removeCached(for id: UUID) {
        cache.removeObject(forKey: id as NSUUID)
    }

    func clearMemoryCache() {
        cache.removeAllObjects()
        loadedCount &+= 1
    }

    // MARK: - Dominant Color Extraction

    nonisolated static func extractDominantColor(from cgImage: CGImage) -> (hex: String, isDark: Bool) {
        let ciImage = CIImage(cgImage: cgImage)
        let extentVector = CIVector(x: ciImage.extent.origin.x, y: ciImage.extent.origin.y, z: ciImage.extent.size.width, w: ciImage.extent.size.height)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ciImage, kCIInputExtentKey: extentVector]),
              let outputImage = filter.outputImage else {
            return ("#1C1C1E", true)
        }

        var bitmap = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: kCFNull as Any])
        context.render(outputImage, toBitmap: &bitmap, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)

        let r = Double(bitmap[0]) / 255.0
        let g = Double(bitmap[1]) / 255.0
        let b = Double(bitmap[2]) / 255.0
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let hex = String(format: "#%02X%02X%02X", bitmap[0], bitmap[1], bitmap[2])
        return (hex, luminance < 0.55)
    }

    nonisolated private static func resizeCGImage(_ cgImage: CGImage, maxSize: CGSize) -> CGImage? {
        let ratio = min(maxSize.width / CGFloat(cgImage.width), maxSize.height / CGFloat(cgImage.height), 1.0)
        let w = max(1, Int((CGFloat(cgImage.width) * ratio).rounded()))
        let h = max(1, Int((CGFloat(cgImage.height) * ratio).rounded()))
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
