#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tools/xcode-env.sh
source "$ROOT_DIR/tools/xcode-env.sh"
MODE="${1:-}"
REPORT_ROOT="${ALIKE_LOCAL_CI_REPORT_ROOT:-$ROOT_DIR/build/reports/local-ci}"
TIMESTAMP="$(date -u +"%Y%m%dT%H%M%SZ")"
RUN_ID="${TIMESTAMP}-$$"
REPORT_DIR="$REPORT_ROOT/$RUN_ID"
LATEST_REPORT="$REPORT_ROOT/latest.json"
PROJECT_PATH="Alike/Alike.xcodeproj"
APP_SCHEME="Alike"
RELEASE_SCHEME="Alike"
# Build output lives on the internal disk, outside the repository.
BUILD_ROOT="${ALIKE_BUILD_ROOT:-$HOME/Library/Developer}"
PROJECT_BUILDS_ROOT="$BUILD_ROOT/Xcode/ProjectBuilds/Alike"
DERIVED_DATA_ROOT="${ALIKE_DERIVED_DATA_ROOT:-$PROJECT_BUILDS_ROOT/local-ci-derived-data}"
CACHE_ROOT="${ALIKE_LOCAL_CI_CACHE_ROOT:-$PROJECT_BUILDS_ROOT/local-ci-swiftpm}"
SWIFTPM_SHARED_CACHE="$CACHE_ROOT/shared-cache"
SWIFTPM_SCRATCH_ROOT="$CACHE_ROOT/scratch"
BUILD_DESTINATION="${ALIKE_BUILD_DESTINATION:-}"
RELEASE_ARCHIVE_PATH="$REPORT_DIR/Alike.xcarchive"
RELEASE_EXPORT_PATH="$REPORT_DIR/export"
RELEASE_EXPORT_OPTIONS="$REPORT_DIR/ExportOptions.plist"
XCODE_ARCHIVES_ROOT="${ALIKE_XCODE_ARCHIVES_ROOT:-$HOME/Library/Developer/Xcode/Archives}"

QUICK_PACKAGES=(
  "Packages/Cleanup"
  "Packages/CleanupWorkspace"
  "Packages/Scanner"
  "Packages/Settings"
  "Packages/Storage"
  "Packages/UserGuide"
  "Packages/WidgetSupport"
)

# Packages that cannot run under a plain `swift test` on macOS: not skipped,
# routed to `xcodebuild test` instead (or `xcodebuild build` if the package has
# no Tests/ directory to run).
# Storage: SwiftPM does not compile the `.xcdatamodeld`, so
# `PersistenceController` traps with "Failed to load Core Data model".
# WidgetSupport: SwiftPM does not compile the `.xcstrings` catalog either, so
# every lookup returns its own key and the composition suites fail on strings
# that are in fact present — eleven issues that say nothing about the code.
# Diagnostics: same `.xcstrings` reason as WidgetSupport, and its MetricKit and
# MessageUI code only exists on iOS, so a macOS `swift test` would cover none of it.
# CleanupWorkspace: it does not reach DesignSystem, so it would otherwise land on
# plain `swift test`, but it depends on Storage and its model defaults to Core Data
# repositories. Its tests also came from Cleanup, which runs them on an iOS simulator.
SWIFTPM_UNSUPPORTED_PACKAGES=(
  "Storage"
  "WidgetSupport"
  "Diagnostics"
  "CleanupWorkspace"
)

# Anything that reaches DesignSystem reaches its `lottie-spm` binary target, and
# plain `swift test` does not resolve the XCFramework's macOS slice — every such
# package fails to compile with "no such module 'Lottie'" no matter how healthy
# its own tests are. `xcodebuild test` against an iOS simulator resolves it, so
# those packages are routed there instead of being skipped. The set is derived
# from the manifests rather than listed by hand, so a new dependency edge on
# DesignSystem cannot silently reintroduce the failure.
XCODEBUILD_TEST_PACKAGES=()
XCODEBUILD_TEST_PACKAGES_RESOLVED=0

usage() {
  cat <<'USAGE'
Usage:
  tools/local_ci.sh quick
  tools/local_ci.sh full
  tools/local_ci.sh ui
  tools/local_ci.sh device-smoke
  tools/local_ci.sh release-check --version X.Y.Z --build N

Modes:
  quick          Fast local checks for day-to-day agent or solo development.
  full           All package tests, App Store metadata bundle validation, the full app compile gate, a scan of
                 that Release app for DEBUG-only switches, AlikeTests, and a short UI smoke test.
                 Needs Xcode 27.3 or later.
  ui             All of AlikeUITests on an iPhone simulator. Needs Xcode 27.3 or later.
  device-smoke   Only the read-only DeviceSmoke suite of AlikeUITests, on a real iPhone. Needs Xcode 27.3 or
                 later. It replaces the installed Alike with a Debug build. Not part of full.
  release-check  Version/build check, strict metadata validation, Release archive/export validation,
                 and a scan of the Release app for DEBUG-only switches.

Environment:
  ALIKE_BUILD_ROOT               Build data root. Default: $HOME/Library/Developer
  ALIKE_DERIVED_DATA_ROOT        Override DerivedData root.
                                  Default: $ALIKE_BUILD_ROOT/Xcode/ProjectBuilds/Alike/local-ci-derived-data
  ALIKE_LOCAL_CI_CACHE_ROOT      Override SwiftPM scratch/cache root.
                                  Default: $ALIKE_BUILD_ROOT/Xcode/ProjectBuilds/Alike/local-ci-swiftpm
  ALIKE_BUILD_DESTINATION        Override the xcodebuild destination for the app compile, AlikeTests, and the UI tests.
                                  full and ui need an id=<simulator udid> in it.
                                  By default, the newest available iPhone simulator is used. A beta runtime
                                  is used only when there is no other.
  ALIKE_UI_TESTS_ONLY            ui mode runs only this suite or test, for example UITests/LaunchTests.
  ALIKE_DEVICE_UDID              The iPhone for device-smoke. Default: the only paired iPhone.
  ALIKE_DEVICE_UNLOCK_TIMEOUT    Seconds that device-smoke waits for an unlocked iPhone before each test.
                                  Default: 60.
  ALIKE_CI_BASE_REF              Override committed diff base. Default: origin/develop
  CLANG_MODULE_CACHE_PATH        In a sandbox, set this at command launch to a writable path.
  DEVELOPER_DIR                  Xcode toolchain to use. When unset and `xcode-select` points at the
                                  Command Line Tools, the newest installed Xcode is selected automatically.
  ALIKE_LINT_BASE                Base branch for the lint step. Default: ALIKE_CI_BASE_REF, then origin/develop.
  ALIKE_SKIP_LINT=1              Emergency hotfix only: record the lint steps as skipped in quick and full.
  ALIKE_ALLOW_WARNINGS=1         Emergency hotfix only: build without warnings-as-errors in quick and full,
                                  and record the gate as skipped in the report.
  ALIKE_SKIP_APP_BUILD=1         Skip the full app compile, its scan, AlikeTests, and the UI smoke test in full mode.
  ALIKE_SKIP_ARCHIVE=1           Records archive as skipped; release-check fails because archive validation is required.
  ALIKE_XCODE_ALLOW_PROVISIONING_UPDATES=1
                                  Pass -allowProvisioningUpdates to release archive/export.
  ALIKE_XCODE_AUTHENTICATION_KEY_PATH
                                  Optional override for xcodebuild App Store Connect auth key path.
  ALIKE_UPLOAD_SYMBOLS=0         Omit App Store symbols during Release export. Default: 1,
                                 so Xcode Organizer can symbolicate released crashes.
  ALIKE_ALLOW_LIFETIME_OPTION=1  Let the scan of release-check and full accept the DEBUG-only lifetime switch. Only for
                                  the release that is meant to ship the lifetime paywall option
                                  (Experiment B, from 16.01.2027). See Docs/release-checklist.md.
  ALIKE_ALLOW_TAB1_NEXT_STEP=1   Let the scan of release-check and full accept the DEBUG-only tab 1 "Next step" switch.
                                  Only for the release that is meant to ship the card (after 16.01.2027).
  ALIKE_PRESERVE_ARCHIVE=0       Skip copying the release archive and IPA into Xcode's Archives folder. Default: 1.
  ALIKE_XCODE_ARCHIVES_ROOT      Override the Xcode Archives folder. Default: ~/Library/Developer/Xcode/Archives.
  ALIKE_PRIVACY_URL              Enables strict metadata generation in quick and full when set with ALIKE_SUPPORT_URL.
  ALIKE_SUPPORT_URL              Enables strict metadata generation in quick and full when set with ALIKE_PRIVACY_URL.
                                  release-check always generates strictly and fails if the values are absent.

Safety:
  This script never uploads metadata or binaries to Apple.
USAGE
}

