import AVFoundation
import Foundation

/// Built-in video tools: trimming, seamless crossfade loop maker, and HEVC optimization.
enum MediaProcessingService {
    static func exportTrimmedVideo(
        sourceURL: URL,
        startSeconds: Double,
        endSeconds: Double,
        seamlessCrossfadeSeconds: Double,
        optimizeHEVC: Bool,
        outputURL: URL
    ) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let totalDuration = CMTimeGetSeconds(try await asset.load(.duration))
        let safeStart = max(0, min(startSeconds, max(0, totalDuration - 0.5)))
        let safeEnd = max(safeStart + 0.5, min(endSeconds, totalDuration))

        let composition = AVMutableComposition()
        guard let sourceVideoTrack = try await asset.loadTracks(withMediaType: .video).first,
              let compVideoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "HikariMedia", code: 1, userInfo: [NSLocalizedDescriptionKey: "Видеодорожка не найдена"])
        }

        let naturalSize = try await sourceVideoTrack.load(.naturalSize)
        let preferredTransform = try await sourceVideoTrack.load(.preferredTransform)
        compVideoTrack.preferredTransform = preferredTransform

        let timeRange = CMTimeRange(
            start: CMTime(seconds: safeStart, preferredTimescale: 600),
            end: CMTime(seconds: safeEnd, preferredTimescale: 600)
        )

        let clipDuration = safeEnd - safeStart
        let crossfade = min(max(0, seamlessCrossfadeSeconds), clipDuration * 0.25)

        var videoComposition: AVMutableVideoComposition?

        if crossfade >= 0.25,
           let compTailTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            compTailTrack.preferredTransform = preferredTransform
            let mainStart = CMTime(seconds: safeStart + crossfade, preferredTimescale: 600)
            let mainDuration = CMTime(seconds: clipDuration - crossfade, preferredTimescale: 600)
            try compVideoTrack.insertTimeRange(CMTimeRange(start: mainStart, duration: mainDuration), of: sourceVideoTrack, at: .zero)

            let overlapStart = CMTime(seconds: safeStart, preferredTimescale: 600)
            let overlapDuration = CMTime(seconds: crossfade, preferredTimescale: 600)
            let tailInsertAt = CMTime(seconds: max(0, clipDuration - crossfade * 2), preferredTimescale: 600)
            try compTailTrack.insertTimeRange(CMTimeRange(start: overlapStart, duration: overlapDuration), of: sourceVideoTrack, at: tailInsertAt)

            let vc = AVMutableVideoComposition()
            let transformed = naturalSize.applying(preferredTransform)
            vc.renderSize = CGSize(width: abs(transformed.width), height: abs(transformed.height))
            vc.frameDuration = CMTime(value: 1, timescale: 30)

            let mainInstruction = AVMutableVideoCompositionInstruction()
            mainInstruction.timeRange = CMTimeRange(start: .zero, duration: mainDuration)

            let baseLayer = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoTrack)
            baseLayer.setTransform(preferredTransform, at: .zero)
            baseLayer.setOpacityRamp(
                fromStartOpacity: 1.0,
                toEndOpacity: 0.0,
                timeRange: CMTimeRange(start: tailInsertAt, duration: overlapDuration)
            )

            let tailLayer = AVMutableVideoCompositionLayerInstruction(assetTrack: compTailTrack)
            tailLayer.setTransform(preferredTransform, at: .zero)
            tailLayer.setOpacityRamp(
                fromStartOpacity: 0.0,
                toEndOpacity: 1.0,
                timeRange: CMTimeRange(start: tailInsertAt, duration: overlapDuration)
            )

            mainInstruction.layerInstructions = [tailLayer, baseLayer]
            vc.instructions = [mainInstruction]
            videoComposition = vc
        } else {
            try compVideoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: .zero)
        }

        if let sourceAudioTrack = try? await asset.loadTracks(withMediaType: .audio).first,
           let compAudioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? compAudioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: .zero)
        }

        let preset = optimizeHEVC ? AVAssetExportPresetHEVC1920x1080 : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: composition, presetName: preset) else {
            throw NSError(domain: "HikariMedia", code: 2, userInfo: [NSLocalizedDescriptionKey: "Не удалось создать AVAssetExportSession"])
        }

        try? FileManager.default.removeItem(at: outputURL)
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        if let vc = videoComposition {
            session.videoComposition = vc
        }

        await session.export()

        if session.status == .completed {
            return outputURL
        }
        throw session.error ?? NSError(domain: "HikariMedia", code: 3, userInfo: [NSLocalizedDescriptionKey: "Ошибка экспорта видео"])
    }
}
