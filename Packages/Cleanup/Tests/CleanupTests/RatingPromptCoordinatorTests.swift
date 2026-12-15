import Core
import Foundation
import Testing
@testable import Cleanup

@MainActor
struct RatingPromptCoordinatorTests {
    private let appVersion = "1.4.0"
    private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

    private final class TestClock: @unchecked Sendable {
        var now: Date

        init(now: Date) {
            self.now = now
        }
    }

    /// Mutable flag the `isBusy` closure can read live, so a test can flip it while a
    /// repository call is suspended and observe whether the coordinator notices.
    private final class Box: @unchecked Sendable {
        var value: Bool

        init(_ value: Bool) {
            self.value = value
        }
    }

    private func makeCoordinator(
        repository: MockRatingPromptHistoryRepository,
        clock: TestClock
    ) -> RatingPromptCoordinator {
        RatingPromptCoordinator(
            repository: repository,
            now: { clock.now },
            appVersion: appVersion,
            settleDelay: .zero
        )
    }

    private func makeRecord(deletedCount: Int) -> CleanupCompletionRecord {
        CleanupCompletionRecord(
            sourceClusterID: UUID(),
            deletedCount: deletedCount,
            estimatedSavingsBytes: 1_024
        )
    }

    private func establishedHistory() -> RatingPromptHistory {
        RatingPromptHistory(
            firstLaunchDate: referenceDate.addingTimeInterval(-30 * 86_400),
            successfulCleanupCount: 2,
            totalDeletedCount: 12
        )
    }

    @Test func testFirstEligibleCleanupRequestsReviewAndRecordsHistory() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        let shouldRequest = await coordinator.requestReviewIfEligible(
            isBusy: { false }
        )