fail_usage() {
  usage >&2
  exit 64
}

json_escape() {
  python3 -c 'import json, sys; print(json.dumps(sys.stdin.read())[1:-1])'
}

record_step() {
  local name="$1"
  local status="$2"
  local exit_code="$3"
  local log_path="$4"
  local attempts="${5:-1}"
  local escaped_name escaped_log

  escaped_name="$(printf "%s" "$name" | json_escape)"
  escaped_log="$(printf "%s" "$log_path" | json_escape)"
  printf '    {"name":"%s","status":"%s","exitCode":%s,"attempts":%s,"log":"%s"}' \
    "$escaped_name" "$status" "$exit_code" "$attempts" "$escaped_log" >> "$REPORT_DIR/steps.tmp"
}

append_step_record() {
  local name="$1"
  local status="$2"
  local exit_code="$3"
  local log_path="$4"
  local attempts="${5:-1}"

  if [[ -s "$REPORT_DIR/steps.tmp" ]]; then
    printf ',\n' >> "$REPORT_DIR/steps.tmp"
  fi
  record_step "$name" "$status" "$exit_code" "$log_path" "$attempts"
}

skip_step() {
  local name="$1"
  local reason="$2"
  local slug log_file

  slug="$(printf "%s" "$name" | tr '[:upper:] /:' '[:lower:]---' | tr -cd '[:alnum:]_.-')"
  log_file="$REPORT_DIR/${slug}.log"

  printf "\n==> %s\n" "$name"
  printf "Skipped: %s\n" "$reason"
  printf "Skipped: %s\n" "$reason" > "$log_file"
  append_step_record "$name" "skipped" 0 "$log_file"
}

# A step whose log carries this line lost its simulator instead of failing.
# CoreSimulator tears the device down mid-run, every process on it takes SIGTERM
# and then SIGKILL, xctest dies with the device, and xcodebuild blames whichever
# test happened to be executing — the matching device teardown shows up in the
# diagnostic reports as XPC_EXIT_REASON_SIGTERM_TIMEOUT across that device's
# daemons. Nothing here shuts a device down; the trigger is on the machine (a
# simulator runtime that fails to load, another client driving the same device),
# and the suite passes on a rerun. Assertion failures, compile errors, and a
# crash inside the code under test all report differently, so this signature
# spends a rerun only on a run that was never valid to begin with.
STEP_LOST_SIMULATOR_SIGNATURE='Test crashed with signal kill'
STEP_MAX_ATTEMPTS=2

step_lost_its_simulator() {
  grep -q "$STEP_LOST_SIMULATOR_SIGNATURE" "$1"
}

run_step() {
  local name="$1"
  shift
  local slug log_file status exit_code attempt

  slug="$(printf "%s" "$name" | tr '[:upper:] /:' '[:lower:]---' | tr -cd '[:alnum:]_.-')"
  log_file="$REPORT_DIR/${slug}.log"

  printf "\n==> %s\n" "$name"
  : > "$log_file"

  # Both attempts land in one log, separated by a banner, so a retried step is
  # still diagnosable from the report alone.
  for (( attempt = 1; attempt <= STEP_MAX_ATTEMPTS; attempt++ )); do
    if (( attempt > 1 )); then
      printf -- '--- attempt %s of %s ---\n\n' "$attempt" "$STEP_MAX_ATTEMPTS" >> "$log_file"
    fi
    printf '$' >> "$log_file"
    printf ' %q' "$@" >> "$log_file"
    printf '\n\n' >> "$log_file"

    set +e
    "$@" >> "$log_file" 2>&1
    exit_code=$?
    set -e

    if [[ "$exit_code" -eq 0 ]]; then
      break
    fi

    if (( attempt < STEP_MAX_ATTEMPTS )) && step_lost_its_simulator "$log_file"; then
      printf "[retry] %s (exit %s): the simulator was torn down mid-run\n" "$name" "$exit_code"
      printf '\n' >> "$log_file"
      continue
    fi

    break
  done

  if [[ "$exit_code" -eq 0 ]]; then
    status="passed"
    printf "[pass] %s\n" "$name"
  else
    status="failed"
    printf "[fail] %s (exit %s)\n" "$name" "$exit_code"
    printf "Log: %s\n" "$log_file"
  fi

  append_step_record "$name" "$status" "$exit_code" "$log_file" "$attempt"

  if [[ "$exit_code" -ne 0 ]]; then
    write_report "failed"
    exit "$exit_code"
  fi
}

