import Core
import Foundation
import Testing
@testable import Scanner

/// The "Next step" rule (Notion card «Поради про галерею та очищення на першій табі»,
/// acceptance 6): one test for each branch, each tie, and each case where no card shows.
struct ScannerNextStepTests {
    /// A settled home screen with nothing to do: no groups, no categories, no change.
    private func input(
        phase: ScannerHomePresentation.VisualPhase = .reviews,
        offerPending: Bool = false,
        reviewed: Int = 0,
        inReview: Int = 0,
        needsReReview: Int = 0,
        notReviewed: Int = 0,
        clusterBytes: Int64 = 0,
        screenshots: (Int, Int64)? = nil,
        blurred: (Int, Int64)? = nil,
        access: Set<CleanupCategoryKind> = [],
        libraryChanged: Bool = false,
        unlimitedScans: Bool = false,
        remainingFreeScans: Int = 3,
        dayOfYear: Int = 1
    ) -> ScannerNextStep.Input {
        var categories: [CleanupCategorySummary] = []
        if let screenshots {
            categories.append(.init(kind: .screenshots, assetCount: screenshots.0, estimatedSavingsBytes: screenshots.1))
        }
        if let blurred {
            categories.append(.init(kind: .blurredPhotos, assetCount: blurred.0, estimatedSavingsBytes: blurred.1))
        }
        return ScannerNextStep.Input(
            visualPhase: phase,
            isPremiumOfferPending: offerPending,
            reviewedGroups: reviewed,
            inReviewGroups: inReview,
            needsReReviewGroups: needsReReview,
            notReviewedGroups: notReviewed,
            clusterBytes: clusterBytes,
            categories: categories,
            accessibleCategories: access,
            isLibraryChanged: libraryChanged,
            hasUnlimitedScans: unlimitedScans,
            remainingFreeScans: remainingFreeScans,
            totalFreeScans: 3,
            dayOfYear: dayOfYear
        )
    }

    private let premium: Set<CleanupCategoryKind> = [.screenshots, .blurredPhotos]

    // MARK: - No card

    @Test(arguments: [
        ScannerHomePresentation.VisualPhase.ready, .scanning, .error,
    ])
    func testUnsettledHeroShowsNoCard(phase: ScannerHomePresentation.VisualPhase) {
        #expect(ScannerNextStep.resolve(input(phase: phase, inReview: 2, notReviewed: 4)) == nil)
    }

    @Test func testPendingPremiumOfferKeepsItsPlace() {
        #expect(ScannerNextStep.resolve(input(offerPending: true, notReviewed: 4)) == nil)
    }

    @Test(arguments: [
        ScannerHomePresentation.VisualPhase.reviews, .caughtUp, .libraryChanged,
    ])
    func testSettledHeroShowsACard(phase: ScannerHomePresentation.VisualPhase) {
        #expect(ScannerNextStep.resolve(input(phase: phase)) != nil)
    }

    // MARK: - 1. Resume

    @Test func testStartedReviewResumesWithEveryUnfinishedGroup() {
        let step = ScannerNextStep.resolve(input(reviewed: 1, inReview: 1, needsReReview: 2, notReviewed: 3))
        #expect(step == .resumeReview(remainingGroups: 6))
        #expect(step?.route == .resumeReview)
    }

    @Test func testAnOpenGroupAloneCountsAsStarted() {
        #expect(ScannerNextStep.resolve(input(inReview: 1)) == .resumeReview(remainingGroups: 1))
    }

    @Test func testResumeOutranksPremiumCategoriesAndLibraryChange() {
        let step = ScannerNextStep.resolve(input(
            reviewed: 1, notReviewed: 1,
            screenshots: (10, 900), access: premium, libraryChanged: true
        ))
        #expect(step == .resumeReview(remainingGroups: 1))
    }

    @Test func testAFinishedReviewDoesNotResume() {
        let step = ScannerNextStep.resolve(input(reviewed: 4, libraryChanged: true))
        #expect(step == .refreshScan(remainingFreeScans: 3, totalFreeScans: 3))
    }

    // MARK: - 2. Similar photos

    @Test func testUntouchedGroupsSuggestSimilarPhotosWithClusterBytesOnly() {
        let step = ScannerNextStep.resolve(input(
            needsReReview: 1, notReviewed: 4, clusterBytes: 1_800_000_000,
            screenshots: (10, 5_000_000_000), access: premium
        ))
        #expect(step == .reviewSimilar(groupCount: 5, bytes: 1_800_000_000))
        #expect(step?.route == .similarPhotos)
    }

    @Test func testNegativeCountsAndBytesAreClamped() {
        let step = ScannerNextStep.resolve(input(inReview: -1, needsReReview: -2, notReviewed: 2, clusterBytes: -5))
        #expect(step == .reviewSimilar(groupCount: 2, bytes: 0))
    }

    // MARK: - 3. Categories

    @Test func testFreeUserNeverSeesALockedCategory() {
        let step = ScannerNextStep.resolve(input(screenshots: (10, 900), blurred: (5, 800)))
        #expect(step == .educational(index: 1))
    }

    @Test func testCategoryWithMoreBytesWins() {
        let step = ScannerNextStep.resolve(input(screenshots: (10, 100), blurred: (2, 900), access: premium))
        #expect(step == .reviewCategory(.blurredPhotos, count: 2, bytes: 900))
        #expect(step?.route == .blurredPhotos)
    }

