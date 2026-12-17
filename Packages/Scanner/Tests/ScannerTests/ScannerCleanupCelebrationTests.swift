import Core
import Foundation
import Testing
@testable import Scanner

/// The `cleanupSuccess` reaction on return to tab 1 (Notion card, slice 3).
struct ScannerCleanupCelebrationTests {
    private func record(deleted: Int = 3, bytes: Int64 = 9_000) -> CleanupCompletionRecord {
        CleanupCompletionRecord(sourceClusterID: UUID(), deletedCount: deleted, estimatedSavingsBytes: bytes)
    }

    @Test func testNewCleanupPlaysOneShotSuccess() throws {
        let latest = record()
        let cue = try #require(ScannerCleanupCelebration.cue(latest: latest, lastSeenID: UUID()))
        #expect(cue.id == AlikeReactionCueID(eventID: .cleanup(latest.id), kind: .cleanupSuccess))
        #expect(cue.state == .cleanupSuccess(AlikeCleanupSummary(itemCount: 3, estimatedSavingsBytes: 9_000)))
        #expect(cue.persistence == .oneShot)
    }

    @Test func testFirstCleanupEverPlays() {
        #expect(ScannerCleanupCelebration.cue(latest: record(), lastSeenID: nil) != nil)
    }

    @Test func testSeenCleanupDoesNotPlayAgain() {
        let latest = record()
        #expect(ScannerCleanupCelebration.cue(latest: latest, lastSeenID: latest.id) == nil)
    }

    @Test func testNoCleanupPlaysNothing() {
        #expect(ScannerCleanupCelebration.cue(latest: nil, lastSeenID: nil) == nil)
    }

    @Test func testCleanupThatRemovedNothingPlaysNothing() {
        #expect(ScannerCleanupCelebration.cue(latest: record(deleted: 0), lastSeenID: nil) == nil)
    }

    // MARK: - Tracker: the view's events in order

    @Test func testCleanupBeforeTheFirstLoadNeverPlays() {
        let old = record()
        var tracker = ScannerCleanupCelebrationTracker()
        tracker.setVisible(true)
        #expect(tracker.cue(latest: old) == nil, "onAppear before the load finishes")
        tracker.recordBaseline(latestCleanupID: old.id)
        #expect(tracker.cue(latest: old) == nil, "onChange after the load")
    }

    @Test func testLaterLoadKeepsTheBaseline() {
        let old = record()
        let new = record()
        var tracker = ScannerCleanupCelebrationTracker()
        tracker.recordBaseline(latestCleanupID: old.id)
        tracker.recordBaseline(latestCleanupID: new.id)
        tracker.setVisible(true)
        #expect(tracker.cue(latest: new) != nil)
    }

    @Test func testCleanupOnAnotherTabPlaysOnReturnOnce() {
        let new = record()
        var tracker = ScannerCleanupCelebrationTracker()
        tracker.recordBaseline(latestCleanupID: nil)
        tracker.setVisible(false)
        #expect(tracker.cue(latest: new) == nil, "hidden: the cleanup stays unseen")
        tracker.setVisible(true)
        #expect(tracker.cue(latest: new)?.id.eventID == .cleanup(new.id))
        tracker.setVisible(false)
        tracker.setVisible(true)
        #expect(tracker.cue(latest: new) == nil, "the same cleanup never plays twice")
    }

    @Test func testNoBaselineNoReaction() {
        var tracker = ScannerCleanupCelebrationTracker()
        tracker.setVisible(true)
        #expect(tracker.cue(latest: record()) == nil)
    }
}