run_whitespace_validation() {
  local base_ref="${ALIKE_CI_BASE_REF:-origin/develop}"

  run_step "git diff whitespace committed ${base_ref}...HEAD" git diff --check "${base_ref}...HEAD"
  run_step "git diff whitespace staged" git diff --cached --check
  run_step "git diff whitespace unstaged" git diff --check
}

run_no_xctest_validation() {
  run_step "no XCTest imports script tests" python3 tools/check_no_xctest_imports_test.py
  run_step "no XCTest imports" python3 tools/check_no_xctest_imports.py
}

run_package_graph_validation() {
  run_step "package graph script tests" python3 tools/check_package_graph_test.py
  run_step "package graph" python3 tools/check_package_graph.py
}

# Blocking: a changed file has a work marker without a card link (ADR-0001
# written rule 13). SwiftLint checks the Swift markers; see Docs/ci-cd.md.
run_todo_validation() {
  local base_ref="${ALIKE_CI_BASE_REF:-origin/develop}"

  run_step "TODO check script tests" python3 tools/check_todos_test.py
  run_step "TODO card links in changed files" env ALIKE_CI_BASE_REF="$base_ref" tools/check-todos
}

# Report only (exit 0): stale, unused, or untranslated localization keys and
# unused asset catalog entries. The report goes into the run's report folder.
run_resource_hygiene_report() {
  run_step "resource hygiene script tests" python3 tools/report_resource_hygiene_test.py
  run_step "resource hygiene report" python3 tools/report_resource_hygiene.py --output-dir "$REPORT_DIR"
  tail -n 2 "$REPORT_DIR/resource-hygiene-report.log"
}

# Strict lint of the Swift files changed against the base branch (stage 3 of the
# clean-code epic). It runs before the package tests and builds, so it fails fast.
run_lint_validation() {
  local base_ref="${ALIKE_LINT_BASE:-${ALIKE_CI_BASE_REF:-origin/develop}}"

  if [[ "${ALIKE_SKIP_LINT:-0}" == "1" ]]; then
    skip_step "lint script tests" "ALIKE_SKIP_LINT=1 (emergency hotfix only)"
    skip_step "install-hooks script tests" "ALIKE_SKIP_LINT=1 (emergency hotfix only)"
    skip_step "lint changed Swift files (strict)" "ALIKE_SKIP_LINT=1 (emergency hotfix only)"
    return
  fi
  run_step "lint script tests" python3 tools/lint_test.py
  run_step "install-hooks script tests" python3 tools/install_hooks_test.py
  run_step "lint changed Swift files (strict)" \
    env ALIKE_LINT_STRICT=1 ALIKE_LINT_BASE="$base_ref" tools/lint
}

# Stage 8B of the clean-code epic: a Swift warning fails quick and full. The
# setting goes on the command line, not into the project or the manifests, so a
# plain Xcode build and the Release archive keep their own behavior.
# A command-line setting reaches every target, also remote packages. Xcode builds
# those with SWIFT_SUPPRESS_WARNINGS=YES, and swiftc rejects "-suppress-warnings"
# together with "-warnings-as-errors" (seen on lottie-spm's _LottieStub). So the
# value is picked per target from SWIFT_SUPPRESS_WARNINGS: YES only where
# warnings are not suppressed, that is, in Alike's own targets.
# The SwiftPM flag is safe because no package that runs under plain `swift`
# depends on a remote package; those that reach DesignSystem go to xcodebuild.
WARNINGS_AS_ERRORS_XCODEBUILD_ARGS=()
WARNINGS_AS_ERRORS_SWIFTPM_ARGS=()

configure_warnings_as_errors() {
  if [[ "${ALIKE_ALLOW_WARNINGS:-0}" == "1" ]]; then
    skip_step "Swift warnings as errors" "ALIKE_ALLOW_WARNINGS=1 (emergency hotfix only)"
    return
  fi
  # Single quotes: xcodebuild, not the shell, expands the $(...) references.
  # shellcheck disable=SC2016
  WARNINGS_AS_ERRORS_XCODEBUILD_ARGS=(
    'SWIFT_TREAT_WARNINGS_AS_ERRORS=$(ALIKE_WARNINGS_AS_ERRORS_WHEN_SUPPRESSED_$(SWIFT_SUPPRESS_WARNINGS:default=NO))'
    ALIKE_WARNINGS_AS_ERRORS_WHEN_SUPPRESSED_NO=YES
    ALIKE_WARNINGS_AS_ERRORS_WHEN_SUPPRESSED_YES=NO
  )
  WARNINGS_AS_ERRORS_SWIFTPM_ARGS=(-Xswiftc -warnings-as-errors)
}

write_report() {
  local status="$1"
  mkdir -p "$REPORT_ROOT"
  {
    printf '{\n'
    printf '  "mode":"%s",\n' "$MODE"
    printf '  "status":"%s",\n' "$status"
    printf '  "startedAt":"%s",\n' "$TIMESTAMP"
    printf '  "runId":"%s",\n' "$RUN_ID"
    printf '  "reportDirectory":"%s",\n' "$REPORT_DIR"
    printf '  "steps":[\n'
    if [[ -f "$REPORT_DIR/steps.tmp" ]]; then
      cat "$REPORT_DIR/steps.tmp"
      printf '\n'
    fi
    printf '  ]\n'
    printf '}\n'
  } > "$REPORT_DIR/report.json"
  cp "$REPORT_DIR/report.json" "$LATEST_REPORT"
}

all_package_paths() {
  find "$ROOT_DIR/Packages" -maxdepth 2 -name Package.swift -print \
    | sed "s#/Package.swift##" \
    | sort
}

package_slug() {
  local package_path="$1"
  printf "%s" "${package_path#$ROOT_DIR/}" | tr '/:' '--' | tr -cd '[:alnum:]_.-'
}

# Populates SWIFTPM_COMMON_ARGS instead of printing, so paths containing
# spaces survive the expansion at the call site.
SWIFTPM_COMMON_ARGS=()

set_swiftpm_common_args() {
  local package_path="$1"
  local slug
  slug="$(package_slug "$package_path")"

  SWIFTPM_COMMON_ARGS=(
    --package-path "$package_path"
    --scratch-path "$SWIFTPM_SCRATCH_ROOT/$slug"
    --cache-path "$SWIFTPM_SHARED_CACHE"
  )
}

