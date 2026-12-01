import Core
import Foundation
import Photos
import Testing
@testable import Details

@MainActor
struct ClusterDetailsViewModelReconnectionTests: ClusterDetailsViewModelFixture {
    let repository = MockClusterReviewStateRepository()
    let cleanupService = MockPhotoCleanupService()
    let cleanupHistoryRepository = MockCleanupHistoryRepository()
    let clusterID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!

    private var snapshots: [ReviewAssetSnapshot] {
        [
            snapshot(id: "favorite", isFavorite: true, area: 4_000, createdAt: Date(timeIntervalSince1970: 20)),
            snapshot(id: "sharp", isFavorite: false, area: 1_000, createdAt: Date(timeIntervalSince1970: 10)),
        ]
    }

    @Test("Back online, photos that could not be measured are ranked again")
    func reconnectionRanksUnmeasuredPhotos() async {
        let analyzer = SequencedPhotoQualityAnalyzer(answers: [
            [("favorite", nil), ("sharp", nil)],
            [("favorite", 12), ("sharp", 60)],
        ])
        let viewModel = makeViewModel(analyzer: analyzer)

        await viewModel.load()
        #expect(viewModel.bestShotAssetID == "favorite")
        #expect(viewModel.hasUnmeasuredPhotos)

        await viewModel.refineAfterReconnection()

        #expect(await analyzer.callCount == 2)
        #expect(viewModel.bestShotAssetID == "sharp")
        #expect(!viewModel.hasUnmeasuredPhotos)
        #expect(!viewModel.isRankingQualityPending)
    }

    @Test("A choice the user made is not overwritten after reconnection")
    func reconnectionKeepsUserChoice() async {
        let analyzer = SequencedPhotoQualityAnalyzer(answers: [
            [("favorite", nil), ("sharp", nil)],
            [("favorite", 12), ("sharp", 60)],
        ])
        let viewModel = makeViewModel(analyzer: analyzer)
        await viewModel.load()

        viewModel.toggleSelection(for: "sharp")
        await viewModel.refineAfterReconnection()

        #expect(await analyzer.callCount == 1)
        #expect(viewModel.bestShotAssetID == "favorite")
        #expect(viewModel.isSelected("sharp"))
    }

    @Test("A fully measured ranking is not run again")
    func reconnectionSkipsMeasuredRanking() async {
        let analyzer = SequencedPhotoQualityAnalyzer(answers: [
            [("favorite", 12), ("sharp", 60)],
        ])
        let viewModel = makeViewModel(analyzer: analyzer)
        await viewModel.load()

        await viewModel.refineAfterReconnection()

        #expect(await analyzer.callCount == 1)
    }

    @Test("A reconnection during the first ranking runs the ranking once more", .timeLimit(.minutes(1)))
    func reconnectionDuringFirstRankingIsKept() async {
        let analyzer = SequencedPhotoQualityAnalyzer(
            answers: [
                [("favorite", nil), ("sharp", nil)],
                [("favorite", 12), ("sharp", 60)],
            ],
            heldCall: 1
        )
        let viewModel = makeViewModel(analyzer: analyzer)

        let loading = Task { await viewModel.load() }
        await analyzer.waitForHeldCall()
        await viewModel.refineAfterReconnection()
        #expect(viewModel.needsRankingAfterReconnection)
        await analyzer.releaseHeldCall()
        await loading.value

        #expect(await analyzer.callCount == 2)
        #expect(viewModel.bestShotAssetID == "sharp")
        #expect(!viewModel.isRankingQualityPending)
    }

    @Test("An open delete confirmation is not changed by a reconnection")
    func reconnectionSkipsWhileDeleteConfirmationIsOpen() async {
        let analyzer = SequencedPhotoQualityAnalyzer(answers: [
            [("favorite", nil), ("sharp", nil)],
            [("favorite", 12), ("sharp", 60)],
        ])
        let viewModel = makeViewModel(analyzer: analyzer)
        await viewModel.load()

        viewModel.isDeleteConfirmationPresented = true
        await viewModel.refineAfterReconnection()

        #expect(await analyzer.callCount == 1)
        #expect(viewModel.bestShotAssetID == "favorite")
    }

