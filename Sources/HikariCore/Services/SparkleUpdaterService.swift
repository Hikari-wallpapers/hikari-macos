import Combine
import Foundation
import Sparkle

/// Real Sparkle 2 auto-updater wrapper.
/// Automatically skips starting background update checks when running unsigned in unit tests
/// or without a valid SUFeedURL host configured.
@MainActor
final class SparkleUpdaterService: ObservableObject {
    @Published private(set) var canCheckForUpdates: Bool = false
    @Published private(set) var isConfigured: Bool = false

    private var updaterController: SPUStandardUpdaterController?
    private var cancellable: AnyCancellable?

    init(autoStart: Bool = true) {
        guard autoStart,
              let bundleID = Bundle.main.bundleIdentifier,
              !bundleID.contains("xctest"),
              let feedURL = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feedURL),
              url.scheme == "https" else {
            return
        }

        let isPlaceholderHost = url.host?.contains("example.com") == true
        let hasPublicKey = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty == false

        // Only auto-start Sparkle when configured with a real HTTPS feed & EdDSA public key
        let controller = SPUStandardUpdaterController(
            startingUpdater: (!isPlaceholderHost && hasPublicKey),
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.updaterController = controller
        self.isConfigured = (!isPlaceholderHost && hasPublicKey)
        self.cancellable = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: \.canCheckForUpdates, on: self)
    }

    var automaticallyChecksForUpdates: Bool {
        get { updaterController?.updater.automaticallyChecksForUpdates ?? false }
        set { updaterController?.updater.automaticallyChecksForUpdates = newValue }
    }

    var feedURLString: String {
        (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String) ?? ""
    }

    func checkForUpdates() {
        updaterController?.checkForUpdates(nil)
    }
}
