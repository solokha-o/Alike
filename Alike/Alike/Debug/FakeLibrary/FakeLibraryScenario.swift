#if DEBUG
import Foundation
import Photos

/// A fixed photo library state that a DEBUG build can show without a scan.
///
/// The simulator cannot form clusters, so iPad layout work needs every screen in a
/// state with data from somewhere else. Turn a scenario on with a launch argument:
///
///     -AlikeFakeLibrary manyClusters -AlikeFakePremium YES
///
/// `UserDefaults` reads `-key value` launch arguments into its argument domain, so
/// nothing is parsed by hand and nothing is persisted.
enum FakeLibraryScenario: String, CaseIterable, Sendable {
    /// A finished scan that found nothing.
    case empty
    /// 1 group of 4 photos.
    case oneCluster
    /// 55 groups of 3 photos.
    case manyClusters
    /// 1 group of 32 photos and 2 small groups.
    case largeCluster
    /// Groups with finished reviews, a cleanup history and an active session.
    case afterCleanup
    /// Photo access denied: the app stops at the permission screen.
    case noPhotosAccess
    /// 12 groups of 4 real-looking photos for the App Store screenshots. On the
    /// simulator the photos come from the folder named by
    /// `FakeLibraryPhotoStore.photoFolderEnvironmentKey`. Half of the groups are
    /// reviewed, the rest are in review with 2 photos selected, and a cleanup never
    /// finishes, so its progress screen stays up for a capture.
    case store
    /// No scan yet, and photo access not asked: the app starts at Welcome. "Continue" on
    /// the last page gives access without a prompt, and a scan finds 3 groups.
    case firstLaunch
    /// 1 group of 4 photos, and all free scans of this month used.
    case freeScanLimitReached

    static let launchArgumentKey = "AlikeFakeLibrary"
    static let premiumLaunchArgumentKey = "AlikeFakePremium"
    /// `YES` unlocks the features by the real `SubscriptionStore`, so a purchase in the
    /// paywall opens them. It replaces `AlikeFakePremium`.
    static let premiumFromStoreLaunchArgumentKey = "AlikeFakePremiumFromStore"
    /// Replaces the photo access of the scenario, see `FakePhotoAccess`.
    static let photoAccessLaunchArgumentKey = "AlikeFakePhotoAccess"
    /// An `alike://` link to follow at launch, as a widget tap would, for example
    /// `-AlikeFakeOpenURL alike://resume`. Read only while a scenario runs.
    static let openURLLaunchArgumentKey = "AlikeFakeOpenURL"
    /// `YES` makes each scan last `slowScanDuration`. Without it a fake scan ends at once,
    /// and nobody can see its progress.
    static let slowScanLaunchArgumentKey = "AlikeFakeSlowScan"
    static let slowScanDuration: Duration = .seconds(3)

    /// The scenario named by the launch arguments, or `nil` for the real library.
    static func fromLaunchArguments(_ defaults: UserDefaults = .standard) -> FakeLibraryScenario? {
        guard let rawValue = defaults.string(forKey: launchArgumentKey) else { return nil }
        return FakeLibraryScenario(rawValue: rawValue)
    }

    static func openURLFromLaunchArguments(_ defaults: UserDefaults = .standard) -> URL? {
        defaults.string(forKey: openURLLaunchArgumentKey).flatMap(URL.init(string:))
    }

    static func isPremiumFromLaunchArguments(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: premiumLaunchArgumentKey)
    }

    static func isPremiumFromStoreFromLaunchArguments(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: premiumFromStoreLaunchArgumentKey)
    }

    static func scanDurationFromLaunchArguments(_ defaults: UserDefaults = .standard) -> Duration {
        defaults.bool(forKey: slowScanLaunchArgumentKey) ? slowScanDuration : .zero
    }

    /// The photo access the app sees when no launch argument names another one.
    var defaultPhotoAccess: FakePhotoAccess {
        switch self {
        case .noPhotosAccess: .denied
        case .firstLaunch: .notDetermined
        default: .authorized
        }
    }

    /// Photo count of each group, largest first.
    var clusterSizes: [Int] {
        switch self {
        case .empty, .noPhotosAccess:
            []
        case .oneCluster, .freeScanLimitReached:
            [4]
        case .firstLaunch:
            [4, 3, 2]
        case .manyClusters:
            Array(repeating: 3, count: 55)
        case .largeCluster:
            [32, 3, 2]
        case .afterCleanup:
            [5, 4, 3, 3, 2, 2]
        case .store:
            Array(repeating: FakeLibraryPhotoStore.photosPerSeries, count: 12)
        }
    }

    /// Distinct photos the scenario needs, so every group has a unique set.
    var requiredPhotoCount: Int {
        switch self {
        case .manyClusters:
            // Group `i` uses photos `i ..< i + 3`, so neighbours overlap but no two
            // groups hold the same set.
            clusterSizes.count + 2
        default:
            clusterSizes.reduce(0, +)
        }
    }

    /// Photos of the screenshot and blurred-photo categories together.
    var categoryPhotoCount: Int {
        switch self {
        case .empty, .noPhotosAccess, .oneCluster, .firstLaunch, .freeScanLimitReached:
            0
        case .manyClusters, .largeCluster, .afterCleanup, .store:
            6
        }
    }

    /// The first category photos are screenshots, and the rest are blurred.
    static let screenshotCount = 4

    var hasCompletedScan: Bool {
        self != .noPhotosAccess && self != .firstLaunch
    }
}

/// The photo access a fake session reports to the app. The real access of the process
/// does not change, and the fake library still needs it to load its photos.
enum FakePhotoAccess: String, CaseIterable, Sendable {
    case authorized
    case limited
    /// Welcome shows its pages, and its last button gives full access without a prompt.
    case notDetermined
    case denied

    /// The access named by the launch arguments, or `nil` for the scenario's own.
    static func fromLaunchArguments(_ defaults: UserDefaults = .standard) -> FakePhotoAccess? {
        guard let rawValue = defaults.string(forKey: FakeLibraryScenario.photoAccessLaunchArgumentKey) else {
            return nil
        }
        return FakePhotoAccess(rawValue: rawValue)
    }

    var authorizationStatus: PHAuthorizationStatus {
        switch self {
        case .authorized: .authorized
        case .limited: .limited
        case .notDetermined: .notDetermined
        case .denied: .denied
        }
    }
}
#endif
