import AVFoundation
import Foundation

/// Shares a single hardware-accelerated AVQueuePlayer + AVPlayerLooper per unique video URL.
/// On multi-monitor setups displaying the same wallpaper, only 1 video decoder runs in hardware,
/// cutting GPU/CPU/RAM usage by 2x-3x and keeping all screens frame-synchronized.
@MainActor
final class SharedPlayerPool {
    @MainActor
    private final class Entry {
        let url: URL
        let player: AVQueuePlayer
        let looper: AVPlayerLooper
        var refCount: Int = 0
        var failureObserver: NSObjectProtocol?
        var stalledObserver: NSObjectProtocol?
        var isExplicitlyPaused: Bool

        init(url: URL, playbackSpeed: Double, isMuted: Bool, volume: Double, paused: Bool) {
            self.url = url
            self.isExplicitlyPaused = paused

            let asset = AVURLAsset(url: url, options: [
                AVURLAssetPreferPreciseDurationAndTimingKey: false
            ])
            let templateItem = AVPlayerItem(asset: asset)
            templateItem.preferredForwardBufferDuration = 1.0
            templateItem.canUseNetworkResourcesForLiveStreamingWhilePaused = false

            let player = AVQueuePlayer()
            player.isMuted = isMuted
            player.volume = Float(volume)
            player.automaticallyWaitsToMinimizeStalling = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.defaultRate = Float(playbackSpeed)

            let looper = AVPlayerLooper(player: player, templateItem: templateItem)

            self.player = player
            self.looper = looper

            if !paused {
                player.playImmediately(atRate: Float(playbackSpeed))
            }

            // Filter strictly by notifications whose object is an item belonging to this player
            self.failureObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let failedItem = note.object as? AVPlayerItem else { return }
                Task { @MainActor [weak self] in
                    guard let self,
                          !self.isExplicitlyPaused,
                          self.owns(item: failedItem),
                          self.player.defaultRate > 0 else { return }
                    self.player.seek(to: .zero)
                    self.player.playImmediately(atRate: self.player.defaultRate)
                }
            }

            self.stalledObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemPlaybackStalled,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let stalledItem = note.object as? AVPlayerItem else { return }
                Task { @MainActor [weak self] in
                    guard let self,
                          !self.isExplicitlyPaused,
                          self.owns(item: stalledItem),
                          self.player.defaultRate > 0 else { return }
                    self.player.playImmediately(atRate: self.player.defaultRate)
                }
            }
        }

        private func owns(item: AVPlayerItem) -> Bool {
            if player.currentItem === item { return true }
            if player.items().contains(where: { $0 === item }) { return true }
            if looper.loopingPlayerItems.contains(where: { $0 === item }) { return true }
            return false
        }

        func teardown() {
            if let obs = failureObserver {
                NotificationCenter.default.removeObserver(obs)
                failureObserver = nil
            }
            if let obs = stalledObserver {
                NotificationCenter.default.removeObserver(obs)
                stalledObserver = nil
            }
            player.pause()
            looper.disableLooping()
            player.removeAllItems()
        }
    }

    private var entries: [URL: Entry] = [:]

    var activeDecoderCount: Int {
        entries.count
    }

    func refCount(for url: URL) -> Int {
        entries[url]?.refCount ?? 0
    }

    func acquirePlayer(
        for url: URL,
        playbackSpeed: Double,
        isMuted: Bool,
        volume: Double,
        paused: Bool
    ) -> AVQueuePlayer {
        if let existing = entries[url] {
            existing.refCount += 1
            applyPlayback(to: existing, speed: playbackSpeed, isMuted: isMuted, volume: volume, paused: paused)
            return existing.player
        }

        let entry = Entry(
            url: url,
            playbackSpeed: playbackSpeed,
            isMuted: isMuted,
            volume: volume,
            paused: paused
        )
        entry.refCount = 1
        entries[url] = entry
        return entry.player
    }

    func releasePlayer(for url: URL) {
        guard let entry = entries[url] else { return }
        entry.refCount -= 1
        if entry.refCount <= 0 {
            entry.teardown()
            entries.removeValue(forKey: url)
        }
    }

    func applyPlayback(
        for url: URL,
        speed: Double,
        isMuted: Bool,
        volume: Double,
        paused: Bool
    ) {
        guard let entry = entries[url] else { return }
        applyPlayback(to: entry, speed: speed, isMuted: isMuted, volume: volume, paused: paused)
    }

    func applyPlaybackToAll(speed: Double, isMuted: Bool, volume: Double, paused: Bool) {
        for entry in entries.values {
            applyPlayback(to: entry, speed: speed, isMuted: isMuted, volume: volume, paused: paused)
        }
    }

    /// Ensures decoders resume cleanly after macOS wake from sleep or Space transitions.
    func recoverPlaybackIfNeeded(speed: Double, paused: Bool) {
        guard !paused else { return }
        let rate = Float(speed)
        for entry in entries.values {
            entry.isExplicitlyPaused = false
            entry.player.defaultRate = rate
            if entry.player.rate == 0 || entry.player.timeControlStatus == .paused {
                entry.player.playImmediately(atRate: rate)
            }
        }
    }

    func stopAll() {
        for entry in entries.values {
            entry.teardown()
        }
        entries.removeAll()
    }

    private func applyPlayback(
        to entry: Entry,
        speed: Double,
        isMuted: Bool,
        volume: Double,
        paused: Bool
    ) {
        entry.isExplicitlyPaused = paused
        let rate = Float(speed)
        entry.player.isMuted = isMuted
        entry.player.volume = Float(volume)
        entry.player.defaultRate = rate

        if paused {
            if entry.player.rate != 0 {
                entry.player.pause()
            }
        } else {
            if abs(entry.player.rate - rate) > 0.01 || entry.player.timeControlStatus != .playing {
                entry.player.playImmediately(atRate: rate)
            }
        }
    }
}
