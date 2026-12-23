import Foundation
import StoreKitTest
import Testing
import XCUIAutomation

extension UITests {
    /// Buys the plans of the paywall from the local `Alike.storekit`, never from the App Store.
    @MainActor struct PaywallPlanTests {
        @Test(arguments: [
            (AccessibilityID.Paywall.yearlyPlan, "com.alike.app.pro.yearly"),
            (AccessibilityID.Paywall.monthlyPlan, "com.alike.app.pro.monthly"),
            (AccessibilityID.Paywall.lifetimePlan, "com.alike.app.pro.lifetime"),
        ])
        func purchaseUnlocksPro(plan: String, productID: String) async throws {
            try await withPaywall(extraArguments: ["-ShowLifetimeOption"]) { app, session in
                let card = try app.requireElement(plan)
                let purchaseButton = try app.requireElement(AccessibilityID.Paywall.purchaseButton)
                // The purchase bar covers the lower cards: a tap there would hit the bar.
                for _ in 0 ..< 5 where card.frame.maxY > purchaseButton.frame.minY {
                    app.swipeUp()
                }
                card.tap()
                try #require(card.isSelected, "\(plan) is not selected")
                purchaseButton.tap()

                // With Pro active, the paywall has nothing to sell.
                #expect(purchaseButton.waitForNonExistence(timeout: 10))
                #expect(session.allTransactions().map(\.productIdentifier) == [productID])
            }
        }

        /// The shipped paywall: the lifetime purchase is behind a debug argument.
        @Test func lifetimeIsHiddenByDefault() async throws {
            try await withPaywall { app, _ in
                try app.requireElement(AccessibilityID.Paywall.yearlyPlan)
                try app.requireElement(AccessibilityID.Paywall.monthlyPlan)
                // The lifetime card would come after the plans, when its status check ends.
                #expect(!app.element(AccessibilityID.Paywall.lifetimePlan).waitForExistence(timeout: 3))
            }
        }

        /// Opens the paywall from Settings, with the products of `Alike.storekit`.
        ///
        /// A `SKTestSession` of the test process also controls StoreKit in the app. Its
        /// purchases stay on the simulator after the test, so they are cleared at the end:
        /// with Pro active, the next test would find no paywall.
        ///
        /// The file is read from the source tree, which a real iPhone does not have: there
        /// the test fails before the app starts.
        private func withPaywall(
            extraArguments: [String] = [],
            _ body: @MainActor (XCUIApplication, SKTestSession) async throws -> Void
        ) async throws {
            let configuration = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Configuration/Alike.storekit")
            let session = try SKTestSession(contentsOf: configuration)
            session.resetToDefaultState()
            session.clearTransactions()
            session.disableDialogs = true
            defer { session.clearTransactions() }

            try await withLaunchedApp(AppLaunch(extraArguments: extraArguments)) { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.settings)
                try app.tapElement(AccessibilityID.Settings.viewPlansButton)
                try await body(app, session)
            }
        }
    }
}