# The transitive closure of path dependencies that reach DesignSystem, read out
# of the manifests so the list cannot drift from the graph.
resolve_xcodebuild_test_packages() {
  if [[ "$XCODEBUILD_TEST_PACKAGES_RESOLVED" == "1" ]]; then
    return
  fi

  local name
  while IFS= read -r name; do
    [[ -n "$name" ]] && XCODEBUILD_TEST_PACKAGES+=("$name")
  done < <(python3 - "$ROOT_DIR/Packages" <<'PYTHON'
import pathlib
import re
import sys

packages_root = pathlib.Path(sys.argv[1])
edges = {}
for manifest in sorted(packages_root.glob("*/Package.swift")):
    source = manifest.read_text(encoding="utf-8")
    edges[manifest.parent.name] = set(re.findall(r'\.package\(path:\s*"\.\./([A-Za-z0-9_]+)"', source))

def reaches_design_system(name, seen):
    if name in seen:
        return False
    seen.add(name)
    for dependency in edges.get(name, ()):
        if dependency == "DesignSystem" or reaches_design_system(dependency, seen):
            return True
    return False

for name in sorted(edges):
    if name == "DesignSystem" or reaches_design_system(name, set()):
        print(name)
PYTHON
  )

  XCODEBUILD_TEST_PACKAGES_RESOLVED=1
}

needs_xcodebuild_tests() {
  local name="$1"
  local candidate

  resolve_xcodebuild_test_packages
  for candidate in "${XCODEBUILD_TEST_PACKAGES[@]}"; do
    if [[ "$name" == "$candidate" ]]; then
      return 0
    fi
  done
  return 1
}

# Resolved once per run: every package that goes through xcodebuild shares it.
PACKAGE_TEST_DESTINATION=""

package_test_destination() {
  if [[ -z "$PACKAGE_TEST_DESTINATION" ]]; then
    PACKAGE_TEST_DESTINATION="$(resolve_build_destination)"
  fi
  printf '%s\n' "$PACKAGE_TEST_DESTINATION"
}

# A package whose only product is named after the package gets one generated
# scheme, "<Name>", and it carries the test targets. A package with several
# products gets a library scheme per product plus an aggregate
# "<Name>-Package" — and only the aggregate is configured for the test action,
# so "-scheme Purchases test" fails with "not currently configured for the test
# action". Prefer the aggregate whenever Xcode generated one.
package_scheme() {
  local package_path="$1"
  local name="$2"

  if xcodebuild -workspace "$package_path" -list 2>/dev/null \
    | grep -qx "        ${name}-Package"; then
    printf '%s\n' "${name}-Package"
    return
  fi

  printf '%s\n' "$name"
}

run_xcodebuild_package_step() {
  local package_path="$1"
  local action="$2"
  local name relative_path destination slug scheme

  name="$(basename "$package_path")"
  relative_path="${package_path#$ROOT_DIR/}"
  slug="$(package_slug "$package_path")"
  destination="$(package_test_destination)"
  scheme="$(package_scheme "$package_path" "$name")"

  run_step "xcodebuild $action $relative_path" \
    xcodebuild \
      -workspace "$package_path" \
      -scheme "$scheme" \
      -destination "$destination" \
      -derivedDataPath "$DERIVED_DATA_ROOT/packages/$slug" \
      ${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]+"${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]}"} \
      "$action"
}

run_package_tests() {
  local package_path
  for package_path in "$@"; do
    if needs_xcodebuild_tests "$(basename "$package_path")" || swiftpm_unsupported "$(basename "$package_path")"; then
      run_xcodebuild_package_step "$package_path" test
      continue
    fi
    set_swiftpm_common_args "$package_path"
    run_step "swift test ${package_path#$ROOT_DIR/}" swift test "${SWIFTPM_COMMON_ARGS[@]}" ${WARNINGS_AS_ERRORS_SWIFTPM_ARGS[@]+"${WARNINGS_AS_ERRORS_SWIFTPM_ARGS[@]}"}
  done
}

swiftpm_unsupported() {
  local name="$1"
  local unsupported
  for unsupported in "${SWIFTPM_UNSUPPORTED_PACKAGES[@]}"; do
    if [[ "$name" == "$unsupported" ]]; then
      return 0
    fi
  done
  return 1
}

run_package_validation() {
  local package_path relative_path
  for package_path in "$@"; do
    relative_path="${package_path#$ROOT_DIR/}"
    if swiftpm_unsupported "$(basename "$package_path")"; then
      if [[ -d "$package_path/Tests" ]]; then
        run_xcodebuild_package_step "$package_path" test
      else
        skip_step "swift test $relative_path" "not runnable under plain swift test on macOS; no Tests/ directory to route to xcodebuild"
      fi
      continue
    fi
    if needs_xcodebuild_tests "$(basename "$package_path")"; then
      if [[ -d "$package_path/Tests" ]]; then
        run_xcodebuild_package_step "$package_path" test
      else
        run_xcodebuild_package_step "$package_path" build
      fi
      continue
    fi
    set_swiftpm_common_args "$package_path"
    if [[ -d "$package_path/Tests" ]]; then
      run_step "swift test $relative_path" swift test "${SWIFTPM_COMMON_ARGS[@]}" ${WARNINGS_AS_ERRORS_SWIFTPM_ARGS[@]+"${WARNINGS_AS_ERRORS_SWIFTPM_ARGS[@]}"}
    else
      run_step "swift build $relative_path" swift build "${SWIFTPM_COMMON_ARGS[@]}" ${WARNINGS_AS_ERRORS_SWIFTPM_ARGS[@]+"${WARNINGS_AS_ERRORS_SWIFTPM_ARGS[@]}"}
    fi
  done
}

run_metadata_validation() {
  # release-check vouches for what an upload sends, so it never takes placeholders:
  # they shorten each description by about 34 characters and hide an over-limit one.
  if [[ "$MODE" == "release-check" || ( -n "${ALIKE_PRIVACY_URL:-}" && -n "${ALIKE_SUPPORT_URL:-}" ) ]]; then
    run_step "metadata bundle generate strict URLs" python3 tools/prepare_app_store_upload_bundle.py
  else
    run_step "metadata bundle generate placeholders" python3 tools/prepare_app_store_upload_bundle.py --allow-placeholder-urls
  fi
  run_step "symbolicate script tests" python3 tools/symbolicate_crash_payload_test.py
  run_step "device-smoke script tests" python3 tools/device_smoke_test.py
  run_step "metadata bundle script tests" python3 tools/prepare_app_store_upload_bundle_test.py
  run_step "iPad capture script tests" python3 tools/capture_ipad_store_screens_test.py
  run_step "altool false failure tests" ruby fastlane/lib/altool_upload_false_failure_test.rb
  run_step "creative assets uploader tests" ruby fastlane/lib/app_store_creative_assets_test.rb
  run_step "IAP price and win-back tests" ruby tools/app_store_iap_metadata_test.rb
  run_step "creative assets copy tests" python3 tools/generate_app_store_creative_assets_test.py
}

