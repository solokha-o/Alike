import Testing
import XCUIAutomation

extension UITests {
    @MainActor struct SettingsTests {
        /// Stops at the confirmation: it cancels, and nothing is deleted.
        @Test func deleteDataCanBeCancelled() async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "empty")) { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.settings)
                #expect(app.scrollsDown(to: AccessibilityID.Settings.deleteDataButton))
                try app.tapElement(AccessibilityID.Settings.deleteDataButton)
                #expect(app.scrollsDown(to: AccessibilityID.Settings.confirmDeleteDataButton))
                try app.tapElement(AccessibilityID.Settings.confirmDeleteDataButton)

                let confirmation = app.sheets.firstMatch
                try #require(confirmation.waitForExistence(timeout: 10))
                try app.dismissConfirmationDialog()
                #expect(confirmation.waitForNonExistence(timeout: 10))
                // A deletion would lead to Welcome.
                try app.requireElement(AccessibilityID.Settings.confirmDeleteDataButton)
            }
        }
    }
}
