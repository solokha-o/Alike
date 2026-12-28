import StoreKitTest
import Testing
import UIKit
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
                try app.scrollClearOfPaywallBars(card)
                card.tap()
                try #require(card.isSelected, "\(plan) is not selected")
                purchaseButton.tap()

                // With Pro active, the paywall has nothing to sell.
                #expect(purchaseButton.waitForNonExistence(timeout: 10))
                try app.requireElement(AccessibilityID.Paywall.activeTitle)
                #expect(session.allTransactions().map(\.productIdentifier) == [productID])
            }
        }

        /// The names and prices are the ones of `Alike.storekit` for the USA.
        @Test(arguments: UITests.Appearance.allCases)
        func cardsShowTheNameAndThePrice(appearance: UITests.Appearance) async throws {
            try await withPaywall(appearance: appearance) { app, _ in
                let purchaseButton = try app.requireElement(AccessibilityID.Paywall.purchaseButton)
                #expect(purchaseButton.label.contains("$34.99"), "The yearly plan is not the selected one")
                for (plan, name, price) in [
                    (AccessibilityID.Paywall.yearlyPlan, "Alike Pro Yearly", "$34.99"),
                    (AccessibilityID.Paywall.monthlyPlan, "Alike Pro Monthly", "$8.99"),
                ] {
                    let card = try app.requireElement(plan)
                    try app.scrollClearOfPaywallBars(card)
                    #expect(card.staticTexts[name].exists, "\(plan) has no name")
                    #expect(card.staticTexts[price].exists, "\(plan) has no price")
                    #expect(try clippedTexts(in: app).isDisjoint(with: card.staticTexts.allLabels))
                }
            }
        }

        @Test(arguments: UITests.Appearance.allCases)
        func termsAreNotCut(appearance: UITests.Appearance) async throws {
            try await withPaywall(appearance: appearance) { app, _ in
                for identifier in [AccessibilityID.Paywall.renewalTerms, AccessibilityID.Paywall.trialTerms] {
                    let terms = try app.requireElement(identifier)
                    try app.scrollClearOfPaywallBars(terms)
                    let frame = terms.frame
                    let fullHeight = captionHeight(of: terms.label, width: frame.width, appearance: appearance)
                    // The tolerance is less than one line.
                    #expect(frame.height > fullHeight - 8, "\(identifier) is cut, it needs \(fullHeight) pt")
                }
            }
        }

        /// The height that all lines of the text need. The accessibility audit does not find
        /// every cut text here: with one line per text, it missed both of them at xxxLarge.
        private func captionHeight(of text: String, width: CGFloat, appearance: UITests.Appearance) -> CGFloat {
            let category: UIContentSizeCategory = appearance == .xxxLargeText ? .extraExtraExtraLarge : .large
            let font = UIFont.preferredFont(
                forTextStyle: .caption1,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: category)
            )
            return (text as NSString).boundingRect(
                with: CGSize(width: width + 1, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin,
                attributes: [.font: font],
                context: nil
            ).height
        }

        /// The labels of the texts that the accessibility audit reports as cut.
        ///
        /// The audit always reports "Restore Purchases", also when the screen shows all of it,
        /// so a test compares only its own texts with this list.
        private func clippedTexts(in app: XCUIApplication) throws -> Set<String> {
            var labels: Set<String> = []
            try app.performAccessibilityAudit(for: .textClipped) { issue in
                if let label = issue.element?.label {
                    labels.insert(label)
                } else {
                    Issue.record("A cut text without an element: \(issue.compactDescription)")
                }
                return true
            }
            return labels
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
    }
}
