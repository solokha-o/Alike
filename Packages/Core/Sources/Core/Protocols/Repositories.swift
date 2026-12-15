import CoreGraphics
import Foundation
import Photos

/// Repository for managing photo clusters
public protocol PhotoClusterRepository: Sendable {
    /// Load all saved clusters
    func loadClusters() async throws -> [PhotoCluster]

    /// Load persisted cluster snapshots without resolving live PHAssets.
    func loadClusterSnapshots() async throws -> [PhotoClusterSnapshot]

    /// Save clusters to persistent storage
    func saveClusters(_ clusters: [PhotoCluster]) async throws

    /// Delete all clusters
    func deleteAllClusters() async throws

    /// Get the timestamp of the last scan
    func getLastScanDate() async -> Date?

    /// Update the last scan timestamp
    func updateLastScanDate(_ date: Date) async throws

    /// Read the persisted scan baseline.
    func loadScanMetadata() async -> ScanMetadataSnapshot?

    /// Replace the scan baseline in a single write; `nil` clears it.
    func updateScanMetadata(_ metadata: ScanMetadataSnapshot?) async throws

    /// Fingerprint the library as it is right now so a finished scan can be
    /// recorded as the baseline future change checks compare against.
    func captureScanMetadata(completedAt: Date) async -> ScanMetadataSnapshot

    /// Check if gallery has changed since last scan
    func hasGalleryChanged() async -> Bool
}

/// Date-only defaults so repositories and test doubles that predate library
/// fingerprinting keep working unchanged.
extension PhotoClusterRepository {
    public func loadScanMetadata() async -> ScanMetadataSnapshot? {
        await getLastScanDate().map { ScanMetadataSnapshot(lastScanDate: $0) }
    }

    public func updateScanMetadata(_ metadata: ScanMetadataSnapshot?) async throws {
        guard let metadata else { return }
        try await updateLastScanDate(metadata.lastScanDate)
    }

    public func captureScanMetadata(completedAt: Date) async -> ScanMetadataSnapshot {
        ScanMetadataSnapshot(lastScanDate: completedAt)
    }
}

public struct MonthlyScanUsage: Codable, Equatable, Sendable {
    public let periodStart: Date
    public let nextResetDate: Date
    public let completedScanCount: Int

    public init(periodStart: Date, nextResetDate: Date, completedScanCount: Int) {
        self.periodStart = periodStart
        self.nextResetDate = nextResetDate
        self.completedScanCount = max(0, completedScanCount)
    }

    public var remainingFreeScans: Int {
        max(0, PremiumAccessPolicy.monthlyFreeScanLimit - completedScanCount)
    }
}

/// Repository for installation-local monthly scan usage.
public protocol ScanUsageRepository: Sendable {
    /// Loads usage for the calendar month containing date, resetting stale persisted usage.
    func loadMonthlyUsage(at date: Date) async -> MonthlyScanUsage?

    /// Stores initial usage when migrating an existing installation.
    func initializeMonthlyUsage(_ usage: MonthlyScanUsage) async

    /// Records one successful scan in the current calendar month.
    func recordCompletedScan(at date: Date) async -> MonthlyScanUsage
}

/// Repository for installation-local, one-time premium conversion prompts.
public protocol PremiumPromptHistoryRepository: Sendable {
    /// Atomically claims the post-first-useful-scan prompt.
    ///
    /// Returns `true` only for the first successful claim on this installation.
    func claimPostFirstUsefulScanPrompt() async -> Bool

    /// Releases a claim that could not be resolved into a free-user offer.
    func releasePostFirstUsefulScanPromptClaim() async
}

/// Repository for the installation-local history of App Store review requests.
public protocol RatingPromptHistoryRepository: Sendable {
    /// Loads the stored history, seeding the install date on the first read.
    func loadHistory(now: Date) async -> RatingPromptHistory

    /// Records that a review request was issued.
    func recordPromptShown(at date: Date, appVersion: String) async

    /// Adds a finished cleanup to the running totals the policy reads. A cleanup that
    /// removed nothing is ignored. Seeds the install date if it is still missing.
    func recordCleanup(deletedCount: Int, at date: Date) async
}

/// Repository for cleanup review state per photo cluster.
public protocol ClusterReviewStateRepository: Sendable {
    /// Load review state for a cluster.
    func loadReviewState(clusterID: UUID) async throws -> ClusterReviewState?

    /// Load all review states keyed by cluster id.
    func loadAllReviewStates() async throws -> [UUID: ClusterReviewState]

    /// Save or overwrite review state.
    func saveReviewState(_ state: ClusterReviewState) async throws

    /// Delete one review state.
    func deleteReviewState(clusterID: UUID) async throws

    /// Delete all stored review states.
    func deleteAllReviewStates() async throws
}

