import CleanupWorkspace
import Core
import Launch
import Photos
import PurchasesUI
import Settings
import SwiftUI
import Testing
import UserGuide
import Welcome
@testable import Alike
@testable import Cleanup
@testable import Details
@testable import Scanner

/// Draws every main screen with fake library data, for the iPad layout audit.
///
/// The simulator cannot form clusters, so these screens never get data from a real
/// scan there. Each test builds a `FakeLibraryEnvironment`, the same one the
/// `-AlikeFakeLibrary` launch argument uses, and draws the screen in the test host.
///
/// The suite runs only when `TEST_RUNNER_ALIKE_SCREENSHOT_DIR` is set in the shell
/// before `xcodebuild`, so a normal test run stays fast. Grant photo access first
/// (`xcrun simctl privacy <udid> grant photos com.alike.app`): the first run draws
/// the scenario photos into an album. See `Docs/images/ipad/baseline/README.md`.
@MainActor
@Suite(
    .serialized,
    .enabled(if: ScreenCaptureHost.outputFolder != nil, "Set TEST_RUNNER_ALIKE_SCREENSHOT_DIR to capture")
)
struct FakeLibraryScreenCaptureTests {
    // MARK: - Launch and Welcome

    @Test func testLaunch() async throws {
        try await capture("launch") {
            LaunchView(isCompleted: .constant(false))
        }
    }

    @Test func testWelcomeWithoutPhotoAccess() async throws {
        let environment = FakeLibraryEnvironment(scenario: .noPhotosAccess, isPremium: false)
        try await capture("welcome-no-photos-access") {
            WelcomeView(
                isCompleted: .constant(false),
                mode: .permissionRequest,
                viewModel: WelcomeViewModel(permissionManager: environment.permissionManager)
            )
        }
    }

    /// The first onboarding page with its Back/Next row. The replay mode shows the
    /// pages whatever the photo access is.
    @Test func testWelcomeOnboarding() async throws {
        let environment = FakeLibraryEnvironment(scenario: .noPhotosAccess, isPremium: false)
        try await capture("welcome-onboarding") {
            WelcomeView(
                isCompleted: .constant(false),
                mode: .dataDeletionReplay,
                viewModel: WelcomeViewModel(permissionManager: environment.permissionManager)
            )
        }
    }

    // MARK: - Scanner

    @Test(arguments: [FakeLibraryScenario.empty, .manyClusters])
    func testScanner(scenario: FakeLibraryScenario) async throws {
        let (environment, workspace) = try await prepared(scenario)
        try await capture("scanner-\(scenario.rawValue)") {
            ScannerView(
                workspace: workspace,
                sensitivity: .constant(.medium),
                viewModel: ScannerViewModel(
                    workspace: workspace,
                    premiumAccess: environment.premiumAccess,
                    scanUsageRepository: environment.scanUsageRepository,
                    premiumPromptHistoryRepository: environment.premiumPromptRepository
                )
            )
        }
    }

    /// The tab 1 live estimate and "Next step" card (slice 2). Runs only with the debug
    /// switch: export `TEST_RUNNER_ALIKE_SHOW_TAB1_NEXT_STEP=1` with the screenshot
    /// folder. Without it the test is skipped, so the iPad capture sets stay as they are.
    /// A free user sees only similar-photo bytes; AX5 checks that nothing is cut.
    @Test(
        .enabled(if: ScannerFeatureFlags.showsNextStepCard, "Export TEST_RUNNER_ALIKE_SHOW_TAB1_NEXT_STEP=1"),
        arguments: [
            (false, DynamicTypeSize.large),
            (true, .large),
            (false, .accessibility5),
        ]
    )
    func testScannerLiveHero(isPremium: Bool, typeSize: DynamicTypeSize) async throws {
        let (environment, workspace) = try await prepared(.manyClusters, isPremium: isPremium)
        let suffix = (isPremium ? "-premium" : "-free") + (typeSize.isAccessibilitySize ? "-ax5" : "")
        try await capture("scanner-live-hero\(suffix)") {
            ScannerView(
                workspace: workspace,
                sensitivity: .constant(.medium),
                viewModel: ScannerViewModel(
                    workspace: workspace,
                    premiumAccess: environment.premiumAccess,
                    scanUsageRepository: environment.scanUsageRepository,
                    premiumPromptHistoryRepository: environment.premiumPromptRepository
                )
            )
            .environment(\.dynamicTypeSize, typeSize)
        }
    }

