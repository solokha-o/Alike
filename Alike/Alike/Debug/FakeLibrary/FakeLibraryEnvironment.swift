#if DEBUG
import CleanupWorkspace
import Core
import Foundation
import os
import PhotoAnalysis
import Photos
import Storage

/// The dependencies of one fake library scenario, built from the public Core mocks.
///
/// Every store is in memory: a fake session never writes Core Data, the JSON files
/// in Application Support, or the widget snapshot, and it never deletes a photo.
/// Scan counts and settings go to their own `UserDefaults` suites. Enhancement edits
/// only the drawn album photos on the simulator and is off on a device.
final class FakeLibraryEnvironment {
    /// The scenario named by the launch arguments, or `nil` for the real library.
    static let current: FakeLibraryEnvironment? = {
        guard let scenario = FakeLibraryScenario.fromLaunchArguments() else {
            if let rawValue = UserDefaults.standard.string(forKey: FakeLibraryScenario.launchArgumentKey) {
                AppLog.ui.error("Fake library: unknown scenario \(rawValue), the real library is used")
            }
            return nil
        }
        let photoAccess = FakePhotoAccess.fromLaunchArguments()
        if photoAccess == nil,
           let rawValue = UserDefaults.standard.string(forKey: FakeLibraryScenario.photoAccessLaunchArgumentKey)
        {
            AppLog.ui.error("Fake library: unknown photo access \(rawValue), the scenario's own is used")
        }
        let environment = FakeLibraryEnvironment(
            scenario: scenario,
            isPremium: FakeLibraryScenario.isPremiumFromLaunchArguments(),
            photoAccess: photoAccess
        )
        AppLog.ui.info("""
        Fake library: \(scenario.rawValue), premium \(environment.isPremium), \
        photo access \(environment.photoAccess.rawValue)
        """)
        return environment
    }()

    /// A fixed date, so every capture shows the same "last scan" text.
    nonisolated static let referenceDate = Date(timeIntervalSince1970: 1_794_000_000)

    let scenario: FakeLibraryScenario
    let isPremium: Bool
    /// The photo access at launch.
    let photoAccess: FakePhotoAccess
    /// `false` in tests: an access prompt there has no one to answer it.
    let requestsPhotoAccess: Bool

    let permissionManager: MockPhotoPermissionManager
    let repository = MockPhotoClusterRepository()
    let analysisService = MockPhotoAnalysisService()
    let reviewRepository = MockClusterReviewStateRepository()
    let categoryRepository = MockCleanupCategorySnapshotRepository()
    let sessionRepository = MockCleanupSessionRepository()
    /// Never finishes in the `store` scenario; see `HoldingPhotoCleanupService`.
    let cleanupService: any PhotoCleanupService
    let historyRepository = MockCleanupHistoryRepository()
    let qualityAnalyzer = MockPhotoQualityAnalyzer()
    let assetByteSizeRepository = MockAssetByteSizeRepository()
    let reminderManager = MockCleanupReminderManager()
    let ratingPromptRepository = MockRatingPromptHistoryRepository()
    let premiumPromptRepository = MockPremiumPromptHistoryRepository()
    /// Scan counts of the fake session only, so a fake rescan does not use the
    /// real free scans. Emptied when the environment is made.
    let scanUsageRepository: UserDefaultsScanUsageRepository
    /// The `@AppStorage` settings and the saved Premium status of the fake session.
    /// Emptied when the environment is made, so a session starts with the defaults.
    let settingsDefaults: UserDefaults

    private(set) var clusters: [PhotoCluster] = []
    private(set) var categoryAssets: [PHAsset] = []
    private var preparation: Task<Void, Never>?

    /// - Parameters:
    ///   - photoAccess: `nil` keeps the scenario's own.
    ///   - scanUsageSuiteName: Tests pass their own, so parallel tests do not empty
    ///     each other's counts.
    ///   - settingsSuiteName: Tests that read the settings pass their own too.
    init(
        scenario: FakeLibraryScenario,
        isPremium: Bool,
        photoAccess: FakePhotoAccess? = nil,
        requestsPhotoAccess: Bool = true,
        scanUsageSuiteName: String = FakeLibraryEnvironment.scanUsageSuiteName,
        settingsSuiteName: String = FakeLibraryEnvironment.settingsSuiteName
    ) {
        self.scenario = scenario
        self.isPremium = isPremium
        self.requestsPhotoAccess = requestsPhotoAccess
        let photoAccess = photoAccess ?? scenario.defaultPhotoAccess
        self.photoAccess = photoAccess
        permissionManager = MockPhotoPermissionManager(authorizationStatus: photoAccess.authorizationStatus)
        if photoAccess == .notDetermined {
            permissionManager.requestAuthorizationResult = .authorized
        }
        cleanupService = scenario == .store ? HoldingPhotoCleanupService() : MockPhotoCleanupService()
        scanUsageRepository = UserDefaultsScanUsageRepository(
            defaults: Self.makeEmptyDefaults(suiteName: scanUsageSuiteName)
        )
        settingsDefaults = Self.makeEmptyDefaults(suiteName: settingsSuiteName)
    }