        #expect(shouldRequest)
        let history = await repository.currentHistory()
        #expect(history.promptCount == 1)
        #expect(history.lastPromptedDate == referenceDate)
        #expect(history.lastPromptedAppVersion == appVersion)
    }

    @Test func testSecondCleanupInSameSessionDoesNotRequestReview() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        _ = await coordinator.requestReviewIfEligible(
            isBusy: { false }
        )
        let shouldRequestAgain = await coordinator.requestReviewIfEligible(
            isBusy: { false }
        )

        #expect(!shouldRequestAgain)
        let history = await repository.currentHistory()
        #expect(history.promptCount == 1)
    }

    @Test func testBusySurfaceDoesNotSpendAPrompt() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        let shouldRequest = await coordinator.requestReviewIfEligible(
            isBusy: { true }
        )

        #expect(!shouldRequest)
        let history = await repository.currentHistory()
        #expect(history.promptCount == 0)
    }

    @Test func testManualRatingBlocksTheAutomaticPrompt() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        await coordinator.recordManualRating()
        clock.now = referenceDate.addingTimeInterval(86_400)

        let shouldRequest = await coordinator.requestReviewIfEligible(
            isBusy: { false }
        )

        #expect(!shouldRequest)
    }

    @Test func testSurfaceBecomingBusyDuringTheRepositoryAwaitBlocksTheRequest() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)
        let becameBusyDuringAwait = Box(false)

        // Simulate a sheet, paywall, or scene-phase change landing while `loadHistory`
        // is still suspended — the exact race the coordinator's final recheck guards.
        await repository.setOnLoadHistory {
            becameBusyDuringAwait.value = true
        }

        let shouldRequest = await coordinator.requestReviewIfEligible(
            isBusy: { becameBusyDuringAwait.value }
        )

        #expect(!shouldRequest)
        let history = await repository.currentHistory()
        #expect(history.promptCount == 0, "A prompt must not be recorded once the screen became busy mid-await")
    }

    @Test func testEligibleAgainAfterCooldownOnANewVersion() async {
        let repository = MockRatingPromptHistoryRepository(
            history: RatingPromptHistory(
                firstLaunchDate: referenceDate.addingTimeInterval(-400 * 86_400),
                lastPromptedDate: referenceDate.addingTimeInterval(-200 * 86_400),
                lastPromptedAppVersion: "1.2.0",
                promptCount: 1,
                successfulCleanupCount: 3,
                totalDeletedCount: 9
            )
        )
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        let shouldRequest = await coordinator.requestReviewIfEligible(
            isBusy: { false }
        )

        #expect(shouldRequest)
    }

    @Test func testRecordedCleanupsReachTheAskOnTheSecondCleanup() async {
        let repository = MockRatingPromptHistoryRepository(
            history: RatingPromptHistory(firstLaunchDate: referenceDate.addingTimeInterval(-30 * 86_400))
        )
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        await coordinator.recordCompletedCleanup(makeRecord(deletedCount: 4))
        let afterFirst = await coordinator.requestReviewIfEligible(isBusy: { false })
        await coordinator.recordCompletedCleanup(makeRecord(deletedCount: 1))
        let afterSecond = await coordinator.requestReviewIfEligible(isBusy: { false })

        #expect(!afterFirst)
        #expect(afterSecond)
        let history = await repository.currentHistory()
        #expect(history.successfulCleanupCount == 2)
        #expect(history.totalDeletedCount == 5)
        #expect(history.promptCount == 1)
    }

    @Test func testCleanupThatRemovedNothingIsNotCounted() async {
        let repository = MockRatingPromptHistoryRepository(history: RatingPromptHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        await coordinator.recordCompletedCleanup(makeRecord(deletedCount: 0))

        let history = await repository.currentHistory()
        #expect(history.successfulCleanupCount == nil)
        #expect(history.totalDeletedCount == nil)
    }

    /// A busy screen must not lose the ask: the totals stay recorded and the same check
    /// succeeds once the screen is free.
    @Test func testBusyCheckLeavesTheAskForTheNextFreeScreen() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        let whileBusy = await coordinator.requestReviewIfEligible(isBusy: { true })
        let whenFree = await coordinator.requestReviewIfEligible(isBusy: { false })

        #expect(!whileBusy)
        #expect(whenFree)
    }

    /// The free plan removes one photo per cleanup; five such cleanups must reach the ask.
    @Test func testFreePlanSinglePhotoCleanupsReachTheAsk() async {
        let repository = MockRatingPromptHistoryRepository(
            history: RatingPromptHistory(firstLaunchDate: referenceDate.addingTimeInterval(-30 * 86_400))
        )
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)

        var results: [Bool] = []
        for _ in 0..<5 {
            await coordinator.recordCompletedCleanup(makeRecord(deletedCount: 1))
            results.append(await coordinator.requestReviewIfEligible(isBusy: { false }))
        }

        #expect(results == [false, false, false, false, true])
    }

    @Test func testPendingCheckWaitsForAFreeScreenThenAsksOnce() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let clock = TestClock(now: referenceDate)
        let coordinator = makeCoordinator(repository: repository, clock: clock)
        let record = makeRecord(deletedCount: 1)

        await coordinator.recordCompletedCleanup(record)
        let whileBusy = await coordinator.requestReviewIfPending(isBusy: { true })
        #expect(!whileBusy)
        #expect(coordinator.pendingCleanupID == record.id, "A busy screen must keep the check pending")

        let whenFree = await coordinator.requestReviewIfPending(isBusy: { false })
        #expect(whenFree)
        #expect(coordinator.pendingCleanupID == nil)

        let again = await coordinator.requestReviewIfPending(isBusy: { false })
        #expect(!again)
        #expect(await repository.currentHistory().promptCount == 1)
    }

    @Test func testNoPendingCleanupNeverAsks() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let coordinator = makeCoordinator(repository: repository, clock: TestClock(now: referenceDate))

        let shouldRequest = await coordinator.requestReviewIfPending(isBusy: { false })

        #expect(!shouldRequest)
        #expect(await repository.loadCallCount == 0)
    }

    @Test func testDiscardedPendingCheckDoesNotAsk() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let coordinator = makeCoordinator(repository: repository, clock: TestClock(now: referenceDate))

        await coordinator.recordCompletedCleanup(makeRecord(deletedCount: 2))
        coordinator.discardPendingCheck()
        let shouldRequest = await coordinator.requestReviewIfPending(isBusy: { false })

        #expect(!shouldRequest)
        #expect(await repository.currentHistory().promptCount == 0)
    }

    /// A pending check that is not eligible yet is spent, so it does not run again on every
    /// screen change in the same session.
    @Test func testIneligiblePendingCheckIsClearedWithoutAsking() async {
        let repository = MockRatingPromptHistoryRepository(
            history: RatingPromptHistory(firstLaunchDate: referenceDate.addingTimeInterval(-30 * 86_400))
        )
        let coordinator = makeCoordinator(repository: repository, clock: TestClock(now: referenceDate))

        await coordinator.recordCompletedCleanup(makeRecord(deletedCount: 1))
        let shouldRequest = await coordinator.requestReviewIfPending(isBusy: { false })

        #expect(!shouldRequest)
        #expect(coordinator.pendingCleanupID == nil)
        #expect(await repository.currentHistory().promptCount == 0)
    }

    /// A sheet that opens while the history loads must not spend the pending check: it runs
    /// again once the screen is free.
    @Test func testScreenBusyDuringTheCheckKeepsItPending() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let coordinator = makeCoordinator(repository: repository, clock: TestClock(now: referenceDate))
        let busy = Box(false)
        let record = makeRecord(deletedCount: 1)

        await coordinator.recordCompletedCleanup(record)
        await repository.setOnLoadHistory { busy.value = true }
        let duringBusy = await coordinator.requestReviewIfPending(isBusy: { busy.value })
        #expect(!duringBusy)
        #expect(coordinator.pendingCleanupID == record.id)

        await repository.setOnLoadHistory(nil)
        busy.value = false
        let whenFree = await coordinator.requestReviewIfPending(isBusy: { busy.value })
        #expect(whenFree)
        #expect(coordinator.pendingCleanupID == nil)
    }

    @Test func testCleanupThatRemovedNothingLeavesNoPendingCheck() async {
        let repository = MockRatingPromptHistoryRepository(history: establishedHistory())
        let coordinator = makeCoordinator(repository: repository, clock: TestClock(now: referenceDate))

        await coordinator.recordCompletedCleanup(makeRecord(deletedCount: 0))

        #expect(coordinator.pendingCleanupID == nil)
        #expect(await coordinator.requestReviewIfPending(isBusy: { false }) == false)
    }
}
