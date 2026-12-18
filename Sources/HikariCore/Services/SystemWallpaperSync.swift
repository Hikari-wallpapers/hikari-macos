import AppKit
import AVFoundation
import CoreImage
import Foundation

/// Synchronizes the static macOS desktop wallpaper with a high-resolution frame
/// (including active visual effects!) across every macOS Space.
@MainActor
final class SystemWallpaperSync {
    private let storage: StorageService
    private var originalWallpapers: [String: String]
    private var lastAppliedSignature: [String: String] = [:]
    private var pendingDebounceWorkItem: DispatchWorkItem?

    init(storage: StorageService) {
        self.storage = storage
        self.originalWallpapers = storage.loadOriginalWallpapers()
    }

    func captureOriginalWallpapersIfNeeded() {
        let workspace = NSWorkspace.shared
        let framesPath = storage.staticFramesDir.path
        var changed = false

        for screen in NSScreen.screens {
            let key = screen.hikariDisplayID
            guard originalWallpapers[key] == nil else { continue }
            if let currentURL = workspace.desktopImageURL(for: screen),
               !currentURL.path.hasPrefix(framesPath) {
                originalWallpapers[key] = currentURL.path
                changed = true
            }
        }

        if changed {
            storage.saveOriginalWallpapers(originalWallpapers)
        }
    }

    func syncDebounced(
        item: WallpaperItem,
        videoURL: URL?,
        for screens: [NSScreen],
        scalingMode: VideoScalingMode,
        effects: VisualEffectsSettings,
        delay: TimeInterval = 0.65
    ) {
        pendingDebounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.sync(
                item: item,
                videoURL: videoURL,
                for: screens,
                scalingMode: scalingMode,
                effects: effects
            )
        }
        pendingDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func sync(
        item: WallpaperItem,
        videoURL: URL?,
        for screens: [NSScreen],
        scalingMode: VideoScalingMode,
        effects: VisualEffectsSettings,
        force: Bool = false
    ) {
        captureOriginalWallpapersIfNeeded()

        let ts = item.previewTimestamp ?? 0.5
        let sig = "\(item.id.uuidString)|\(scalingMode.rawValue)|\(String(format: "%.2f", ts))|\(effects.effectSignature)"
        let frameURL = storage.staticFrameURL(for: item.id, signature: sig)

        let targetScreens = screens.filter { screen in
            if force { return true }
            let currentSystemURL = NSWorkspace.shared.desktopImageURL(for: screen)
            if currentSystemURL?.path != frameURL.path {
                return true
            }
            return lastAppliedSignature[screen.hikariDisplayID] != sig
        }

        guard !targetScreens.isEmpty else { return }

        if FileManager.default.fileExists(atPath: frameURL.path) {
            applyStaticImage(frameURL, to: targetScreens, scalingMode: scalingMode, signature: sig)
            return
        }

        Task { [weak self] in
            let generated = await Task.detached(priority: .utility) { () -> Bool in
                guard let baseCG = Self.extractBaseCGImage(item: item, videoURL: videoURL, timestamp: ts) else {
                    return false
                }
                let finalCG = Self.applyEffects(to: baseCG, effects: effects)
                let bitmapRep = NSBitmapImageRep(cgImage: finalCG)
                guard let jpegData = bitmapRep.representation(using: .jpeg, properties: [.compressionFactor: 0.90]) else {
                    return false
                }
                do {
                    try jpegData.write(to: frameURL, options: .atomic)
                    return true
                } catch {
                    return false
                }
            }.value
            guard generated else { return }
            self?.applyStaticImage(frameURL, to: targetScreens, scalingMode: scalingMode, signature: sig)
        }
    }

    func restoreOriginalWallpapers() {
        let workspace = NSWorkspace.shared
        for screen in NSScreen.screens {
            let key = screen.hikariDisplayID
            if let path = originalWallpapers[key] {
                let url = URL(fileURLWithPath: path)
                if FileManager.default.fileExists(atPath: url.path) {
                    try? workspace.setDesktopImageURL(url, for: screen, options: [:])
                }
            }
        }
        lastAppliedSignature.removeAll()
    }

