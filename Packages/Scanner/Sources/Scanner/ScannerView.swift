import CleanupWorkspace
import Core
import DesignSystem
import NavigationKit
import Purchases
import PurchasesUI
import SwiftUI
import UserGuide

/// The focused scan lifecycle. Review, deletion and history live in Cleanup.
public struct ScannerView: View {
    @State private var viewModel: ScannerViewModel
    @State private var paywall: PresentedPaywall?
    @State private var isGuidePresented = false
    @Binding private var sensitivity: SensitivityLevel
    @Binding private var shouldStartScan: Bool
    @Binding private var isModalPresented: Bool
    private let subscriptionStore: SubscriptionStore?
    private let onOpenCleanup: () -> Void
    private let onOpenNextStep: (ScannerNextStepRoute) -> Void

    public init(
        workspace: CleanupWorkspaceModel,
        sensitivity: Binding<SensitivityLevel>,
        shouldStartScan: Binding<Bool> = .constant(false),
        isModalPresented: Binding<Bool> = .constant(false),
        subscriptionStore: SubscriptionStore? = nil,
        onOpenCleanup: @escaping () -> Void = {},
        onOpenNextStep: @escaping (ScannerNextStepRoute) -> Void = { _ in },
        viewModel: ScannerViewModel? = nil
    ) {
        _sensitivity = sensitivity
        _shouldStartScan = shouldStartScan
        _isModalPresented = isModalPresented
        self.subscriptionStore = subscriptionStore
        self.onOpenCleanup = onOpenCleanup
        self.onOpenNextStep = onOpenNextStep
        _viewModel = State(initialValue: viewModel ?? ScannerViewModel(
            workspace: workspace,
            sensitivity: sensitivity.wrappedValue
        ))
    }

    public var body: some View {
        RoutedNavigationStack {
            ScrollView {
                VStack(spacing: Spacing.medium) {
                    ScannerHomeHero(
                        presentation: homePresentation,
                        estimate: heroEstimate.map { ScannerHeroEstimateContent.resolve($0) },
                        onAction: perform
                    )

                    if homePresentation.progress == nil,
                       let nextStep,
                       let content = ScannerNextStepContent.resolve(nextStep)
                    {
                        ScannerNextStepCard(content: content) { perform(nextStep) }
                            .alikeTransition(.alikeRise)
                    }

                    if homePresentation.progress == nil {
                        supportingContent
                            .alikeTransition(.alikeRise)

                        if viewModel.pendingPostScanPremiumOffer != nil {
                            ScannerPremiumOfferCard(action: presentPremiumOffer)
                                .alikeTransition(.alikeRise)
                        }
                    }
                }
                .alikeAnimation(.appSmooth, value: homePresentation.progress == nil)
                .alikeAnimation(.appSmooth, value: viewModel.pendingPostScanPremiumOffer != nil)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .padding(Spacing.medium)
            }
            .navigationTitle(Text(ScannerL10n.Main.scanner))
#if os(iOS)
            .navigationBarTitleDisplayMode(.large)
#endif
            .toolbar { guideToolbarItem }
        }
        .task { await viewModel.load() }
        .onChange(of: sensitivity) { _, value in viewModel.sensitivity = value }
        .onChange(of: shouldStartScan) { _, requested in
            guard requested else { return }
            Task {
                await startScan()
                shouldStartScan = false
            }
        }
        // Reported outwards so the app never stacks one of its own sheets on top of a
        // paywall or the guide; both live in local state the root cannot see.
        .onChange(of: paywall != nil || isGuidePresented, initial: true) { _, presented in
            isModalPresented = presented
        }
        .sheet(item: $paywall) { paywall in
            SubscriptionPaywallView(context: paywall.context, store: subscriptionStore)
        }
        .sheet(isPresented: $isGuidePresented) {
            UserGuideSheet()
        }
    }