    @Test("Continue free during a reconnection ranking keeps its selection", .timeLimit(.minutes(1)))
    func continueFreeWinsOverRunningRanking() async {
        let analyzer = SequencedPhotoQualityAnalyzer(
            answers: [
                [("favorite", nil), ("sharp", nil)],
                [("favorite", 12), ("sharp", 60)],
            ],
            heldCall: 2
        )
        let viewModel = makeViewModel(analyzer: analyzer)
        await viewModel.load()
        viewModel.selectedAssetIDs = ["sharp"]

        let ranking = Task { await viewModel.refineAfterReconnection() }
        await analyzer.waitForHeldCall()
        await viewModel.continueWithSingleFreeSelection()
        await analyzer.releaseHeldCall()
        await ranking.value

        #expect(await analyzer.callCount == 2)
        #expect(viewModel.bestShotAssetID == "favorite")
        #expect(viewModel.selectedAssetIDs == ["sharp"])
        #expect(viewModel.isDeleteConfirmationPresented)
        #expect(!viewModel.isRankingQualityPending)
    }

    @Test("Photos that can never be measured do not trigger a new ranking")
    func permanentFailuresDoNotCount() async {
        let analyzer = SequencedPhotoQualityAnalyzer(answers: [
            [("favorite", 12), ("sharp", -1)],
        ])
        let viewModel = makeViewModel(analyzer: analyzer)
        await viewModel.load()

        #expect(!viewModel.hasUnmeasuredPhotos)
        await viewModel.refineAfterReconnection()
        #expect(await analyzer.callCount == 1)
    }

    private func makeViewModel(analyzer: SequencedPhotoQualityAnalyzer) -> ClusterDetailsViewModel {
        ClusterDetailsViewModel(
            cluster: PhotoCluster(id: clusterID, assets: []),
            reviewRepository: repository,
            cleanupService: cleanupService,
            cleanupHistoryRepository: cleanupHistoryRepository,
            premiumAccess: PremiumAccessController(),
            qualityAnalyzer: analyzer,
            assetSnapshots: snapshots,
            completionDelay: {}
        )
    }
}

/// Answers each scoring call with the next scripted set. A `nil` sharpness is
/// a photo that could not be read, as an iCloud-only photo offline; a negative
/// one is a photo too small to analyze. With `heldCall`, that call (1-based)
/// waits until the test releases it.
actor SequencedPhotoQualityAnalyzer: PhotoQualityAnalyzing {
    private let answers: [[(String, Double?)]]
    private let heldCall: Int?
    private(set) var callCount = 0
    private var heldCallRelease: CheckedContinuation<Void, Never>?
    private var heldCallWaiters: [CheckedContinuation<Void, Never>] = []
    private var isHeldCallReleased = false

    init(answers: [[(String, Double?)]], heldCall: Int? = nil) {
        self.answers = answers
        self.heldCall = heldCall
    }

    func waitForHeldCall() async {
        guard let heldCall, callCount < heldCall else { return }
        await withCheckedContinuation { heldCallWaiters.append($0) }
    }

    func releaseHeldCall() {
        isHeldCallReleased = true
        heldCallRelease?.resume()
        heldCallRelease = nil
    }

    func scores(for _: [PHAsset]) async throws -> [PhotoQualityScore] {
        let answer = answers[min(callCount, answers.count - 1)]
        callCount += 1
        if callCount == heldCall {
            heldCallWaiters.forEach { $0.resume() }
            heldCallWaiters.removeAll()
            if !isHeldCallReleased {
                await withCheckedContinuation { heldCallRelease = $0 }
            }
        }
        let config = PhotoQualityScoringConfig.current
        return answer.map { identifier, sharpness in
            PhotoQualityScore(
                localIdentifier: identifier,
                sourceModificationDate: nil,
                scoringModelVersion: config.scoringModelVersion,
                thumbnailConfigVersion: config.thumbnailConfigVersion,
                signals: Self.signals(sharpness),
                isAlikeEnhanced: false
            )
        }
    }

    private static func signals(_ sharpness: Double?) -> PhotoQualitySignals {
        guard let sharpness else { return .failed(.assetUnavailable, pixelArea: 1_000) }
        guard sharpness >= 0 else { return .failed(.tooSmallToAnalyze, pixelArea: 1_000) }
        return PhotoQualitySignals(
            globalSharpness: sharpness,
            subjectLumaStdDev: 0.25,
            noiseEstimate: 0.1,
            pixelArea: 1_000
        )
    }
}
