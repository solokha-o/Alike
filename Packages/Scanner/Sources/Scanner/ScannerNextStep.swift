import CleanupWorkspace
import Core
import Foundation

/// Where a "Next step" card sends the user.
///
/// Each case names the same place as the widget link of the same name
/// (`WidgetDestination`), and the app follows it through the same router call.
/// Nothing here can name the paywall: a card only ever opens a screen the user can
/// already reach.
public enum ScannerNextStepRoute: Equatable, Sendable {
    case resumeReview
    case similarPhotos
    case screenshots
    case blurredPhotos
}

/// The one suggestion the home screen shows under the hero.
///
/// The choice is local and deterministic: the same input always gives the same step.
/// There is no ranking by taps, no event, and no network.
enum ScannerNextStep: Equatable, Sendable {
    /// A review that the user started and did not finish.
    case resumeReview(remainingGroups: Int)
    /// Groups of similar photos that nobody looked at yet.
    case reviewSimilar(groupCount: Int, bytes: Int64)
    /// A category the user already has access to. Never shown when the category is locked.
    case reviewCategory(CleanupCategoryKind, count: Int, bytes: Int64)
    /// The library changed after the last scan. `remainingFreeScans` is `nil` with
    /// unlimited scans.
    case refreshScan(remainingFreeScans: Int?, totalFreeScans: Int)
    /// Nothing to do. One tip from a local list, picked by the day of the year.
    case educational(index: Int)

    /// How many educational tips the local list holds. The texts arrive with the
    /// "all clean" state; until then the card does not show this step.
    static let educationalTipCount = 3

    struct Input: Equatable, Sendable {
        var visualPhase: ScannerHomePresentation.VisualPhase
        var isPremiumOfferPending: Bool
        var reviewedGroups: Int
        var inReviewGroups: Int
        var needsReReviewGroups: Int
        var notReviewedGroups: Int
        var clusterBytes: Int64
        var categories: [CleanupCategorySummary]
        var accessibleCategories: Set<CleanupCategoryKind>
        var isLibraryChanged: Bool
        var hasUnlimitedScans: Bool
        var remainingFreeScans: Int
        var totalFreeScans: Int
        var dayOfYear: Int
    }

    /// The first rule that matches wins.
    ///
    /// 1. A started, unfinished review → resume it.
    /// 2. Groups left to review → similar photos.
    /// 3. A category the user can open → the one with more bytes; a tie goes to screenshots.
    /// 4. The library changed → scan again. A free user with no scans left skips this
    ///    step, because the scan action would open the paywall.
    /// 5. Otherwise → an educational tip.
    ///
    /// No step while the hero is not settled (before the first scan, during a scan, after
    /// an error), and none while the post-scan Premium offer is pending: that card keeps
    /// its place.
    static func resolve(_ input: Input) -> Self? {
        switch input.visualPhase {
        case .ready, .scanning, .error:
            return nil
        case .reviews, .caughtUp, .libraryChanged:
            break
        }
        guard !input.isPremiumOfferPending else { return nil }

        // The same reading of "started" as the widget's resume state: a group the user
        // reviewed or opened. A session the scan opened on its own does not count.
        let hasStartedReview = input.reviewedGroups > 0 || input.inReviewGroups > 0
        let remainingGroups = max(0, input.inReviewGroups)
            + max(0, input.needsReReviewGroups)
            + max(0, input.notReviewedGroups)

        if hasStartedReview, remainingGroups > 0 {
            return .resumeReview(remainingGroups: remainingGroups)
        }

        if remainingGroups > 0 {
            return .reviewSimilar(groupCount: remainingGroups, bytes: max(0, input.clusterBytes))
        }

        if let category = bestCategory(input) {
            return .reviewCategory(category.kind, count: category.assetCount, bytes: category.estimatedSavingsBytes)
        }

        if input.isLibraryChanged {
            if input.hasUnlimitedScans {
                return .refreshScan(remainingFreeScans: nil, totalFreeScans: input.totalFreeScans)
            }
            if input.remainingFreeScans > 0 {
                return .refreshScan(
                    remainingFreeScans: input.remainingFreeScans,
                    totalFreeScans: input.totalFreeScans
                )
            }
        }

        return .educational(index: educationalIndex(dayOfYear: input.dayOfYear))
    }

    /// Screenshots first in the candidate order, so a strict `>` keeps them on a tie.
    private static func bestCategory(_ input: Input) -> CleanupCategorySummary? {
        let order: [CleanupCategoryKind] = [.screenshots, .blurredPhotos]
        var best: CleanupCategorySummary?
        for kind in order where input.accessibleCategories.contains(kind) {
            guard let summary = input.categories.first(where: { $0.kind == kind }),
                  summary.assetCount > 0 else { continue }
            if let current = best, summary.estimatedSavingsBytes <= current.estimatedSavingsBytes { continue }
            best = summary
        }
        return best
    }

    private static func educationalIndex(dayOfYear: Int) -> Int {
        let count = educationalTipCount
        return ((dayOfYear % count) + count) % count
    }
}

extension ScannerNextStep {
    /// Where a tap goes. `nil` for the steps that do not open Cleanup.
    var route: ScannerNextStepRoute? {
        switch self {
        case .resumeReview: .resumeReview
        case .reviewSimilar: .similarPhotos
        case .reviewCategory(.screenshots, _, _): .screenshots
        case .reviewCategory(.blurredPhotos, _, _): .blurredPhotos
        case .refreshScan, .educational: nil
        }
    }
}
