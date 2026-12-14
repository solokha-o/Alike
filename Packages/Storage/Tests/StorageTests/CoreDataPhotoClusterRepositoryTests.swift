import Core
import CoreData
import Foundation
import Photos
import Testing
@testable import Storage

@MainActor
struct CoreDataPhotoClusterRepositoryTests {
    let repository: CoreDataPhotoClusterRepository
    let inMemoryController: PersistenceController

    init() {
        // Create in-memory store for testing
        inMemoryController = PersistenceController.preview()
        repository = CoreDataPhotoClusterRepository(persistence: inMemoryController)
    }

    // MARK: - Save and Load Tests

    @Test(.enabled(if: photoLibraryHasImages(atLeast: 5), "Test requires at least 5 photos in the library"))
    func testSaveAndLoadClusters() async throws {
        // Given: Sample clusters
        let cluster1 = try createMockPhotoCluster(photoCount: 3)
        let cluster2 = try createMockPhotoCluster(photoCount: 5)
        let clusters = [cluster1, cluster2]

        // When: Saving clusters
        try await repository.saveClusters(clusters)

        // Then: Loading should return same clusters
        let loadedClusters = try await repository.loadClusters()

        #expect(loadedClusters.count == 2, "Should load 2 clusters")
        #expect(loadedClusters[0].assets.count == 3, "First cluster should have 3 photos")
        #expect(loadedClusters[1].assets.count == 5, "Second cluster should have 5 photos")
    }

    @Test(.enabled(if: photoLibraryHasImages(atLeast: 4), "Test requires at least 4 photos in the library"))
    func testSaveOverwritesExistingClusters() async throws {
        // Given: Initial clusters
        let initialCluster = try createMockPhotoCluster(photoCount: 2)
        try await repository.saveClusters([initialCluster])

        // When: Saving new clusters (should overwrite)
        let newCluster = try createMockPhotoCluster(photoCount: 4)
        try await repository.saveClusters([newCluster])

        // Then: Should only have new cluster
        let loadedClusters = try await repository.loadClusters()

        #expect(loadedClusters.count == 1, "Should only have new cluster")
        #expect(loadedClusters.first?.assets.count == 4, "Should have 4 photos")
    }

    @Test func testLoadEmptyClusters() async throws {
        // Given: Empty database

        // When: Loading clusters
        let clusters = try await repository.loadClusters()

        // Then: Should return empty array
        #expect(clusters.isEmpty, "Should return empty array when no clusters saved")
    }

    // MARK: - Delete Tests

    @Test(.enabled(if: photoLibraryHasImages(atLeast: 3), "Test requires at least 3 photos in the library"))
    func testDeleteAllClusters() async throws {
        // Given: Saved clusters
        let cluster = try createMockPhotoCluster(photoCount: 3)
        try await repository.saveClusters([cluster])

        // Verify clusters exist
        var loadedClusters = try await repository.loadClusters()
        #expect(loadedClusters.count == 1)

        // When: Deleting all clusters
        try await repository.deleteAllClusters()

        // Then: Should have no clusters
        loadedClusters = try await repository.loadClusters()
        #expect(loadedClusters.isEmpty, "All clusters should be deleted")
    }

    // MARK: - Scan Metadata Tests

