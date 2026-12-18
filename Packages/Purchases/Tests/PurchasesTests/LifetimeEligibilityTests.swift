import Core
import Foundation
import Testing
@testable import Purchases

/// The rule that keeps the lifetime purchase off sale while an own subscription
/// can still charge the customer.
struct LifetimeEligibilityRuleTests {
    private func status(
        _ state: SubscriptionRenewalStateSnapshot,
        willAutoRenew: Bool,
        isInBillingRetry: Bool = false,
        isFamilyShared: Bool = false,
        isTransactionVerified: Bool = true,
        isRenewalInfoVerified: Bool = true
    ) -> SubscriptionStatusSnapshot {
        SubscriptionStatusSnapshot(
            productID: "test.alike.monthly",
            state: state,
            isFamilyShared: isFamilyShared,
            isTransactionVerified: isTransactionVerified,
            isRenewalInfoVerified: isRenewalInfoVerified,
            willAutoRenew: willAutoRenew,
            isInBillingRetry: isInBillingRetry
        )
    }

    private func evaluate(
        _ groups: [SubscriptionGroupStatusLookup],
        hasActivePremium: Bool = false
    ) -> LifetimeEligibility {
        LifetimeEligibilityRule.evaluate(groups: groups, hasActivePremium: hasActivePremium)
    }

    @Test func testNoSubscriptionHistoryIsEligible() {
        #expect(evaluate([.loaded([])]) == .eligible)
    }

    @Test func testActiveAutoRenewingSubscriptionBlocks() {
        #expect(evaluate([.loaded([status(.subscribed, willAutoRenew: true)])]) == .blockedByRenewingSubscription)
    }

    @Test func testExpiredSubscriptionWithAutoRenewOffIsEligible() {
        #expect(evaluate([.loaded([status(.expired, willAutoRenew: false)])]) == .eligible)
    }

    @Test func testCancelledButStillActiveSubscriptionIsEligibleWhenPremiumIsOff() {
        #expect(evaluate([.loaded([status(.subscribed, willAutoRenew: false)])]) == .eligible)
    }

    @Test func testBillingRetryBlocksEvenWithoutPremium() {
        #expect(evaluate([.loaded([status(.inBillingRetryPeriod, willAutoRenew: true)])]) == .blockedByRenewingSubscription)
        #expect(evaluate([.loaded([status(.inBillingRetryPeriod, willAutoRenew: false)])]) == .blockedByRenewingSubscription)
        #expect(evaluate([.loaded([status(.expired, willAutoRenew: false, isInBillingRetry: true)])]) == .blockedByRenewingSubscription)
    }

    @Test func testGracePeriodBlocks() {
        #expect(evaluate([.loaded([status(.inGracePeriod, willAutoRenew: false)])]) == .blockedByRenewingSubscription)
    }

    @Test func testFamilySharedRenewalDoesNotBlock() {
        let shared = status(.subscribed, willAutoRenew: true, isFamilyShared: true)
        let sharedRetry = status(.inBillingRetryPeriod, willAutoRenew: true, isFamilyShared: true)
        #expect(evaluate([.loaded([shared, sharedRetry])]) == .eligible)
    }

    @Test func testRevokedSubscriptionDoesNotBlock() {
        #expect(evaluate([.loaded([status(.revoked, willAutoRenew: true)])]) == .eligible)
    }

    @Test func testUnverifiedStatusFailsClosed() {
        #expect(evaluate([.loaded([status(.expired, willAutoRenew: false, isTransactionVerified: false)])]) == .unavailable)
        #expect(evaluate([.loaded([status(.expired, willAutoRenew: false, isRenewalInfoVerified: false)])]) == .unavailable)
    }

    @Test func testUnknownStateFailsClosed() {
        #expect(evaluate([.loaded([status(.unknown, willAutoRenew: false)])]) == .unavailable)
    }

    @Test func testLookupErrorFailsClosed() {
        #expect(evaluate([.failed]) == .unavailable)
        #expect(evaluate([.loaded([]), .failed]) == .unavailable)
    }

    @Test func testNoKnownGroupFailsClosed() {
        #expect(evaluate([]) == .unavailable)
    }

    @Test func testAnyBlockingGroupBlocksAcrossMultipleGroups() {
        let groups: [SubscriptionGroupStatusLookup] = [
            .loaded([status(.expired, willAutoRenew: false)]),
            .failed,
            .loaded([status(.inBillingRetryPeriod, willAutoRenew: true)]),
        ]
        #expect(evaluate(groups) == .blockedByRenewingSubscription)
        #expect(evaluate([.loaded([]), .loaded([status(.expired, willAutoRenew: false)])]) == .eligible)
    }

