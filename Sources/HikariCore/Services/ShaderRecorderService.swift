import AppKit
import AVFoundation
import Foundation

enum RecorderResolutionPreset: String, CaseIterable, Identifiable, Sendable {
    case hd720
    case fullHD1080
    case qhd1440
    case uhd4K
    case iphonePortrait

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hd720: return "720p"
        case .fullHD1080: return "1080p"
        case .qhd1440: return "1440p"
        case .uhd4K: return "4K"
        case .iphonePortrait: return "iPhone 9:16"
        }
    }

    var size: CGSize {
        switch self {
        case .hd720: return CGSize(width: 1280, height: 720)
        case .fullHD1080: return CGSize(width: 1920, height: 1080)
        case .qhd1440: return CGSize(width: 2560, height: 1440)
        case .uhd4K: return CGSize(width: 3840, height: 2160)
        case .iphonePortrait: return CGSize(width: 1080, height: 1920)
        }
    }
}

/// Records any procedural or custom Metal shader into a smooth MP4/HEVC video file.
enum ShaderRecorderService {
    static func recordShader(
        config: ShaderWallpaperConfig,
        outputURL: URL,
        size: CGSize = CGSize(width: 1280, height: 720),
        durationSeconds: Double = 6.0,
        fps: Int = 30,
        useHEVC: Bool = false,
        onProgress: (@MainActor (Double) -> Void)? = nil
    ) async throws -> URL {
        let width = (Int(size.width) / 2) * 2
        let height = (Int(size.height) / 2) * 2
        let totalFrames = max(1, Int(durationSeconds * Double(fps)))

        try? FileManager.default.removeItem(at: outputURL)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let codec: AVVideoCodecType = useHEVC ? .hevc : .h264
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "HikariRecorder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to start writer"])
        }
        writer.startSession(atSourceTime: .zero)

        let timescale: CMTimeScale = 600
        let frameDelta = CMTime(value: Int64(timescale) / Int64(max(1, fps)), timescale: timescale)

        for i in 0..<totalFrames {
            try Task.checkCancellation()
            let t = Float(i) / Float(max(1, fps)) * Float(max(0.1, config.speed))
            let nsImage = MetalShaderWallpaperView.renderPreviewImage(config: config, size: CGSize(width: width, height: height), time: t)
            guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }

            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            if let pool = adaptor.pixelBufferPool {
                var pb: CVPixelBuffer?
                if CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let buffer = pb {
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
                    let pts = CMTimeMultiply(frameDelta, multiplier: Int32(i))
                    adaptor.append(buffer, withPresentationTime: pts)
                }
            }
            if let onProgress {
                let p = Double(i + 1) / Double(totalFrames)
                await onProgress(p)
            }
        }

        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw writer.error ?? NSError(domain: "HikariRecorder", code: 2, userInfo: [NSLocalizedDescriptionKey: "Recording failed"])
        }
        return outputURL
    }
}