    @Test func testUpdateAndGetLastScanDate() async throws {
        // Given: A scan date
        let scanDate = Date()

        // When: Updating last scan date
        try await repository.updateLastScanDate(scanDate)

        // Then: Should retrieve same date
        let retrievedDate = await repository.getLastScanDate()

        #expect(retrievedDate != nil, "Scan date should not be nil")
        let eps = 1.0
        #expect(
            abs(scanDate.timeIntervalSince1970 - (try #require(retrievedDate?.timeIntervalSince1970))) <= eps,
            "Retrieved date should match saved date"
        )
    }

    @Test func testGetLastScanDateWhenNoneExists() async {
        // Given: No scan metadata

        // When: Getting last scan date
        let scanDate = await repository.getLastScanDate()

        // Then: Should return nil
        #expect(scanDate == nil, "Should return nil when no scan has been performed")
    }

    @Test func testUpdateLastScanDateMultipleTimes() async throws {
        // Given: First scan date
        let firstDate = Date()
        try await repository.updateLastScanDate(firstDate)

        // When: Updating with new date
        let secondDate = Date().addingTimeInterval(3_600) // 1 hour later
        try await repository.updateLastScanDate(secondDate)

        // Then: Should return latest date
        let retrievedDate = await repository.getLastScanDate()

        let eps = 1.0
        #expect(
            abs(secondDate.timeIntervalSince1970 - (try #require(retrievedDate?.timeIntervalSince1970))) <= eps,
            "Should return most recent scan date"
        )
    }

    @Test func testUpdateScanMetadataCollapsesDuplicateRows() async throws {
        // Given: Two metadata rows, as an interrupted write could leave behind
        let context = inMemoryController.viewContext
        try await context.perform {
            let older = ScanMetadataEntity(context: context)
            older.lastScanDate = Date(timeIntervalSince1970: 1_000)
            let newer = ScanMetadataEntity(context: context)
            newer.lastScanDate = Date(timeIntervalSince1970: 2_000)
            try context.save()
        }

        // When: Writing a new baseline
        let scanDate = Date(timeIntervalSince1970: 3_000)
        try await repository.updateScanMetadata(
            ScanMetadataSnapshot(lastScanDate: scanDate, imageAssetCount: 7)
        )

        // Then: One row remains and it holds the newest baseline
        let rowCount = try await context.perform {
            try context.count(for: ScanMetadataEntity.fetchRequest())
        }
        #expect(rowCount == 1, "Duplicate metadata rows should be collapsed")

        let metadata = await repository.loadScanMetadata()
        #expect(metadata?.lastScanDate.timeIntervalSince1970 == 3_000)
        #expect(metadata?.imageAssetCount == 7)
    }

    @Test func testUpdateScanMetadataWithNilClearsBaseline() async throws {
        try await repository.updateLastScanDate(Date())

        try await repository.updateScanMetadata(nil)

        let metadata = await repository.loadScanMetadata()
        #expect(metadata == nil, "Passing nil should clear the scan baseline")
    }

    @Test func testScanMetadataRoundTripsChangeToken() async throws {
        let token = Data([0x01, 0x02, 0x03])
        let snapshot = ScanMetadataSnapshot(
            lastScanDate: Date(timeIntervalSince1970: 5_000),
            libraryChangeToken: token,
            imageAssetCount: 42
        )

        try await repository.updateScanMetadata(snapshot)

        let loaded = await repository.loadScanMetadata()
        #expect(loaded?.libraryChangeToken == token)
        #expect(loaded?.imageAssetCount == 42)
    }

    // MARK: - Gallery Change Detection Tests

    @Test func testHasGalleryChangedWhenNoScanExists() async {
        // Given: No previous scan

        // When: Checking for changes
        let hasChanged = await repository.hasGalleryChanged()

        // Then: Should return true (needs initial scan)
        #expect(hasChanged, "Should indicate change when no previous scan exists")
    }

    /// The reported bug: a scan finishes, nothing is added or removed, and the
    /// Cleanup tab immediately asks for a rescan because assets were *touched*.
    @Test func testHasGalleryChangedIsFalseWhenAssetsWereOnlyModified() async throws {
        let detector = FakeChangeDetector(
            token: Data([0xAA]),
            imageAssetCount: 120,
            summary: PhotoLibraryChangeSummary.none
        )
        let repository = CoreDataPhotoClusterRepository(
            persistence: inMemoryController,
            changeDetector: detector
        )
        try await repository.updateScanMetadata(
            await repository.captureScanMetadata(completedAt: Date())
        )

        let hasChanged = await repository.hasGalleryChanged()

        #expect(!hasChanged, "Metadata-only changes must not request a rescan")
    }

    @Test func testHasGalleryChangedIsTrueWhenImagesWereInserted() async throws {
        let detector = FakeChangeDetector(
            token: Data([0xAA]),
            imageAssetCount: 120,
            summary: PhotoLibraryChangeSummary(insertedImageCount: 2, hasDeletions: false)
        )
        let repository = CoreDataPhotoClusterRepository(
            persistence: inMemoryController,
            changeDetector: detector
        )
        try await repository.updateScanMetadata(
            await repository.captureScanMetadata(completedAt: Date())
        )

        let hasChanged = await repository.hasGalleryChanged()

        #expect(hasChanged, "Newly inserted images should request a rescan")
    }

    @Test func testHasGalleryChangedIgnoresDeletionsThatDoNotChangeImageCount() async throws {
        // A deleted video: history reports a deletion, the image count is intact.
        let detector = FakeChangeDetector(
            token: Data([0xAA]),
            imageAssetCount: 120,
            summary: PhotoLibraryChangeSummary(insertedImageCount: 0, hasDeletions: true)
        )
        let repository = CoreDataPhotoClusterRepository(
            persistence: inMemoryController,
            changeDetector: detector
        )
        try await repository.updateScanMetadata(
            await repository.captureScanMetadata(completedAt: Date())
        )

        let hasChanged = await repository.hasGalleryChanged()

        #expect(!hasChanged, "A deletion that leaves the image count intact is not a change")
    }

    @Test func testHasGalleryChangedUsesCountFallbackWhenTokenIsUnusable() async throws {
        let detector = FakeChangeDetector(
            token: Data([0xAA]),
            imageAssetCount: 120,
            summary: nil
        )
        let repository = CoreDataPhotoClusterRepository(
            persistence: inMemoryController,
            changeDetector: detector
        )
        try await repository.updateScanMetadata(
            await repository.captureScanMetadata(completedAt: Date())
        )

        var hasChanged = await repository.hasGalleryChanged()
        #expect(!hasChanged, "An expired token with an unchanged count is not a change")

        detector.currentImageAssetCount = 121
        hasChanged = await repository.hasGalleryChanged()
        #expect(hasChanged, "An expired token with a changed count is a change")
    }

    @Test func testHasGalleryChangedRequestsOneTimeRescanForLegacyBaselineWithoutToken() async throws {
        // Given: A baseline written before change tracking existed, so there is
        // no trustworthy historical fingerprint to migrate from. Changes made
        // between the legacy scan and now would be silently folded into any
        // fingerprint captured today, so a rescan must be requested instead.
        let detector = FakeChangeDetector(
            token: Data([0xBB]),
            imageAssetCount: 30,
            summary: PhotoLibraryChangeSummary.none
        )
        let repository = CoreDataPhotoClusterRepository(
            persistence: inMemoryController,
            changeDetector: detector
        )
        let legacyDate = Date(timeIntervalSince1970: 9_000)
        try await repository.updateLastScanDate(legacyDate)

        // When: Checking for changes
        let hasChanged = await repository.hasGalleryChanged()

        // Then: A one-time rescan is requested rather than silently adopting
        // today's library state as the historical baseline.
        #expect(hasChanged, "A missing legacy token must request a one-time rescan")
        let metadata = await repository.loadScanMetadata()
        #expect(
            metadata?.libraryChangeToken == nil,
            "The legacy baseline must not be backfilled from an untrustworthy fingerprint"
        )
        let storedMetadata = try #require(metadata)
        let eps = 1.0
        #expect(
            abs(storedMetadata.lastScanDate.timeIntervalSince1970 - legacyDate.timeIntervalSince1970) <= eps,
            "Requesting a rescan must not alter the stored baseline"
        )
    }

