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

    public init(
        workspace: CleanupWorkspaceModel,
        sensitivity: Binding<SensitivityLevel>,
        shouldStartScan: Binding<Bool> = .constant(false),
        isModalPresented: Binding<Bool> = .constant(false),
        subscriptionStore: SubscriptionStore? = nil,
        onOpenCleanup: @escaping () -> Void = {},
        viewModel: ScannerViewModel? = nil
    ) {
        _sensitivity = sensitivity
        _shouldStartScan = shouldStartScan
        _isModalPresented = isModalPresented
        self.subscriptionStore = subscriptionStore
        self.onOpenCleanup = onOpenCleanup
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
                        onAction: perform
                    )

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