    @Test func testScreenshotsWinWithMoreBytes() {
        let step = ScannerNextStep.resolve(input(screenshots: (3, 900), blurred: (9, 100), access: premium))
        #expect(step == .reviewCategory(.screenshots, count: 3, bytes: 900))
        #expect(step?.route == .screenshots)
    }

    @Test func testEqualBytesGoToScreenshots() {
        let step = ScannerNextStep.resolve(input(screenshots: (1, 500), blurred: (7, 500), access: premium))
        #expect(step == .reviewCategory(.screenshots, count: 1, bytes: 500))
    }

    @Test func testOnlyAnUnlockedCategoryIsOffered() {
        let step = ScannerNextStep.resolve(input(screenshots: (10, 900), blurred: (2, 100), access: [.blurredPhotos]))
        #expect(step == .reviewCategory(.blurredPhotos, count: 2, bytes: 100))
    }

    @Test func testAnEmptyCategoryIsSkipped() {
        let step = ScannerNextStep.resolve(input(screenshots: (0, 900), blurred: (1, 10), access: premium))
        #expect(step == .reviewCategory(.blurredPhotos, count: 1, bytes: 10))
    }

    @Test func testCategoryOutranksLibraryChange() {
        let step = ScannerNextStep.resolve(input(screenshots: (1, 10), access: premium, libraryChanged: true))
        #expect(step == .reviewCategory(.screenshots, count: 1, bytes: 10))
    }

    // MARK: - 4. Library changed

    @Test func testFreeUserSeesRemainingScansBeforeTheTap() {
        let step = ScannerNextStep.resolve(input(phase: .libraryChanged, libraryChanged: true, remainingFreeScans: 2))
        #expect(step == .refreshScan(remainingFreeScans: 2, totalFreeScans: 3))
        #expect(step?.route == nil)
    }

    @Test func testUnlimitedScansShowNoAllowance() {
        let step = ScannerNextStep.resolve(input(libraryChanged: true, unlimitedScans: true, remainingFreeScans: 0))
        #expect(step == .refreshScan(remainingFreeScans: nil, totalFreeScans: 3))
    }

    /// The scan action opens the paywall when no free scan is left, and no tip may.
    @Test func testFreeUserWithNoScansLeftGetsNoRefreshTip() {
        let step = ScannerNextStep.resolve(input(libraryChanged: true, remainingFreeScans: 0, dayOfYear: 2))
        #expect(step == .educational(index: 2))
    }

    // MARK: - 5. Educational

    @Test(arguments: [(1, 1), (2, 2), (3, 0), (365, 2), (366, 0), (0, 0), (-1, 2)])
    func testEducationalTipFollowsTheDayOfTheYear(day: Int, index: Int) {
        #expect(ScannerNextStep.resolve(input(dayOfYear: day)) == .educational(index: index))
    }

    @Test func testEducationalTipHasNoRoute() {
        #expect(ScannerNextStep.educational(index: 0).route == nil)
    }

    @Test func testSameInputGivesSameStep() {
        let value = input(needsReReview: 1, screenshots: (2, 3), access: premium, libraryChanged: true)
        #expect(ScannerNextStep.resolve(value) == ScannerNextStep.resolve(value))
    }

    // MARK: - Card content

    /// The "all clean" tips teach and open nothing: no hint, so the card is not a button.
    @Test func testEveryEducationalTipIsADistinctTipWithNoAction() throws {
        var titles = Set<String>()
        for index in 0 ..< ScannerNextStep.educationalTipCount {
            let content = try #require(ScannerNextStepContent.resolve(.educational(index: index)))
            #expect(content.accessibilityHint == nil)
            #expect(!content.isActionable)
            #expect(!content.title.isEmpty && !content.detail.isEmpty)
            titles.insert(content.title)
        }
        #expect(titles.count == ScannerNextStep.educationalTipCount)
    }

    @Test func testEducationalIndexOutsideTheListWraps() {
        #expect(
            ScannerNextStepContent.resolve(.educational(index: ScannerNextStep.educationalTipCount))
                == ScannerNextStepContent.resolve(.educational(index: 0))
        )
        #expect(ScannerNextStepContent.resolve(.educational(index: -1)) != nil)
    }

    @Test func testEveryOtherStepHasACardWithAHint() {
        let steps: [ScannerNextStep] = [
            .resumeReview(remainingGroups: 4),
            .reviewSimilar(groupCount: 2, bytes: 1_000),
            .reviewCategory(.screenshots, count: 3, bytes: 10),
            .reviewCategory(.blurredPhotos, count: 1, bytes: 10),
            .refreshScan(remainingFreeScans: 1, totalFreeScans: 3),
            .refreshScan(remainingFreeScans: nil, totalFreeScans: 3),
        ]
        for step in steps {
            let content = ScannerNextStepContent.resolve(step)
            #expect(content != nil, "\(step)")
            #expect(content?.title.isEmpty == false, "\(step)")
            #expect(content?.accessibilityHint?.isEmpty == false, "\(step)")
        }
    }

    @Test func testFlagFollowsTheDebugSwitchesOnly() {
        let process = ProcessInfo.processInfo
        #expect(ScannerFeatureFlags.showsNextStepCard == (
            process.arguments.contains("-ShowTab1NextStep")
                || process.environment["ALIKE_SHOW_TAB1_NEXT_STEP"] == "1"
        ))
    }
}