    // MARK: - Cluster Property Tests

    @Test(.enabled(if: photoLibraryHasImages(atLeast: 3), "Test requires at least 3 photos in the library"))
    func testClusterAverageSimilarity() async throws {
        // Given: Cluster with specific average similarity
        let cluster = try createMockPhotoCluster(
            photoCount: 3,
            averageSimilarity: 0.92
        )

        // When: Saving and loading
        try await repository.saveClusters([cluster])
        let loadedClusters = try await repository.loadClusters()

        // Then: Average similarity should be preserved
        let eps: Float = 0.01
        #expect(
            abs((loadedClusters.first?.averageSimilarity ?? 0) - (0.92 as Float)) <= eps,
            "Average similarity should be preserved"
        )
    }

    @Test(.enabled(if: photoLibraryHasImages(atLeast: 2), "Test requires at least 2 photos in the library"))
    func testClusterCreatedDate() async throws {
        // Given: Cluster with specific creation date
        let createdDate = Date()
        let cluster = try createMockPhotoCluster(
            photoCount: 2,
            createdAt: createdDate
        )

        // When: Saving and loading
        try await repository.saveClusters([cluster])
        let loadedClusters = try await repository.loadClusters()

        // Then: Creation date should be preserved
        let eps = 1.0
        #expect(
            abs(createdDate.timeIntervalSince1970 - (loadedClusters.first?.createdAt.timeIntervalSince1970 ?? 0)) <= eps,
            "Creation date should be preserved"
        )
    }

    // MARK: - Helper Methods

    private func createMockPhotoCluster(
        photoCount: Int,
        averageSimilarity: Float = 0.95,
        createdAt: Date = Date()
    ) throws -> PhotoCluster {
        // Fetch real PHAssets for testing
        let fetchOptions = PHFetchOptions()
        fetchOptions.fetchLimit = photoCount
        let fetchResult = PHAsset.fetchAssets(with: .image, options: fetchOptions)

        var assets: [PHAsset] = []
        fetchResult.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        try #require(
            assets.count == photoCount,
            "Test requires at least \(photoCount) photos in the library; found \(assets.count)."
        )

        return PhotoCluster(
            assets: assets,
            createdAt: createdAt,
            averageSimilarity: averageSimilarity
        )
    }
}

