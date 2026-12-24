import Core
import Foundation

/// The `cleanupSuccess` reaction in the home hero when the user comes back to tab 1
/// after a cleanup (Notion card «Поради про галерею та очищення на першій табі»,
/// slice 3).
///
/// The baseline is the latest cleanup tab 1 saw when it first loaded, so a cleanup
/// from an earlier launch never plays again. Nothing is stored. With Reduce Motion,
/// `AnimatedImageOverlay` shows the static art instead of the animation.
enum ScannerCleanupCelebration {
    /// How long the hero shows the reaction before it goes back to its phase art.
    static let duration: Duration = .seconds(4)

    /// `nil` unless the latest cleanup is new since `lastSeenID` and removed a photo.
    static func cue(latest: CleanupCompletionRecord?, lastSeenID: UUID?) -> AlikeReactionCue? {
        guard let latest, latest.id != lastSeenID, latest.deletedCount > 0 else { return nil }
        return AlikeReactionCue(
            id: AlikeReactionCueID(eventID: .cleanup(latest.id), kind: .cleanupSuccess),
            state: .cleanupSuccess(AlikeCleanupSummary(
                itemCount: latest.deletedCount,
                estimatedSavingsBytes: latest.estimatedSavingsBytes
            )),
            persistence: .oneShot
        )
    }
}

/// When tab 1 plays the reaction: the baseline from the first load, the last cleanup
/// it played or saw, and whether the tab is on screen. A value type, so tests can
/// replay the view's events in order.
struct ScannerCleanupCelebrationTracker: Equatable, Sendable {
    private(set) var hasBaseline = false
    private(set) var seenCleanupID: UUID?
    private(set) var isVisible = false

    /// Called after every load. Only the first call counts, so a later load (the tab
    /// appearing again reruns `.task`) never resets the baseline.
    mutating func recordBaseline(latestCleanupID: UUID?) {
        guard !hasBaseline else { return }
        seenCleanupID = latestCleanupID
        hasBaseline = true
    }

    mutating func setVisible(_ visible: Bool) {
        isVisible = visible
    }

    /// The cue to play now, or `nil`. A cleanup that arrives while the tab is hidden
    /// stays unseen, so it plays on the next appear.
    mutating func cue(latest: CleanupCompletionRecord?) -> AlikeReactionCue? {
        guard hasBaseline, isVisible,
              let cue = ScannerCleanupCelebration.cue(latest: latest, lastSeenID: seenCleanupID)
        else { return nil }
        seenCleanupID = latest?.id
        return cue
    }
}
