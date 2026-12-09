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
            showsLifetimeOption: false
        )

        #expect(options == [.plan(.yearly), .plan(.monthly)])
    }

    @Test func testFlagOnWithoutTheProductShowsOnlyThePlans() {
        let options = PaywallOption.visibleOptions(
            loadedPlans: [.monthly, .yearly],
            hasLifetimeProduct: false,
            showsLifetimeOption: true
        )

        #expect(options == [.plan(.yearly), .plan(.monthly)])
    }

    @Test func testFlagOnWithTheProductPutsLifetimeLast() {
        let options = PaywallOption.visibleOptions(
            loadedPlans: [.monthly, .yearly],
            hasLifetimeProduct: true,
            showsLifetimeOption: true
        )

        #expect(options == [.plan(.yearly), .plan(.monthly), .lifetime])
    }

    @Test func testDefaultSelectionStaysYearly() {
        #expect(PaywallOption.default == .plan(.yearly))
    }

    @Test func testOnlyLoadedPlansAreShown() {
        let options = PaywallOption.visibleOptions(
            loadedPlans: [.yearly],
            hasLifetimeProduct: false,
            showsLifetimeOption: false
        )

        #expect(options == [.plan(.yearly)])
    }

    /// Test runs are debug builds without `-ShowLifetimeOption`, so the shipped
    /// default must be off here too.
    @Test func testTheFlagIsOffWithoutTheLaunchArgument() {
        #expect(PaywallFeatureFlags.showsLifetimeOption == false)
    }
}
