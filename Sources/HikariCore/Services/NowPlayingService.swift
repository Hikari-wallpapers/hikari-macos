import Foundation

struct NowPlayingTrack: Equatable, Sendable {
    var title: String
    var artist: String
    var isPlaying: Bool
}

/// Observes Apple Music & Spotify track changes via DistributedNotificationCenter (zero polling).
@MainActor
final class NowPlayingService: ObservableObject {
    @Published private(set) var track: NowPlayingTrack?
    private var tokens: [NSObjectProtocol] = []

    init() {
        let dnc = DistributedNotificationCenter.default()
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            let token = dnc.addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo
                let title = info?["Name"] as? String ?? ""
                let artist = info?["Artist"] as? String ?? ""
                let state = (info?["Player State"] as? String ?? "").lowercased()
                let isPlaying = state == "playing"
                Task { @MainActor [weak self] in
                    if title.isEmpty {
                        self?.track = nil
                    } else {
                        self?.track = NowPlayingTrack(title: title, artist: artist, isPlaying: isPlaying)
                    }
                }
            }
            tokens.append(token)
        }
    }

    func stop() {
        let dnc = DistributedNotificationCenter.default()
        for token in tokens { dnc.removeObserver(token) }
        tokens.removeAll()
    }
}
