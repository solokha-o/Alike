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
