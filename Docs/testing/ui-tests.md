# UI tests

UI tests are in the target `AlikeUITests` (`Alike/AlikeUITests`). They use Swift Testing with
`XCUIAutomation`, not XCTest. This needs **Xcode 27.3 or later**.

## Run

```bash
ALIKE_BUILD_DESTINATION='id=<iPhone simulator udid>' tools/local_ci.sh ui
```

The command checks the Xcode version, boots the simulator, grants photo access, and runs only
`AlikeUITests`. It shuts the simulator down again if it booted it.

`tools/full` runs only 3 of the tests, as a smoke test of about 1 minute: `UI_SMOKE_TESTS` in
`tools/local_ci.sh`. It fails when fewer than all of them pass, so change the list when you rename
one. Its `AlikeTests` step builds all UI tests, so a compile error in any of them fails `tools/full`.

To run one suite or test, set `ALIKE_UI_TESTS_ONLY`, for example `UITests/LaunchTests`. The
command fails when no test passed. The `.xcresult` is in the report folder of the run, under
`build/reports/local-ci/`.

### Photo access

Swift Testing has no `addUIInterruptionMonitor`, so a test cannot answer the photo access prompt.
The fake library needs that access, and the launch waits until the prompt is answered. Grant
access before the run, on a booted simulator:

```bash
xcrun simctl privacy <udid> grant photos com.alike.app
```

`tools/local_ci.sh ui` does this. Run it by hand once before you run the tests in Xcode, and
again after you erase the simulator. It works for simulators only.

### Real iPhone

```bash
tools/device-smoke
```

The command runs only the suite `DeviceSmoke` on a paired iPhone. It finds the iPhone when only
one is paired. If there are more, set `ALIKE_DEVICE_UDID`. The repository is public, so do not
write a UDID in it.

**The run changes the iPhone.** It installs a Debug build over the installed Alike, because both
have the bundle ID `com.alike.app`, and it adds the test runner app. The Debug build stays after
the run. To go back, install Alike from the App Store over it. Do not delete the app first: that
deletes its data.

Before the run, unlock the iPhone and give Alike access to photos on it. The command stops with a
message when:

- the selected Xcode is older than 27.3;
- the iPhone has iOS 26 or earlier: the swipe buttons of a photo need iOS 27, so
  `swipeSelectsAPhotoAndKeepsIt` fails;
- another `xcodebuild test` runs;
- the iPhone is not paired, does not answer, or is locked. Before each test, it waits 60 s for you to
  unlock the iPhone (`ALIKE_DEVICE_UNLOCK_TIMEOUT`);
- a test did not pass.

A test in `DeviceSmoke` only reads. It uses the fake library, and it never moves or deletes a photo,
resets Best Shot, or deletes data. The app itself still writes a little: its caches and the settings of
the fake library, which are apart from the real ones. The suite also runs on the simulator with the other suites.

The first run on an iPhone 13 mini (iOS 27.2.1, Debug build installed just before) took 54 s: 35 s
of that was the launch, and the suite had only `opensEveryTab`. With a screen recording, the test
after such a launch can fail after about 30 s (see "Write"). So the command runs each test in its own
`xcodebuild` run. The scheme no longer records, but the separate runs stay: nobody checked an iPhone
without them. On the same iPhone, `opensEveryTab` then took 60 s, 48 s of that for the launch,
and `swipeSelectsAPhotoAndKeepsIt` took 22 s.

The script tests need no iPhone: `python3 tools/device_smoke_test.py`. `tools/quick` and
`tools/full` run them.

## Write

- Put each suite in an extension of `UITests`, and mark it `@MainActor`. `UITests` is
  `.serialized`, because all tests drive one app on one device.
- Start the app only with `withLaunchedApp`. It terminates the app after the test, also when the
  test fails or throws. Without that, the next `launch()` leaves the app not running (FB25692723).