/// The skip traits run the same fetch as `createMockPhotoCluster`.
private func photoLibraryHasImages(atLeast photoCount: Int) -> Bool {
    let fetchOptions = PHFetchOptions()
    fetchOptions.fetchLimit = photoCount
    return PHAsset.fetchAssets(with: .image, options: fetchOptions).count == photoCount
}

/// Stands in for PhotoKit so change interpretation is testable without a
/// library the test can mutate.
private final class FakeChangeDetector: PhotoLibraryChangeDetecting, @unchecked Sendable {
    var token: Data?
    var currentImageAssetCount: Int
    var summary: PhotoLibraryChangeSummary?

    init(token: Data?, imageAssetCount: Int, summary: PhotoLibraryChangeSummary?) {
        self.token = token
        currentImageAssetCount = imageAssetCount
        self.summary = summary
    }

    func currentToken() -> Data? { token }

    func imageAssetCount() -> Int { currentImageAssetCount }

    func changes(since _: Data) -> PhotoLibraryChangeSummary? { summary }
}

/// `loadClusters()` resolves every stored identifier in batches off the main
/// thread and then regroups the assets. These cases pin that without a photo
/// library: `String` stands in for `PHAsset`.
@MainActor
struct ClusterAssemblyTests {
    private typealias Repository = CoreDataPhotoClusterRepository

    private func clusterData(
        _ identifiers: [String],
        createdAt: Date = Date(timeIntervalSince1970: 0)
    ) -> Repository.ClusterData {
        Repository.ClusterData(
            id: UUID(),
            createdAt: createdAt,
            averageSimilarity: 0.9,
            assets: identifiers.map { identifier in
                Repository.AssetData(
                    localIdentifier: identifier,
                    creationDate: nil,
                    modificationDate: nil,
                    pixelWidth: 1,
                    pixelHeight: 1,
                    isFavorite: false
                )
            }
        )
    }