    func resetSignatures() {
        lastAppliedSignature.removeAll()
    }

    private func applyStaticImage(
        _ imageURL: URL,
        to screens: [NSScreen],
        scalingMode: VideoScalingMode,
        signature: String
    ) {
        let workspace = NSWorkspace.shared
        var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
        switch scalingMode {
        case .fill:
            options[.imageScaling] = NSImageScaling.scaleProportionallyUpOrDown.rawValue
            options[.allowClipping] = true
        case .fit:
            options[.imageScaling] = NSImageScaling.scaleProportionallyUpOrDown.rawValue
            options[.allowClipping] = false
        case .stretch:
            options[.imageScaling] = NSImageScaling.scaleAxesIndependently.rawValue
            options[.allowClipping] = false
        }

        for screen in screens {
            try? workspace.setDesktopImageURL(imageURL, for: screen, options: options)
            lastAppliedSignature[screen.hikariDisplayID] = signature
        }
    }

    nonisolated private static func extractBaseCGImage(item: WallpaperItem, videoURL: URL?, timestamp: Double) -> CGImage? {
        switch item.kind {
        case .shader:
            let cfg = item.shaderConfig ?? ShaderWallpaperConfig()
            let img = MetalShaderWallpaperView.renderPreviewImage(config: cfg, size: CGSize(width: 1920, height: 1080))
            return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
        case .web:
            return nil
        case .image:
            guard let videoURL, let img = NSImage(contentsOf: videoURL) else { return nil }
            return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
        case .video:
            guard let videoURL else { return nil }
            let asset = AVURLAsset(url: videoURL)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
            let times = [
                CMTime(seconds: max(0, timestamp), preferredTimescale: 600),
                CMTime(seconds: 0.0, preferredTimescale: 600)
            ]
            for time in times {
                if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
                    return cgImage
                }
            }
            return nil
        }
    }

    nonisolated static func applyEffects(to cgImage: CGImage, effects: VisualEffectsSettings) -> CGImage {
        guard !effects.isDefault else { return cgImage }
        var image = CIImage(cgImage: cgImage)
        let originalExtent = image.extent

        if effects.needsCoreImageFilters {
            if let filters = DesktopWallpaperWindow.buildCoreImageFilters(from: effects) {
                for filter in filters {
                    filter.setValue(image, forKey: kCIInputImageKey)
                    if let out = filter.outputImage {
                        image = out.cropped(to: originalExtent)
                    }
                }
            }
        }

        if effects.tintOpacity > 0.005 {
            let nsColor = NSColor.fromHex(effects.tintHex, default: .clear)
                .withAlphaComponent(CGFloat(effects.tintOpacity))
            if let ciColor = CIColor(color: nsColor) {
                let overlay = CIImage(color: ciColor).cropped(to: originalExtent)
                if let comp = CIFilter(name: "CISourceOverCompositing", parameters: [
                    kCIInputImageKey: overlay,
                    kCIInputBackgroundImageKey: image
                ]), let out = comp.outputImage {
                    image = out.cropped(to: originalExtent)
                }
            }
        }

        if effects.dimmingOpacity > 0.005 {
            let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(effects.dimmingOpacity)))
                .cropped(to: originalExtent)
            if let comp = CIFilter(name: "CISourceOverCompositing", parameters: [
                kCIInputImageKey: black,
                kCIInputBackgroundImageKey: image
            ]), let out = comp.outputImage {
                image = out.cropped(to: originalExtent)
            }
        }

        let context = CIContext()
        return context.createCGImage(image, from: originalExtent) ?? cgImage
    }
}

extension NSScreen {
    var hikariDisplayID: String {
        if let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return "display-\(number.uint32Value)"
        }
        return localizedName
    }
}
