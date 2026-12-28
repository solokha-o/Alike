import Testing
import XCUIAutomation

extension UITests {
    /// The way from Welcome to the first scan.
    @MainActor struct FirstLaunchTests {
        @Test func welcomePagesLeadToTheFirstScan() async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "firstLaunch")) { app in
                try app.requireElement(AccessibilityID.Welcome.nextButton, timeout: 30)
                #expect(!app.element(AccessibilityID.Welcome.backButton).exists)

                try app.tapElement(AccessibilityID.Welcome.nextButton)
                try app.tapElement(AccessibilityID.Welcome.backButton)
                #expect(app.element(AccessibilityID.Welcome.backButton).waitForNonExistence(timeout: 10))

                try app.tapElement(AccessibilityID.Welcome.nextButton)
                try app.requireElement(AccessibilityID.Welcome.backButton)
                try app.tapElement(AccessibilityID.Welcome.nextButton)
                try app.tapElement(AccessibilityID.Welcome.finishButton)

                // Without a scan there is nothing to open in Cleanup. The first scan finds groups.
                try app.requireElement(AccessibilityID.Scanner.scanButton)
                #expect(!app.element(AccessibilityID.Scanner.openCleanupButton).exists)
                try app.tapElement(AccessibilityID.Scanner.scanButton)
                try app.tapElement(AccessibilityID.Scanner.openCleanupButton)
                try app.requireElement(AccessibilityID.Cleanup.clusterCard)
            }
        }

        /// Limited access opens the app, the same as full access. Without the argument this
        /// scenario stops at the screen for denied access.
        @Test func limitedAccessSkipsWelcome() async throws {
            let launch = AppLaunch(fakeLibrary: "noPhotosAccess", extraArguments: ["-AlikeFakePhotoAccess", "limited"])
            try await withLaunchedApp(launch) { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
            }
        }
    }
}