resolve_build_destination() {
  if [[ -n "$BUILD_DESTINATION" ]]; then
    printf '%s\n' "$BUILD_DESTINATION"
    return
  fi

  local device_id
  # The build of a beta runtime ends in a lowercase letter, for example 24A5264n.
  device_id="$(xcrun simctl list -j | python3 -c '
import json
import re
import sys

payload = json.load(sys.stdin)
finals = {
    runtime["identifier"] for runtime in payload.get("runtimes", [])
    if not runtime.get("buildversion", "")[-1:].islower()
}
candidates = []
for runtime, devices in payload.get("devices", {}).items():
    version = tuple(int(part) for part in re.findall(r"\d+", runtime))
    for device in devices:
        if device.get("isAvailable") and device.get("name", "").startswith("iPhone"):
            candidates.append((runtime in finals, version, device.get("name", ""), device.get("udid", "")))

if candidates:
    print(max(candidates)[3])
')"

  if [[ -z "$device_id" ]]; then
    printf 'No available iPhone simulator was found. Set ALIKE_BUILD_DESTINATION explicitly.\n' >&2
    return 1
  fi

  printf 'id=%s\n' "$device_id"
}

run_app_build() {
  if [[ "${ALIKE_SKIP_APP_BUILD:-0}" == "1" ]]; then
    skip_step "xcodebuild ${APP_SCHEME} build" "ALIKE_SKIP_APP_BUILD=1"
    return
  fi

  local build_destination
  build_destination="$(resolve_build_destination)"

  run_step "xcodebuild ${APP_SCHEME} build" \
    xcodebuild \
      -project "$PROJECT_PATH" \
      -scheme "$APP_SCHEME" \
      -configuration Release \
      -destination "$build_destination" \
      -derivedDataPath "$DERIVED_DATA_ROOT/app" \
      ${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]+"${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]}"} \
      build
}

run_app_flag_validation() {
  if [[ "${ALIKE_SKIP_APP_BUILD:-0}" == "1" ]]; then
    skip_step "$RELEASE_FLAG_STEP" "ALIKE_SKIP_APP_BUILD=1"
    return
  fi
  run_release_flag_validation --app "$DERIVED_DATA_ROOT/app/Build/Products/Release-iphonesimulator/Alike.app"
}

# Tests in the app target: no package suite reaches them, and a compile gate does
# not run them. The build above uses the Release configuration and the
# test action uses Debug, so this step compiles the app again. Parallel testing is
# off, because it clones the simulator.
run_app_tests() {
  if [[ "${ALIKE_SKIP_APP_BUILD:-0}" == "1" ]]; then
    skip_step "xcodebuild ${APP_SCHEME} test AlikeTests" "ALIKE_SKIP_APP_BUILD=1"
    return
  fi

  local test_destination
  test_destination="$(resolve_build_destination)"

  run_step "xcodebuild ${APP_SCHEME} test AlikeTests" \
    xcodebuild \
      -project "$PROJECT_PATH" \
      -scheme "$APP_SCHEME" \
      -destination "$test_destination" \
      -derivedDataPath "$DERIVED_DATA_ROOT/app" \
      -jobs 6 \
      -parallel-testing-enabled NO \
      -only-testing:AlikeTests \
      ${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]+"${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]}"} \
      test
}

# The UI tests are Swift Testing tests that use XCUIAutomation. Xcode supports that
# since 27.3; an older Xcode fails with errors that do not name the cause.
UI_TESTS_MIN_XCODE="27.3"

require_ui_test_xcode() {
  local version
  version="$(xcodebuild -version | awk '/^Xcode /{print $2}')"
  if [[ -z "$version" || "$(printf '%s\n' "$UI_TESTS_MIN_XCODE" "$version" | sort -V | head -n 1)" != "$UI_TESTS_MIN_XCODE" ]]; then
    printf 'AlikeUITests need Xcode %s or later, and the selected Xcode is %s.\n' "$UI_TESTS_MIN_XCODE" "${version:-unknown}" >&2
    printf 'Install it, or set DEVELOPER_DIR=/Applications/<Xcode>.app/Contents/Developer.\n' >&2
    return 1
  fi
}

# Swift Testing has no addUIInterruptionMonitor, so nothing can answer the photo
# access prompt during a test: access is granted before the run. simctl needs a booted
# simulator. A simulator that this function boots is shut down when the script ends.
UI_TESTS_BOOTED_SIMULATOR=""

shutdown_ui_test_simulator() {
  if [[ -n "$UI_TESTS_BOOTED_SIMULATOR" ]]; then
    xcrun simctl shutdown "$UI_TESTS_BOOTED_SIMULATOR" || true
  fi
}

ui_test_udid() {
  local destination udid
  destination="$(resolve_build_destination)" || return 1
  udid="$(printf '%s' "$destination" | sed -nE 's/^(.*,)?id=([^,]+).*$/\2/p')"
  if [[ -z "$udid" ]]; then
    printf 'The UI tests need a simulator UDID. Set ALIKE_BUILD_DESTINATION=id=<udid>.\n' >&2
    return 1
  fi
  printf '%s\n' "$udid"
}

prepare_ui_test_simulator() {
  local udid="$1"
  if ! xcrun simctl list devices booted | grep -qF "($udid)"; then
    UI_TESTS_BOOTED_SIMULATOR="$udid"
    trap shutdown_ui_test_simulator EXIT
  fi
  run_step "boot UI test simulator" xcrun simctl bootstatus "$udid" -b
  run_step "grant photo access" xcrun simctl privacy "$udid" grant photos com.alike.app
}

run_ui_tests() {
  local udid
  udid="$(ui_test_udid)"
  prepare_ui_test_simulator "$udid"
  run_step "xcodebuild ${APP_SCHEME} test AlikeUITests" \
    ui_test_xcodebuild "id=$udid" test "AlikeUITests${ALIKE_UI_TESTS_ONLY:+/$ALIKE_UI_TESTS_ONLY}"
  run_step "check that at least 1 UI test passed" require_passed_tests "$UI_TESTS_RESULT_BUNDLE"
}

# The UI smoke test of full mode: Welcome with the first scan, every tab with groups,
# and a cleanup. All use the fake library. Keep it near 1 minute; ui mode runs the rest.
UI_SMOKE_TESTS=(
  "AlikeUITests/UITests/FirstLaunchTests/welcomePagesLeadToTheFirstScan()"
  "AlikeUITests/UITests/DeviceSmoke/opensEveryTab()"
  "AlikeUITests/UITests/CleanupTests/movedPhotosLeaveTheScreen()"
)