    /// One-tap way into the user guide from the screen where people first wonder what the app does.
    private var guideToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                isGuidePresented = true
            } label: {
                Image(systemName: "questionmark.circle")
            }
            .accessibilityLabel(Text(ScannerL10n.Main.howToUse))
            .accessibilityHint(
                Text(ScannerL10n.Main.openUsageInstructionsCleanupWorkflow)
            )
        }
    }

    private var homePresentation: ScannerHomePresentation {
        .resolve(
            state: viewModel.state,
            hasLibraryChanged: viewModel.workspace.shouldShowRescanPrompt,
            hasCompletedScanBaseline: viewModel.hasCompletedScanBaseline,
            scanEventID: viewModel.scanEventID
        )
    }

    /// `nil` whenever the flag is off, so the release hero keeps its old title.
    private var heroEstimate: ScannerHeroEstimate? {
        guard ScannerFeatureFlags.showsNextStepCard else { return nil }
        let premiumAccess = viewModel.premiumAccess
        let premiumCategories = PremiumFeature.allCases.filter { $0.categoryKind != nil }
        return .resolve(ScannerHeroEstimate.Input(
            visualPhase: homePresentation.visualPhase,
            estimate: viewModel.workspace.reclaimableEstimate,
            includesCategoryBytes: !premiumCategories.isEmpty
                && premiumCategories.allSatisfy { premiumAccess.hasAccess(to: $0) },
            scanDate: viewModel.librarySummary?.completedAt,
            isLibraryChanged: viewModel.workspace.shouldShowRescanPrompt
        ))
    }

    /// `nil` whenever the flag is off, so the release screen has no new view at all.
    private var nextStep: ScannerNextStep? {
        guard ScannerFeatureFlags.showsNextStepCard else { return nil }
        let workspace = viewModel.workspace
        let progress = workspace.sessionProgress()
        let premiumAccess = viewModel.premiumAccess
        let accessibleCategories = Set(
            PremiumFeature.allCases
                .filter { $0.categoryKind != nil && premiumAccess.hasAccess(to: $0) }
                .compactMap(\.categoryKind)
        )
        return .resolve(ScannerNextStep.Input(
            visualPhase: homePresentation.visualPhase,
            isPremiumOfferPending: viewModel.pendingPostScanPremiumOffer != nil,
            reviewedGroups: progress.reviewedCount,
            inReviewGroups: progress.inReviewCount,
            needsReReviewGroups: progress.needsReReviewCount,
            notReviewedGroups: progress.notReviewedCount,
            clusterBytes: workspace.reclaimableEstimate.clusterBytes,
            categories: workspace.cleanupCategories,
            accessibleCategories: accessibleCategories,
            isLibraryChanged: workspace.shouldShowRescanPrompt,
            hasUnlimitedScans: viewModel.hasUnlimitedScanAccess,
            remainingFreeScans: viewModel.remainingFreeScans,
            totalFreeScans: PremiumAccessPolicy.monthlyFreeScanLimit,
            dayOfYear: Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        ))
    }

    private var allowancePresentation: ScannerAllowancePresentation? {
        .resolve(
            hasUnlimitedAccess: viewModel.hasUnlimitedScanAccess,
            remainingScans: viewModel.remainingFreeScans,
            totalScans: PremiumAccessPolicy.monthlyFreeScanLimit
        )
    }

    @ViewBuilder
    private var supportingContent: some View {
        if let summary = viewModel.librarySummary {
            ScannerLibraryStatusCard(
                summary: summary,
                isStale: viewModel.workspace.shouldShowRescanPrompt,
                allowance: allowancePresentation
            )
        } else {
            ScannerScanScopeCard(allowance: allowancePresentation)
        }
    }

    private func perform(_ action: ScannerHomeAction) {
        switch action {
        case .startScanning:
            Task { await startScan() }
        case .openCleanup:
            onOpenCleanup()
        }
    }

    /// A route opens the same place as the widget link of the same name. A refresh uses
    /// the scan action of the hero, with its own allowance check.
    private func perform(_ step: ScannerNextStep) {
        if let route = step.route {
            onOpenNextStep(route)
        } else if case .refreshScan = step {
            Task { await startScan() }
        }
    }

    private func presentPremiumOffer() {
        guard let offer = viewModel.pendingPostScanPremiumOffer else { return }
        paywall = PresentedPaywall(context: .postFirstScan(
            similarClusterCount: offer.similarClusterCount,
            candidateCount: offer.cleanupCategoryCandidateCount,
            estimatedSavings: String.alikeByteCount(offer.estimatedSavingsBytes)
        ))
        viewModel.consumePostScanPremiumOffer()
    }

    private func startScan() async {
        let decision = await viewModel.startScanning()
        if !decision.isAllowed {
            paywall = PresentedPaywall(context: .scanAllowance(
                remaining: viewModel.remainingFreeScans,
                resetDate: viewModel.nextFreeScanResetDate
            ))
        }
    }
}

private struct PresentedPaywall: Identifiable {
    let id = UUID()
    let context: PremiumSurfaceContext
}