    /// Resolution in fetch order, as PhotoKit would return it.
    private func resolved(_ identifiers: [String]) -> [String: (order: Int, asset: String)] {
        Dictionary(uniqueKeysWithValues: identifiers.enumerated().map { ($1, ($0, $1.uppercased())) })
    }

    // MARK: - assembleClusters

    @Test func keepsClusterOrder() {
        let first = clusterData(["a"])
        let second = clusterData(["b"])
        let third = clusterData(["c"])

        let result = Repository.assembleClusters([first, second, third], resolved: resolved(["c", "a", "b"]))

        #expect(result.map(\.cluster.id) == [first.id, second.id, third.id])
    }

    @Test func skipsClusterWithNoResolvedAssets() {
        let kept = clusterData(["a"])
        let gone = clusterData(["x", "y"])

        let result = Repository.assembleClusters([gone, kept], resolved: resolved(["a"]))

        #expect(result.map(\.cluster.id) == [kept.id])
    }

    @Test func dropsMissingIdentifiersAndKeepsFetchOrder() {
        let cluster = clusterData(["a", "b", "c", "d"])

        let result = Repository.assembleClusters([cluster], resolved: resolved(["d", "a", "c"]))

        #expect(result.first?.assets == ["D", "A", "C"])
    }

    // MARK: - clusterBatches

    @Test func batchesPackWholeClusters() {
        let batches = Repository.clusterBatches(
            [clusterData(["a", "b"]), clusterData(["c", "d"]), clusterData(["e"])],
            batchSize: 3
        )

        #expect(batches == [["a", "b"], ["c", "d", "e"]])
    }

    @Test func clusterLargerThanBatchGetsOneBatchOfItsOwn() {
        let batches = Repository.clusterBatches(
            [clusterData(["a"]), clusterData(["b", "c", "d", "e"]), clusterData(["f"])],
            batchSize: 2
        )

        #expect(batches == [["a"], ["b", "c", "d", "e"], ["f"]])
    }

    @Test func batchesSkipEmptyClusters() {
        let batches = Repository.clusterBatches([clusterData([]), clusterData(["a"])], batchSize: 2)

        #expect(batches == [["a"]])
    }

    // MARK: - loadResolvedClusters

    @Test func resolvesInBatchesOffTheMainThread() async throws {
        let repository = CoreDataPhotoClusterRepository(persistence: .preview())
        let older = clusterData(["a", "b"], createdAt: Date(timeIntervalSince1970: 100))
        let newer = clusterData(["c", "d", "e"], createdAt: Date(timeIntervalSince1970: 200))
        try await repository.saveClusterData([older, newer])
        let recorder = FetchRecorder()

        let result = try await repository.loadResolvedClusters(
            batchSize: 2,
            fetch: { identifiers in
                recorder.record(identifiers, onMainThread: Thread.isMainThread)
                return identifiers.map { ($0, $0.uppercased()) }
            },
            build: { cluster, assets in "\(cluster.id):\(assets.joined())" }
        )

        #expect(result == ["\(newer.id):CDE", "\(older.id):AB"])
        #expect(recorder.batchSizes == [3, 2])
        #expect(recorder.anyOnMainThread == false)
    }

    /// PhotoKit may return a fetch in its own order. Each cluster must take the
    /// order of one fetch, never a mix of two batches.
    @Test func eachClusterKeepsTheOrderOfItsOwnFetch() async throws {
        let repository = CoreDataPhotoClusterRepository(persistence: .preview())
        let newer = clusterData(["a", "b"], createdAt: Date(timeIntervalSince1970: 200))
        let older = clusterData(["c", "d"], createdAt: Date(timeIntervalSince1970: 100))
        try await repository.saveClusterData([older, newer])

        let result = try await repository.loadResolvedClusters(
            batchSize: 3,
            fetch: { identifiers in identifiers.reversed().map { ($0, $0.uppercased()) } },
            build: { _, assets in assets.joined() }
        )

        #expect(result == ["BA", "DC"])
    }

