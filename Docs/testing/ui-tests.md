# UI tests

UI tests are in the target `AlikeUITests` (`Alike/AlikeUITests`). They use Swift Testing with
`XCUIAutomation`, not XCTest. This needs **Xcode 27.3 or later**.

## Run

```bash
ALIKE_BUILD_DESTINATION='id=<iPhone simulator udid>' tools/local_ci.sh ui
```

The command checks the Xcode version, boots the simulator, grants photo access, and runs only
`AlikeUITests`. It shuts the simulator down again if it booted it. `tools/full` does not run
the UI tests, but its `AlikeTests` step builds them: a compile error in a UI test fails `tools/full`.

### Photo access

Swift Testing has no `addUIInterruptionMonitor`, so a test cannot answer the photo access prompt.
The fake library needs that access, and the launch waits until the prompt is answered. Grant
access before the run, on a booted simulator:

```bash
xcrun simctl privacy <udid> grant photos com.alike.app
```

`tools/local_ci.sh ui` does this. Run it by hand once before you run the tests in Xcode, and
again after you erase the simulator. It works for simulators only.

## Write

- Put each suite in an extension of `UITests`, and mark it `@MainActor`. `UITests` is
  `.serialized`, because all tests drive one app on one device.
- Start the app only with `withLaunchedApp`. It terminates the app after the test, also when the
  test fails or throws. Without that, the next `launch()` leaves the app not running (FB25692723).
- A failed action on a missing element, for example `tap()`, stops the test runner. Xcode starts
  it again and runs the next test, but the log and its last summary line then have 2 parts. Read
  the result from the `.xcresult`. To keep one run, check `waitForExistence(timeout:)` first.
- `AppLaunch` holds the options: the fake library scenario, Dynamic Type xxxLarge, right to left
  (Arabic), Dark Mode, and more launch arguments. The scenarios are in
  `Skills/SwiftConcurrency/ios-debugger-agent/references/fake-library.md`.
- To open a link, use `XCUIDevice.shared.system.open(_:)`. `app.open(_:)` breaks the next test.
- Find elements by `accessibilityIdentifier`, never by text: text changes with the language.
  The name has the form `package.screen.element`, for example `scanner.home.guideButton`.
- To select a nested suite, include the parent: `AlikeUITests/UITests/LaunchTests`.
- The simulator forms no clusters from a real scan. Use a fake library scenario there.
- If Dark Mode has no effect in any app on the simulator, restart the simulator.
