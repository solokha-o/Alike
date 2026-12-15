import Foundation

/// Pure eligibility rules for the native App Store review request.
///
/// The policy holds no state and performs no I/O so every rule can be unit tested without
/// StoreKit. Callers combine it with a ``RatingPromptHistoryRepository`` for persistence.
///
/// The defaults deliberately stay well inside Apple's quota of three review sheets per
/// 365 days per device: a request spent at a bad moment is a request that cannot be spent
/// at a good one.
public struct RatingPromptPolicy: Sendable {
    public enum Defaults {
        /// Successful cleanups needed before the first ask. Two, so the app is judged on a
        /// repeated result rather than on one first impression.
        public static let minimumSuccessfulCleanups = 2
        /// Photos removed over all cleanups. Counted in total, not per cleanup: the free
        /// plan removes one photo per cleanup, and a per-cleanup threshold above one never
        /// asked a free user.
        public static let minimumTotalDeletedItems = 5
        /// One day rather than three, so a user who comes back the next day and cleans again
        /// is asked. The first cleanup on install day is still never asked: the app is judged
        /// on a return visit, not on first impressions.
        public static let minimumInstallAge: TimeInterval = 1 * 86_400
        public static let cooldown: TimeInterval = 120 * 86_400
        public static let maximumLifetimePrompts = 3
    }

    /// The moment being evaluated.
    public struct Context: Sendable {
        /// Current time, injected so tests stay deterministic.
        public let now: Date

        /// Marketing version of the running build.
        public let appVersion: String

        /// `true` while another surface owns the screen: a paywall, a sheet, an in-flight
        /// scan, or a background scene phase.
        public let isBusy: Bool

        public init(now: Date, appVersion: String, isBusy: Bool) {
            self.now = now
            self.appVersion = appVersion
            self.isBusy = isBusy
        }
    }

    /// Successful cleanups recorded before the first ask.
    public var minimumSuccessfulCleanups: Int

    /// Photos removed over all recorded cleanups before the first ask.
    public var minimumTotalDeletedItems: Int

    /// How long an installation must exist before it may be asked.
    public var minimumInstallAge: TimeInterval

    /// Minimum spacing between two review requests.
    public var cooldown: TimeInterval

    /// Lifetime budget of review requests, matching the system cap.
    public var maximumLifetimePrompts: Int

    public init(
        minimumSuccessfulCleanups: Int = Defaults.minimumSuccessfulCleanups,
        minimumTotalDeletedItems: Int = Defaults.minimumTotalDeletedItems,
        minimumInstallAge: TimeInterval = Defaults.minimumInstallAge,
        cooldown: TimeInterval = Defaults.cooldown,
        maximumLifetimePrompts: Int = Defaults.maximumLifetimePrompts
    ) {
        self.minimumSuccessfulCleanups = minimumSuccessfulCleanups
        self.minimumTotalDeletedItems = minimumTotalDeletedItems
        self.minimumInstallAge = minimumInstallAge
        self.cooldown = cooldown
        self.maximumLifetimePrompts = maximumLifetimePrompts
    }

    /// Decides whether the system review sheet may be requested right now.
    public func shouldRequestReview(history: RatingPromptHistory, context: Context) -> Bool {
        guard !context.isBusy else { return false }
        guard (history.successfulCleanupCount ?? 0) >= minimumSuccessfulCleanups else { return false }
        guard (history.totalDeletedCount ?? 0) >= minimumTotalDeletedItems else { return false }
        guard history.promptCount < maximumLifetimePrompts else { return false }

        if let firstLaunchDate = history.firstLaunchDate {
            guard context.now.timeIntervalSince(firstLaunchDate) >= minimumInstallAge else {
                return false
            }
        } else {
            // No recorded install date means this is the very first read; treat the
            // installation as brand new rather than guessing it is old enough.
            return false
        }

        if let lastPromptedDate = history.lastPromptedDate {
            guard context.now.timeIntervalSince(lastPromptedDate) >= cooldown else { return false }
        }

        if let lastPromptedAppVersion = history.lastPromptedAppVersion {
            guard lastPromptedAppVersion != context.appVersion else { return false }
        }

        return true
    }
}
