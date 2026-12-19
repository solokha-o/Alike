import Core
import Foundation
import Testing
@testable import Scanner

/// The live hero estimate (Notion card «Поради про галерею та очищення на першій
/// табі», acceptance 3 and 5): free users see only similar-photo bytes, and every
/// figure carries its scan date.
struct ScannerHeroEstimateTests {
    private static let scanDate = Date(timeIntervalSince1970: 1_797_000_000)

    private func input(
        phase: ScannerHomePresentation.VisualPhase = .reviews,
        clusterBytes: Int64 = 1_000,
        categoryBytes: Int64 = 500,
        premium: Bool = false,
        scanDate: Date? = ScannerHeroEstimateTests.scanDate,
        libraryChanged: Bool = false
    ) -> ScannerHeroEstimate.Input {
        ScannerHeroEstimate.Input(
            visualPhase: phase,
            estimate: ReclaimableEstimate(clusterBytes: clusterBytes, categoryBytes: categoryBytes),
            includesCategoryBytes: premium,
            scanDate: scanDate,
            isLibraryChanged: libraryChanged
        )
    }

    @Test func testFreeUserSeesOnlyClusterBytes() {
        let estimate = ScannerHeroEstimate.resolve(input(premium: false))
        #expect(estimate == ScannerHeroEstimate(bytes: 1_000, scanDate: Self.scanDate, freshness: .current))
    }

    @Test func testPremiumUserSeesClusterAndCategoryBytes() {
        #expect(ScannerHeroEstimate.resolve(input(premium: true))?.bytes == 1_500)
    }

    /// The Library Status card shows the same figure as the hero.
    @Test func testVisibleBytesFollowTheSameRule() {
        let estimate = ReclaimableEstimate(clusterBytes: 1_000, categoryBytes: 500)
        #expect(ScannerHeroEstimate.visibleBytes(estimate, includesCategoryBytes: false) == 1_000)
        #expect(ScannerHeroEstimate.visibleBytes(estimate, includesCategoryBytes: true) == 1_500)
        let negative = ReclaimableEstimate(clusterBytes: -1, categoryBytes: -1)
        #expect(ScannerHeroEstimate.visibleBytes(negative, includesCategoryBytes: true) == 0)
    }

    @Test func testCategoryBytesNeedEveryPremiumCategory() {
        let categoryFeatures = PremiumFeature.allCases.filter { $0.categoryKind != nil }
        #expect(categoryFeatures.count >= 2)
        #expect(ScannerHeroEstimate.includesCategoryBytes { _ in false } == false)
        #expect(ScannerHeroEstimate.includesCategoryBytes { _ in true })
        // Access to one category only, such as screenshots without blurred photos.
        let first = categoryFeatures[0]
        #expect(ScannerHeroEstimate.includesCategoryBytes { $0 == first } == false)
        // Access to every feature except one category.
        let last = categoryFeatures[categoryFeatures.count - 1]
        #expect(ScannerHeroEstimate.includesCategoryBytes { $0 != last } == false)
    }

    @Test func testFreeUserWithOnlyCategoryBytesGetsNoEstimate() {
        #expect(ScannerHeroEstimate.resolve(input(clusterBytes: 0, categoryBytes: 900)) == nil)
        #expect(ScannerHeroEstimate.resolve(input(clusterBytes: 0, categoryBytes: 900, premium: true))?.bytes == 900)
    }

    @Test func testNegativeBytesCountAsZero() {
        #expect(ScannerHeroEstimate.resolve(input(clusterBytes: -5, categoryBytes: -5, premium: true)) == nil)
        #expect(ScannerHeroEstimate.resolve(input(clusterBytes: 10, categoryBytes: -5, premium: true))?.bytes == 10)
    }

    @Test func testNoEstimateWithoutScanDate() {
        #expect(ScannerHeroEstimate.resolve(input(scanDate: nil)) == nil)
    }

    @Test(arguments: [
        ScannerHomePresentation.VisualPhase.ready, .scanning, .caughtUp, .error,
    ])
    func testNoEstimateOutsideReviewPhases(phase: ScannerHomePresentation.VisualPhase) {
        #expect(ScannerHeroEstimate.resolve(input(phase: phase)) == nil)
    }

    @Test func testLibraryChangedPhaseIsStale() {
        #expect(ScannerHeroEstimate.resolve(input(phase: .libraryChanged))?.freshness == .stale)
    }

    @Test func testChangedLibraryMarksReviewsEstimateStale() {
        #expect(ScannerHeroEstimate.resolve(input(libraryChanged: true))?.freshness == .stale)
    }

    // MARK: - Content

    private static let utc = TimeZone(identifier: "UTC")!

    /// Noon UTC on an ISO day such as `"2026-12-12"`.
    private func date(_ day: String) -> Date {
        ISO8601DateFormatter().date(from: "\(day)T12:00:00Z")!
    }

    @Test func testCurrentEstimateReplacesTitleAndShowsScanDate() {
        let estimate = ScannerHeroEstimate(bytes: 1_800_000_000, scanDate: date("2026-12-12"), freshness: .current)
        let content = ScannerHeroEstimateContent.resolve(
            estimate,
            now: date("2026-12-17"),
            locale: Locale(identifier: "en_US"),
            timeZone: Self.utc
        )
        let bytes = String.alikeByteCount(1_800_000_000).replacing(" ", with: "\u{00A0}")
        #expect(content.title == ScannerL10n.HeroEstimate.title(bytes))
        #expect(content.title?.contains(bytes) == true)
        #expect(content.detail == ScannerL10n.HeroEstimate.scanDate("Dec 12"))
    }

    @Test func testStaleEstimateKeepsTitleAndNamesTheLastScan() {
        let estimate = ScannerHeroEstimate(bytes: 2_000, scanDate: date("2026-12-12"), freshness: .stale)
        let content = ScannerHeroEstimateContent.resolve(
            estimate,
            now: date("2026-12-17"),
            locale: Locale(identifier: "en_US"),
            timeZone: Self.utc
        )
        #expect(content.title == nil)
        #expect(content.detail == ScannerL10n.HeroEstimate.stale(
            String.alikeByteCount(2_000).replacing(" ", with: "\u{00A0}"),
            "Dec 12"
        ))
    }

    @Test func testScanDateFromAnotherYearShowsTheYear() {
        let text = ScannerHeroEstimateContent.formattedScanDate(
            date("2025-12-30"),
            now: date("2026-01-02"),
            locale: Locale(identifier: "en_US"),
            timeZone: Self.utc
        )
        #expect(text == "Dec 30, 2025")
    }

    @Test func testArabicScanDateKeepsWesternDigitsAndGregorianMonths() {
        let text = ScannerHeroEstimateContent.formattedScanDate(
            date("2026-12-12"),
            now: date("2026-12-17"),
            locale: Locale(identifier: "ar_SA"),
            timeZone: Self.utc
        )
        #expect(text.contains("12"))
        #expect(!text.contains("١"))
    }

    @Test func testUkrainianScanDate() {
        let text = ScannerHeroEstimateContent.formattedScanDate(
            date("2026-12-12"),
            now: date("2026-12-17"),
            locale: Locale(identifier: "uk_UA"),
            timeZone: Self.utc
        )
        #expect(text.hasPrefix("12 "))
        #expect(!text.contains("2026"))
    }
}
