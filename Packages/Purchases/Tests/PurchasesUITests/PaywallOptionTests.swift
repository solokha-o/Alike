import Purchases
import Testing
@testable import PurchasesUI

/// Experiment B ships the lifetime option in the binary before it goes live, so
/// these tests pin the one thing that keeps it hidden: the flag.
struct PaywallOptionTests {
    @Test func testFlagOffHidesLifetimeEvenWhenStoreKitReturnedIt() {
        let options = PaywallOption.visibleOptions(
            loadedPlans: [.monthly, .yearly],
            hasLifetimeProduct: true,
            showsLifetimeOption: false,
            lifetimeEligibility: .eligible
        )

        #expect(options == [.plan(.yearly), .plan(.monthly)])
    }

    @Test func testFlagOnWithoutTheProductShowsOnlyThePlans() {
        let options = PaywallOption.visibleOptions(
            loadedPlans: [.monthly, .yearly],
            hasLifetimeProduct: false,
            showsLifetimeOption: true,
            lifetimeEligibility: .eligible
        )

        #expect(options == [.plan(.yearly), .plan(.monthly)])
    }

    @Test func testFlagOnWithTheProductPutsLifetimeLast() {
        let options = PaywallOption.visibleOptions(
            loadedPlans: [.monthly, .yearly],
            hasLifetimeProduct: true,
            showsLifetimeOption: true,
            lifetimeEligibility: .eligible
        )

        #expect(options == [.plan(.yearly), .plan(.monthly), .lifetime])
    }

    /// Billing retry, a renewing subscription, an unchecked or failed status:
    /// lifetime stays off the paywall.
    @Test func testLifetimeNeedsAnEligibleStatus() {
        for eligibility in [
            LifetimeEligibility.unknown, .unavailable, .blockedByRenewingSubscription, .blockedByActivePremium,
        ] {
            let options = PaywallOption.visibleOptions(
                loadedPlans: [.monthly, .yearly],
                hasLifetimeProduct: true,
                showsLifetimeOption: true,
                lifetimeEligibility: eligibility
            )
            #expect(options == [.plan(.yearly), .plan(.monthly)])
        }
    }

    @Test func testManageSubscriptionNoticeOnlyForARenewingSubscriptionWithTheFlagOn() {
        #expect(PaywallOption.showsManageSubscriptionNotice(
            hasLifetimeProduct: true, showsLifetimeOption: true, lifetimeEligibility: .blockedByRenewingSubscription
        ))
        #expect(!PaywallOption.showsManageSubscriptionNotice(
            hasLifetimeProduct: true, showsLifetimeOption: false, lifetimeEligibility: .blockedByRenewingSubscription
        ))
        #expect(!PaywallOption.showsManageSubscriptionNotice(
            hasLifetimeProduct: false, showsLifetimeOption: true, lifetimeEligibility: .blockedByRenewingSubscription
        ))
        #expect(!PaywallOption.showsManageSubscriptionNotice(
            hasLifetimeProduct: true, showsLifetimeOption: true, lifetimeEligibility: .unavailable
        ))
    }

    @Test func testDefaultSelectionStaysYearly() {
        #expect(PaywallOption.default == .plan(.yearly))
    }

    @Test func testOnlyLoadedPlansAreShown() {
        let options = PaywallOption.visibleOptions(
            loadedPlans: [.yearly],
            hasLifetimeProduct: false,
            showsLifetimeOption: false,
            lifetimeEligibility: .eligible
        )

        #expect(options == [.plan(.yearly)])
    }

    /// Test runs are debug builds without `-ShowLifetimeOption`, so the shipped
    /// default must be off here too.
    @Test func testTheFlagIsOffWithoutTheLaunchArgument() {
        #expect(PaywallFeatureFlags.showsLifetimeOption == false)
    }

    // MARK: - Selection after the options change

    @Test func testSelectionFallsBackToYearlyWhenLifetimeDisappears() {
        let selection = PaywallOption.lifetime.keptSelection(in: [.plan(.yearly), .plan(.monthly)])

        #expect(selection == .plan(.yearly))
    }

    @Test func testSelectionStaysWhileItIsVisible() {
        let options: [PaywallOption] = [.plan(.yearly), .plan(.monthly), .lifetime]

        #expect(PaywallOption.plan(.monthly).keptSelection(in: options) == .plan(.monthly))
        #expect(PaywallOption.lifetime.keptSelection(in: options) == .lifetime)
    }

    // MARK: - Purchase routing

    @MainActor
    @Test func testEachOptionBuysThroughItsOwnStoreCall() async throws {
        let store = RecordingPurchaser()

        _ = try await PaywallOption.plan(.yearly).purchase(using: store)
        _ = try await PaywallOption.plan(.monthly).purchase(using: store)
        _ = try await PaywallOption.lifetime.purchase(using: store)

        #expect(store.calls == ["plan:yearly", "plan:monthly", "lifetime"])
    }

    // MARK: - Lifetime owner

    @Test func testFlagOffNeverTreatsTheCustomerAsALifetimeOwner() {
        let owns = PaywallOption.ownsLifetime(
            entitledProductID: "com.alike.app.pro.lifetime",
            lifetimeProductID: "com.alike.app.pro.lifetime",
            showsLifetimeOption: false
        )

        #expect(owns == false)
    }

    /// Restore can finish before StoreKit returns product metadata, so ownership
    /// comes from the catalog ID, not from the loaded product.
    @Test func testFlagOnMatchesTheEntitlementAgainstTheCatalogID() {
        #expect(PaywallOption.ownsLifetime(
            entitledProductID: "com.alike.app.pro.lifetime",
            lifetimeProductID: "com.alike.app.pro.lifetime",
            showsLifetimeOption: true
        ))
        #expect(!PaywallOption.ownsLifetime(
            entitledProductID: "com.alike.app.pro.yearly",
            lifetimeProductID: "com.alike.app.pro.lifetime",
            showsLifetimeOption: true
        ))
        #expect(!PaywallOption.ownsLifetime(
            entitledProductID: nil,
            lifetimeProductID: "com.alike.app.pro.lifetime",
            showsLifetimeOption: true
        ))
    }

    // MARK: - Restore feedback

    @Test func testRestoreFeedback() {
        #expect(PaywallRestoreFeedback(isPremium: false, ownsLifetime: false) == .nothingFound)
        #expect(PaywallRestoreFeedback(isPremium: true, ownsLifetime: false) == .subscriptionRestored)
        #expect(PaywallRestoreFeedback(isPremium: true, ownsLifetime: true) == .lifetimeRestored)
    }
}

@MainActor
private final class RecordingPurchaser: PaywallPurchasing {
    private(set) var calls: [String] = []

    func purchase(plan: SubscriptionPlan) async throws -> PurchaseOutcome {
        calls.append("plan:\(plan.rawValue)")
        return .purchased
    }

    func purchaseLifetime() async throws -> PurchaseOutcome {
        calls.append("lifetime")
        return .purchased
    }
}