    @Test func testActivePremiumBlocks() {
        #expect(evaluate([.loaded([])], hasActivePremium: true) == .blockedByActivePremium)
    }
}

/// The store side: the check runs before every lifetime purchase.
@MainActor
struct SubscriptionStoreLifetimeEligibilityTests {
    private let catalog = SubscriptionCatalog(
        monthlyID: "test.alike.monthly",
        yearlyID: "test.alike.yearly",
        additionalProductIDs: [.monthly: ["test.alike.monthly.v0"]],
        lifetimeProductID: "test.alike.lifetime"
    )

    private func makeStore(client: MockStoreKitClient) -> SubscriptionStore {
        let defaults = UserDefaults(suiteName: "PurchasesTests.\(UUID().uuidString)")!
        return SubscriptionStore(catalog: catalog, client: client, defaults: defaults, cacheKey: UUID().uuidString)
    }

    private func makeClient() -> MockStoreKitClient {
        MockStoreKitClient(
            products: [
                StorefrontProduct(id: "test.alike.monthly", displayName: "Monthly", displayPrice: "$6.99"),
                StorefrontProduct(id: "test.alike.yearly", displayName: "Yearly", displayPrice: "$39.99"),
                StorefrontProduct(id: "test.alike.lifetime", displayName: "Lifetime", displayPrice: "$49.99"),
            ],
            purchaseOutcome: .success(
                StoreKitEntitlement(
                    productID: "test.alike.lifetime",
                    expirationDate: nil,
                    revocationDate: nil,
                    isUpgraded: false,
                    isVerified: true
                )
            )
        )
    }

    @Test func testEligibilityStaysUnknownUntilAsked() async {
        let store = makeStore(client: makeClient())
        await store.loadProducts()
        #expect(store.lifetimeEligibility == .unknown)
    }

    @Test func testRefreshAsksForEveryShippedSubscriptionID() async {
        let client = makeClient()
        let store = makeStore(client: client)
        await store.refreshLifetimeEligibility()

        #expect(client.requestedSubscriptionProductIDs == [
            "test.alike.monthly", "test.alike.yearly", "test.alike.monthly.v0",
        ])
        #expect(store.lifetimeEligibility == .eligible)
    }

    @Test func testBillingRetryBlocksTheLifetimePurchase() async throws {
        let client = makeClient()
        client.subscriptionStatuses["test.group"] = [
            SubscriptionStatusSnapshot(
                productID: "test.alike.monthly",
                state: .inBillingRetryPeriod,
                willAutoRenew: true,
                isInBillingRetry: true
            ),
        ]
        let store = makeStore(client: client)
        await store.loadProducts()

        let outcome = try await store.purchaseLifetime()

        #expect(outcome == .lifetimeNotEligible)
        #expect(client.purchasedProductID == nil)
        #expect(store.lifetimeEligibility == .blockedByRenewingSubscription)
        #expect(!store.entitlementState.isPremium)
    }

    @Test func testFailedGroupLookupBlocksTheLifetimePurchase() async throws {
        let client = makeClient()
        client.subscriptionGroupError = TestFailure.expected
        let store = makeStore(client: client)
        await store.loadProducts()

        #expect(try await store.purchaseLifetime() == .lifetimeNotEligible)
        #expect(client.purchasedProductID == nil)
        #expect(store.lifetimeEligibility == .unavailable)
    }

    @Test func testFailedStatusLookupInOneGroupBlocks() async {
        let client = makeClient()
        client.subscriptionGroupIDs = ["a", "b"]
        client.failingStatusGroupIDs = ["b"]
        let store = makeStore(client: client)

        await store.refreshLifetimeEligibility()

        #expect(store.lifetimeEligibility == .unavailable)
    }

    @Test func testRecoveredStatusAllowsTheLifetimePurchaseAgain() async throws {
        let client = makeClient()
        client.subscriptionStatuses["test.group"] = [
            SubscriptionStatusSnapshot(productID: "test.alike.monthly", state: .inBillingRetryPeriod, willAutoRenew: true),
        ]
        let store = makeStore(client: client)
        await store.loadProducts()
        #expect(try await store.purchaseLifetime() == .lifetimeNotEligible)

        client.subscriptionStatuses["test.group"] = [
            SubscriptionStatusSnapshot(productID: "test.alike.monthly", state: .expired, willAutoRenew: false),
        ]
        #expect(try await store.purchaseLifetime() == .purchased)
        #expect(client.purchasedProductID == "test.alike.lifetime")
    }
}
