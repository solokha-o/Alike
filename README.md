# 📸 Alike

**Find visually similar photos in your library**

Alike is an iOS app that finds and groups visually similar photos using Computer Vision (Apple Vision framework). Every scan runs on your device — no account, no uploads.

[![Download on the App Store](https://toolbox.marketingtools.apple.com/api/v2/badges/download-on-the-app-store/black/en-us)](https://apps.apple.com/app/id6798399598)

## ✨ Features

- 🔍 **Vision-based analysis** — uses `VNFeaturePrintObservation` for accurate comparisons
- 🎯 **Sensitivity levels** — 3 accuracy modes (Low/Medium/High)
- 🧭 **Guided cleanup review** — review each cluster with clear, step-by-step actions
- ⭐ **Best Shot detection** — the strongest photo in each cluster, picked from measured sharpness, exposure, faces and noise, and nudged by the picks you make yourself
- ✨ **Reversible enhancement** — improve the photo you keep with one tap; the edit is written non-destructively through PhotoKit, iOS keeps the original, and one step puts it back
- ✅ **Quick cleanup actions** — Keep Best Only, Select All Except Best, and Clear Selection
- 🏷️ **Review badges and states** — Not reviewed, In review, Reviewed, and Needs review after rescans
- 🧹 **Smart categories** — screenshot cleanup and blurred-photo cleanup alongside similar-photo clusters *(Pro)*
- 📈 **Cleanup session progress** — track reviewed clusters, selected items, and estimated savings
- 🕓 **History and insights** — every completed cleanup recorded locally, grouped by month
- ⏰ **Cleanup reminders** — optional local notifications, on your own schedule *(custom schedules are Pro)*
- 🧩 **Widgets** — reclaimable space and a library overview on the home screen, and three Lock Screen sizes — a line above the clock, a card, and a ring — all reading the same App Group snapshot, all free
- 🩺 **Crash reports you send yourself** — after an unexpected close, Alike asks once whether to email the MetricKit report; you read the mail first, and Alike itself sends nothing
- 📖 **In-app user guide** — searchable topics, one tap from the Scanner toolbar
- 💾 **Persistent review state** — selection and review progress are saved locally between app launches
- 📊 **Adaptive grid** — 1 to 2 columns on iPhone; on iPad the column range follows the width, so tiles stay between 150 and 320 pt; the choice is remembered between screens and launches
- 📱 **Native iPad** — full screen in every orientation, side by side with other apps, with lists and text in a readable column
- 💾 **CoreData caching** — stores scan results, with PhotoKit change history driving rescan prompts
- 🔒 **On-device by design** — no analytics, no tracking, no photo ever leaves the device
- 🎨 **Teal design** — modern UI with animations and haptic feedback
- 🌍 **Fourteen languages** — English (with UK, Canadian and Australian English), Ukrainian, Spanish (Spain and Latin America), Portuguese (Brazil and Portugal), German, French (with Canadian French), Italian, Dutch, Polish, Turkish, Traditional Chinese and Arabic
- 🌓 **Dark Mode** — full support

## 🆕 What ships in 1.8.0

A minor release: Alike runs natively on iPad.

- **iPad, natively.** `TARGETED_DEVICE_FAMILY` is `1,2`. On iPad the app fills the screen, supports all 4 orientations and multitasking, and does not set `UIRequiresFullScreen`. iPhone stays portrait-only.
- **Layout for wide screens.** Photo grids choose their column range from the width (`AdaptivePhotoGridLayoutPolicy.regular(containerWidth:)`). Lists, text and the Details cards sit in a 720 pt column (`dsReadableContentWidth()`, `dsReadableScrollContentMargins()`); the Cleanup cards follow the grid width and sit side by side from 888 pt. Navigation stays one stack (ADR-0005). These rules apply only in regular width, so iPhone screens do not change.
- **Zoom keeps the photo in view.** The full-screen zoom clamps its offset again when the window size changes, after a rotation or a resize.
- **Store listing.** New iPhone screenshots (slide 1 leads with free space, slide 5 with the 30 days in Recently Deleted) and the first 13-inch iPad set, in 14 locales.
- **Purchases.** The catalog can grant Premium for several product IDs, to prepare a lifetime purchase. The paywall does not change: it shows the prices from App Store Connect.

Stored data does not change.

Earlier: 1.7.2 was a maintenance release with no user-visible change:

- **Code health.** SwiftLint and SwiftFormat rules are on and enforced, with warnings treated as errors; `CleanupWorkspace` splits its workspace model by responsibility; `Scanner` declares `Storage` instead of re-exporting it. The DesignSystem and Storage tests check real values. There is no change to stored data.
- **Store listing.** The en-US subtitle names similar photos again, with narrower keywords. What's New now comes from one place for every locale, so en-CA, fr-CA and the reviewed listings no longer keep the 1.7.0 text.

Before 1.7.2, 1.7.1 was a patch release with one user-visible fix:

- **No freeze while groups load.** `CoreDataPhotoClusterRepository.loadClusters()` used to call `PHAsset.fetchAssets` once per cluster on the main queue. On a large library the calls added up past the 10-second scene-update watchdog, and iOS killed the app (`0x8BADF00D`). The store is now read on a background context, and the assets are fetched on a background task in batches of up to 500 identifiers that never split a cluster. Each cluster is still resolved by a single fetch, so cluster order and the order of photos inside a cluster are unchanged.

Before 1.7.1, 1.7.0 was a minor release for iOS 27; on iOS 17–26 the app behaves as in 1.6.2:

- **Extra-large portrait widget.** On iOS 27, `AlikeStatusWidget` also offers `systemExtraLargePortrait`: the reclaimable figure, its share of the library, the group count, up to four largest groups and links to Similar Photos, Screenshots and Blurred Photos, with the Pro lock on the paid categories. The snapshot gains an optional `topClusters` field (bytes and photo count, no identifiers); a 1.6.2 snapshot without it still decodes.
- **The widget hero keeps its colours.** On tinted and clear Home Screens (iOS 18+), the hero illustration renders in full colour; iOS 17 and the Lock Screen are unchanged.
- **Swipe actions on photo tiles.** On iOS 27, the cluster grid offers Select, Keep and Make Best Shot by swipe, and the screenshot grid offers Select and Keep. Each swipe calls the tile's existing tap or context-menu action, and VoiceOver lists the same actions in the rotor.
- **A Cleanup toolbar that fits.** On iOS 27, Rescan is pinned, and grid columns and filter/sort fold into the overflow menu, so the toolbar does not clip at 375 pt.
- **Cross-fade into the photo pager.** On iOS 27, opening a photo full screen cross-fades.

Before 1.7.0, 1.6.2 was a patch release around ratings and the store listing:

- **Rate Alike opens the review page.** The Settings button used to call the system `requestReview`, which iOS may silently skip, and every tap counted as a prompt that blocked the post-cleanup ask for 120 days. It now opens the App Store write-review page and records nothing.
- **The rating ask comes from day two.** `RatingPromptPolicy.Defaults.minimumInstallAge` drops from 3 days to 1, so a cleanup finished on a return visit from the second day on can trigger the system rating sheet. The stored prompt history keeps its format.
- **New store texts.** Subtitles, keywords, promotional text and description openers in all thirteen locales come from the ASO keyword work; the binary is unchanged by them.

Before that, 1.6.1 fixed the group summary card crash on iOS 26 and made Delete Alike Data win over a running scan; 1.6.0 added crash reports the user sends themselves — MetricKit payloads kept on the device, one prompt per crash, sent by the user's own mail — and the app's first privacy manifest; 1.5.0 put the widget on the Lock Screen in three sizes and added `libraryTotalBytes` to the snapshot; 1.4.1 fixed the reclaimable figure to count each photo once at its real file size; 1.4.0 added the two home screen widgets and the App Group snapshot behind them; 1.3.0 measured Best Shot from the image itself, added the reversible one-tap enhancement and the on-device personalisation that learns from your own picks, and froze the Core Data model as version 1; 1.2.0 added Arabic and its right-to-left layout, taking the listing to thirteen locales; 1.1.0 added Italian, Dutch, Polish, Turkish and Traditional Chinese. 1.0.0 was the first public release — similar-photo scanning with Vision feature prints, guided cleanup review, persistent review state, history and reminders.

## 🔒 Privacy

Alike makes no network requests of its own; iOS can download a photo from iCloud Photos when one is not on the device. Photos, feature prints, scan results and cleanup history stay in the app's own storage on the device; deletion goes through PhotoKit into **Recently Deleted**, so nothing is removed without the system's own confirmation. There is no account, no analytics SDK, and no advertising SDK in the binary.

The one thing Alike writes back is an enhancement you asked for: a non-destructive PhotoKit adjustment on a single photo, applied only after you confirm the preview, with the original kept by iOS and restorable from either Alike or Apple Photos. The weights Best Shot learns from your own picks are derived numbers in `UserDefaults` — never photos, never uploaded — resettable from Settings and erased along with everything else by Delete Alike Data.

- [Privacy Policy](https://alikeapp.github.io/privacy/) · [Terms of Use](https://alikeapp.github.io/terms/) · [Support](https://alikeapp.github.io/support/)
- Also published in [Українська](https://alikeapp.github.io/uk/privacy/) · [Deutsch](https://alikeapp.github.io/de/privacy/) · [Français](https://alikeapp.github.io/fr/privacy/) · [Español](https://alikeapp.github.io/es/privacy/) · [Português (Brasil)](https://alikeapp.github.io/pt-br/privacy/) · [Italiano](https://alikeapp.github.io/it/privacy/) · [Nederlands](https://alikeapp.github.io/nl/privacy/) · [Polski](https://alikeapp.github.io/pl/privacy/) · [Türkçe](https://alikeapp.github.io/tr/privacy/) · [繁體中文](https://alikeapp.github.io/zh-hant/privacy/) · [العربية](https://alikeapp.github.io/ar/privacy/), each with its own Terms and support page.
- The runbook for all of it lives in [`Docs/legal/`](Docs/legal/); the pages themselves are in [`alikeapp/alikeapp.github.io`](https://github.com/alikeapp/alikeapp.github.io).

## 🧠 Similarity algorithm

1. **Image fingerprint**: each photo gets a Vision feature print.
2. **Pre-filter**: only photos close in capture time and location are compared; screenshots are excluded.
3. **Similarity metric**: compute distance between two feature prints; **smaller distance = more similar**.
4. **Sensitivity threshold**: Low/Medium/High define the maximum distance for similarity.
5. **Clustering** (complete‑link): a photo joins a group only if it is similar to **all** photos in that group.
6. **Result**: clusters are shown as tiles with the first photo as a preview.

## 🏗️ Architecture

Modular SwiftUI architecture with Swift Packages:

```
Packages/
├── Core/                    # Models, Protocols, Extensions
├── Storage/                 # CoreData persistence
├── PhotoAnalysis/           # Vision framework + clustering
├── DesignSystem/            # Theme, Typography, Components
├── NavigationKit/           # Shared navigation primitives
├── Launch/                  # Splash screen
├── Welcome/                 # Onboarding & permissions
├── Scanner/                 # Scan lifecycle, allowance, and scan admission
├── Cleanup/                 # Review queue, smart cleanup, deletion, and history
├── CleanupWorkspace/        # Shared scan and cleanup state, without UI
├── Purchases/               # StoreKit subscriptions, entitlements, paywalls
├── UserGuide/               # In-app guide catalog, hub and topics
├── Settings/                # Configuration
├── Details/                 # Cluster details
├── Diagnostics/             # Crash reports the user sends by mail (MetricKit)
├── WidgetSupport/           # Widget snapshot, compositions and deep links
└── BestShotCalibration/     # Offline Best Shot calibration tool (CLI)
```

## 🛠 Tech stack

- **Platform**: iOS 17+ (iPhone and iPad)
- **Language**: Swift 6.0 (Strict Concurrency)
- **UI**: SwiftUI
- **Frameworks**:
  - Vision (analysis)
  - Photos (PhotoKit — library access, change history, deletion)
  - CoreData (caching)
  - StoreKit 2 (subscriptions, entitlements, and the review prompt)
  - User Notifications (cleanup reminders)
- **Dependency**: [Lottie](https://github.com/airbnb/lottie-spm) via SwiftPM — see [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)
- **Architecture**: MVVM + Swift Packages
- **Async**: async/await, Actors

## 🤖 Agent skills

Alike includes a project-owned skill library that gives coding agents the same
repository-specific playbook: where code belongs, which architectural rules
apply, how changes should be validated, and which Git conventions to follow.
[`Skills/INDEX.md`](Skills/INDEX.md) is the canonical router and detailed catalog.

### Skill library

- **Local skills** cover Alike's architecture, native design, SwiftUI patterns,
  concurrency, testing, localization, Git and PR flows, simulator debugging, and
  repository workflows.
- **Vendored external skills** provide deeper expertise for selected topics such
  as Core Data, SwiftUI, Swift Concurrency, Swift Testing, and motion design. See
  [`Skills/External/README.md`](Skills/External/README.md) for their sources and
  update policy.

Local Alike skills are authoritative for repository paths, package boundaries,
architecture, validation commands, and commit conventions. Generic or external
guidance supplements them only when the skill index explicitly recommends it.

### How agents work

1. Read the compact router in [`Skills/INDEX.md`](Skills/INDEX.md).
2. Load the narrowest local `SKILL.md` that matches the task.
3. Add vendored external depth only when the router recommends it and the local
   guidance is not enough.
4. Explore the repository through its code graph before falling back to text
   search, then implement within the owning package's conventions.
5. Run validation proportional to the change: focused tests for local behavior,
   broader suites for cross-package work, and a full app compile when compilable
   source or build configuration changes.

For simple discovery or update checks that need no interpretation:

```bash
find Skills -name SKILL.md | sort
./Skills/External/check-updates.sh
```

## 🚀 Installation

1. **Clone the repository**
```bash
git clone https://github.com/solokha-o/Alike.git
cd Alike
```

2. **Open in Xcode**
```bash
open Alike/Alike.xcodeproj
```

3. **Build & Run** (⌘R)

## 🧾 Schemes and logging

There are five shared schemes:

- `Alike` — builds and runs **Release** with no debugger attached and no local StoreKit configuration, so ⌘R gives the same build the App Store gets. Normal logging (info/errors only). Its Test action stays on Debug, because the test targets need the `#if DEBUG` mocks in `Packages/Core/Sources/Core/Mocks`.
- `Alike-VerboseLogs` — Debug build with verbose logging for scan/vision/storage via `OS_ACTIVITY_MODE=debug`.
- `Alike-DebugVerboseLogs` — Debug build with verbose logging, profiled and analyzed in Debug too.
- `Alike-Pseudolocale` — Debug build launched with `-NSDoubleLocalizedStrings YES -NSShowNonLocalizedStrings YES -NSSurroundLocalizedStrings [[]]`, so every string renders doubled and bracketed and anything unlocalized shows in capitals. It is the layout-and-coverage pass for fourteen languages without reading fourteen languages; see `Docs/Localization/pseudo-locale-qa.md`.
- `Alike-RTL` — Debug build launched with `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES`, which flips the whole interface right-to-left for Arabic layout checks. It is how mirroring, directional symbols and composited art get checked; see `Docs/Localization/pseudo-locale-qa.md`.

Use one of the verbose schemes for anything that needs a debugger, the debug menu, the premium overrides, or local StoreKit transactions — all of those are compiled out of `Alike`.

## 📱 User flow

1. **Launch Screen** (3 sec) → 📸 animation
2. **Welcome Screen** → photo permission request
3. **Main TabView**:
   - **Scanner Tab**: start and monitor scans, retry failures, open cleanup results, and reach the user guide from the **How to Use** toolbar button
   - **Cleanup Tab**: continue review, browse smart categories and clusters, confirm cleanup, and view history
   - **Settings Tab**: configuration, subscription, reminders, legal links, and support

Scanning continues while you move between tabs. A completed scan refreshes the
Cleanup tab without automatically changing the selected tab.

## 🎨 Design

- **Accent Color**: Teal (#1F9EB8), defined in `DesignSystem/Theme.swift`
- **Typography**: SF Rounded
- **Spacing**: 8pt grid system
- **Animations**: Spring-based
- **Haptics**: Sensory Feedback API

## 🧪 Testing

Tests live in the package that owns the code and run with Swift Testing.
`tools/quick` runs the suites of Cleanup, CleanupWorkspace, Scanner, Settings, Storage,
UserGuide, and WidgetSupport. All of them run with `xcodebuild test` on an iOS Simulator:

```bash
tools/quick
# or one package (use the <Name>-Package scheme for a package with several products):
xcodebuild -workspace Packages/Cleanup -scheme Cleanup \
  -destination 'platform=iOS Simulator,name=<available iPhone>' test
```

Only BestShotCalibration, Core, NavigationKit, and PhotoAnalysis run with
`swift test --package-path Packages/<Name>`. `tools/local_ci.sh` picks the route.

`tools/full` runs the tests of every package on the same routes, the app compile
gate, `AlikeTests`, and a short UI smoke test. See [`Docs/ci-cd.md`](Docs/ci-cd.md).

SwiftUI `#Preview` blocks accompany the screens in each feature package; use one of
the verbose Debug schemes for previews and the debug menu.

## 🚦 CI/CD

Local validation and App Store delivery run through the wrappers in `tools/`:

```bash
tools/quick
```

```bash
tools/full
```

`tools/quick` runs whitespace checks, the seven package suites above, and App Store
metadata bundle validation. `tools/full` adds every remaining package, the app
compile gate, `AlikeTests`, and a short UI smoke test. Release preflight, metadata upload, and TestFlight upload live behind
`tools/release-check`, `tools/upload`, and `tools/upload-build`. `tools/symbolicate`
turns a crash report a user emailed into a readable stack.

See [`Docs/ci-cd.md`](Docs/ci-cd.md) for the full runbook, required environment
variables, and the safety rules that keep uploads deliberate.

## 📝 Localization

Fourteen languages and 18 locales, each in per-package `Localizable.xcstrings` catalogs:

| Tier | Locales |
|---|---|
| Base | 🇬🇧 `en` · 🇺🇦 `uk` |
| Tier 1 | 🇲🇽 `es-419` · 🇪🇸 `es` · 🇧🇷 `pt-BR` · 🇵🇹 `pt-PT` · 🇩🇪 `de` · 🇫🇷 `fr` |
| Tier 3 | 🇮🇹 `it` · 🇳🇱 `nl` · 🇵🇱 `pl` · 🇹🇷 `tr` · 🇹🇼 `zh-Hant` · 🇸🇦 `ar` |
| Regional | 🇬🇧 `en-GB` · 🇨🇦 `en-CA` · 🇦🇺 `en-AU` · 🇨🇦 `fr-CA` |

A package that renders text owns its own catalog and typed `L10n` accessors; the app
target's catalog holds app-level strings only. Every package has a `LocalizationCatalogTests`
suite asserting that each key carries every shipped language and declares the right plural
categories for it.

[`Docs/Localization/README.md`](Docs/Localization/README.md) is the convention and the
recipe for adding a language; [`native-review.md`](Docs/Localization/native-review.md) is
the review log and the list of strings a native speaker still needs to sign off.

## 🤝 Contributing

Contributions are welcome.

### Ways to contribute

- Open a **GitHub Issue** for:
  - bug reports
  - feature requests
  - UX or product proposals
- Submit a **Pull Request** with code, tests, or documentation improvements.
- Share cleanup-flow ideas and edge cases (for example, tricky photo-library scenarios) through Issues.

### Before opening an issue

- Search existing issues to avoid duplicates.
- Use a clear title and include context.
- For bugs, include:
  - expected behavior
  - actual behavior
  - steps to reproduce
  - device + iOS version

### Pull request guidelines

- Base feature work on `develop` and keep PRs focused.
- Use clear, English commit messages.
- Add or update tests when behavior changes.
- Update docs/README if user-facing behavior changes.

If GitHub Discussions are enabled later, product ideas and broader proposals can also be posted there. Until then, please use Issues.

## 👨‍💻 Contact

- Email: oleksandr.solokha@gmail.com
- Support: [alikeapp.github.io/support](https://alikeapp.github.io/support/)
- App Store: [Alike on the App Store](https://apps.apple.com/app/id6798399598)

## 📄 License

[PolyForm Noncommercial 1.0.0](LICENSE) © 2026 Oleksandr Solokha.

The source is open to read, study, modify, and redistribute for any
**noncommercial** purpose. Commercial use — except for purposes expressly
permitted by the PolyForm Noncommercial License — requires a separate
license: oleksandr.solokha@gmail.com.

The "Alike" name, icon, and visual assets are **not** covered by the code
license; see [`NOTICE.md`](NOTICE.md). Third-party components are covered by
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

---

Made with ❤️ using Swift & SwiftUI
