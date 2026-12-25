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
                try scroll(card, clearOfTheBarsIn: app, above: purchaseButton)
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

        /// Moves the card fully between the navigation bar and the purchase bar.
        ///
        /// A bar over the center of the card takes the tap, or makes XCUITest scroll again
        /// before the tap and put the card under the other bar. A swipe goes a different
        /// distance each time, so this drags by the distance that is missing.
        ///
        /// The drag is slow, because at the default speed the scroll often goes on after it,
        /// also with a hold at the end. On iPhone Duo that was up to 186 points, more than the
        /// room around the card, so the card went from under one bar to under the other.
        private func scroll(
            _ card: XCUIElement,
            clearOfTheBarsIn app: XCUIApplication,
            above purchaseButton: XCUIElement,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws {
            /// Read again for each check, because the sheet can still move.
            func freeArea() -> ClosedRange<CGFloat> {
                // The bar of Settings is still in the tree, and nothing tells the two bars apart on
                // every iPhone. The lowest edge is clear of both.
                let top = app.navigationBars.allElementsBoundByIndex.map(\.frame.maxY).max() ?? 0
                // The purchase bar has no element. It starts above its button, by less than half a button.
                let button = purchaseButton.frame
                return top ... max(top, button.minY - button.height / 2)
            }
            func isClear() -> Bool {
                let area = freeArea()
                return card.frame.minY >= area.lowerBound && card.frame.maxY <= area.upperBound
            }

            try #require(app.navigationBars.firstMatch.exists, "No navigation bar", sourceLocation: sourceLocation)
            for _ in 0 ..< 5 where !isClear() {
                let area = freeArea()
                let middle = (area.lowerBound + area.upperBound) / 2
                // One drag stays inside the free area, so a card far away needs more of them.
                let longestDrag = (area.upperBound - area.lowerBound) * 0.8
                let distance = min(max(card.frame.midY - middle, -longestDrag), longestDrag)
                let center = app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: card.frame.midX, dy: middle))
                center.withOffset(CGVector(dx: 0, dy: distance / 2)).press(
                    forDuration: 0.05,
                    thenDragTo: center.withOffset(CGVector(dx: 0, dy: -distance / 2)),
                    withVelocity: .slow,
                    thenHoldForDuration: 0.2
                )
            }
            try #require(
                isClear(),
                "The card at \(card.frame) is not in the free area between the bars, y \(freeArea())",
                sourceLocation: sourceLocation
            )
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
