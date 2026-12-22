import Core
import DesignSystem
import NavigationKit
import Purchases
import SwiftUI

private enum HeroIconAnimationPhase: CaseIterable, Equatable {
    case idle
    case zoomed
    case settled
    case rotated

    var scale: CGFloat {
        self == .zoomed ? 1.14 : 1
    }

    var rotation: Double {
        self == .rotated ? 360 : 0
    }
}

public struct SubscriptionPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.subscriptionLegalLinks) private var environmentLegalLinks

    private let context: PremiumSurfaceContext
    private let store: SubscriptionStore?
    private let legalLinksOverride: SubscriptionLegalLinks?
    /// Read from the flag only, never from a caller, so no call site can show
    /// the lifetime option in a release build before the experiment starts.
    private let showsLifetimeOption = PaywallFeatureFlags.showsLifetimeOption
    @State private var selectedOption: PaywallOption
    @State private var purchaseFeedback: PurchaseFeedback?
    @State private var isPurchasing = false
    @State private var isRestoring = false
    @State private var heroEffectTrigger = 0
    @State private var activationEffectTrigger = 0

    public init(
        context: PremiumSurfaceContext,
        store: SubscriptionStore? = nil,
        legalLinks: SubscriptionLegalLinks? = nil
    ) {
        self.context = context
        self.store = store
        legalLinksOverride = legalLinks
        _selectedOption = State(initialValue: .default)
    }

    private var legalLinks: SubscriptionLegalLinks {
        legalLinksOverride ?? environmentLegalLinks
    }

    public var body: some View {
        RoutedNavigationStack {
            ScrollView {
                VStack(spacing: Spacing.large) {
                    hero

                    benefits

                    if isPremium {
                        activeStatus
                            .transition(activeStatusTransition)
                    } else {
                        plans
                            .transition(.opacity)

                        if let store, PaywallManageSubscriptionNotice.isShown(for: store, showsLifetimeOption: showsLifetimeOption) {
                            PaywallManageSubscriptionNotice(store: store, isDisabled: isPurchasing || isRestoring)
                        }

                        if let purchaseFeedback {
                            feedbackView(purchaseFeedback)
                                .transition(feedbackTransition)
                        }
                    }

                    PaywallDisclosure(showsLifetimeParagraph: showsLifetimeCard, legalLinks: legalLinks)
                }
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Spacing.large)
                .padding(.top, Spacing.medium)
                .padding(.bottom, isPremium ? Spacing.large : 140)
                .animation(stateAnimation, value: store?.productLoadState)
                .animation(stateAnimation, value: purchaseFeedback)
                .animation(stateAnimation, value: isPremium)
                // Only a finished load decides; a reload in progress keeps the choice.
                .onChange(of: store?.productLoadState == .loaded ? visibleOptions : nil) { _, options in
                    if let options { selectedOption = selectedOption.keptSelection(in: options) }
                }
            }
            .modifier(LifetimeEligibilityRefresh(store: showsLifetimeOption ? store : nil))
            .safeAreaInset(edge: .bottom) {
                if !isPremium {
                    purchaseActions
                        .transition(.opacity)
                }
            }
            .animation(stateAnimation, value: isPremium)
            .navigationTitle(Text(PurchasesL10n.Common.alikePro))
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(PurchasesL10n.SubscriptionPaywall.close))
                    .accessibilityIdentifier(AccessibilityID.Paywall.closeButton)
                    .disabled(isPurchasing)
                }
            }
        }