/// Repository for persisted cleanup category candidate snapshots.
public protocol CleanupCategorySnapshotRepository: Sendable {
    /// Load a stored snapshot for one cleanup category.
    func loadSnapshot(for kind: CleanupCategoryKind) async throws -> CleanupCategorySnapshot?

    /// Load all stored snapshots keyed by category kind.
    func loadAllSnapshots() async throws -> [CleanupCategoryKind: CleanupCategorySnapshot]

    /// Save or overwrite a category snapshot.
    func saveSnapshot(_ snapshot: CleanupCategorySnapshot) async throws

    /// Atomically replace every stored category snapshot.
    func replaceAllSnapshots(_ snapshots: [CleanupCategorySnapshot]) async throws

    /// Delete all stored category snapshots.
    func deleteAllSnapshots() async throws
}

/// Repository for measured asset byte sizes, so a cold launch does not ask
/// PhotoKit for resources it already measured. A disposable cache: losing it only
/// costs a re-measure.
public protocol AssetByteSizeRepository: Sendable {
    /// Every stored record; empty when the store is missing, unreadable or was
    /// written in another unit.
    func loadAll() async -> [AssetByteSizeRecord]

    /// Atomically replace every stored record.
    func replaceAll(_ records: [AssetByteSizeRecord]) async throws

    /// The whole library's size as the last scan summed it; `nil` when none was stored.
    func loadLibraryTotalBytes() async -> Int64?

    /// Store the whole library's size, or clear it with `nil`.
    func saveLibraryTotalBytes(_ bytes: Int64?) async throws
}

extension AssetByteSizeRepository {
    public func loadLibraryTotalBytes() async -> Int64? { nil }
    public func saveLibraryTotalBytes(_: Int64?) async throws {}
}

/// Repository for the active cleanup session aggregate state.
public protocol CleanupSessionRepository: Sendable {
    /// Load currently active cleanup session.
    func loadActiveSession() async throws -> CleanupSession?

    /// Save or overwrite currently active cleanup session.
    func saveActiveSession(_ session: CleanupSession) async throws

    /// Delete currently active cleanup session.
    func deleteActiveSession() async throws
}

/// Service for deleting photos from the device photo library.
public protocol PhotoCleanupService: Sendable {
    /// Delete the assets identified by the provided local identifiers.
    func deleteAssets(
        localIdentifiers: Set<String>,
        sourceClusterID: UUID,
        estimatedSavingsBytes: Int64
    ) async throws -> CleanupCompletionRecord
}

/// Repository for persisted cleanup completion history.
public protocol CleanupHistoryRepository: Sendable {
    /// Load all persisted cleanup completion entries.
    func loadEntries() async throws -> [CleanupCompletionRecord]

    /// Persist one cleanup completion entry.
    func append(_ entry: CleanupCompletionRecord) async throws
}

/// Repository for persisted cleanup reminder preference.
public protocol CleanupReminderPreferenceRepository: Sendable {
    /// Load whether the user enabled weekly cleanup reminders.
    func loadReminderEnabled() async -> Bool

    /// Persist whether the user enabled weekly cleanup reminders.
    func saveReminderEnabled(_ isEnabled: Bool) async

    /// Load the stored weekly cleanup reminder schedule.
    func loadReminderSchedule() async -> CleanupReminderSchedule

    /// Persist the weekly cleanup reminder schedule.
    func saveReminderSchedule(_ schedule: CleanupReminderSchedule) async
}

/// Service for managing cleanup reminder scheduling and premium customization gating.
public protocol CleanupReminderManaging: Sendable {
    /// Load the current reminder state for the supplied premium access state.
    func loadState(isPremiumUnlocked: Bool) async -> CleanupReminderState

    /// Enable or disable the weekly reminder for the supplied premium access state.
    func setEnabled(_ isEnabled: Bool, isPremiumUnlocked: Bool) async throws -> CleanupReminderState

    /// Update the stored weekly reminder schedule when premium customization is available.
    func setSchedule(
        _ schedule: CleanupReminderSchedule,
        isPremiumUnlocked: Bool
    ) async throws -> CleanupReminderState

    /// Reconcile stored preference and scheduled notification at app launch.
    func resync(isPremiumUnlocked: Bool) async throws
}

/// Repository for cached per-photo technical quality measurements.
public protocol PhotoQualityScoreRepository: Sendable {
    /// Load cached scores for the requested assets, keyed by local identifier.
    func loadScores(localIdentifiers: [String]) async throws -> [String: PhotoQualityScore]

    /// Insert or replace the supplied scores.
    func saveScores(_ scores: [PhotoQualityScore]) async throws

    /// Drop every cached score.
    func deleteAllScores() async throws
}