    /// Slice 3: the "all clean" tip after a scan that found nothing, and the
    /// `cleanupSuccess` reaction in the hero. The reaction is drawn on the hero alone,
    /// because a capture cannot finish a cleanup after tab 1 loads.
    @Test(.enabled(if: ScannerFeatureFlags.showsNextStepCard, "Export TEST_RUNNER_ALIKE_SHOW_TAB1_NEXT_STEP=1"))
    func testScannerAllCleanAndCelebration() async throws {
        let (environment, workspace) = try await prepared(.empty)
        try await capture("scanner-all-clean-tip") {
            ScannerView(
                workspace: workspace,
                sensitivity: .constant(.medium),
                viewModel: ScannerViewModel(
                    workspace: workspace,
                    premiumAccess: environment.premiumAccess,
                    scanUsageRepository: environment.scanUsageRepository,
                    premiumPromptHistoryRepository: environment.premiumPromptRepository
                )
            )
        }

        let record = CleanupCompletionRecord(sourceClusterID: UUID(), deletedCount: 12, estimatedSavingsBytes: 48_000_000)
        let cue = try #require(ScannerCleanupCelebration.cue(latest: record, lastSeenID: nil))
        let presentation = ScannerHomePresentation.resolve(
            state: .completed(ScanSummary(
                clusterCount: 0,
                cleanupCategoryCandidateCount: 0,
                estimatedSavingsBytes: 0,
                completedAt: Date()
            )),
            hasLibraryChanged: false,
            hasCompletedScanBaseline: true,
            scanEventID: UUID()
        )
        try await capture("scanner-cleanup-celebration", settle: .seconds(1)) {
            ScrollView {
                ScannerHomeHero(presentation: presentation, celebrationCue: cue) { _ in }
                    .padding()
            }
        }
    }

    /// Tab 1 appear time for the Notion card, slice 3 (acceptance 11): the time from
    /// a new window to its first drawn frame, 15 times, with 55 groups. Run it once with
    /// and once without `TEST_RUNNER_ALIKE_SHOW_TAB1_NEXT_STEP=1` and compare the
    /// printed medians. A simulator number is not the device number.
    @Test func testScannerAppearTime() async throws {
        let (environment, workspace) = try await prepared(.manyClusters)
        try await ScreenCaptureHost.prepareScene()
        let clock = ContinuousClock()
        var samples: [Duration] = []
        for _ in 0 ..< 15 {
            let start = clock.now
            let host = try ScreenCaptureHost {
                ScannerView(
                    workspace: workspace,
                    sensitivity: .constant(.medium),
                    viewModel: ScannerViewModel(
                        workspace: workspace,
                        premiumAccess: environment.premiumAccess,
                        scanUsageRepository: environment.scanUsageRepository,
                        premiumPromptHistoryRepository: environment.premiumPromptRepository
                    )
                )
            }
            host.draw()
            samples.append(clock.now - start)
            host.close()
        }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let flag = ScannerFeatureFlags.showsNextStepCard ? "on" : "off"
        print("ALIKE_TAB1_APPEAR flag=\(flag) median=\(median) min=\(sorted[0]) max=\(sorted[sorted.count - 1])")
        #expect(median < .seconds(2))
    }

    // MARK: - Cleanup

    @Test(arguments: [
        (FakeLibraryScenario.empty, false),
        (.manyClusters, false),
        (.largeCluster, true),
        (.afterCleanup, false),
    ])
    func testCleanup(scenario: FakeLibraryScenario, isPremium: Bool) async throws {
        let (environment, workspace) = try await prepared(scenario, isPremium: isPremium)
        let suffix = isPremium ? "-premium" : ""
        try await capture("cleanup-\(scenario.rawValue)\(suffix)") {
            CleanupView(
                workspace: workspace,
                sensitivity: .constant(.medium),
                premiumAccess: environment.premiumAccess,
                ratingPrompt: RatingPromptCoordinator(repository: environment.ratingPromptRepository),
                onOpenScanner: {},
                onRequestScan: {}
            ) { _ in
                EmptyView()
            } screenshotDestination: { _ in
                EmptyView()
            }
        }
    }

    @Test func testCleanupHistory() async throws {
        let (environment, _) = try await prepared(.afterCleanup)
        try await capture("cleanup-history") {
            NavigationStack {
                CleanupHistoryView(repository: environment.historyRepository)
            }
        }
    }

    // MARK: - Details