- Keep `preferredScreenCaptureFormat = "screenshots"` in the test action of the scheme `Alike`. With
  the default, a screen recording, a test that is not the first one of a run can fail after about 30.3 s:
  XCTest waits up to 30 s for the recording of the previous test to stop, and the next test can run inside
  that wait. Each argument of a test counts as a test. When the wait ends, it interrupts the test. The
  test then reports missing elements and `Failed to terminate com.alike.app`, and the simulator log
  says `SIGTERM | sent by xcodebuild`. The app did not crash. A test of 36 s failed with the recording,
  and passed in 3 of 3 cases without it (iPhone Duo, Xcode 27.3, iOS 27.3).
  A failed test has screenshots, but no video.
- Keep each test short all the same: on a busy Mac, a test took twice as long. `ClusterReviewTests`
  reads a group from one `app.snapshot()`, because a query for each tile is slower.
- A failed action on a missing element, for example `tap()`, stops the test runner. Xcode starts
  it again and runs the next test, but the log and its last summary line then have 2 parts. Read
  the result from the `.xcresult`. To keep one run, check `waitForExistence(timeout:)` first.
- `AppLaunch` holds the options: the fake library scenario, Dynamic Type xxxLarge, right to left
  (Arabic), Dark Mode, and more launch arguments. The scenarios are in
  `Skills/SwiftConcurrency/ios-debugger-agent/references/fake-library.md`.
- A fake library starts each launch with the default settings, so a test can change a setting and
  does not have to put it back.
- A fake scan ends at once, so a test cannot see it. With `-AlikeFakeSlowScan YES` it takes about 3 s,
  and `Scanner.scanProgress` is there during that time. `ScannerTests` proves with it that a scan ran.
- To test a purchase, start the app with `withStoreKitTestApp`, or with `withPaywall` to open the
  paywall from Settings too. They create a `SKTestSession` from `Alike/Configuration/Alike.storekit`
  before the app starts. It also controls StoreKit in the app, so no scheme needs a StoreKit
  configuration (checked on Xcode 27.3, iOS 27.3). They clear its transactions and simulated errors
  before and after the test: these stay on the simulator, and with Pro active the next test finds no
  paywall. If a run stops before that, run `UITests/PaywallPlanTests` once: it also clears them at
  the start.
- No test opens the system sheet of a purchase: with `disableDialogs = false`, iOS asks to sign in to
  an Apple Account. For a cancelled or failed purchase, and for a failed restore, use
  `setSimulatedError(_:forAPI:)`. `failTransactionsEnabled` is deprecated, and a warning stops the build.
- The app sees a new purchase at once, without Restore. To test Restore, set a simulated error for
  `.verification` **before** `buyProduct`, and remove it after the launch. With the error set after
  `buyProduct`, the app accepted the purchase at launch.
- The accessibility audit does not find every cut text, and it can report a whole text as cut. For a
  text of several lines, compare its height with the needed one, as `termsAreNotCut` does.
- Not covered: the batch offer on the Screenshots screen. Without Pro that screen does not open, and
  with Pro it has no offer.
- In a fake session a purchase opens no feature, unless you add `-AlikeFakePremiumFromStore YES`.
- A pinned bar can cover an element that `exists`, and `tap()` then hits the bar without a warning.
  Scroll the element clear of the bar, and check the result of the tap, for example `isSelected`.
  Do not use `swipeUp()` for that: its distance changes, and it can put the element under the top bar.
  XCUITest then scrolls again before the tap. Drag by the missing distance, as `scrollClearOfPaywallBars` does.
  Drag with the velocity `.slow`: at `.default`, 17 of 28 drags on iPhone Duo went 144 to 186 points
  too far, also with a hold of 1 s at the end. At `.slow`, the scroll was always 10 points shorter
  than the drag (Xcode 27.3, iOS 27.3).
- After a move that leaves a group with 2 or more photos, its card in Cleanup still opens the old
  group. Cleanup updates its cards when the group IDs or the filters change, or when the tab opens,
  but not when only the photos of a group change. A real scan makes new IDs, and the fake library
  keeps the ID. Open another tab and come back, as `ClusterReviewTests` does.
