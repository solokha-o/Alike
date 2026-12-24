import CleanupWorkspace
import Core
import Foundation
import Photos
import Testing
@testable import Alike

/// Pins what a cleanup and a rescan do to the photos of a fake library.
@MainActor
struct FakePhotoLibraryTests {
    @Test func testCleanupReturnsTheRealRecordAndRemovesThePhotos() async throws {
        let library = try await makeLibrary(.largeCluster)
        let cluster = try #require(library.clusters.first)
        let deleted = Set(cluster.assets.prefix(3).map(\.localIdentifier))

        let record = try await library.photos.deleteAssets(
            localIdentifiers: deleted,
            sourceClusterID: cluster.id,
            estimatedSavingsBytes: 7
        )
        #expect(record.sourceClusterID == cluster.id)
        #expect(record.deletedCount == 3)
        #expect(record.estimatedSavingsBytes == 7)

        let rescanned = try await library.photos.analyzePhotoLibrary(sensitivity: 0.5) { _ in }
        #expect(rescanned.map(\.count) == [29, 3, 2])
        #expect(deleted.isDisjoint(with: rescanned.flatMap(\.assets).map(\.localIdentifier)))
        // A new workspace loads the clusters from the repository.
        #expect(try await library.clusterRepository.loadClusters().map(\.count) == [29, 3, 2])
    }

    /// In `firstLaunch` the repository gets its groups from the first scan.
    @Test func testAScanSavesTheGroups() async throws {
        let library = try await makeLibrary(.firstLaunch)
        #expect(try await library.clusterRepository.loadClusters().isEmpty)
        _ = try await library.photos.analyzePhotoLibrary(sensitivity: 0.5) { _ in }
        #expect(try await library.clusterRepository.loadClusters().map(\.count) == [4, 3, 2])
    }

    /// The `store` capture needs a cleanup that does not finish.
    @Test func testOnlyTheStoreScenarioHoldsTheCleanup() {
        for scenario in FakeLibraryScenario.allCases {
            let environment = FakeLibraryEnvironment(scenario: scenario, isPremium: false)
            #expect((environment.cleanupService is FakePhotoLibrary) == (scenario != .store), "\(scenario)")
        }
    }

