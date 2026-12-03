import Combine
import Foundation
import Sparkle

@MainActor
final class SparkleUpdaterService: ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var isSparkleConfigured = false
    @Published var automaticallyChecksForUpdates = true {
        didSet {
            updaterController?.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }
    @Published private(set) var statusSummary: String

    let currentVersionString: String
    let buildNumberString: String
    let feedUrlString: String

    private var updaterController: SPUStandardUpdaterController?
    private var cancellables = Set<AnyCancellable>()

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let shortVersion = (info["CFBundleShortVersionString"] as? String) ?? "0.1.0"
        let buildNumber = (info["CFBundleVersion"] as? String) ?? "1"
        let rawFeed = ((info["SUFeedURL"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawPubKey = ((info["SUPublicEDKey"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        self.currentVersionString = shortVersion
        self.buildNumberString = buildNumber
        self.feedUrlString = rawFeed.contains("$(") ? "" : rawFeed

        let isAppBundle = Bundle.main.bundlePath.hasSuffix(".app")
        let hasValidFeed = !self.feedUrlString.isEmpty && URL(string: self.feedUrlString) != nil
        let hasValidKey = !rawPubKey.isEmpty && !rawPubKey.contains("$(")

        if isAppBundle && hasValidFeed && hasValidKey {
            let controller = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: nil,
                userDriverDelegate: nil
            )
            self.updaterController = controller
            self.isSparkleConfigured = true
            self.automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
            self.statusSummary = "Sparkle auto-update active via GitHub Releases (EdDSA verified)."

            controller.updater.publisher(for: \.canCheckForUpdates)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] canCheck in
                    self?.canCheckForUpdates = canCheck
                }
                .store(in: &cancellables)
        } else {
            self.updaterController = nil
            self.isSparkleConfigured = false
            self.canCheckForUpdates = false
            self.statusSummary = "Local Dev build — run ./macos/scripts/release.py to embed your Sparkle EdDSA key and enable auto-updates."
        }
    }

    var lastUpdateCheckDate: Date? {
        updaterController?.updater.lastUpdateCheckDate
    }

    func checkForUpdates() {
        guard let controller = updaterController else { return }
        controller.checkForUpdates(nil)
    }
}
