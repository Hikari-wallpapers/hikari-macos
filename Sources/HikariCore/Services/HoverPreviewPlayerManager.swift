import AVFoundation
import Foundation

/// Single reusable muted AVPlayer for smooth live video hover previews across Gallery cards.
@MainActor
final class HoverPreviewPlayerManager: ObservableObject {
    @Published private(set) var activeItemID: UUID?
    let player: AVQueuePlayer = {
        let p = AVQueuePlayer()
        p.isMuted = true
        p.preventsDisplaySleepDuringVideoPlayback = false
        p.automaticallyWaitsToMinimizeStalling = false
        return p
    }()

    private var looper: AVPlayerLooper?
    private var debounceTask: Task<Void, Never>?

    func requestPreview(itemID: UUID, videoURL: URL) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }
            self.startPreview(itemID: itemID, videoURL: videoURL)
        }
    }

    func stopPreview(itemID: UUID? = nil) {
        if let itemID, activeItemID != itemID {
            debounceTask?.cancel()
            return
        }
        debounceTask?.cancel()
        debounceTask = nil
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        activeItemID = nil
    }

    private func startPreview(itemID: UUID, videoURL: URL) {
        guard activeItemID != itemID else { return }
        stopPreview()
        let asset = AVURLAsset(url: videoURL, options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: false
        ])
        let template = AVPlayerItem(asset: asset)
        template.preferredForwardBufferDuration = 0.8
        looper = AVPlayerLooper(player: player, templateItem: template)
        activeItemID = itemID
        player.playImmediately(atRate: 1.0)
    }
}
