# Alike CI/CD Runbook

Run everything from the repository root.

Shipping a release rather than validating a change? Follow
`Docs/release-checklist.md` — it sequences these commands into the go-live gate.

## Quick Start

Daily commands are the short wrappers in `tools/`:

| Goal | Short command | Under the hood |
|---|---|---|
| Fast local validation | `tools/quick` | `tools/local_ci.sh quick` |
| Broad local validation | `tools/full` | `tools/local_ci.sh full` |
| Smoke test on a real iPhone | `tools/device-smoke` | `tools/local_ci.sh device-smoke` |
| Release preflight | `tools/release-check` | `tools/local_ci.sh release-check --version X.Y.Z --build N` |
| Prepare or validate App Store metadata locally | `tools/meta` | `fastlane ios metadata_validate` or placeholder bundle generation |
| Upload text + screenshots | `tools/upload` | `tools/local_cd.sh upload-metadata` |
| Upload text only | `tools/text` | `tools/local_cd.sh upload-text-metadata` |
| Upload screenshots only | `tools/upload-screenshots` | `tools/local_cd.sh upload-screenshots` |
| Upload TestFlight build | `tools/upload-build` | `tools/local_cd.sh upload-testflight --version X.Y.Z --build N` |
| Download Apple's dSYMs for a build | `tools/dsyms` | `fastlane ios dsyms version:X.Y.Z build_number:N` |
| Read a crash report a user emailed | `tools/symbolicate <payload.json>` | `tools/symbolicate_crash_payload.py` |

## What The Shortcuts Do

- `tools/quick` and `tools/full` automatically set a writable `CLANG_MODULE_CACHE_PATH` when one is not already provided.
- `tools/release-check`, `tools/meta`, `tools/upload`, `tools/text`, `tools/upload-screenshots`, `tools/upload-build`, and `tools/dsyms` automatically load `.env` when it exists. Disable that with `ALIKE_NO_ENV=1`.
- Upload shortcuts ask for interactive confirmation. For non-interactive runs, set `ALIKE_ASSUME_YES=1`.
- `tools/release-check` and `tools/upload-build` infer `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` from `Alike/Alike.xcodeproj/project.pbxproj` when you omit them.

Examples:

```sh
tools/quick
```

```sh
tools/full
```

```sh
tools/release-check
```

```sh
tools/meta
```

If you need to override version and build explicitly:

```sh
tools/release-check 1.0.0 4
```

```sh
tools/upload-build 1.0.0 4
```

## Mental Model

There are two real engines:

| Script | Purpose | External state |
|---|---|---|
| `tools/local_ci.sh` | Local validation only | Never uploads or submits anything |
| `tools/local_cd.sh` | App Store Connect and TestFlight mutations | Can upload metadata, screenshots, or a build |

Use the short wrappers for day-to-day work. Use `local_ci.sh` and `local_cd.sh` directly only when you need the raw low-level interface.

## Prerequisites

For CI:

- Xcode and command line tools are installed.
- SwiftPM can build packages under `Packages/`.
- The app project exists at `Alike/Alike.xcodeproj`.

`xcode-select` does not have to point at Xcode. `local_ci.sh` and `local_cd.sh`
both source `tools/xcode-env.sh` and call `ensure_developer_dir`, which falls
back to the newest installed Xcode when the active developer directory is the
Command Line Tools. An explicit `DEVELOPER_DIR` always wins. Both scripts
resolve it independently, because `local_cd.sh` runs Fastlane as a sibling of
`local_ci.sh` and does not inherit its export — and Fastlane fails obscurely
without it: `Helper.xcode_version` shells out to `xcodebuild -version`, gets
nothing, and `iTunesTransporter` crashes on `nil.start_with?`.

For metadata validation and uploads:

