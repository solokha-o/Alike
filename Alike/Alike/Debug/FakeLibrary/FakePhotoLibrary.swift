#if DEBUG
import Core
import Foundation
import Photos

/// The photos of a fake session, and the analysis and cleanup that work on them.
///
/// A cleanup only removes photos from these lists: PhotoKit is never called, and the
/// photos stay in the library of the device. The change lasts until the app quits.
actor FakePhotoLibrary: PhotoAnalysisService, PhotoCleanupService {
    private var clusters: [PhotoCluster] = []
    private var categoryAssets: [CleanupCategoryKind: [PHAsset]] = [:]
    private var cleanupCount = 0

    private let clusterRepository: MockPhotoClusterRepository
    private let categoryRepository: MockCleanupCategorySnapshotRepository
    /// How long the analysis stays at half. The Scanner then shows 40%.
    private let scanDuration: Duration

    init(
        clusterRepository: MockPhotoClusterRepository,
        categoryRepository: MockCleanupCategorySnapshotRepository,
        scanDuration: Duration = .zero
    ) {
        self.scanDuration = scanDuration
        self.clusterRepository = clusterRepository
        self.categoryRepository = categoryRepository
    }

    func fill(clusters: [PhotoCluster], categoryAssets: [CleanupCategoryKind: [PHAsset]]) {
        self.clusters = clusters
        self.categoryAssets = categoryAssets
    }

    /// Writes the lists to the repositories, as a finished scan does, so a new workspace
    /// loads the same photos.
    func saveToRepositories() async {
        await clusterRepository.setLoadClustersResult(.success(clusters))
        await categoryRepository.setStoredSnapshots(Self.makeCategorySnapshots(from: categoryAssets))
    }

    // MARK: - PhotoCleanupService

    func deleteAssets(
        localIdentifiers: Set<String>,
        sourceClusterID: UUID,
        estimatedSavingsBytes: Int64
    ) async throws -> CleanupCompletionRecord {
        guard !localIdentifiers.isEmpty else { throw PhotoCleanupError.nothingSelected }
        let known = Set((clusters.flatMap(\.assets) + categoryAssets.values.flatMap(\.self)).map(\.localIdentifier))
        let missingCount = localIdentifiers.subtracting(known).count
        guard missingCount == 0 else {
            throw PhotoCleanupError.selectedAssetsUnavailable(missingCount: missingCount)
        }

        clusters = Self.removing(localIdentifiers, from: clusters)
        categoryAssets = categoryAssets.mapValues { assets in
            assets.filter { !localIdentifiers.contains($0.localIdentifier) }
        }
        cleanupCount += 1
        // 1 s apart, so the history keeps the order of the cleanups.
        let completedAt = FakeLibraryEnvironment.referenceDate.addingTimeInterval(Double(cleanupCount))
        await saveToRepositories()
        return CleanupCompletionRecord(
            sourceClusterID: sourceClusterID,
            deletedCount: localIdentifiers.count,
            estimatedSavingsBytes: estimatedSavingsBytes,
            completedAt: completedAt
        )
    }

    /// The groups without the deleted photos. As after a real scan, 1 photo is not a
    /// group, and no 2 groups hold the same photos: groups of `manyClusters` overlap.
    static func removing(_ localIdentifiers: Set<String>, from clusters: [PhotoCluster]) -> [PhotoCluster] {
        var photoSets: Set<Set<String>> = []
        return clusters.compactMap { cluster in
            let assets = cluster.assets.filter { !localIdentifiers.contains($0.localIdentifier) }
            guard assets.count >= 2, photoSets.insert(Set(assets.map(\.localIdentifier))).inserted else { return nil }
            return PhotoCluster(
                id: cluster.id,
                assets: assets,
                createdAt: cluster.createdAt,
                averageSimilarity: cluster.averageSimilarity
            )
        }
    }

    // MARK: - PhotoAnalysisService

    func analyzePhotoLibrary(
        sensitivity _: Float,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [PhotoCluster] {
        if scanDuration > .zero {
            progress(0.5)
            try await Task.sleep(for: scanDuration)
        }
        progress(1)
        await saveToRepositories()
        return clusters
    }

    func summarizeCleanupCategories() async throws -> [CleanupCategorySummary] {
        let snapshots = Self.makeCategorySnapshots(from: categoryAssets)
        return CleanupCategoryKind.allCases.compactMap { snapshots[$0]?.summary }
    }

    func refreshCleanupCategories(
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [CleanupCategorySummary] {
        progress(1)
        return try await summarizeCleanupCategories()
    }

    func loadAssets(for category: CleanupCategoryKind) async throws -> [PHAsset] {
        categoryAssets[category] ?? []
    }

    func calculateSimilarity(asset1 _: PHAsset, asset2 _: PHAsset) async throws -> Float {
        0.95
    }

    /// A category without photos has no snapshot, so Cleanup shows no card for it.
    static func makeCategorySnapshots(
        from categoryAssets: [CleanupCategoryKind: [PHAsset]]
    ) -> [CleanupCategoryKind: CleanupCategorySnapshot] {
        var snapshots: [CleanupCategoryKind: CleanupCategorySnapshot] = [:]
        for (kind, assets) in categoryAssets where !assets.isEmpty {
            snapshots[kind] = CleanupCategorySnapshot(
                kind: kind,
                localIdentifiers: assets.map(\.localIdentifier),
                assetCount: assets.count,
                estimatedSavingsBytes: Int64(assets.count) * 2_400_000,
                refreshedAt: FakeLibraryEnvironment.referenceDate
            )
        }
        return snapshots
    }
}
#endif
