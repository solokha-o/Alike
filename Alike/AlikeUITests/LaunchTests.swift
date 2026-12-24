import Testing
import XCUIAutomation

extension UITests {
    @MainActor struct LaunchTests {
        /// The fake library reports photo access as given, so the launch ends on the
        /// main screen, with the scanner tab in front. The guide button is there in
        /// every scanner state.
        @Test func launchShowsRootScreen() async throws {
            try await withLaunchedApp { app in
                #expect(
                    app.buttons[AccessibilityID.Scanner.guideButton].waitForExistence(timeout: 30),
                    """
                    The main screen did not appear. If the simulator shows a photo access \
                    prompt, run: xcrun simctl privacy <udid> grant photos com.alike.app
                    """
                )
            }
        }
    }
}