    @Test func testCleanupRefusesWhatTheLibraryDoesNotHold() async throws {
        let library = try await makeLibrary(.oneCluster)
        let cluster = try #require(library.clusters.first)
        let photo = cluster.assets[0].localIdentifier

        await #expect(throws: PhotoCleanupError.nothingSelected) {
            try await library.photos.deleteAssets(
                localIdentifiers: [], sourceClusterID: cluster.id, estimatedSavingsBytes: 0
            )
        }
        await #expect(throws: PhotoCleanupError.selectedAssetsUnavailable(missingCount: 1)) {
            try await library.photos.deleteAssets(
                localIdentifiers: [photo, "unknown"], sourceClusterID: cluster.id, estimatedSavingsBytes: 0
            )
        }
        #expect(try await library.photos.analyzePhotoLibrary(sensitivity: 0.5) { _ in }.map(\.count) == [4])
    }

    /// Neighbour groups of `manyClusters` share photos. A cleanup must not leave a group
    /// of 1 photo, or 2 groups with the same photos.
    @Test func testOverlappingGroupsStayDifferent() async throws {
        let clusters = try await makeLibrary(.manyClusters).clusters
        let left = FakePhotoLibrary.removing(["asset-10", "asset-13"], from: clusters)
        let photoSets = left.map { Set($0.assets.map(\.localIdentifier)) }

        #expect(photoSets.allSatisfy { $0.count >= 2 && $0.isDisjoint(with: ["asset-10", "asset-13"]) })
        #expect(Set(photoSets).count == left.count)
        #expect(FakePhotoLibrary.removing(["asset-0", "asset-1"], from: clusters).count == clusters.count - 1)
    }

    @Test(arguments: [FakeLibraryScenario.manyClusters, .largeCluster, .afterCleanup, .store])
    func testCategoriesShowDifferentPhotosOutsideTheGroups(scenario: FakeLibraryScenario) async throws {
        let library = try await makeLibrary(scenario)
        let screenshots = try await library.photos.loadAssets(for: .screenshots).map(\.localIdentifier)
        let blurred = try await library.photos.loadAssets(for: .blurredPhotos).map(\.localIdentifier)
        let grouped = library.clusters.flatMap(\.assets).map(\.localIdentifier)

        #expect(screenshots.count == 4)
        #expect(blurred.count == 2)
        #expect(Set(screenshots + blurred).count == 6)
        #expect(Set(screenshots + blurred).isDisjoint(with: grouped))
    }

    /// Each card counts the photos its screen shows, and an empty category has no card.
    @Test func testCategoriesSurviveARescanAndShrinkAfterACleanup() async throws {
        let library = try await makeLibrary(.largeCluster)
        let before = try await library.photos.refreshCleanupCategories()
        #expect(before.map(\.kind) == [.screenshots, .blurredPhotos])
        #expect(before.map(\.assetCount) == [4, 2])

        let blurred = try await library.photos.loadAssets(for: .blurredPhotos)
        _ = try await library.photos.deleteAssets(
            localIdentifiers: Set(blurred.map(\.localIdentifier)),
            sourceClusterID: UUID(),
            estimatedSavingsBytes: 0
        )
        let after = try await library.photos.refreshCleanupCategories()
        #expect(after.map(\.kind) == [.screenshots])
        #expect(try await library.photos.loadAssets(for: .blurredPhotos).isEmpty)
        #expect(await Set(library.categoryRepository.storedSnapshots.keys) == [.screenshots])
    }

    /// The path of the app: the workspace gets the fake library, and what it shows after a
    /// cleanup has no deleted photo.
    @Test func testWorkspaceShowsTheCleanup() async throws {
        let environment = FakeLibraryEnvironment(scenario: .largeCluster, isPremium: true, requestsPhotoAccess: false)
        let assets = (0 ..< 43).map { FakeLibraryTestAsset("asset-\($0)") }
        let clusters = FakeLibraryEnvironment.makeClusters(for: .largeCluster, from: assets)
        await environment.photoLibrary.fill(
            clusters: clusters,
            categoryAssets: FakeLibraryEnvironment.makeCategoryAssets(for: .largeCluster, from: assets)
        )
        let workspace = environment.makeWorkspace()
        try await workspace.scan(sensitivity: .medium)
        #expect(workspace.clusters.count == 3)

        let smallest = clusters[2]
        let record = try await workspace.cleanupService.deleteAssets(
            localIdentifiers: [smallest.assets[0].localIdentifier],
            sourceClusterID: smallest.id,
            estimatedSavingsBytes: 1
        )
        await workspace.reconcile(after: record, sensitivity: .medium)

        #expect(Set(workspace.clusters.map(\.id)) == Set(clusters.prefix(2).map(\.id)))
        #expect(workspace.cleanupCategories.map(\.assetCount) == [4, 2])
    }

    // MARK: - Helpers

    private struct Library {
        let photos: FakePhotoLibrary
        let clusters: [PhotoCluster]
        let clusterRepository: MockPhotoClusterRepository
        let categoryRepository: MockCleanupCategorySnapshotRepository
    }

    private func makeLibrary(_ scenario: FakeLibraryScenario) async throws -> Library {
        let assets = (0 ..< scenario.requiredPhotoCount + scenario.categoryPhotoCount)
            .map { FakeLibraryTestAsset("asset-\($0)") }
        let clusterRepository = MockPhotoClusterRepository()
        let categoryRepository = MockCleanupCategorySnapshotRepository()
        let photos = FakePhotoLibrary(clusterRepository: clusterRepository, categoryRepository: categoryRepository)
        let clusters = FakeLibraryEnvironment.makeClusters(for: scenario, from: assets)
        await photos.fill(
            clusters: clusters,
            categoryAssets: FakeLibraryEnvironment.makeCategoryAssets(for: scenario, from: assets)
        )
        return Library(
            photos: photos,
            clusters: clusters,
            clusterRepository: clusterRepository,
            categoryRepository: categoryRepository
        )
    }
}
