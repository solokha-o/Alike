import Foundation
import Testing
import XCUIAutomation

extension UITests {
    /// What one launch changes must not reach the next one.
    @MainActor struct IsolationTests {
        /// Both launches expect the default sensitivity and then change it, so the second
        /// one fails when the first one's choice is still there.
        @Test(arguments: 1 ... 2)
        func everyLaunchStartsWithTheDefaultSensitivity(launch _: Int) async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "empty")) { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.settings)
                #expect(app.scrollsDown(to: AccessibilityID.Settings.sensitivityPicker))
                let picker = try app.requireElement(AccessibilityID.Settings.sensitivityPicker)
                let defaultLabel = picker.label
                picker.tap()

                // The menu is the only list with a selected button. Its options are in the
                // order low, medium (the default), high, and have no identifiers.
                let options = app.collectionViews
                    .containing(NSPredicate(format: "elementType == %d AND selected == true", XCUIElement.ElementType.button.rawValue))
                    .buttons
                try #require(options.element(boundBy: 2).waitForExistence(timeout: 10))
                #expect(options.element(boundBy: 1).isSelected, "The launch did not start with the default")

                options.element(boundBy: 2).tap()
                let changed = NSPredicate(format: "label != %@", defaultLabel)
                #expect(app.buttons.matching(identifier: AccessibilityID.Settings.sensitivityPicker)
                    .matching(changed).firstMatch.waitForExistence(timeout: 10))
            }
        }
    }
}
