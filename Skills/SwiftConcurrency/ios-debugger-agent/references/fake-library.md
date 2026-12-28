# Fake library (DEBUG)

Use it to see a screen with data on a simulator, where a real scan forms no
groups. The code is in `Alike/Alike/Debug/FakeLibrary/`, under `#if DEBUG`. It
reuses the public mocks from `Packages/Core/Sources/Core/Mocks`.

`tools/full` and `release-check` fail when `AlikeFake` is in a Release app. So start
the name of a new launch argument with it, and use at least 16 characters: Swift puts
a shorter literal into the code, where the scan does not find it.

## Launch arguments

| Argument | Values |
|---|---|
| `-AlikeFakeLibrary` | `empty`, `oneCluster`, `manyClusters` (55 groups), `largeCluster` (32 photos), `afterCleanup`, `noPhotosAccess`, `store` (App Store screenshots), `firstLaunch` (Welcome, no scan yet), `freeScanLimitReached` (all free scans of the month used) |
| `-AlikeFakePremium` | `YES` or `NO` (default `NO`) |
| `-AlikeFakePremiumFromStore` | `YES`: the real `SubscriptionStore` unlocks the features, and `-AlikeFakePremium` has no effect. For purchase tests with a `SKTestSession`. Default `NO` |
| `-AlikeFakePhotoAccess` | `authorized`, `limited`, `notDetermined`, `denied`. Replaces the photo access of any scenario |
| `-AlikeFakeOpenURL` | An `alike://` link to follow at launch, as a widget tap does: `alike://cleanup`, `alike://resume`. No "Open in Alike?" prompt, unlike `simctl openurl` |
| `-AlikeFakeSlowScan` | `YES`: each scan takes about 3 s and stays at 40%. Default `NO`: a scan ends at once |

Example, in the scheme's Arguments tab or with `simctl launch`:

```bash
xcrun simctl launch <udid> com.alike.app -AlikeFakeLibrary manyClusters -AlikeFakePremium YES
```

## Behaviour

- All stores are in-memory mocks. The session writes no Core Data, no JSON in
  Application Support, and no widget snapshot. Delete all data only restarts
  onboarding. Scan counts go to the suite `com.alike.fake-library.scan-usage`,
  emptied at each launch.
- The settings (`@AppStorage`: sensitivity, columns, the `DebugPremium` toggles) and
  the saved Premium status go to the suite `com.alike.fake-library.settings`, also
  emptied at each launch. So each launch starts with the defaults, and the real
  values are not read or changed.
- Without `-AlikeFakePremiumFromStore YES`, Premium comes from
  `MockPremiumAccessController`, not StoreKit, so `NO` stays
  free with a sandbox subscription. The paywall and the Settings plan row still
  read the real `SubscriptionStore`. The `DebugPremium` toggles have no effect.
- Enhance edits only the drawn album photos on the simulator. On a device it is
  off, because the groups hold the user's own photos.
- On the simulator, the first launch asks for photo access and draws 64 photos
  into the album `Alike Fake Library`. On a device nothing is written: the newest
  library photos are used.
- `-AlikeFakePhotoAccess` changes only what the app sees. The process still needs the
  real photo access to load the photos, also in `firstLaunch`. Without the argument,
  `noPhotosAccess` reports `denied`, `firstLaunch` reports `notDetermined`, and the
  other scenarios report `authorized`.
- With `notDetermined` the app starts at Welcome. "Continue" on the last page gives
  full access, and no system prompt appears. In `firstLaunch` a scan then finds 3 groups.
- `freeScanLimitReached` counts 3 scans in the current month. The scan button then opens
  the paywall, unless `-AlikeFakePremium YES` is set.
- An unknown scenario name logs an error and keeps the real library. An unknown photo
  access logs an error and keeps the scenario's own.
- Do not use the DEBUG section of Settings in a fake session. Best Shot
  Calibration and Crash Reports there read and write the real stores.
- Moving photos to Recently Deleted works on the lists in `FakePhotoLibrary` only.
  PhotoKit is not called, and the photos stay in the library. They leave the groups and
  the categories, also after a rescan, until the app quits. A group with 1 photo left
  disappears. The cleanup record has the real group ID and photo count.
- A rescan, also the one after a cleanup, clears all review states: the mock store has no
  group snapshots to carry them over. The real app keeps them.
- Screenshots (4) and Blurred (2) show different photos. None of them is in a group, if
  the library has enough photos: the simulator album always does.
- If photo access is denied, the groups stay empty and only a log line says why.
  Grant access, then launch again.

## The `store` scenario

12 groups of 4 photos for the iPad App Store screenshots. Half are reviewed, the
rest are in review with the Best Shot kept and 2 photos selected, so
`alike://resume` opens a review half done. Its cleanup never finishes and deletes
nothing, so the "Organizing Photos" screen stays up for a capture.

The photos come from a folder, not from drawing: set `ALIKE_FAKE_LIBRARY_PHOTOS`
(`SIMCTL_CHILD_ALIKE_FAKE_LIBRARY_PHOTOS` with `simctl launch`). They go into
their own album, `Alike Store Library`. Build the folder with
`tools/build_fake_photo_library.py` from the generated scenes in
`tools/assets/fake-library/`. To replace the photos in the album, erase the
simulator. `tools/capture_ipad_store_screens.py` runs the whole capture.

## Screen captures

`AlikeTests/FakeLibraryScreenCaptureTests` draws every main screen with this data.
The steps are in `Docs/images/ipad/baseline/README.md`.