#if os(iOS)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled()
#endif
    }

    private var hero: some View {
        VStack(spacing: Spacing.small) {
            heroIcon

            Text(context.title)
                .font(.appTitle2)
                .multilineTextAlignment(.center)

            Text(context.message)
                .font(.appBody)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
        .task {
            guard !reduceMotion else { return }
            await Task.yield()
            heroEffectTrigger += 1
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            benefit(PurchasesL10n.SubscriptionPaywall.unlimitedLibraryScans, icon: "arrow.triangle.2.circlepath")
            benefit(PurchasesL10n.SubscriptionPaywall.smartScreenshotBlurredPhotoCategories, icon: "wand.and.stars")
            benefit(PurchasesL10n.SubscriptionPaywall.advancedFiltersAndBatchCleanup, icon: "line.3.horizontal.decrease.circle")
            benefit(PurchasesL10n.SubscriptionPaywall.cleanupReminderSchedule, icon: "calendar.badge.clock")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.medium)
        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: CornerRadius.large))
    }

    private func benefit(_ title: String, icon: String) -> some View {
        Label {
            Text(title)
                .font(.appSubheadline)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(Color.accent)
        }
    }

    @ViewBuilder
    private var plans: some View {
        switch store?.productLoadState {
        case .loading, .idle:
            VStack(spacing: Spacing.small) {
                ProgressView()
                Text(PurchasesL10n.SubscriptionPaywall.loadingAppStorePlans)
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(Spacing.large)
        case .failed(let message):
            ContentUnavailableView {
                Label(PurchasesL10n.SubscriptionPaywall.plansCouldntBeLoaded, systemImage: "exclamationmark.triangle.fill")
            } description: {
                Text(PurchasesL10n.SubscriptionPaywall.checkConnectionTryLoadingSubscription)
            } actions: {
                Button(PurchasesL10n.SubscriptionPaywall.retry) {
                    Task { await store?.loadProducts() }
                }
                .buttonStyle(.bordered)
            }
            .onAppear {
                logFailure(operation: "product loading", details: message)
            }
        case .unconfigured, .none:
            ContentUnavailableView {
                Label(PurchasesL10n.SubscriptionPaywall.plansArentAvailableYet, systemImage: "exclamationmark.triangle")
            } description: {
                Text(PurchasesL10n.SubscriptionPaywall.canContinueUsingAlikeFree)
            }
        case .loaded:
            if #available(iOS 26.0, macOS 26.0, *) {
                GlassEffectContainer(spacing: Spacing.small) {
                    planCardLayout(usesGlass: true)
                }
            } else {
                planCardLayout(usesGlass: false)
            }
        }
    }

    @ViewBuilder
    private func planCardLayout(usesGlass: Bool) -> some View {
        if horizontalSizeClass == .regular {
            HStack(alignment: .top, spacing: Spacing.small) {
                planCards(usesGlass: usesGlass)
            }
        } else {
            VStack(spacing: Spacing.small) {
                planCards(usesGlass: usesGlass)
            }
        }
    }

    private var visibleOptions: [PaywallOption] {
        PaywallOption.visibleOptions(
            loadedPlans: Set(store?.products.keys.map { $0 } ?? []),
            hasLifetimeProduct: store?.lifetimeProduct != nil,
            showsLifetimeOption: showsLifetimeOption,
            lifetimeEligibility: store?.lifetimeEligibility ?? .unknown
        )
    }

    private var showsLifetimeCard: Bool {
        !isPremium && store?.productLoadState == .loaded && visibleOptions.contains(.lifetime)
    }

    private func planCards(usesGlass: Bool) -> some View {
        ForEach(visibleOptions, id: \.self) { option in
            switch option {
            case .plan(let plan):
                if let product = store?.products[plan] {
                    planCard(product, usesGlass: usesGlass)
                }
            case .lifetime:
                if let product = store?.lifetimeProduct {
                    lifetimeCard(product, usesGlass: usesGlass)
                }
            }
        }
    }

    private func select(_ option: PaywallOption) {
        withAnimation(interactionAnimation) {
            selectedOption = option
            purchaseFeedback = nil
        }
    }

    private func planCard(_ product: SubscriptionProduct, usesGlass: Bool) -> some View {
        PaywallOptionCard(
            content: .init(
                title: product.displayName,
                price: product.displayPrice,
                period: product.plan == .yearly ? PurchasesL10n.SubscriptionPaywall.billedYearly : PurchasesL10n.SubscriptionPaywall.billedMonthly,
                value: planValueDescription(for: product),
                accessibilityHint: PurchasesL10n.SubscriptionPaywall.selectThisSubscriptionPlan
            ),
            isSelected: selectedOption == .plan(product.plan),
            isRecommended: product.plan.isPrimary,
            usesGlass: usesGlass
        ) {
            select(.plan(product.plan))
        }
        .accessibilityIdentifier(product.plan == .yearly ? AccessibilityID.Paywall.yearlyPlan : AccessibilityID.Paywall.monthlyPlan)
    }

    private func lifetimeCard(_ product: LifetimeProduct, usesGlass: Bool) -> some View {
        PaywallOptionCard(
            content: .init(
                title: product.displayName,
                price: product.displayPrice,
                period: PurchasesL10n.SubscriptionPaywall.lifetimeOneTimePurchase,
                value: PurchasesL10n.SubscriptionPaywall.lifetimePayOnceNoRenewals,
                accessibilityHint: PurchasesL10n.SubscriptionPaywall.selectThisPurchaseOption
            ),
            isSelected: selectedOption == .lifetime,
            isRecommended: false,
            usesGlass: usesGlass
        ) {
            select(.lifetime)
        }
        .accessibilityIdentifier(AccessibilityID.Paywall.lifetimePlan)
    }

    private func planValueDescription(for product: SubscriptionProduct) -> String {
        guard product.plan == .yearly else {
            return PurchasesL10n.SubscriptionPaywall.payOneMonthAtTime
        }
        guard
            let monthlyPrice = store?.products[.monthly]?.price,
            monthlyPrice > 0
        else {
            return PurchasesL10n.SubscriptionPaywall.saveWithAnnualBilling
        }

        let monthlyAnnualCost = monthlyPrice * 12
        guard monthlyAnnualCost > product.price else {
            return PurchasesL10n.SubscriptionPaywall.saveWithAnnualBilling
        }

        var savingsPercentage = (1 - product.price / monthlyAnnualCost) * 100
        var roundedSavingsPercentage = Decimal()
        NSDecimalRound(&roundedSavingsPercentage, &savingsPercentage, 0, .plain)
        let percentage = NSDecimalNumber(decimal: roundedSavingsPercentage).intValue
        return String(
            format: PurchasesL10n.SubscriptionPaywall.saveComparedWithMonthly,
            percentage
        )
    }

    private var purchaseActions: some View {
        VStack(spacing: Spacing.xSmall) {
            if #available(iOS 26.0, macOS 26.0, *) {
                GlassEffectContainer(spacing: Spacing.xSmall) {
                    purchaseControls(usesGlass: true)
                }
            } else {
                purchaseControls(usesGlass: false)
            }

            Text(PurchasesL10n.SubscriptionPaywall.alikeFreeStillIncludesThree)
                .font(.appCaption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.xxSmall)
        .background(.regularMaterial)
    }

    private func purchaseControls(usesGlass: Bool) -> some View {
        VStack(spacing: Spacing.xSmall) {
            Button(action: purchaseSelectedPlan) {
                HStack(spacing: Spacing.small) {
                    if isPurchasing {
                        ProgressView()
                            .tint(.white)
                            .transition(.opacity)
                    }
                    Text(purchaseButtonTitle)
                        .font(.appHeadline)
                        .contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity)
                .animation(stateAnimation, value: isPurchasing)
            }
            .alikeGlassButton(isProminent: true, usesGlass: usesGlass)
            .controlSize(.large)
            .disabled(!canPurchase || isPurchasing || isRestoring)
            .accessibilityIdentifier(AccessibilityID.Paywall.purchaseButton)

            Button(action: restorePurchases) {
                if isRestoring {
                    ProgressView()
                        .transition(.opacity)
                } else {
                    Label(PurchasesL10n.Common.restorePurchases, systemImage: "arrow.clockwise")
                        .transition(.opacity)
                }
            }
            .alikeGlassButton(regularFallback: .borderless, usesGlass: usesGlass)
            .disabled(store == nil || isPurchasing || isRestoring)
            .accessibilityIdentifier(AccessibilityID.Paywall.restoreButton)
            .animation(stateAnimation, value: isRestoring)
        }
    }

    private var activeStatus: some View {
        Label {
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(PurchasesL10n.Common.alikeProIsActive)
                    .font(.appHeadline)
                Text(activePlanDescription)
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            activeStatusIcon
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.medium)
        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: CornerRadius.large))
    }

    private func feedbackView(_ feedback: PurchaseFeedback) -> some View {
        Label(feedback.message, systemImage: feedback.icon)
            .font(.appSubheadline)
            .foregroundStyle(feedback.isError ? Color.red : Color.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.small)
            .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: CornerRadius.medium))
    }

    private var isPremium: Bool {
        store?.entitlementState.isPremium == true
    }

    private var stateAnimation: Animation? {
        MotionPreference.animation(.appSmooth, reduceMotion: reduceMotion)
    }

    private var interactionAnimation: Animation? {
        MotionPreference.animation(.appInteractive, reduceMotion: reduceMotion)
    }

    private var feedbackTransition: AnyTransition {
        MotionPreference.transition(.move(edge: .top).combined(with: .opacity), reduceMotion: reduceMotion)
    }

    private var activeStatusTransition: AnyTransition {
        MotionPreference.transition(.scale(scale: 0.96).combined(with: .opacity), reduceMotion: reduceMotion)
    }

    @ViewBuilder
    private var heroIcon: some View {
        let image = Image(systemName: context.systemImage)
            .font(.system(size: 52, weight: .semibold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(Color.accent, Color.heroGold, Color.heroCoral)
            .frame(width: Spacing.xxxLarge, height: Spacing.xxxLarge)
            .accessibilityHidden(true)

        if reduceMotion {
            image
        } else {
            image.phaseAnimator(
                HeroIconAnimationPhase.allCases,
                trigger: heroEffectTrigger
            ) { content, phase in
                content
                    .scaleEffect(phase.scale)
                    .rotationEffect(.degrees(phase.rotation))
            } animation: { phase in
                switch phase {
                case .idle:
                    .appQuick
                case .zoomed:
                    .appBouncy
                case .settled:
                    .appQuick
                case .rotated:
                    .easeInOut(duration: 0.5)
                }
            }
        }
    }

    @ViewBuilder
    private var activeStatusIcon: some View {
        let image = Image(systemName: "checkmark.seal.fill")
            .font(.title2)
            .foregroundStyle(Color.accent)

        if reduceMotion {
            image
        } else {
            image.symbolEffect(.bounce, value: activationEffectTrigger)
        }
    }

    /// The selected option's price, when StoreKit returned that product and the
    /// option is on screen.
    private var selectedDisplayPrice: String? {
        guard visibleOptions.contains(selectedOption) else { return nil }
        switch selectedOption {
        case .plan(let plan):
            return store?.products[plan]?.displayPrice
        case .lifetime:
            return store?.lifetimeProduct?.displayPrice
        }
    }

    private var canPurchase: Bool {
        guard store?.productLoadState == .loaded else { return false }
        return selectedDisplayPrice != nil
    }

    private var purchaseButtonTitle: String {
        if isPurchasing { return PurchasesL10n.SubscriptionPaywall.purchasing }
        guard store?.productLoadState == .loaded else {
            return PurchasesL10n.SubscriptionPaywall.subscriptionPlansUnavailable
        }
        guard let displayPrice = selectedDisplayPrice else {
            return PurchasesL10n.SubscriptionPaywall.selectASubscriptionPlan
        }
        return String(format: PurchasesL10n.SubscriptionPaywall.continueWith, displayPrice)
    }

    private var ownsLifetime: Bool {
        PaywallOption.ownsLifetime(
            entitledProductID: store?.entitlementState.productID,
            lifetimeProductID: store?.lifetimeProductID,
            showsLifetimeOption: showsLifetimeOption
        )
    }

    private var activePlanDescription: String {
        guard let productID = store?.entitlementState.productID else {
            return PurchasesL10n.SubscriptionPaywall.unlimitedScansAllProCleanup
        }
        if ownsLifetime, let lifetime = store?.lifetimeProduct {
            return lifetime.displayName
        }
        guard let product = store?.products.values.first(where: { $0.id == productID }) else {
            return PurchasesL10n.SubscriptionPaywall.unlimitedScansAllProCleanup
        }
        return product.displayName
    }

    private func purchaseSelectedPlan() {
        guard let store else { return }
        isPurchasing = true
        purchaseFeedback = nil
        let option = selectedOption
        Task {
            defer { isPurchasing = false }
            do {
                switch try await option.purchase(using: store) {
                case .purchased:
                    purchaseFeedback = .success(PurchasesL10n.SubscriptionPaywall.alikeProIsNowActive)
                    activationEffectTrigger += 1
                case .pending:
                    purchaseFeedback = .pending(PurchasesL10n.SubscriptionPaywall.purchasePendingAppStoreApproval)
                case .cancelled:
                    purchaseFeedback = nil
                case .lifetimeNotEligible:
                    // A renewing subscription shows the Manage Subscription notice instead.
                    let isBlocked = store.lifetimeEligibility == .blockedByRenewingSubscription
                    purchaseFeedback = isBlocked ? nil : .failure(PurchasesL10n.SubscriptionPaywall.weCouldntCompletePurchaseCheck)
                }
            } catch {
                logFailure(operation: "purchase", details: error.localizedDescription)
                purchaseFeedback = .failure(
                    PurchasesL10n.SubscriptionPaywall.weCouldntCompletePurchaseCheck
                )
            }
        }
    }

    private func restorePurchases() {
        guard let store else { return }
        isRestoring = true
        purchaseFeedback = nil
        Task {
            defer { isRestoring = false }
            do {
                try await store.restorePurchases()
                let feedback = PaywallRestoreFeedback(isPremium: store.entitlementState.isPremium, ownsLifetime: ownsLifetime)
                purchaseFeedback = feedback == .nothingFound ? .pending(feedback.message) : .success(feedback.message)
            } catch {
                logFailure(operation: "restore", details: error.localizedDescription)
                purchaseFeedback = .failure(
                    PurchasesL10n.SubscriptionPaywall.weCouldntRestorePurchasesCheck
                )
            }
        }
    }

    private func logFailure(operation: String, details: String) {
        let message = AppLog.tag(.error, "Subscription \(operation) failed: \(details)")
        AppLog.ui.error("\(message, privacy: .public)")
    }
}

#Preview("General paywall") {
    SubscriptionPaywallView(context: .general)
}

#Preview("Batch cleanup paywall") {
    SubscriptionPaywallView(
        context: .batchCleanup(
            selectedCount: 24,
            estimatedSavings: "480 MB"
        )
    )
}

private struct PurchaseFeedback: Equatable {
    let message: String
    let icon: String
    let isError: Bool

    static func success(_ message: String) -> PurchaseFeedback {
        PurchaseFeedback(message: message, icon: "checkmark.seal.fill", isError: false)
    }

    static func pending(_ message: String) -> PurchaseFeedback {
        PurchaseFeedback(message: message, icon: "clock.badge.questionmark", isError: false)
    }

    static func failure(_ message: String) -> PurchaseFeedback {
        PurchaseFeedback(message: message, icon: "exclamationmark.triangle.fill", isError: true)
    }
}
