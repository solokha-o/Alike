import Foundation

/// Installation-local record of every time the user was asked to rate the app.
///
/// Persisted as a single payload so the eligibility policy can reason about install age,
/// cooldown, and the lifetime prompt budget without additional round trips.
///
/// Fields added after the first release are optional, so a payload written by an older
/// build still decodes: a missing field reads as "nothing recorded yet".
public struct RatingPromptHistory: Codable, Sendable, Equatable {
    /// First time the app read this history; used as the install date proxy.
    public var firstLaunchDate: Date?

    /// Last time a review request was issued. Builds before the Settings rate button became
    /// an App Store link also recorded taps on that button here.
    public var lastPromptedDate: Date?

    /// Marketing version that was current when the last request was issued.
    public var lastPromptedAppVersion: String?

    /// Number of review requests issued over the lifetime of this installation.
    public var promptCount: Int

    /// Cleanups that removed at least one photo. `nil` in payloads written by 1.8.3 and earlier.
    public var successfulCleanupCount: Int?

    /// Photos removed by all successful cleanups. `nil` in payloads written by 1.8.3 and earlier.
    public var totalDeletedCount: Int?

    public init(
        firstLaunchDate: Date? = nil,
        lastPromptedDate: Date? = nil,
        lastPromptedAppVersion: String? = nil,
        promptCount: Int = 0,
        successfulCleanupCount: Int? = nil,
        totalDeletedCount: Int? = nil
    ) {
        self.firstLaunchDate = firstLaunchDate
        self.lastPromptedDate = lastPromptedDate
        self.lastPromptedAppVersion = lastPromptedAppVersion
        self.promptCount = promptCount
        self.successfulCleanupCount = successfulCleanupCount
        self.totalDeletedCount = totalDeletedCount
    }

    /// Adds one finished cleanup to the running totals. A cleanup that removed nothing is
    /// not a delivered result and is ignored.
    public mutating func recordCleanup(deletedCount: Int) {
        guard deletedCount > 0 else { return }
        successfulCleanupCount = (successfulCleanupCount ?? 0) + 1
        totalDeletedCount = (totalDeletedCount ?? 0) + deletedCount
    }
}