    @Test(arguments: [FakeLibraryScenario.oneCluster, .largeCluster])
    func testClusterDetails(scenario: FakeLibraryScenario) async throws {
        let (environment, workspace) = try await prepared(scenario)
        let cluster = try #require(environment.clusters.first)
        // An unreviewed group shows the comparison artwork in its summary card.
        try await capture("details-\(scenario.rawValue)") {
            NavigationStack {
                ClusterDetailsView(
                    cluster: cluster,
                    cleanupService: environment.cleanupService,
                    cleanupHistoryRepository: environment.historyRepository,
                    premiumAccess: environment.premiumAccess,
                    qualityAnalyzer: workspace.qualityAnalyzer,
                    enhancementService: workspace.enhancementService,
                    overrideMetrics: workspace.bestShotOverrideMetrics,
                    personalizedConfigProvider: workspace.bestShotPersonalizedConfigProvider,
                    reviewRepository: environment.reviewRepository
                )
            }
        }
    }

    /// Finishing the review starts the celebration; it plays for 4 s.
    @Test func testBestShotCelebration() async throws {
        let (environment, _) = try await prepared(.oneCluster)
        let cluster = try #require(environment.clusters.first)
        let viewModel = ClusterDetailsViewModel(
            cluster: cluster,
            reviewRepository: environment.reviewRepository,
            cleanupService: environment.cleanupService,
            cleanupHistoryRepository: environment.historyRepository,
            premiumAccess: environment.premiumAccess,
            qualityAnalyzer: environment.qualityAnalyzer
        )
        try await ScreenCaptureHost.prepareScene()
        let host = try ScreenCaptureHost {
            NavigationStack {
                ClusterDetailsView(cluster: cluster, viewModel: viewModel)
            }
        }
        defer { host.close() }
        try await host.settle()
        viewModel.toggleReviewConfirmation()
        try await host.settle(for: .seconds(1))
        #expect(viewModel.bestShotCelebrationCue != nil)
        try host.capture("details-best-shot-celebration")
    }

    @Test func testFullscreenZoom() async throws {
        let (environment, _) = try await prepared(.oneCluster)
        let cluster = try #require(environment.clusters.first)
        try await capture("details-fullscreen") {
            FullscreenPhotoPagerView(assets: cluster.assets, selectedIndex: 0)
        }
    }

    // MARK: - Settings, Paywall, User Guide

    @Test(arguments: [false, true])
    func testSettings(isPremium: Bool) async throws {
        let environment = FakeLibraryEnvironment(scenario: .oneCluster, isPremium: isPremium)
        try await capture(isPremium ? "settings-premium" : "settings-free") {
            SettingsView(
                sensitivity: .constant(.medium),
                needsRescan: .constant(false),
                premiumAccess: environment.premiumAccess,
                viewModel: SettingsViewModel(cleanupReminderManager: environment.reminderManager)
            )
        }
    }

    /// Drawn as shipped: the paywall is not changed while its experiment runs.
    @Test func testPaywall() async throws {
        try await capture("paywall") {
            SubscriptionPaywallView(context: .general)
        }
    }

    @Test func testUserGuide() async throws {
        try await capture("user-guide") {
            UserGuideSheet()
        }
        try await capture("user-guide-topic") {
            NavigationStack {
                UserGuideTopicView(topicID: .comparingPhotos)
            }
        }
    }

    // MARK: - Helpers

    private func capture(
        _ name: String,
        settle: Duration = .seconds(2),
        @ViewBuilder content: () -> some View
    ) async throws {
        try await ScreenCaptureHost.prepareScene()
        let host = try ScreenCaptureHost(content: content)
        defer { host.close() }
        // The first draw warms PhotoKit; the second, after the wait, is the one kept.
        host.draw()
        try await host.settle(for: settle)
        try host.capture(name)
    }

    /// A filled environment and its loaded workspace. Fails when a scenario that
    /// needs photos got none: a capture with empty groups is not evidence.
    private func prepared(
        _ scenario: FakeLibraryScenario,
        isPremium: Bool = false
    ) async throws -> (FakeLibraryEnvironment, CleanupWorkspaceModel) {
        // Never ask for access here: a system alert would hang the run.
        let environment = FakeLibraryEnvironment(
            scenario: scenario,
            isPremium: isPremium,
            requestsPhotoAccess: false
        )
        await environment.prepare()
        try #require(
            environment.clusters.count == scenario.clusterSizes.count,
            "No fake library photos: grant photo access to com.alike.app first"
        )
        let workspace = environment.makeWorkspace()
        await workspace.loadCachedContent()
        return (environment, workspace)
    }
}