- `.env` or your shell provides real public `https` values for:
  - `ALIKE_PRIVACY_URL`
  - `ALIKE_SUPPORT_URL`
  - `ALIKE_TERMS_URL` — the footer appended to every description.
  - `ALIKE_MARKETING_URL` — optional. Set, it writes `marketing_url.txt`;
    unset, the App Store Connect value is left untouched.
  - `ALIKE_{PRIVACY,TERMS,SUPPORT}_URL_{UK,DE_DE,FR_FR,ES_ES,ES_MX,PT_BR,PT_PT,IT,NL_NL,PL,TR,ZH_HANT,AR_SA,EN_GB,EN_CA,EN_AU,FR_CA}` —
    fifty-one per-locale overrides, three for each listing except `en-US`, and all of
    them are required. Strict generation fails on an unset override rather than
    quietly reusing the three URLs above, which point at the English pages even
    though the site publishes all twelve locales. `--allow-shared-urls` takes
    the fallback deliberately, and only the generator accepts it: `tools/text`
    and the Fastlane lanes have no such flag, so an upload path cannot silence
    the check. The suffix is the App Store locale, uppercased, with `-` replaced
    by `_`, so a further localization follows the same pattern. `ES_MX` points
    at the same `/es/` pages as `ES_ES`. Values are listed in
    `Docs/release-checklist.md` step 0.

For App Store Connect uploads:

- `.env` or your shell provides:
  - `APP_STORE_CONNECT_KEY_ID`
  - `APP_STORE_CONNECT_ISSUER_ID`
  - `APP_STORE_CONNECT_API_KEY_PATH`
    or `APP_STORE_CONNECT_API_KEY_CONTENT`

For TestFlight upload:

- Signing is already configured locally. Specifically an **App Store
  distribution** profile for `com.alike.app` — a development certificate is
  enough to archive but not to export, and the export fails with
  `No profiles for 'com.alike.app' were found`.
- `ALIKE_XCODE_ALLOW_PROVISIONING_UPDATES=1` if it is not, which lets
  `xcodebuild` create the certificate and profile using the App Store Connect
  API key. The key must be Admin or App Manager.
- The `Alike` scheme can archive and export successfully in the `Release` configuration.

## CI Commands

### `tools/quick`

Use after narrow code, docs, or script changes.

Runs:

