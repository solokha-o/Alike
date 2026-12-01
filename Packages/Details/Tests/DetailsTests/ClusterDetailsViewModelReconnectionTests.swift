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
/// a photo that could not be read, as an iCloud-only photo offline.
actor SequencedPhotoQualityAnalyzer: PhotoQualityAnalyzing {
    private let answers: [[(String, Double?)]]
    private(set) var callCount = 0

    init(answers: [[(String, Double?)]]) {
        self.answers = answers
    }

    func scores(for _: [PHAsset]) async throws -> [PhotoQualityScore] {
        let answer = answers[min(callCount, answers.count - 1)]
        callCount += 1
        let config = PhotoQualityScoringConfig.current
        return answer.map { identifier, sharpness in
            PhotoQualityScore(
                localIdentifier: identifier,
                sourceModificationDate: nil,
                scoringModelVersion: config.scoringModelVersion,
                thumbnailConfigVersion: config.thumbnailConfigVersion,
                signals: sharpness.map {
                    PhotoQualitySignals(
                        globalSharpness: $0,
                        subjectLumaStdDev: 0.25,
                        noiseEstimate: 0.1,
                        pixelArea: 1_000
                    )
                } ?? .failed(.assetUnavailable, pixelArea: 1_000),
                isAlikeEnhanced: false
            )
        }
    }
}