# Stops full mode at the start, not after the package tests. The checks are not steps,
# so without write_report latest.json keeps the previous result.
require_ui_smoke_setup() {
  [[ "${ALIKE_SKIP_APP_BUILD:-0}" == "1" ]] && return
  if ! require_ui_test_xcode || ! ui_test_udid > /dev/null; then
    write_report "failed"
    exit 1
  fi
}

run_ui_smoke() {
  if [[ "${ALIKE_SKIP_APP_BUILD:-0}" == "1" ]]; then
    skip_step "xcodebuild ${APP_SCHEME} test UI smoke" "ALIKE_SKIP_APP_BUILD=1"
    return
  fi

  local udid
  udid="$(ui_test_udid)"
  prepare_ui_test_simulator "$udid"
  run_step "xcodebuild ${APP_SCHEME} test UI smoke" ui_test_xcodebuild "id=$udid" test "${UI_SMOKE_TESTS[@]}"
  # A renamed test is not selected, and xcodebuild still succeeds.
  run_step "check that every UI smoke test passed" \
    require_passed_tests "$UI_TESTS_RESULT_BUNDLE" "${#UI_SMOKE_TESTS[@]}"
}

UI_TESTS_RESULT_BUNDLE="$REPORT_DIR/AlikeUITests.xcresult"

# xcodebuild stops when the result bundle exists, so a second attempt of run_step
# needs a clean path. `build-for-testing` writes a bundle too, without tests in it.
ui_test_xcodebuild() {
  local destination="$1"
  local action="$2"
  shift 2

  rm -rf "$UI_TESTS_RESULT_BUNDLE"
  xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$APP_SCHEME" \
    -destination "$destination" \
    -derivedDataPath "$DERIVED_DATA_ROOT/app" \
    -resultBundlePath "$UI_TESTS_RESULT_BUNDLE" \
    -jobs 6 \
    -parallel-testing-enabled NO \
    "${@/#/-only-testing:}" \
    ${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]+"${WARNINGS_AS_ERRORS_XCODEBUILD_ARGS[@]}"} \
    "$action"
}

# xcodebuild reports success and exit code 0 when -only-testing selects no test (Xcode 27.3).
require_passed_tests() {
  local minimum="${2:-1}"
  local summary
  summary="$(xcrun xcresulttool get test-results summary --path "$1" --compact)" || return 1
  printf '%s' "$summary" | python3 -c '
import json, sys

minimum = int(sys.argv[1])
summary = json.load(sys.stdin)
passed, skipped, failed = (summary.get(key, 0) for key in ("passedTests", "skippedTests", "failedTests"))
print(f"Tests: {passed} passed, {failed} failed, {skipped} skipped.", flush=True)
if passed == 0:
    sys.exit("No test passed. Check that the suite in -only-testing exists.")
if passed < minimum:
    sys.exit(f"Expected {minimum} passed tests. Check the names in -only-testing.")
' "$minimum"
}

# The parent suite is part of the path: AlikeUITests/DeviceSmoke selects nothing.
DEVICE_SMOKE_SUITE="AlikeUITests/UITests/DeviceSmoke"
DEVICE_SMOKE_TESTS=(
  "opensEveryTab()"
  "swipeSelectsAPhotoAndKeepsIt()"
)

require_no_running_tests() {
  local running status=0
  running="$(pgrep -fl 'xcodebuild( .*)? (test|test-without-building)( |$)')" || status=$?
  if [[ "$status" -gt 1 ]]; then
    printf 'pgrep could not list the processes, so running tests are unknown. In a sandbox, run this script outside it.\n' >&2
    return 1
  fi
  if [[ -n "$running" ]]; then
    printf 'Other tests are running. Wait until they end, then run this again:\n%s\n' "$running" >&2
    return 1
  fi
}

# Prints the UDID. The repository is public, so it holds no default UDID.
resolve_smoke_device() {
  if [[ -n "${ALIKE_DEVICE_UDID:-}" ]]; then
    printf '%s\n' "$ALIKE_DEVICE_UDID"
    return
  fi

  local devices="$REPORT_DIR/devices.json"
  if ! xcrun devicectl list devices --json-output "$devices" > "$REPORT_DIR/devices.log" 2>&1; then
    printf 'devicectl could not list the devices. Log: %s\n' "$REPORT_DIR/devices.log" >&2
    return 1
  fi
  python3 - "$devices" <<'PYTHON'
import json, sys

with open(sys.argv[1]) as file:
    devices = json.load(file)["result"]["devices"]
phones = [
    device for device in devices
    if device["hardwareProperties"].get("reality") == "physical"
    and device["hardwareProperties"].get("deviceType") == "iPhone"
    and device["connectionProperties"].get("pairingState") == "paired"
]
if len(phones) != 1:
    for phone in phones:
        name = phone["deviceProperties"].get("name")
        print(f"{phone['hardwareProperties']['udid']}  {name}", file=sys.stderr)
    sys.exit(f"device-smoke needs one paired iPhone and found {len(phones)}. "
             "Connect and pair one, or set ALIKE_DEVICE_UDID.")
print(phones[0]["hardwareProperties"]["udid"])
PYTHON
}

# Returns 0 when the iPhone is unlocked, 2 when it is locked, and 1 when it does not answer.
smoke_device_state() {
  local state="$REPORT_DIR/lock-state.json"
  xcrun devicectl device info lockState --device "$1" --timeout 30 --json-output "$state" \
    > "$REPORT_DIR/lock-state.log" 2>&1 || return 1
  python3 - "$state" <<'PYTHON' 2>> "$REPORT_DIR/lock-state.log"
import json, sys

with open(sys.argv[1]) as file:
    locked = json.load(file)["result"]["passcodeRequired"]
sys.exit(2 if locked else 0)
PYTHON
}

# Stops when the iPhone is not connected, or is still locked after $2 seconds.
require_unlocked_device() {
  local udid="$1"
  local deadline=$((SECONDS + $2))
  local state told=0

  while true; do
    state=0
    smoke_device_state "$udid" || state=$?
    case "$state" in
      0) return 0 ;;
      2) ;;
      *)
        printf 'The iPhone %s does not answer. Connect it with a cable, unlock it, and trust this Mac.\n' "$udid" >&2
        printf 'Log: %s\n' "$REPORT_DIR/lock-state.log" >&2
        return 1
        ;;
    esac
    if (( SECONDS >= deadline )); then
      printf 'The iPhone %s is locked. Unlock it, keep the screen on, and run this again.\n' "$udid" >&2
      return 1
    fi
    if (( told == 0 )); then
      printf 'The iPhone is locked. Unlock it now.\n'
      told=1
    fi
    sleep 2
  done
}

