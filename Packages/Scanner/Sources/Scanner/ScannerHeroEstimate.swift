import Core
import Foundation

/// The live figure in the home hero: how much the last scan says the user can free,
/// and when that scan ran (Notion card «Поради про галерею та очищення на першій
/// табі», concept B, slice 2).
///
/// Every estimate carries its scan date. A free user sees only the similar-photo
/// bytes, because the screenshot and blurred categories need Premium and a figure
/// with them would promise space the free plan cannot free.
struct ScannerHeroEstimate: Equatable, Sendable {
    enum Freshness: Equatable, Sendable {
        /// The library has not changed since the scan.
        case current
        /// The library changed after the scan: the figure is from the last scan.
        case stale
    }

    let bytes: Int64
    let scanDate: Date
    let freshness: Freshness

    struct Input: Equatable, Sendable {
        var visualPhase: ScannerHomePresentation.VisualPhase
        var estimate: ReclaimableEstimate
        /// `true` only when the user can open every Premium cleanup category.
        var includesCategoryBytes: Bool
        var scanDate: Date?
        var isLibraryChanged: Bool
    }

    /// `true` only when the user can open every cleanup category that needs Premium.
    /// With one of them locked, the category bytes stay out of the figure.
    static func includesCategoryBytes(hasAccess: (PremiumFeature) -> Bool) -> Bool {
        let categoryFeatures = PremiumFeature.allCases.filter { $0.categoryKind != nil }
        return !categoryFeatures.isEmpty && categoryFeatures.allSatisfy(hasAccess)
    }

    /// The bytes this user can free: the similar-photo bytes, plus the category bytes
    /// only with every Premium category. The hero and the Library Status card both show it.
    static func visibleBytes(_ estimate: ReclaimableEstimate, includesCategoryBytes: Bool) -> Int64 {
        let clusterBytes = max(0, estimate.clusterBytes)
        let categoryBytes = includesCategoryBytes ? max(0, estimate.categoryBytes) : 0
        return clusterBytes + categoryBytes
    }

    /// `nil` outside the `reviews` and `libraryChanged` phases, without a scan date,
    /// or when there is nothing to free.
    static func resolve(_ input: Input) -> Self? {
        switch input.visualPhase {
        case .reviews, .libraryChanged: break
        case .ready, .scanning, .caughtUp, .error: return nil
        }
        guard let scanDate = input.scanDate else { return nil }
        let bytes = visibleBytes(input.estimate, includesCategoryBytes: input.includesCategoryBytes)
        guard bytes > 0 else { return nil }
        let isStale = input.visualPhase == .libraryChanged || input.isLibraryChanged
        return Self(bytes: bytes, scanDate: scanDate, freshness: isStale ? .stale : .current)
    }
}

/// The text the hero shows for an estimate.
struct ScannerHeroEstimateContent: Equatable, Sendable {
    /// Replaces the hero title in the `reviews` phase; `nil` when the estimate is stale.
    let title: String?
    /// The scan date line, or the whole stale line.
    let detail: String

    static func resolve(
        _ estimate: ScannerHeroEstimate,
        now: Date = Date(),
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> Self {
        // A no-break space keeps "1,8 MB" on one line at large text sizes.
        let bytes = String.alikeByteCount(estimate.bytes).replacing(" ", with: "\u{00A0}")
        let date = formattedScanDate(estimate.scanDate, now: now, locale: locale, timeZone: timeZone)
        switch estimate.freshness {
        case .current:
            return Self(
                title: ScannerL10n.HeroEstimate.title(bytes),
                detail: ScannerL10n.HeroEstimate.scanDate(date)
            )
        case .stale:
            return Self(title: nil, detail: ScannerL10n.HeroEstimate.stale(bytes, date))
        }
    }

    /// "12 Dec" in the current year, "12 Dec 2025" for an older scan, pinned to the
    /// app's Western digits and Gregorian calendar (`Locale.alikeFormatting`), as every
    /// other date in the app. `locale` and `timeZone` are the test seam.
    static func formattedScanDate(_ date: Date, now: Date, locale: Locale, timeZone: TimeZone) -> String {
        var alikeCalendar = Calendar.alikeFormattingCalendar(basedOn: locale)
        alikeCalendar.timeZone = timeZone
        var alikeStyle = Date.FormatStyle(
            locale: .alikeFormatting(basedOn: locale),
            calendar: alikeCalendar,
            timeZone: timeZone
        )
        .day()
        .month(.abbreviated)
        if alikeCalendar.component(.year, from: date) != alikeCalendar.component(.year, from: now) {
            alikeStyle = alikeStyle.year()
        }
        return date.formatted(alikeStyle)
    }
}