    @Test func cancellationDuringAFetchStopsBeforeTheNextBatch() async throws {
        let repository = CoreDataPhotoClusterRepository(persistence: .preview())
        try await repository.saveClusterData([
            clusterData(["a"], createdAt: Date(timeIntervalSince1970: 200)),
            clusterData(["b"], createdAt: Date(timeIntervalSince1970: 100)),
        ])
        let recorder = FetchRecorder()
        let handle = TaskHandle()
        let cancellationSeen = Flag()

        let task = Task {
            try await repository.loadResolvedClusters(
                batchSize: 1,
                fetch: { identifiers in
                    recorder.record(identifiers, onMainThread: Thread.isMainThread)
                    handle.cancel()
                    // `fetch` runs in the repository's detached worker. The outer
                    // task forwards cancellation to it only once it waits on the
                    // worker, which can be later than this line: without the wait,
                    // the worker sometimes finished every batch first. Waiting here
                    // pins the case under test — cancelled during a fetch.
                    if Self.waitUntilCurrentTaskIsCancelled() {
                        cancellationSeen.set()
                    }
                    return identifiers.map { ($0, $0) }
                },
                build: { _, assets in assets }
            )
        }
        handle.set(task)

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(recorder.batchSizes == [1])
        // Fails instead of passing by luck when the worker never saw the
        // cancellation inside the fetch: a broken forward, or a timeout.
        #expect(cancellationSeen.isSet, "the worker did not see the cancellation during the fetch")
    }

    /// Blocks the calling task until it is cancelled, for at most `timeout`.
    /// Only for synchronous test callbacks that cannot `await`.
    /// - Returns: `true` if the task was cancelled before the timeout.
    private nonisolated static func waitUntilCurrentTaskIsCancelled(timeout: Duration = .seconds(5)) -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !Task.isCancelled, clock.now < deadline {
            Thread.sleep(forTimeInterval: 0.001)
        }
        return Task.isCancelled
    }

    @Test func cancelledLoadThrowsAndDoesNotFetch() async throws {
        let repository = CoreDataPhotoClusterRepository(persistence: .preview())
        try await repository.saveClusterData([clusterData(["a"])])
        let recorder = FetchRecorder()

        // The task inherits the main actor, so it cannot start before cancel().
        let task = Task {
            try await repository.loadResolvedClusters(
                fetch: { identifiers in
                    recorder.record(identifiers, onMainThread: Thread.isMainThread)
                    return identifiers.map { ($0, $0) }
                },
                build: { _, assets in assets }
            )
        }
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(recorder.batchSizes.isEmpty)
    }

    @Test func loadClustersOfEmptyStoreReturnsEmpty() async throws {
        let repository = CoreDataPhotoClusterRepository(persistence: .preview())

        let clusters = try await repository.loadClusters()

        #expect(clusters.isEmpty)
    }
}

/// Lets a fetch closure cancel the outer task, which reaches the detached
/// work only through `withTaskCancellationHandler`. `cancel()` waits until
/// `set(_:)` has stored the task, so a fetch that runs first cannot miss it.
private final class TaskHandle: @unchecked Sendable {
    private let condition = NSCondition()
    private var task: Task<[[String]], any Error>?

    func set(_ task: Task<[[String]], any Error>) {
        condition.withLock {
            self.task = task
            condition.broadcast()
        }
    }

    func cancel() {
        let task = condition.withLock {
            while self.task == nil { condition.wait() }
            return self.task
        }
        task?.cancel()
    }
}

/// Locked by `lock`.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() {
        lock.withLock { value = true }
    }

    var isSet: Bool { lock.withLock { value } }
}

private final class FetchRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sizes: [Int] = []
    private var mainThreadSeen = false

    func record(_ identifiers: [String], onMainThread: Bool) {
        lock.withLock {
            sizes.append(identifiers.count)
            mainThreadSeen = mainThreadSeen || onMainThread
        }
    }

    var batchSizes: [Int] { lock.withLock { sizes } }
    var anyOnMainThread: Bool { lock.withLock { mainThreadSeen } }
}
