import Foundation
import Testing
@testable import Core

struct RatingPromptPolicyTests {
    private let policy = RatingPromptPolicy()
    private let appVersion = "1.4.0"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeContext(
        isBusy: Bool = false,
        appVersion: String? = nil
    ) -> RatingPromptPolicy.Context {
        RatingPromptPolicy.Context(
            now: now,
            appVersion: appVersion ?? self.appVersion,
            isBusy: isBusy
        )
    }

    private func makeHistory(
        installedDaysAgo: Double = 30,
        lastPromptedDaysAgo: Double? = nil,
        lastPromptedAppVersion: String? = nil,
        promptCount: Int = 0,
        successfulCleanupCount: Int? = 2,
        totalDeletedCount: Int? = 5
    ) -> RatingPromptHistory {
        RatingPromptHistory(
            firstLaunchDate: now.addingTimeInterval(-installedDaysAgo * 86_400),
            lastPromptedDate: lastPromptedDaysAgo.map { now.addingTimeInterval(-$0 * 86_400) },
            lastPromptedAppVersion: lastPromptedAppVersion,
            promptCount: promptCount,
            successfulCleanupCount: successfulCleanupCount,
            totalDeletedCount: totalDeletedCount
        )
    }

    @Test func testEligibleAfterMeaningfulCleanupOnEstablishedInstall() {
        #expect(policy.shouldRequestReview(history: makeHistory(), context: makeContext()))
    }

    @Test func testDefaultsAreTwoCleanupsAndFivePhotos() {
        #expect(RatingPromptPolicy.Defaults.minimumSuccessfulCleanups == 2)
        #expect(RatingPromptPolicy.Defaults.minimumTotalDeletedItems == 5)
    }

    @Test func testOneCleanupIsNotEligibleEvenWithManyPhotos() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(successfulCleanupCount: 1, totalDeletedCount: 50),
                context: makeContext()
            ))
        )
    }

    @Test func testFourPhotosInTotalIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(successfulCleanupCount: 4, totalDeletedCount: 4),
                context: makeContext()
            ))
        )
    }

    /// The free plan removes one photo per cleanup. Five single-photo cleanups must reach
    /// the ask; the old per-cleanup threshold of three never let a free user get there.
    @Test func testFiveSinglePhotoCleanupsAreEligible() {
        #expect(
            policy.shouldRequestReview(
                history: makeHistory(successfulCleanupCount: 5, totalDeletedCount: 5),
                context: makeContext()
            )
        )
    }

    /// Payloads written by 1.8.3 and earlier have no totals: those installs start counting
    /// from zero and are not asked until they clean again.
    @Test func testHistoryWithoutTotalsIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(successfulCleanupCount: nil, totalDeletedCount: nil),
                context: makeContext()
            ))
        )
    }

    @Test func testRecordCleanupAccumulatesAndIgnoresEmptyCleanups() {
        var history = RatingPromptHistory()
        history.recordCleanup(deletedCount: 0)
        #expect(history.successfulCleanupCount == nil)
        #expect(history.totalDeletedCount == nil)

        history.recordCleanup(deletedCount: 1)
        history.recordCleanup(deletedCount: 3)
        #expect(history.successfulCleanupCount == 2)
        #expect(history.totalDeletedCount == 4)
    }

    @Test func testBusySurfaceIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(),
                context: makeContext(isBusy: true)
            ))
        )
    }

    @Test func testFreshInstallIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(installedDaysAgo: 23.0 / 24),
                context: makeContext()
            ))
        )
    }

    @Test func testInstallOneDayOldIsEligible() {
        #expect(
            policy.shouldRequestReview(
                history: makeHistory(installedDaysAgo: 1),
                context: makeContext()
            )
        )
    }

    @Test func testMissingInstallDateIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: RatingPromptHistory(),
                context: makeContext()
            ))
        )
    }

    @Test func testInsideCooldownIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(
                    installedDaysAgo: 400,
                    lastPromptedDaysAgo: 30,
                    lastPromptedAppVersion: "1.2.0",
                    promptCount: 1
                ),
                context: makeContext()
            ))
        )
    }

    @Test func testOutsideCooldownOnNewVersionIsEligible() {
        #expect(
            policy.shouldRequestReview(
                history: makeHistory(
                    installedDaysAgo: 400,
                    lastPromptedDaysAgo: 200,
                    lastPromptedAppVersion: "1.2.0",
                    promptCount: 1
                ),
                context: makeContext()
            )
        )
    }

    @Test func testSameAppVersionIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(
                    installedDaysAgo: 400,
                    lastPromptedDaysAgo: 200,
                    lastPromptedAppVersion: appVersion,
                    promptCount: 1
                ),
                context: makeContext()
            ))
        )
    }

    @Test func testLifetimeBudgetExhaustedIsNotEligible() {
        #expect(
            !(policy.shouldRequestReview(
                history: makeHistory(
                    installedDaysAgo: 2_000,
                    lastPromptedDaysAgo: 500,
                    lastPromptedAppVersion: "1.2.0",
                    promptCount: 3
                ),
                context: makeContext()
            ))
        )
    }
}