- whitespace validation
- a check that no test imports XCTest
- `tools/check-package-graph`: the package edges, SDKs, and local imports follow ADR-0004
- the lint step (see [Lint](#lint)): the lint script tests, then `ALIKE_LINT_STRICT=1 tools/lint` on the Swift files changed against `origin/develop`
- the TODO check (see [Hygiene checks](#hygiene-checks)): its script tests, then `tools/check-todos` on the changed files
- `xcodebuild test` on an iOS Simulator for:
  - `Packages/Cleanup`
  - `Packages/CleanupWorkspace`
  - `Packages/Scanner`
  - `Packages/Settings`
  - `Packages/Storage`
  - `Packages/UserGuide`
  - `Packages/WidgetSupport`
- App Store upload bundle validation

`tools/local_ci.sh` routes each package. A package that reaches DesignSystem (Lottie),
or a package in `SWIFTPM_UNSUPPORTED_PACKAGES` (Storage, WidgetSupport, Diagnostics,
CleanupWorkspace), uses `xcodebuild`. Only `BestShotCalibration`, `Core`,
`NavigationKit`, and `PhotoAnalysis` use `swift test`.

Does not:

- build the full app
- archive a release
- upload anything

### `tools/full`

Use before PR handoff or after broader app changes.

Runs:

- whitespace validation
- a check that no test imports XCTest
- `tools/check-package-graph`: the package edges, SDKs, and local imports follow ADR-0004
- the lint step, as in `tools/quick`
- the TODO check, as in `tools/quick`
- the resource hygiene report (report only, see [Hygiene checks](#hygiene-checks))
- the tests of every package under `Packages/`, on the routes that `tools/quick`
  uses: `xcodebuild test` for the DesignSystem closure and for
  `SWIFTPM_UNSUPPORTED_PACKAGES`, `swift test` for the other packages
- `xcodebuild build` or `swift build` for a package without tests
- App Store upload bundle validation
- the full app compile gate with `xcodebuild -scheme Alike`, in Release
- `tools/check_release_binary_flags.py` on that app: it fails when a DEBUG-only
  launch argument, also one of the fake library, is in it
- the `AlikeTests` target of the app, with parallel testing off
- a UI smoke test of about 1 minute with the fake library: Welcome with the first
  scan, every tab with groups, and a cleanup. The list is `UI_SMOKE_TESTS` in
  `tools/local_ci.sh`

`Packages/Storage` is in `SWIFTPM_UNSUPPORTED_PACKAGES`: SwiftPM does not compile
its `.xcdatamodeld`, so its tests run through `xcodebuild test` on an iOS
Simulator, not through `swift test`.

Does not:

- archive a release
- export an IPA
- upload anything

The compile gate is the same one required by `AGENTS.md`. To run it by hand (no simulator needed):

```sh
xcodebuild -project Alike/Alike.xcodeproj -scheme Alike -destination 'generic/platform=iOS Simulator' build
```

`tools/full` needs Xcode 27.3 or later for the UI smoke test. Run all UI tests (`AlikeUITests`)
with `tools/local_ci.sh ui`; see [`testing/ui-tests.md`](testing/ui-tests.md).
`tools/device-smoke` runs one read-only suite on a real iPhone, and installs a Debug build over
the Alike on it.

Tests need a concrete device; `tools/local_ci.sh` picks one, and `ALIKE_BUILD_DESTINATION='id=<udid>'` overrides it.

### Warnings as errors

A Swift warning fails `tools/quick` and `tools/full`.

- The package steps, the app build, and `AlikeTests` set
  `SWIFT_TREAT_WARNINGS_AS_ERRORS` on the `xcodebuild` command line.
- A command-line setting reaches every target, also remote packages. Xcode
  builds a remote package with `SWIFT_SUPPRESS_WARNINGS=YES`, and `swiftc`
  stops on `-suppress-warnings` together with `-warnings-as-errors`. So the
  value is `YES` only in targets that do not suppress warnings: the Alike
  targets. A warning in `lottie-spm` (DesignSystem) cannot fail the gate.
- The `swift test` and `swift build` steps pass `-Xswiftc -warnings-as-errors`.
  These packages have no remote dependency, so the flag reaches only Alike code.
- The setting is not in `project.pbxproj` or `Package.swift`. A build in Xcode
  and the release archive and export in `tools/release-check` do not change.
- `ALIKE_ALLOW_WARNINGS=1` drops the setting and records the step
  `Swift warnings as errors` as `skipped` in the report. Use it for an emergency
  hotfix only, and fix the warning in the next change.

### Lint

`tools/lint` runs SwiftFormat (`--lint`, `.swiftformat`) and SwiftLint
(`.swiftlint.yml` with `.swiftlint-baseline.json`). It does not build and does
not use the heavy-job queue.

```sh
tools/lint          # Swift files changed against origin/develop, plus local changes
tools/lint --all    # all Swift files in Alike/ and Packages/
tools/lint --fix    # format the changed files with SwiftFormat, then lint them
tools/lint --staged # the staged version of the staged Swift files (the pre-commit hook)
```

The lint is mandatory for new changes only. The baseline hides the existing
SwiftLint findings, and only changed or staged files are linted.

- `tools/quick` and `tools/full` run the lint step after the package graph check
  and before the package tests and builds: `python3 tools/lint_test.py`,
  `python3 tools/install_hooks_test.py`, then `ALIKE_LINT_STRICT=1 tools/lint`.
  The base branch is `ALIKE_LINT_BASE`, then `ALIKE_CI_BASE_REF`, then `origin/develop`.
- `ALIKE_SKIP_LINT=1` records the three lint steps as `skipped` in the report.
  Use it for an emergency hotfix only, and run the lint step in the next change.
- The pre-commit hook stops a commit when a staged Swift file has a finding. Install it once in each clone with `tools/install-hooks`.
  The hook runs `ALIKE_LINT_STRICT=1 tools/lint --staged` and never changes a file.
  To fix a finding, run `tools/lint --fix`, fix the SwiftLint findings that remain,
  then `git add` the files.
- `tools/lint --staged` writes the staged files from the index to a temporary tree
  under `build/lint-staged/`, with the staged lint configs and baseline, and lints
  that tree. A partly staged file is linted as it will be committed.
- `tools/install-hooks` writes a small shim script to `<git common dir>/hooks/pre-commit`.
  All linked worktrees share it. In each commit, the shim runs `tools/hooks/pre-commit`
  of the worktree that commits, so a removed worktree does not turn the hook off.
  A branch without that file commits with a one-line note. A second run is safe and
  upgrades an old Alike hook, also a broken symbolic link. `--force` replaces a
  different hook, `--uninstall` removes the Alike hook. It never sets `core.hooksPath`: with a
  global `core.hooksPath` (the git-workflow dispatch), the dispatch runs its checks
  and then runs this hook. A local `core.hooksPath` turns the hook off.

- Report mode prints the violations and a summary, and exits 0.
- `ALIKE_LINT_STRICT=1` exits 1 on a violation, a tool problem, a version mismatch, or a missing merge-base with the base branch (missing ref or shallow clone). Stage 3 of the clean-code epic uses it as the gate. A CI checkout needs the base branch and enough history for `git merge-base`.
- `ALIKE_LINT_BASE=<ref>` changes the base branch.
- `tools/lint-versions` pins the tool versions. On a mismatch, `tools/lint` prints the install command.
- `--all --fix` is refused: a whole-project format is a format change ([ADR-0003](adr/0003-format-change-process.md)).
- `--fix` writes nothing when the installed SwiftFormat is not the version in `tools/lint-versions`. Another version can format differently, and a version change is a format change.
- Test files (`Packages/*/Tests/`, `Alike/AlikeTests/`, `Alike/AlikeUITests/`) get `--config .swiftlint.yml --config .swiftlint-tests.yml`, which disables `force_unwrapping` and `force_try`. Other files get `--config .swiftlint.yml`.
- Run SwiftLint from the repository root. The baseline stores repository-relative paths.
- SwiftLint 0.65.1 ignores the baseline when the checkout path starts with `/private`. Keep checkouts under `/Users`.
- Tests: `python3 tools/lint_test.py` and `python3 tools/install_hooks_test.py`.

### Hygiene checks

These checks keep unused or untracked material out of the project. Only the TODO
check blocks. The other checks report and exit 0. Nothing deletes a finding:
each deletion is a separate pull request.

`tools/check-todos` (blocking, in `tools/quick` and `tools/full`):

- Checks the files changed against the merge-base with `origin/develop`, plus
  staged, unstaged, and untracked files (the same set as `tools/lint`).
  `ALIKE_CI_BASE_REF` changes the base. `tools/check-todos --all` checks every file.
- Fails on `TODO`, `FIXME`, or `HACK` without a card link in a shell, Python, or
  Ruby comment (`.sh`, `.py`, `.rb`, the Fastlane files, and extensionless
  scripts with a shebang), and on `XXX` in those comments and in Swift comments.
- The link format is the one in ADR-0001 written rule 13: `TODO(#123): …` or
  `TODO(https://…): …`. SwiftLint (`todo_without_link`) checks `TODO`, `FIXME`,
  and `HACK` in Swift, so this check does not repeat it.
- It reads only comments: `#` comments in shell, Python, and Ruby files, and
  `//` and `/* */` comments in Swift (for `XXX` only). A `#` in Ruby `#{…}`
  interpolation or in shell `$#` and `${#…}` does not start a comment.
- It does not read:
  - Markdown: skills and docs show markers as examples;
  - YAML, including `.swiftlint.yml` and GitHub workflows;
  - Python docstrings and other string literals;
  - `TODO`, `FIXME`, and `HACK` in Swift: SwiftLint covers them;
  - `Skills/External/`, `.build/`, and `build/`.
- The check reads lines, not code: a `#` or `//` inside a string literal starts a
  comment for the check.
- Tests: `python3 tools/check_todos_test.py`.

`tools/report_resource_hygiene.py` (report only, in `tools/full`):

- Writes `resource-hygiene.md` and `resource-hygiene.json` into the run's report
  folder and prints a one-line summary.
- Reports `.xcstrings` keys that are `stale`, keys that no production source
  names as a string literal, keys without a translated value for a locale of the
  same catalog, and `.xcassets` entries that no code, project setting, or plist names.
- Puts a finding under "needs manual check", not "unused", when the name can be
  in use without a literal: an `InfoPlist.xcstrings` key, a format key (`%@`,
  `%lld`), a name that an interpolated or concatenated literal can build, a key
  in a widget or App Intents catalog, or a name that only a test uses.
- Run it by hand: `python3 tools/report_resource_hygiene.py` (prints the report).
- Tests: `python3 tools/report_resource_hygiene_test.py`.

Dead code: `.periphery.yml` configures [Periphery](https://github.com/peripheryapp/periphery)
for the `Alike` scheme. It is not part of `tools/full` and Periphery is not
installed by the project. The release checklist (step 2) runs `periphery scan`
by hand and files a card for each finding.

### `tools/release-check [version] [build]`

Use before TestFlight upload or release work.

Runs:

- version/build validation against `project.pbxproj` via `Skills/GitFlow/ios-git-flow/scripts/bump-ios-version.sh --check`
- strict App Store upload bundle validation, with the real URLs and review values from `.env`
- `Alike` Release archive
- no-upload IPA export

It always validates strictly, because it vouches for what an upload sends. Placeholder URLs make each description about 34 characters shorter, so they can hide one that is over the limit. `tools/quick` and `tools/full` still use placeholders when the URLs are unset. With `ALIKE_NO_ENV=1` or no `.env`, set the values yourself, or the check fails at the metadata step.

Does not:

- upload a build
- submit for review
- create or push tags
- change version/build numbers

## Metadata Commands

### `tools/meta`

Use when you want a local metadata check without any App Store Connect mutation.

Behavior:

- If `ALIKE_PRIVACY_URL` and `ALIKE_SUPPORT_URL` are available, runs strict Fastlane metadata validation.
- Otherwise, regenerates the bundle with placeholder URLs for local structural validation.

Strict validation also fails while the localized App Store copy in `tools/prepare_app_store_upload_bundle.py` still contains `TODO:` placeholders, so no placeholder text can reach App Store Connect.

### `tools/upload`

Uploads localized text metadata and screenshots.

Maps to:

```sh
ALIKE_CONFIRM_UPLOAD=metadata tools/local_cd.sh upload-metadata
```

### `tools/text`

Uploads only localized text metadata and App Review information.

Maps to:

```sh
ALIKE_CONFIRM_UPLOAD=metadata tools/local_cd.sh upload-text-metadata
```

### `tools/upload-screenshots`

Uploads only screenshots.

Maps to:

```sh
ALIKE_CONFIRM_UPLOAD=metadata tools/local_cd.sh upload-screenshots
```

All three upload commands:

- regenerate and validate the App Store upload bundle
- require real public `https` privacy/support URLs
- require App Store Connect API credentials
- do not upload a binary
- do not submit for review
- do not create or push tags

### Duplicate screenshots

deliver 2.230.0 decides whether a screenshot arrived by matching the local MD5
against `sourceFileChecksum` on App Store Connect, and App Store Connect keeps
returning that field as `null` for roughly 20-30 seconds after the bytes land.
deliver looks about 7 seconds in, prints `... is missing on App Store Connect`
for every file and uploads the whole deck a second time, leaving 9-10 images in
a set that should hold 5.

Counting what App Store Connect lists does not detect this: Spaceship creates a
placeholder row before it uploads any bytes, so the full count is there from the
start.

`wait_for_screenshot_checksums_before_verifying` in `fastlane/Fastfile` holds the
verification back until every local checksum is readable on App Store Connect.
The wait is capped by `ALIKE_SCREENSHOT_CHECKSUM_GRACE_SECONDS` (default 300).
On timeout it deletes the screenshots for the locales being uploaded, so
deliver's own retry starts from an empty set instead of stacking a second copy
on top; the worst case is a slow clean re-upload, never a doubled set. A
screenshot that App Store Connect reports as failed ends the wait immediately
and is left to deliver's retry.

If a set already holds duplicates, just upload again — `overwrite_screenshots`
deletes the whole set first. Watch for at least one
`Waiting for App Store Connect to publish screenshot checksums ...` line, a
single `Uploaded ...` block, and no `missing on App Store Connect` lines.

## Build Upload Command

### `tools/upload-build [version] [build]`

Uploads the `Alike` Release IPA to TestFlight.

If version/build are omitted, the script uses the current values from `project.pbxproj`.

Maps to:

```sh
ALIKE_CONFIRM_UPLOAD=testflight tools/local_cd.sh upload-testflight --version X.Y.Z --build N
```

Before upload it always runs:

```sh
tools/local_ci.sh release-check --version X.Y.Z --build N
```

It does not:

- submit for review
- notify external testers
- create or push tags
- publish a release

#### The altool resume-state error

On Xcode 27.2 altool can print
`ERROR: ... Failed to create URL for 'CDUploaderStateInfoResumeFilePath'` and then
finish the upload. fastlane 2.230.0 fails on any `ERROR` line, so the upload looked
failed although App Store Connect had the build.

`fastlane/lib/altool_upload_false_failure.rb` treats a run as successful only if this
is the only error, altool exits with 0, and the output has
`UPLOAD SUCCEEDED with no errors`. Every other failure stays a failure, and the log
still shows the `ERROR` line with a note that the lane ignored it.

Run the check. It uploads nothing, because a shell script replaces altool:

```sh
LC_ALL=en_US.UTF-8 GEM_PATH="$PWD/vendor/bundle/ruby/2.6.0" /usr/bin/ruby fastlane/lib/altool_upload_false_failure_test.rb
```

Do not use `bundle exec` for this check. It hides `minitest`, which is not in the
`Gemfile`. Do not remove `LC_ALL`. Without a UTF-8 locale, fastlane cannot read
altool's error line, and the false failure stays. `tools/upload-build` sets this
locale for you. `tools/local_cd.sh` does not. `tools/local_ci.sh` runs the same file with plain `ruby`. That form does not
load fastlane, so it tests only the decision and the Fastfile wiring.

If `tools/upload-build` still fails, read the end of
`build/reports/local-cd/<run>/testflight_upload.log`. Do not retry before you look
for `UPLOAD SUCCEEDED` there and for the build in App Store Connect. Apple does not
accept a build number twice.

fastlane 2.240.0 has its own fix (fastlane#30196), but it needs Ruby 3.1 or later, and
2.241.0 needs Ruby 3.2 or later. Uploads run on the system Ruby 2.6 with
`vendor/bundle/ruby/2.6.0`, and `Gemfile.lock` is not in Git. An upgrade therefore
moves the whole upload toolchain to another Ruby. If you upgrade:

1. Compare `wait_for_screenshot_checksums_before_verifying` in `fastlane/Fastfile` with
   the new `deliver/lib/deliver/upload_screenshots.rb`. As of 2.241.2 it has its own
   wait for missing checksums, and it deletes `COMPLETE` screenshots that have no
   checksum before a retry.
2. Remove `altool_upload_false_failure.rb`, its test, and the `tools/local_ci.sh` step.
   The upstream fix forgives every error once the success line appears, so the test
   for a second error fails on the new version.

## Crash Reports

Alike collects crashes itself, through MetricKit, because Apple's pipeline does not
deliver them: App Store Connect has no crash-log endpoint, and Xcode Organizer only
receives logs from users who opted into sharing with developers. Nothing is uploaded.
After a crash the app asks once, on the calm scanner home, and the user sends the
report from their own Mail (or the share sheet) as `alike-crash-N.json`.

### `tools/symbolicate <payload.json>`

The payload holds binary UUIDs and offsets, not function names. This turns it into a
readable stack:

```sh
tools/symbolicate ~/Downloads/alike-crash-1.json
```

It finds the dSYM with the payload's UUID — Spotlight first, then `dwarfdump --uuid`
over `$ALIKE_XCODE_ARCHIVES_ROOT` (default `~/Library/Developer/Xcode/Archives`, where
`tools/release-check` preserves every archive), `build/fastlane/AlikeRelease.xcarchive`
and `build/fastlane/dsyms/` (what `tools/dsyms X.Y.Z N` downloads; zips are unpacked) —
and runs `atos`. `--dsym-root DIR` adds a search location.

System frames stay as offsets. A missing dSYM for the `Alike` binary is exit code 2
with the UUID and the searched locations, never a silently raw stack: **the archive
of every shipped build is the only thing that makes its crashes readable**, so
`ALIKE_PRESERVE_ARCHIVE=0` is not for release builds.

Known blind spots, by design of MetricKit: out-of-memory (jetsam) terminations are not
crashes and never appear; a crash is lost if the app is not opened again, or if it
happens before the subscriber registers in `AlikeApp.init`; the widget extension's
process is not covered. Delivery is once a day, on a later launch. In a Debug build,
Settings → Crash Reports lists the stored payloads and can inject a fixture.

## Schemes

| Scheme | Run configuration | Use for |
|---|---|---|
| `Alike` | Release | local validation, package and app compile checks, release archive/export, TestFlight upload |
| `Alike-VerboseLogs` | Debug | manual debugging with verbose scan/vision/storage logging |
| `Alike-DebugVerboseLogs` | Debug | manual debugging with verbose logging in Debug builds |
| `Alike-Pseudolocale` | Debug | localization QA — doubled, bracketed strings and capitalized unlocalized ones (`Docs/Localization/pseudo-locale-qa.md`) |
| `Alike-RTL` | Debug | right-to-left layout QA — the interface mirrored without a right-to-left language installed (`Docs/Localization/pseudo-locale-qa.md`) |

Only `Alike` is used by CI/CD. The other four are for interactive debugging
and localization QA.

`Alike` runs Release with no debugger attached and no local StoreKit
configuration, so ⌘R gives the same build the App Store gets: optimized, with
every `#if DEBUG` surface compiled out (the premium override in
`DebugPremiumAccessController`, the debug section in `SettingsView`, the
`Core/Mocks` doubles) and purchases going to the real StoreKit sandbox instead
of `Alike.storekit`. Use `Alike-DebugVerboseLogs` for anything that needs a
debugger, the debug menu, or local StoreKit transactions.

Its Test action stays on Debug: the test targets depend on the `#if DEBUG`
mocks in `Packages/Core/Sources/Core/Mocks`, which do not exist in a Release
build.

## Reports

- CI reports: `build/reports/local-ci`
- CD reports: `build/reports/local-cd`

Each CI run updates:

```sh
build/reports/local-ci/latest.json
```

## Non-Interactive Usage

If you need automation or copy-paste without prompts:

```sh
ALIKE_ASSUME_YES=1 tools/upload
```

```sh
ALIKE_ASSUME_YES=1 tools/text
```

```sh
ALIKE_ASSUME_YES=1 tools/upload-screenshots
```

```sh
ALIKE_ASSUME_YES=1 tools/upload-build
```

If you do not want `.env` auto-loading:

```sh
ALIKE_NO_ENV=1 tools/meta
```

## Source Of Truth

- App Review notes: `Docs/app-store-review-notes.txt`
- Screenshot captures: `Docs/images/raw/`
- Uploaded product screenshots: `Docs/images/<locale>/`, rendered by
  `tools/generate_app_store_product_screenshots.py`
- Metadata source: `tools/prepare_app_store_upload_bundle.py`
- Screenshot deck brief: `Docs/screenshot-brief.md`
- Subscription catalog reference: `Docs/Subscriptions.md`
- Generated upload bundle: `build/generated/store_upload/`

Do not edit generated files under `build/generated/store_upload/` by hand.

## Landing Page

The marketing site and the legal pages live in their own repository,
[`alikeapp/alikeapp.github.io`](https://github.com/alikeapp/alikeapp.github.io), and
deploy to GitHub Pages on every push to that repository's `main`. An organization Pages
site has to be served from a repository named `<org>.github.io`, which is what buys the
clean `https://alikeapp.github.io/` address instead of a `/Alike/` sub-path.

The practical consequence for releases: the site no longer rides along with the app
release merge. It can be deployed and its URLs verified at any time, independently of
this repository.

| Page | `en` | `uk` | `de` | `fr` | `es` | `pt-BR` | `it` | `nl` | `pl` | `tr` | `zh-Hant` | `ar` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Home | `/` | `/uk/` | `/de/` | `/fr/` | `/es/` | `/pt-br/` | `/it/` | `/nl/` | `/pl/` | `/tr/` | `/zh-hant/` | `/ar/` |
| Privacy Policy | `/privacy/` | `/uk/privacy/` | `/de/privacy/` | `/fr/privacy/` | `/es/privacy/` | `/pt-br/privacy/` | `/it/privacy/` | `/nl/privacy/` | `/pl/privacy/` | `/tr/privacy/` | `/zh-hant/privacy/` | `/ar/privacy/` |
| Terms of Use | `/terms/` | `/uk/terms/` | `/de/terms/` | `/fr/terms/` | `/es/terms/` | `/pt-br/terms/` | `/it/terms/` | `/nl/terms/` | `/pl/terms/` | `/tr/terms/` | `/zh-hant/terms/` | `/ar/terms/` |
| Support | `/support/` | `/uk/support/` | `/de/support/` | `/fr/support/` | `/es/support/` | `/pt-br/support/` | `/it/support/` | `/nl/support/` | `/pl/support/` | `/tr/support/` | `/zh-hant/support/` | `/ar/support/` |

Twelve locales against seventeen listings: the `es` column serves both `es-ES`
and `es-MX`, the root column serves `en-US`, `en-GB`, `en-CA` and `en-AU`, and
the `fr` column serves `fr-FR` and `fr-CA`.

That repository's `scripts/check-site.sh` is the build gate. It runs on every
pull request there and again before each deploy, and asserts the locale matrix,
that every internal link and `hreflang` target resolves, that the Terms page in
each language still names Apple's Standard EULA and carries both subscription
disclosures, and that the rendered site references no third-party host.

The English row supplies the values the metadata bundle needs:

```sh
ALIKE_PRIVACY_URL="https://alikeapp.github.io/privacy/"
```

```sh
ALIKE_SUPPORT_URL="https://alikeapp.github.io/support/"
```

The landing page itself is the marketing URL:

```sh
ALIKE_MARKETING_URL="https://alikeapp.github.io/"
```

Local preview needs Ruby and Jekyll:

```sh
cd site && JEKYLL_NO_BUNDLER_REQUIRE=true jekyll build --destination _site
```

Regenerate the image assets from the app's own artwork after changing the
mascot illustrations or the app icon:

```sh
tools/build_site_assets.sh
```

The deploy workflow fails the build if the rendered site references any
third-party host. That is deliberate: the privacy policy states Alike makes no
network requests and bundles no analytics, and a landing page loading a web font
or an analytics script would make that claim false.

## Outstanding Setup

The tooling is in place but the App Store content is not:

- `Docs/images/` carries five product screenshots per locale. Three of the thirteen shots in `Docs/screenshot-shot-list.md` are still uncaptured, plus some Ukrainian counterparts. None of them are in the shipping deck — see `Docs/screenshot-brief.md`.
- The `alikeapp/alikeapp.github.io` repository must exist, hold the site, and have Pages switched to the **GitHub Actions** source before the site first deploys. Until then the privacy, support and marketing URLs in the metadata are dead links. This is no longer blocked by the app's release merge — it can be done first.

`tools/quick`, `tools/full`, and `tools/meta` work today; the upload commands intentionally refuse to run until the items above are done.
