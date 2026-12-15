import Core
import Foundation
import Storage

/// Decides when the native App Store review sheet may be requested and records every ask.
///
/// The coordinator never imports StoreKit: it answers `true` and the presenting view calls
/// `RequestReviewAction`. That keeps the decision path testable and keeps the one-way,
/// fire-and-forget nature of the system sheet at the view layer, where it belongs.
@MainActor
@Observable
public final class RatingPromptCoordinator {
    private let repository: any RatingPromptHistoryRepository
    private let policy: RatingPromptPolicy
    private let now: @Sendable () -> Date
    private let appVersion: String
    private let settleDelay: Duration

    /// The recorded cleanup whose rating check still waits for a free screen. Lives for one
    /// foreground session: the caller discards it when the scene goes to the background.
    public private(set) var pendingCleanupID: UUID?

    /// - Parameter settleDelay: How long the screen stays free before the ask, so the
    ///   cleanup result lands before the system review sheet takes over.
    public init(
        repository: any RatingPromptHistoryRepository = UserDefaultsRatingPromptHistoryRepository(),
        policy: RatingPromptPolicy = RatingPromptPolicy(),
        now: @escaping @Sendable () -> Date = Date.init,
        appVersion: String = RatingPromptCoordinator.currentAppVersion(),
        settleDelay: Duration = .milliseconds(1_500)
    ) {
        self.repository = repository
        self.policy = policy
        self.now = now
        self.appVersion = appVersion
        self.settleDelay = settleDelay
    }

    /// Adds a finished cleanup to the totals the policy reads and marks a rating check as
    /// pending.
    ///
    /// Call once per completed cleanup, as soon as it completes and whatever is on screen:
    /// the totals must not depend on whether the ask can be shown right now.
    public func recordCompletedCleanup(_ record: CleanupCompletionRecord) async {
        guard record.deletedCount > 0 else { return }
        await repository.recordCleanup(deletedCount: record.deletedCount, at: now())
        pendingCleanupID = record.id
    }

    /// Drops a pending rating check, for example when the scene goes to the background.
    public func discardPendingCheck() {
        pendingCleanupID = nil
    }

    /// Runs the pending rating check once the screen has stayed free for `settleDelay`.
    ///
    /// Returns without spending the check while the screen is busy or when the task is
    /// cancelled during the delay; the caller runs it again when the screen is free.
    ///
    /// - Returns: `true` when the caller should invoke `RequestReviewAction`.
    public func requestReviewIfPending(isBusy: () -> Bool) async -> Bool {
        guard let cleanupID = pendingCleanupID, !isBusy() else { return false }

        do {
            try await Task.sleep(for: settleDelay)
        } catch {
            return false
        }

        guard pendingCleanupID == cleanupID else { return false }
        let shouldRequest = await requestReviewIfEligible(isBusy: isBusy)

        // A screen that became busy during the check leaves it pending: the caller runs it
        // again once the screen is free. This is also the last recheck before the caller's
        // `RequestReviewAction`.
        guard !isBusy() else { return false }
        if pendingCleanupID == cleanupID { pendingCleanupID = nil }
        return shouldRequest
    }

    /// Decides whether the system review sheet may be requested now and, when it may,
    /// records the ask.
    ///
    /// `isBusy` is a closure rather than a snapshot: `loadHistory` awaits a repository that
    /// may suspend, and a sheet, paywall, alert, scan, or inactive scene can claim the screen
    /// while that happens. The closure is read again immediately before the ask is recorded
    /// so the record and the caller's `RequestReviewAction` never fire against stale state.
    ///
    /// - Parameter isBusy: Evaluates to `true` while another surface owns the screen. Called
    ///   more than once, always against live state.
    /// - Returns: `true` when the caller should invoke `RequestReviewAction`.
    public func requestReviewIfEligible(isBusy: () -> Bool) async -> Bool {
        let date = now()
        let history = await repository.loadHistory(now: date)
        let context = RatingPromptPolicy.Context(
            now: date,
            appVersion: appVersion,
            isBusy: isBusy()
        )

        guard policy.shouldRequestReview(history: history, context: context) else { return false }

        // Final check right before spending the ask: `loadHistory` just awaited, and the
        // screen may no longer be free even though it was at eligibility-check time above.
        guard !isBusy() else { return false }

        await repository.recordPromptShown(at: date, appVersion: appVersion)
        return true
    }

    /// Records a review request the user started themselves, so the automatic prompt respects
    /// the same cooldown.
    ///
    /// Settings no longer calls this: its rate button opens the App Store review page, which
    /// does not spend the system review-sheet quota.
    public func recordManualRating() async {
        await repository.recordPromptShown(at: now(), appVersion: appVersion)
    }

    /// Seeds the install-age clock as early as possible, instead of waiting for it to be
    /// seeded implicitly by the first eligible cleanup.
    ///
    /// `loadHistory` stamps `firstLaunchDate` on its first read (see
    /// `RatingPromptHistoryRepository.loadHistory`). Left to the cleanup flow alone, that
    /// first read can land months after the real install, on an established installation's
    /// first qualifying cleanup — which then gets rejected by `minimumInstallAge` as if it
    /// were brand new. Calling this once at app launch/onboarding lets the clock start on
    /// time.
    public func seedInstallAgeOnLaunch() async {
        _ = await repository.loadHistory(now: now())
    }

    public static func currentAppVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
}