/// Service that measures the technical quality of photos.
public protocol PhotoQualityAnalyzing: Sendable {
    /// Measure the supplied assets, returning one score per asset it could
    /// handle. A single unreadable photo is reported through
    /// `PhotoQualitySignals.analysisFailure`, never by throwing.
    func scores(for assets: [PHAsset]) async throws -> [PhotoQualityScore]
}

/// Non-destructive auto-enhancement of a single photo.
///
/// Every implementation must keep the original recoverable: the library stores
/// it, the app never writes a duplicate, and a revert is one step.
public protocol PhotoEnhancementService: Sendable {
    /// Whether the asset can be enhanced, and whether it already is, in one
    /// question: asking PhotoKit twice means resolving the photo twice.
    func availability(localIdentifier: String) async -> PhotoEnhancementAvailability

    /// Renders a preview at screen size. Nothing is written to the library.
    func renderPreview(localIdentifier: String, targetSize: CGSize) async throws -> CGImage

    /// Applies the enhancement as a non-destructive edit and returns the recipe.
    ///
    /// `replacingOtherEdits` is the user's explicit agreement to replace an edit
    /// made by another app; without it such a photo is refused.
    func applyEnhancement(
        localIdentifier: String,
        replacingOtherEdits: Bool
    ) async throws -> PhotoEnhancementAdjustment

    /// Restores the original, refusing edits that were not made by Alike.
    func revertToOriginal(localIdentifier: String) async throws
}

/// Repository for the installation-local, anonymous Best Shot override tally.
public protocol BestShotOverrideMetricsRepository: Sendable {
    /// Loads the current counters.
    func loadMetrics() async -> BestShotOverrideMetrics

    /// Records that a cluster was opened with a recommended Best Shot.
    ///
    /// Counted once per cluster: reopening the same cluster must not inflate the
    /// denominator that manual replacements are measured against.
    func recordRecommendation(confidence: BestShotConfidence, clusterID: UUID) async

    /// Records that the user picked a Best Shot themselves, replacing whatever
    /// the ranking had offered — including nothing at all.
    ///
    /// Counted only for a cluster whose recommendation was counted, so the rate
    /// keeps a numerator and a denominator that describe the same clusters.
    func recordManualPick(replacing confidence: BestShotConfidence, clusterID: UUID) async

    /// Clears the counters, e.g. when the user deletes local app data.
    func resetMetrics() async
}

/// Repository for the on-device Best Shot personalization data: the raw
/// override examples and the weight vectors fitted from them.
public protocol BestShotPersonalizationRepository: Sendable {
    /// Loads the stored examples, filtering out any measured under a
    /// different scoring formula.
    func loadExamples() async -> [BestShotOverrideExample]

    /// Appends an example, dropping the oldest once the cap is reached.
    func record(_ example: BestShotOverrideExample) async

    /// Loads the fitted weights, or `nil` if none are stored or they were
    /// fitted under a different scoring formula.
    func loadWeights() async -> BestShotPersonalWeights?

    /// Persists the fitted weights, replacing whatever was stored before.
    func saveWeights(_ weights: BestShotPersonalWeights) async

    /// Clears both the examples and the weights, e.g. when the user deletes
    /// local app data.
    func reset() async
}

/// Service for analyzing photos using Vision framework
public protocol PhotoAnalysisService: Sendable {
    /// Analyze all photos in the library and return clusters
    func analyzePhotoLibrary(sensitivity: Float, progress: @Sendable @escaping (Double) -> Void) async throws -> [PhotoCluster]

    /// Load cached cleanup category summaries derived from the photo library.
    func summarizeCleanupCategories() async throws -> [CleanupCategorySummary]

    /// Recompute cleanup categories and persist the refreshed snapshots.
    func refreshCleanupCategories(
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> [CleanupCategorySummary]

    /// Load live assets for the requested cleanup category.
    func loadAssets(for category: CleanupCategoryKind) async throws -> [PHAsset]

    /// Calculate similarity between two assets
    func calculateSimilarity(asset1: PHAsset, asset2: PHAsset) async throws -> Float

    /// Bytes of every photo the last category refresh saw, on the same
    /// `AssetByteSize` basis as the reclaimable estimate. `nil` until one ran.
    func libraryTotalBytes() async -> Int64?
}

extension PhotoAnalysisService {
    public func libraryTotalBytes() async -> Int64? { nil }

    /// Recompute cleanup categories without observing intermediate progress.
    public func refreshCleanupCategories() async throws -> [CleanupCategorySummary] {
        try await refreshCleanupCategories(progress: { _ in })
    }
}

/// Manager for photo library permissions
@MainActor
public protocol PhotoPermissionManager: Sendable {
    /// Current authorization status
    var authorizationStatus: PHAuthorizationStatus { get }

    /// Request photo library access
    func requestAuthorization() async -> PHAuthorizationStatus

    /// Check if authorization is granted
    var isAuthorized: Bool { get }

    /// Open iOS Settings app
    func openSettings()
}