    nonisolated static let scanUsageSuiteName = "com.alike.fake-library.scan-usage"
    nonisolated static let settingsSuiteName = "com.alike.fake-library.settings"

    private nonisolated static func makeEmptyDefaults(suiteName: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    /// Premium access for every fake screen. It replaces the StoreKit answer for
    /// feature gates, so `NO` stays free even with an active sandbox subscription.
    /// Screens that read `SubscriptionStore` directly (the paywall, the Settings
    /// plan row) still show the real store.
    var premiumAccess: MockPremiumAccessController {
        MockPremiumAccessController(unlockedFeatures: isPremium ? Set(PremiumFeature.allCases) : [])
    }

    /// Loads the photos and fills the mocks. Safe to call more than once.
    func prepare() async {
        if preparation == nil {
            preparation = Task { await load() }
        }
        await preparation?.value
    }

    /// A workspace that reads and writes only this environment's mocks.
    func makeWorkspace() -> CleanupWorkspaceModel {
        CleanupWorkspaceModel(
            analysisService: analysisService,
            repository: repository,
            reviewRepository: reviewRepository,
            cleanupCategoryRepository: categoryRepository,
            cleanupSessionRepository: sessionRepository,
            cleanupService: cleanupService,
            cleanupHistoryRepository: historyRepository,
            qualityAnalyzer: qualityAnalyzer,
            enhancementService: Self.makeEnhancementService(),
            bestShotOverrideMetrics: MockBestShotOverrideMetricsRepository(),
            bestShotPersonalizedConfigProvider: BestShotPersonalizedScoringConfigProvider(
                repository: MockBestShotPersonalizationRepository()
            ),
            assetByteSizeRepository: assetByteSizeRepository,
            now: { FakeLibraryEnvironment.referenceDate }
        )
    }

    private static func makeEnhancementService() -> any PhotoEnhancementService {
#if targetEnvironment(simulator)
        PhotoKitEnhancementService(qualityScoreRepository: MockPhotoQualityScoreRepository())
#else
        FakeLibraryEnhancementService()
#endif
    }

    private func load() async {
        if scenario == .freeScanLimitReached {
            await useAllFreeScans()
        }
        guard photoAccess != .denied else { return }
        let photoFolder = scenario == .store ? FakeLibraryPhotoStore.photoFolderFromEnvironment() : nil
        if scenario == .store, photoFolder == nil {
            AppLog.ui.error("Fake library: store needs \(FakeLibraryPhotoStore.photoFolderEnvironmentKey)")
        }
        let assets = await FakeLibraryPhotoStore.assets(
            minimumCount: scenario.requiredPhotoCount + scenario.categoryPhotoCount,
            requestsAccess: requestsPhotoAccess,
            photoFolder: photoFolder
        )
        clusters = Self.makeClusters(for: scenario, from: assets)
        categoryAssets = Array(assets.suffix(min(scenario.categoryPhotoCount, assets.count)))

        if scenario.hasCompletedScan {
            await repository.setLoadClustersResult(.success(clusters))
            await repository.setGetLastScanDateResult(Self.referenceDate)
        }
        await repository.setLibraryFingerprint(token: Data([0xFA, 0x4E]), imageAssetCount: assets.count)
        await analysisService.setAnalyzePhotoLibraryResult(.success(clusters))
        await analysisService.setLoadAssetsResult(.success(categoryAssets))

        let snapshots = makeCategorySnapshots()
        await categoryRepository.setStoredSnapshots(snapshots)
        await analysisService.setSummarizeCleanupCategoriesResult(.success(
            CleanupCategoryKind.allCases.compactMap { kind in
                snapshots[kind].map {
                    CleanupCategorySummary(
                        kind: kind,
                        assetCount: $0.assetCount,
                        estimatedSavingsBytes: $0.estimatedSavingsBytes
                    )
                }
            }
        ))

        if scenario == .afterCleanup {
            await seedFinishedReviews()
        }
        if scenario == .store {
            let states = Self.makeStoreReviewStates(for: clusters)
            await reviewRepository.setStoredStates(states)
            await sessionRepository.setStoredSession(CleanupSession(
                createdAt: Self.referenceDate.addingTimeInterval(-2 * 86_400),
                updatedAt: Self.referenceDate,
                totalClusters: clusters.count,
                reviewedClusters: states.values.count { $0.status == .reviewed },
                estimatedSavingsBytes: states.values.reduce(0) { $0 + $1.estimatedSavingsBytes }
            ))
        }
    }

    /// Counts the scans in the current month, because the Scanner reads the real date.
    private func useAllFreeScans() async {
        for _ in 0 ..< PremiumAccessPolicy.monthlyFreeScanLimit {
            _ = await scanUsageRepository.recordCompletedScan(at: Date())
        }
    }

    /// The first half of the groups reviewed, the rest in review. Every group keeps
    /// its second photo as the Best Shot and has 2 other photos selected, so the
    /// resumed review opens on a group with a decision half made.
    static func makeStoreReviewStates(for clusters: [PhotoCluster]) -> [UUID: ClusterReviewState] {
        var states: [UUID: ClusterReviewState] = [:]
        for (index, cluster) in clusters.enumerated() where cluster.count >= 3 {
            let keeper = cluster.assets[1]
            let selected = cluster.assets
                .filter { $0.localIdentifier != keeper.localIdentifier }
                .prefix(2)
                .map(\.localIdentifier)
            states[cluster.id] = ClusterReviewState(
                clusterID: cluster.id,
                bestShotLocalIdentifier: keeper.localIdentifier,
                selectedLocalIdentifiers: Set(selected),
                isReviewConfirmed: index < clusters.count / 2,
                status: index < clusters.count / 2 ? .reviewed : .inReview,
                estimatedSavingsBytes: Int64(selected.count) * 2_400_000,
                updatedAt: referenceDate
            )
        }
        return states
    }

    /// Groups in scenario order. IDs are fixed so review states can point at them.
    static func makeClusters(for scenario: FakeLibraryScenario, from assets: [PHAsset]) -> [PhotoCluster] {
        var clusters: [PhotoCluster] = []
        var offset = 0
        for (index, size) in scenario.clusterSizes.enumerated() {
            let start = scenario == .manyClusters ? index : offset
            let end = start + size
            guard end <= assets.count else { break }
            clusters.append(PhotoCluster(
                id: clusterID(index),
                assets: Array(assets[start ..< end]),
                createdAt: referenceDate,
                averageSimilarity: 0.9 - Float(index % 5) * 0.02
            ))
            offset = end
        }
        return clusters
    }

    static func clusterID(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "FA4E0000-0000-4000-8000-%012d", index)) ?? UUID()
    }

    private func makeCategorySnapshots() -> [CleanupCategoryKind: CleanupCategorySnapshot] {
        Self.makeCategorySnapshots(from: categoryAssets)
    }

    static func makeCategorySnapshots(
        from categoryAssets: [PHAsset]
    ) -> [CleanupCategoryKind: CleanupCategorySnapshot] {
        guard !categoryAssets.isEmpty else { return [:] }
        // `MockPhotoAnalysisService.loadAssets(for:)` returns 1 list for every
        // category, so both categories hold the same photos: each card's count
        // then matches what its screen shows.
        var snapshots: [CleanupCategoryKind: CleanupCategorySnapshot] = [:]
        for kind in CleanupCategoryKind.allCases {
            let assets = categoryAssets
            snapshots[kind] = CleanupCategorySnapshot(
                kind: kind,
                localIdentifiers: assets.map(\.localIdentifier),
                assetCount: assets.count,
                estimatedSavingsBytes: Int64(assets.count) * 2_400_000,
                refreshedAt: referenceDate
            )
        }
        return snapshots
    }

    /// Half of the groups reviewed and cleaned, with matching history and session.
    private func seedFinishedReviews() async {
        let reviewed = clusters.prefix(clusters.count / 2)
        var states: [UUID: ClusterReviewState] = [:]
        var history: [CleanupCompletionRecord] = []
        for (index, cluster) in reviewed.enumerated() {
            guard let keeper = cluster.assets.first else { continue }
            let removed = cluster.assets.dropFirst().map(\.localIdentifier)
            let savings = Int64(removed.count) * 2_400_000
            states[cluster.id] = ClusterReviewState(
                clusterID: cluster.id,
                bestShotLocalIdentifier: keeper.localIdentifier,
                selectedLocalIdentifiers: Set(removed),
                status: .reviewed,
                estimatedSavingsBytes: savings,
                updatedAt: Self.referenceDate
            )
            history.append(CleanupCompletionRecord(
                sourceClusterID: cluster.id,
                deletedCount: removed.count,
                estimatedSavingsBytes: savings,
                completedAt: Self.referenceDate.addingTimeInterval(Double(-index) * 86_400)
            ))
        }
        await reviewRepository.setStoredStates(states)
        await historyRepository.setEntries(history)
        await sessionRepository.setStoredSession(CleanupSession(
            createdAt: Self.referenceDate.addingTimeInterval(-3 * 86_400),
            updatedAt: Self.referenceDate,
            totalClusters: clusters.count,
            reviewedClusters: reviewed.count,
            estimatedSavingsBytes: history.reduce(0) { $0 + $1.estimatedSavingsBytes }
        ))
    }
}

/// The `store` scenario's cleanup. It waits until its task is cancelled and
/// deletes nothing, so the cleanup progress screen stays up for a capture.
private struct HoldingPhotoCleanupService: PhotoCleanupService {
    func deleteAssets(
        localIdentifiers _: Set<String>,
        sourceClusterID _: UUID,
        estimatedSavingsBytes _: Int64
    ) async throws -> CleanupCompletionRecord {
        try await Task.sleep(for: .seconds(3_600))
        throw CancellationError()
    }
}
#endif