- To open the swipe buttons of a photo tile, drag and hold, as `ClusterReviewTests` does. After a fast
  `swipeRight()`, a tile on iPhone Duo once stayed half open with no buttons.
- To open a link, use `XCUIDevice.shared.system.open(_:)`. `app.open(_:)` breaks the next test.
- Find elements by `accessibilityIdentifier`, never by text: text changes with the language.
  Use `app.requireElement(_:)` and `app.tapElement(_:)` with a constant from `AccessibilityID`.
- To select a nested suite, include the parent: `AlikeUITests/UITests/LaunchTests`.
  With a wrong path, `xcodebuild` runs 0 tests and still ends with `TEST SUCCEEDED`.
- The simulator forms no clusters from a real scan. Use a fake library scenario there.
- If Dark Mode has no effect in any app on the simulator, restart the simulator.
  `app.backgroundIsDark(besidePhoto:)` checks that a test really runs in Dark Mode. A test without
  `isDark` does not change the setting, so put the simulator back to light after a stopped run.
- `performAccessibilityAudit()` works under Swift Testing. Its result changes from run to run for the
  same screen, and some findings have no element. `ClusterReviewTests` marks each known finding with
  `withKnownIssue`, and the ones that come and go with `isIntermittent`. After a fix of the app,
  remove the finding from the list. The test does not see a second finding of a known type in the same
  area.
  Run this test together with its suite: Xcode counts a test with a known issue as an expected
  failure, so a run of this test alone ends in `tools/local_ci.sh ui` with "No test passed".

## Identifiers

All identifiers are in one file: `Packages/Core/Sources/Core/Accessibility/AccessibilityID.swift`.
The packages get it with `import Core`. `AlikeUITests` does not link `Core`: it compiles the same
file through a file reference in `Alike.xcodeproj`. So the file must not use other code of `Core`,
and all constants stay in this one file.

To add an identifier:

1. Add a constant. The name has the form `package.screen.element`, for example
   `details.clusterReview.moveButton`. Do not put localized text or a random ID in it.
2. Set it with `.accessibilityIdentifier(AccessibilityID.…)` on the control itself, not on a
   container: a container can pass its identifier to its children. A scroll view is an exception.
3. Do not change the label, hint, traits, grouping, or order for a test. VoiceOver reads those.
4. Find the element in a UI test. SwiftUI drops some identifiers without a warning.

Elements that repeat, for example cluster cards and photo tiles, share one identifier. Select one
with `matching(identifier:)` and `element(boundBy:)`.

Seen on Xcode 27.3, iOS 27.3:

| Element | Identifier |
|---|---|
| Tab (on the `Label` in `tabItem`), toolbar button, `Menu` button, alert button | Works |
| Item in a `Menu` or in `ToolbarOverflowMenu` | Lost. Find the cell by its symbol: `app.cells.containing(.image, identifier: "square.grid.3x2")` |
| The button of `ToolbarOverflowMenu` | Set by the system: `TopOverflowBarButtonItem`, or `BottomOverflowBarButtonItem` on iPhone Duo. Use `app.tapToolbarOverflowButton()` |
| Cancel button of a `confirmationDialog` | Not there: iOS shows the dialog as a popover. Use `app.dismissConfirmationDialog()` |
| Swipe button and context menu item of a photo tile | Has no identifier of ours. Find the button by its symbol: `app.buttons.containing(.image, identifier: "star")`, and wait until it is hittable. The buttons of the other swipe edge exist too, with no size |
| Back button of a pushed screen | `BackButton`, set by the system. Use `app.buttons["BackButton"]`: on iPhone Duo it is not in the navigation bar |
| Page of the fullscreen photo | `app.pageIndicators.firstMatch`, value "page 2 of 4" in the language of the app |
| Best Shot badge | Find its symbol in the tile: `tile.images["star.fill"]` |
