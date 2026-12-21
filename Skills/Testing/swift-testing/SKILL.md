---
name: swift-testing
description: Fast, deterministic Swift tests with Swift Testing (@Suite, @Test, #expect), strong async patterns, and clear package-level test architecture.
---

# Swift Testing

Use this skill when the user asks to add, fix, refactor, or review tests in Swift packages/features.

## Trigger Conditions

- Write new unit/integration tests
- Convert an XCTest test from older or imported code
- Fix flaky async/concurrency tests
- Improve test speed and determinism
- Review tests for isolation/parallel safety

## Framework Rule

Write every new test in Swift Testing. `tools/local_ci.sh` fails on `import XCTest`
in `tools/quick` and `tools/full`. The only exception is a performance test;
`Docs/testing/swift-testing-migration.md` has the exact conditions. UI tests use
Swift Testing too, with `import XCUIAutomation` and Xcode 27.3 or later.

## Workflow

1. Identify behavior under test and smallest boundary (function/type/service).
2. Choose Swift Testing primitives: `@Suite`, `@Test`, `#expect`, `#require`.
3. Prefer deterministic inputs and explicit dependency injection.
4. For async flows, use structured async patterns (continuations/confirmations/TestClock).
5. Validate parallel safety and serialize only where shared mutable state exists.

## Decision Tree

1. Need quick syntax/usage for `@Test` and assertions?
Open `references/components.md`.

2. Working with async flows, timers, callbacks, or race-prone tests?
Open `references/async-and-concurrency.md`.

3. Converting an XCTest test?
Open the API replacement table in `Docs/testing/swift-testing-migration.md`.

4. Writing or running a UI test (`Alike/AlikeUITests`)?
Open `Docs/testing/ui-tests.md`.

5. Need full legacy examples and extended notes?
Open `references/full-guide.md`.

## Running Tests

- One package: `xcodebuild -workspace Packages/<Name> -scheme <Name> -destination 'id=<available simulator>' test`.
  Use the package workspace, never `-project Alike/Alike.xcodeproj -scheme <Name>`:
  the app project's package schemes are library schemes with no test action.
- Prefix ad-hoc commands with `DEVELOPER_DIR=/Applications/Xcode-<version>.app/Contents/Developer`
  when `xcode-select` points at the Command Line Tools. `Packages/<Name>` is a
  plain directory, not a checked-in `.xcworkspace` — Xcode treats it as an
  implicit workspace, which only works under full Xcode. With the Command Line
  Tools selected, the command fails with exactly:
  `xcodebuild: error: 'Packages/<Name>' is not a workspace file.` — that
  signature means the toolchain is wrong, not the command.
- A package with several products has no `<Name>` test action either; use the
  generated aggregate `<Name>-Package` scheme.
- Everything: `tools/quick` or `tools/full` (`tools/local_ci.sh`), which resolves
  the scheme per package and falls back to `swift test` where that works.
- `swift test --package-path Packages/<Name>` fails on this toolchain whenever the
  package reaches `DesignSystem`, because `#Preview` needs a plugin that only
  ships with full Xcode. Prefer `xcodebuild`.

## Guardrails

- Prefer pure/unit boundaries over UI-hosted tests when possible.
- Avoid sleeps/timeouts as primary synchronization strategy.
- Do not over-serialize suites; keep parallelism by default.
- Keep each test focused on one behavior.
- Do not use runtime `print` for diagnostics in production-facing test helpers.

## Logging Policy

- If tests touch service/repository logging behavior, keep them aligned with
  `Packages/Core/Sources/Core/Logging/AppLog.swift`.
- Avoid assertions that depend on global logger state in suites that can execute
  concurrently.
- Use safe, redacted fixture data when log messages include user-facing values.

## Related Skills

- `Skills/SwiftConcurrency/swift-concurrency-expert/SKILL.md`
- `Skills/Architecture/SwiftUIModular/SKILL.md`
- `Skills/Meta/skill-authoring-governance/SKILL.md`