# The checks above are not steps, so without this latest.json keeps the previous result.
stop_device_smoke() {
  write_report "failed"
  exit 1
}

# The build is a step of its own, because the iPhone can lock itself during it.
# Each test has its own xcodebuild run. The launch on an iPhone is slow, and with a screen recording
# a test that is not the first of a run fails after about 30 s (Docs/testing/ui-tests.md).
run_device_smoke() {
  local udid destination name
  require_no_running_tests || stop_device_smoke
  udid="$(resolve_smoke_device)" || stop_device_smoke
  destination="platform=iOS,id=$udid"
  require_unlocked_device "$udid" 0 || stop_device_smoke

  run_step "build DeviceSmoke" ui_test_xcodebuild "$destination" build-for-testing "$DEVICE_SMOKE_SUITE"
  for name in "${DEVICE_SMOKE_TESTS[@]}"; do
    require_unlocked_device "$udid" "${ALIKE_DEVICE_UNLOCK_TIMEOUT:-60}" || stop_device_smoke
    run_step "test DeviceSmoke $name" \
      ui_test_xcodebuild "$destination" test-without-building "$DEVICE_SMOKE_SUITE/$name"
    run_step "check that $name passed" require_passed_tests "$UI_TESTS_RESULT_BUNDLE"
  done
}

run_release_archive() {
  if [[ "${ALIKE_SKIP_ARCHIVE:-0}" == "1" ]]; then
    skip_step "xcodebuild ${RELEASE_SCHEME} archive" "ALIKE_SKIP_ARCHIVE=1 is not valid for release-check"
    write_report "failed"
    printf "release-check requires archive validation; unset ALIKE_SKIP_ARCHIVE or use a clearly named non-release dry-run mode.\n" >&2
    exit 65
  fi

  local provisioning_args=()
  if [[ "${ALIKE_XCODE_ALLOW_PROVISIONING_UPDATES:-0}" == "1" ]]; then
    provisioning_args=(-allowProvisioningUpdates)
    local auth_key_path="${ALIKE_XCODE_AUTHENTICATION_KEY_PATH:-${APP_STORE_CONNECT_API_KEY_PATH:-}}"
    local auth_key_id="${ALIKE_XCODE_AUTHENTICATION_KEY_ID:-${APP_STORE_CONNECT_KEY_ID:-}}"
    local auth_key_issuer_id="${ALIKE_XCODE_AUTHENTICATION_KEY_ISSUER_ID:-${APP_STORE_CONNECT_ISSUER_ID:-}}"

    if [[ "$auth_key_path" == "~/"* ]]; then
      auth_key_path="$HOME/${auth_key_path#"~/"}"
    fi

    if [[ -n "$auth_key_path" && -n "$auth_key_id" && -n "$auth_key_issuer_id" ]]; then
      provisioning_args+=(
        -authenticationKeyPath "$auth_key_path"
        -authenticationKeyID "$auth_key_id"
        -authenticationKeyIssuerID "$auth_key_issuer_id"
      )
    fi
  fi

  if [[ "${#provisioning_args[@]}" -gt 0 ]]; then
    run_step "xcodebuild ${RELEASE_SCHEME} archive" \
      xcodebuild \
        "${provisioning_args[@]}" \
        -project "$PROJECT_PATH" \
        -scheme "$RELEASE_SCHEME" \
        -configuration Release \
        -destination "generic/platform=iOS" \
        -derivedDataPath "$DERIVED_DATA_ROOT/release" \
        -archivePath "$RELEASE_ARCHIVE_PATH" \
        archive
  else
    run_step "xcodebuild ${RELEASE_SCHEME} archive" \
      xcodebuild \
        -project "$PROJECT_PATH" \
        -scheme "$RELEASE_SCHEME" \
        -configuration Release \
        -destination "generic/platform=iOS" \
        -derivedDataPath "$DERIVED_DATA_ROOT/release" \
        -archivePath "$RELEASE_ARCHIVE_PATH" \
        archive
  fi
}

write_release_export_options() {
  local upload_symbols="false"
  if [[ "${ALIKE_UPLOAD_SYMBOLS:-1}" != "0" ]]; then
    upload_symbols="true"
  fi

  cat > "$RELEASE_EXPORT_OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>destination</key>
  <string>export</string>
  <key>method</key>
  <string>app-store-connect</string>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
  <key>uploadSymbols</key>
  <$upload_symbols/>
</dict>
</plist>
PLIST
}

# App Store Connect keeps no dSYM for a build that was exported without symbols,
# and Xcode Organizer can only symbolicate a crash when a matching archive or
# dSYM is on disk. The archive and the IPA live under build/reports/, which gets
# pruned, so releases 1.2.0 and 1.3.0 became permanently unsymbolicatable. Copy
# both into the folder Organizer actually scans — Organizer enumerates
# .xcarchive bundles and ignores the loose .ipa, which is kept because it is the
# exact binary tools/upload-build uploads. Never fail a release over a copy.
preserve_release_artifact() {
  local source="$1"
  local destination="$2"

  if [[ ! -e "$source" ]]; then
    printf "No artifact at %s, nothing to preserve.\n" "$source"
    return 0
  fi

  if [[ -e "$destination" ]]; then
    printf "Already preserved: %s\n" "$destination"
    return 0
  fi

  if cp -R "$source" "$destination"; then
    printf "Preserved: %s\n" "$destination"
  else
    printf "Could not copy %s to %s.\n" "$source" "$destination" >&2
  fi

  return 0
}

preserve_release_artifacts() {
  local dated_dir base_name

  if [[ "${ALIKE_PRESERVE_ARCHIVE:-1}" == "0" ]]; then
    printf "\n==> preserve release artifacts\nSkipped: ALIKE_PRESERVE_ARCHIVE=0\n"
    return 0
  fi

  dated_dir="$XCODE_ARCHIVES_ROOT/$(date +%Y-%m-%d)"
  base_name="Alike $RELEASE_VERSION ($RELEASE_BUILD)"

  printf "\n==> preserve release artifacts\n"

  if ! mkdir -p "$dated_dir"; then
    printf "Could not create %s, nothing preserved.\n" "$dated_dir" >&2
    return 0
  fi

  preserve_release_artifact "$RELEASE_ARCHIVE_PATH" "$dated_dir/$base_name.xcarchive"
  preserve_release_artifact "$RELEASE_EXPORT_PATH/Alike.ipa" "$dated_dir/$base_name.ipa"

  return 0
}

