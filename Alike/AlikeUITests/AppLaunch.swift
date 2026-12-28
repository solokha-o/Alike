import Testing
import XCUIAutomation

/// How a UI test starts the app.
struct AppLaunch {
    /// A `-AlikeFakeLibrary` scenario. The list is in
    /// `Skills/SwiftConcurrency/ios-debugger-agent/references/fake-library.md`.
    var fakeLibrary = "manyClusters"
    /// Dynamic Type xxxLarge, the largest size below the accessibility sizes.
    var usesXXXLargeText = false
    /// Arabic, so the layout is right to left.
    var isRightToLeft = false
    /// English, for a test that reads a localized text. Otherwise the simulator decides.
    var isEnglish = false
    var isDark = false
    /// More launch arguments, for example `["-AlikeFakePremium", "YES"]`.
    var extraArguments: [String] = []

    var arguments: [String] {
        var arguments = ["-AlikeFakeLibrary", fakeLibrary]
        if usesXXXLargeText {
            arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        }
        if isRightToLeft {
            arguments += ["-AppleLanguages", "(ar)"]
        }
        if isEnglish {
            arguments += ["-AppleLanguages", "(en)"]
        }
        return arguments + extraArguments
    }
}

/// Launches the app, runs `body`, and always terminates the app, also when `body`
/// throws. Every UI test starts the app through this function.
///
/// Without `terminate()`, the next `launch()` in the same run leaves the app not
/// running (FB25692723, seen on Xcode 27.3). To open a link, use
/// `XCUIDevice.shared.system.open(_:)`: `app.open(_:)` breaks the next test even after
/// `terminate()`.
@MainActor
func withLaunchedApp(
    _ launch: AppLaunch = AppLaunch(),
    sourceLocation: SourceLocation = #_sourceLocation,
    _ body: @MainActor (XCUIApplication) async throws -> Void
) async throws {
    let app = XCUIApplication()
    app.launchArguments = launch.arguments

    // iOS has no launch argument for Dark Mode, so the test changes the device setting
    // and puts it back. It does that before `terminate()`: a change right before the
    // next `launch()` leaves the app not running.
    let device = XCUIDevice.shared
    let previousAppearance = device.appearance
    if launch.isDark {
        device.appearance = .dark
    }
    defer {
        if launch.isDark {
            device.appearance = previousAppearance
        }
        app.terminate()
    }

    app.launch()
    try #require(
        app.wait(for: .runningForeground, timeout: 10),
        "The app did not reach the foreground, state \(app.state.rawValue)",
        sourceLocation: sourceLocation
    )
    try await body(app)
}