run_release_export() {
  write_release_export_options
  local provisioning_args=()
  if [[ "${ALIKE_XCODE_ALLOW_PROVISIONING_UPDATES:-0}" == "1" ]]; then
    provisioning_args=(-allowProvisioningUpdates)
    local auth_key_path="${ALIKE_XCODE_AUTHENTICATION_KEY_PATH:-${APP_STORE_CONNECT_API_KEY_PATH:-}}"
    local auth_key_id="${ALIKE_XCODE_AUTHENTICATION_KEY_ID:-${APP_STORE_CONNECT_KEY_ID:-}}"
    local auth_key_issuer_id="${ALIKE_XCODE_AUTHENTICATION_KEY_ISSUER_ID:-${APP_STORE_CONNECT_ISSUER_ID:-}}"

    if [[ "$auth_key_path" == "~/"* ]]; then
      auth_key_path="$HOME/${auth_key_path#"~/"}"
    fi

    if [[ -n "$auth_key_path" && -n "$auth_key_id" && -n "$auth_key_issuer_id" ]]; then
      provisioning_args+=(
        -authenticationKeyPath "$auth_key_path"
        -authenticationKeyID "$auth_key_id"
        -authenticationKeyIssuerID "$auth_key_issuer_id"
      )
    fi
  fi

  if [[ "${#provisioning_args[@]}" -gt 0 ]]; then
    run_step "xcodebuild ${RELEASE_SCHEME} export" \
      xcodebuild \
        "${provisioning_args[@]}" \
        -exportArchive \
        -archivePath "$RELEASE_ARCHIVE_PATH" \
        -exportPath "$RELEASE_EXPORT_PATH" \
        -exportOptionsPlist "$RELEASE_EXPORT_OPTIONS"
  else
    run_step "xcodebuild ${RELEASE_SCHEME} export" \
      xcodebuild \
        -exportArchive \
        -archivePath "$RELEASE_ARCHIVE_PATH" \
        -exportPath "$RELEASE_EXPORT_PATH" \
        -exportOptionsPlist "$RELEASE_EXPORT_OPTIONS"
  fi
}

# Each DEBUG-only switch reads its launch argument only under `#if DEBUG`, so the
# literal is in a Release app only when that guard is gone and the feature could
# reach users before its date: `-ShowLifetimeOption`
# (PaywallFeatureFlags.showsLifetimeOption, Experiment B, 16.01.2027) and
# `-ShowTab1NextStep` (ScannerFeatureFlags.showsNextStepCard, the release after
# 16.01.2027). An override variable set to 1 lets that one switch ship; the others
# are still scanned. The launch arguments of the fake library have no override.
# release-check scans the archive and the IPA that tools/upload-build sends, and full
# scans the app of its compile gate. The arguments name what to scan.
RELEASE_FLAG_STEP="no DEBUG-only switches in the Release app"

run_release_flag_validation() {
  run_step "release flag check script tests" python3 tools/check_release_binary_flags_test.py

  local allowed=()
  if [[ "${ALIKE_ALLOW_LIFETIME_OPTION:-0}" == "1" ]]; then
    allowed+=(--allow lifetime)
  fi
  if [[ "${ALIKE_ALLOW_TAB1_NEXT_STEP:-0}" == "1" ]]; then
    allowed+=(--allow tab1-next-step)
  fi
  run_step "$RELEASE_FLAG_STEP" \
    python3 tools/check_release_binary_flags.py "$@" ${allowed[@]+"${allowed[@]}"}
}

parse_release_args() {
  RELEASE_VERSION=""
  RELEASE_BUILD=""
  shift
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --version)
        RELEASE_VERSION="${2:-}"
        shift 2
        ;;
      --build)
        RELEASE_BUILD="${2:-}"
        shift 2
        ;;
      *)
        printf "Unknown release-check argument: %s\n" "$1" >&2
        fail_usage
        ;;
    esac
  done

  if [[ -z "$RELEASE_VERSION" || -z "$RELEASE_BUILD" ]]; then
    printf "release-check requires --version X.Y.Z --build N\n" >&2
    fail_usage
  fi
}

main() {
  [[ -n "$MODE" ]] || fail_usage
  # Help needs no build directories, so it answers before any are created.
  case "$MODE" in
    -h|--help|help)
      usage
      exit 0
      ;;
  esac
  mkdir -p "$REPORT_DIR"
  mkdir -p "$SWIFTPM_SHARED_CACHE" "$SWIFTPM_SCRATCH_ROOT"
  cd "$ROOT_DIR"
  ensure_developer_dir

  case "$MODE" in
    quick)
      run_whitespace_validation
      run_no_xctest_validation
      run_package_graph_validation
      run_lint_validation
      run_todo_validation
      configure_warnings_as_errors
      run_package_tests "${QUICK_PACKAGES[@]}"
      run_metadata_validation
      ;;
    full)
      require_ui_smoke_setup
      run_whitespace_validation
      run_no_xctest_validation
      run_package_graph_validation
      run_lint_validation
      run_todo_validation
      run_resource_hygiene_report
      configure_warnings_as_errors
      packages=()
      while IFS= read -r package_path; do
        packages+=("$package_path")
      done < <(all_package_paths)
      run_package_validation "${packages[@]}"
      run_metadata_validation
      run_app_build
      run_app_flag_validation
      run_app_tests
      run_ui_smoke
      ;;
    ui)
      require_ui_test_xcode
      configure_warnings_as_errors
      run_ui_tests
      ;;
    device-smoke)
      require_ui_test_xcode
      configure_warnings_as_errors
      run_device_smoke
      ;;
    release-check)
      parse_release_args "$@"
      run_step "version build check" \
        Skills/GitFlow/ios-git-flow/scripts/bump-ios-version.sh \
          --version "$RELEASE_VERSION" \
          --build "$RELEASE_BUILD" \
          --project Alike/Alike.xcodeproj/project.pbxproj \
          --check
      run_metadata_validation
      run_release_archive
      run_release_export
      run_release_flag_validation --archive "$RELEASE_ARCHIVE_PATH" --ipa "$RELEASE_EXPORT_PATH/Alike.ipa"
      preserve_release_artifacts
      ;;
    *)
      printf "Unknown mode: %s\n" "$MODE" >&2
      fail_usage
      ;;
  esac

  write_report "passed"
  printf "\nLocal CI passed. Report: %s\n" "$REPORT_DIR/report.json"
}

# The script tests source this file to run one function.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
