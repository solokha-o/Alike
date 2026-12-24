#!/usr/bin/env python3
"""Tests for tools/device-smoke and `tools/local_ci.sh ui` that need no device.

Each test runs the real script with stub `xcrun`, `xcodebuild`, and `pgrep` first
in PATH. The stubs read their answers from files and record the xcodebuild calls.

Run:
  python3 tools/device_smoke_test.py
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PHONE = "00000000-000000000000000A"

XCRUN = """#!/usr/bin/env python3
import os, sys
from pathlib import Path

stub = Path(os.environ["STUB_DIR"])
args = sys.argv[1:]
if args[0] == "xcresulttool":
    print((stub / "summary.json").read_text())
    sys.exit(0)
if args[0] == "simctl":
    if args == ["simctl", "list", "-j"]:
        print((stub / "simulators.json").read_text())
    sys.exit(0)
output = Path(args[args.index("--json-output") + 1])
if args[:3] == ["devicectl", "list", "devices"]:
    output.write_text((stub / "devices.json").read_text())
elif args[:4] == ["devicectl", "device", "info", "lockState"]:
    # One answer for each call; the last one repeats.
    states = (stub / "lock").read_text().split()
    if len(states) > 1:
        (stub / "lock").write_text(" ".join(states[1:]))
    if states[0] == "offline":
        sys.exit("ERROR: The specified device was not found.")
    locked = "true" if states[0] == "locked" else "false"
    output.write_text('{"result": {"passcodeRequired": %s}}' % locked)
else:
    sys.exit(f"unexpected xcrun call: {args}")
"""

XCODEBUILD = """#!/bin/sh
if [ "$1" = "-version" ]; then
  echo "Xcode $(cat "$STUB_DIR/xcode-version")"
  exit 0
fi
echo "$@" >> "$STUB_DIR/calls"
"""

PGREP = """#!/bin/sh
cat "$STUB_DIR/running"
exit "$(cat "$STUB_DIR/pgrep-exit")"
"""


def device(udid: str, reality: str = "physical", kind: str = "iPhone") -> dict:
    return {
        "hardwareProperties": {"udid": udid, "reality": reality, "deviceType": kind},
        "connectionProperties": {"pairingState": "paired"},
        "deviceProperties": {"name": f"Test {kind}"},
    }


class StubbedScriptTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)
        self.bin = self.dir / "bin"
        self.bin.mkdir()
        for name, text in (("xcrun", XCRUN), ("xcodebuild", XCODEBUILD), ("pgrep", PGREP)):
            stub = self.bin / name
            stub.write_text(text)
            stub.chmod(0o755)
        self.stub("xcode-version", "27.3")
        self.stub("running", "")
        self.stub("pgrep-exit", "1")
        self.stub("lock", "unlocked")
        self.stub_devices(device(PHONE), device("watch", kind="appleWatch"), device("sim", reality="simulated"))
        self.stub_summary(passed=1)

    def stub(self, name: str, text: str) -> None:
        (self.dir / name).write_text(text)

    def stub_devices(self, *devices: dict) -> None:
        self.stub("devices.json", json.dumps({"result": {"devices": devices}}))

    def stub_summary(self, passed: int, skipped: int = 0) -> None:
        self.stub("summary.json", json.dumps({"passedTests": passed, "skippedTests": skipped, "failedTests": 0}))

    def run_smoke(self, **extra: str) -> subprocess.CompletedProcess[str]:
        return self.run_script("tools/device-smoke", **extra)

    def run_script(self, *command: str, **extra: str) -> subprocess.CompletedProcess[str]:
        env = {key: value for key, value in os.environ.items() if not key.startswith("ALIKE_")}
        env.update(
            PATH=f"{self.bin}:{env['PATH']}",
            STUB_DIR=str(self.dir),
            ALIKE_BUILD_ROOT=str(self.dir / "builds"),
            ALIKE_LOCAL_CI_REPORT_ROOT=str(self.dir / "reports"),
            ALIKE_DEVICE_UNLOCK_TIMEOUT="0",
        )
        env.update(extra)
        return subprocess.run([str(ROOT / command[0]), *command[1:]], cwd=ROOT, env=env, capture_output=True, text=True, timeout=60)

    def calls(self) -> list[str]:
        path = self.dir / "calls"
        return path.read_text().splitlines() if path.exists() else []

    def assert_stops_before_build(self, message: str, **extra: str) -> None:
        result = self.run_smoke(**extra)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(message, result.stderr)
        self.assertEqual(self.calls(), [])

    def assert_failed_report(self) -> None:
        self.assertEqual(json.loads((self.dir / "reports/latest.json").read_text())["status"], "failed")


class DeviceSmokeTests(StubbedScriptTests):
    def test_builds_once_then_runs_each_smoke_test_alone_on_the_paired_iphone(self) -> None:
        """The names come from the suite, so a test that the script does not list fails this."""
        source = (ROOT / "Alike/AlikeUITests/DeviceSmoke.swift").read_text()
        suite = "AlikeUITests/UITests/DeviceSmoke"
        tests = [f"{suite}/{name}()" for name in re.findall(r"@Test func (\w+)\(\)", source)]
        self.assertEqual(len(tests), source.count("@Test"))
        result = self.run_smoke()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        calls = self.calls()
        self.assertEqual(
            [call.split()[-1] for call in calls], ["build-for-testing"] + ["test-without-building"] * len(tests)
        )
        self.assertEqual([re.findall(r"-only-testing:(\S+)", call) for call in calls], [[name] for name in [suite, *tests]])
        for call in calls:
            self.assertIn(f"-destination platform=iOS,id={PHONE} ", call)
            self.assertIn(f"-derivedDataPath {self.dir}/builds/", call)
            self.assertIn(f"-resultBundlePath {self.dir}/reports/", call)
        report = json.loads((self.dir / "reports/latest.json").read_text())
        self.assertEqual((report["mode"], report["status"]), ("device-smoke", "passed"))

    def test_udid_variable_replaces_the_search(self) -> None:
        self.stub_devices()
        result = self.run_smoke(ALIKE_DEVICE_UDID="other-phone")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("id=other-phone ", self.calls()[0])

    def test_no_test_run_fails(self) -> None:
        for skipped in (0, 1):
            with self.subTest(skipped=skipped):
                self.stub_summary(passed=0, skipped=skipped)
                result = self.run_smoke()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("[fail] check that opensEveryTab() passed", result.stdout)
                log = next((self.dir / "reports").glob("*/check-that-openseverytab-passed.log"))
                self.assertIn("No test passed", log.read_text())

    def test_old_xcode_stops(self) -> None:
        self.stub("xcode-version", "27.2")
        self.assert_stops_before_build("need Xcode 27.3 or later, and the selected Xcode is 27.2")

    def test_running_tests_stop_the_script(self) -> None:
        self.stub("running", "123 xcodebuild -scheme Alike test\n")
        self.stub("pgrep-exit", "0")
        self.assert_stops_before_build("123 xcodebuild -scheme Alike test")
        self.assert_failed_report()

    def test_unknown_process_list_stops_the_script(self) -> None:
        self.stub("pgrep-exit", "3")
        self.assert_stops_before_build("pgrep could not list the processes")

    def test_no_iphone_stops(self) -> None:
        self.stub_devices(device("sim", reality="simulated"))
        self.assert_stops_before_build("found 0")
        self.assert_failed_report()

    def test_two_iphones_stop_and_are_listed(self) -> None:
        self.stub_devices(device(PHONE), device("second-phone"))
        self.assert_stops_before_build("second-phone  Test iPhone")

    def test_unreachable_iphone_stops(self) -> None:
        self.stub("lock", "offline")
        self.assert_stops_before_build("does not answer")

    def test_locked_iphone_stops(self) -> None:
        self.stub("lock", "locked")
        self.assert_stops_before_build("is locked")
        self.assert_failed_report()

    def test_iphone_that_locks_during_the_build_stops_before_the_tests(self) -> None:
        self.stub("lock", "unlocked locked")
        result = self.run_smoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("is locked", result.stderr)
        self.assertEqual([call.split()[-1] for call in self.calls()], ["build-for-testing"])
        self.assert_failed_report()

    def test_iphone_that_locks_after_the_first_test_stops(self) -> None:
        self.stub("lock", "unlocked unlocked locked")
        result = self.run_smoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual([call.split()[-1] for call in self.calls()], ["build-for-testing", "test-without-building"])
        self.assert_failed_report()

    def test_waits_for_the_unlock_after_the_build(self) -> None:
        self.stub("lock", "unlocked locked unlocked")
        result = self.run_smoke(ALIKE_DEVICE_UNLOCK_TIMEOUT="20")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Unlock it now", result.stdout)


class SimulatorUITests(StubbedScriptTests):
    def stub_simulators(self, **builds: str) -> None:
        """One iPhone for each runtime, for example iOS_27_3="24C64"."""
        self.stub("simulators.json", json.dumps({
            "runtimes": [{"identifier": name, "buildversion": build} for name, build in builds.items()],
            "devices": {
                name: [{"isAvailable": True, "name": "iPhone 17", "udid": f"udid-{name}"}] for name in builds
            },
        }))

    def test_a_beta_runtime_is_used_only_without_another(self) -> None:
        for builds, expected in (
            ({"iOS_27_3": "24C64", "iOS_27_4": "24D5034e"}, "iOS_27_3"),
            ({"iOS_27_3": "24C64", "iOS_27_4": "24D60"}, "iOS_27_4"),
            ({"iOS_27_4": "24D5034e"}, "iOS_27_4"),
        ):
            with self.subTest(builds=builds):
                self.stub_simulators(**builds)
                result = self.run_script("tools/local_ci.sh", "ui")
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(f"-destination id=udid-{expected} ", self.calls()[-1])

    def test_full_stops_at_the_start_without_a_simulator_udid(self) -> None:
        destination = "platform=iOS Simulator,name=iPhone 17"
        result = self.run_script("tools/local_ci.sh", "full", ALIKE_BUILD_DESTINATION=destination)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("need a simulator UDID", result.stderr)
        self.assertNotIn("==>", result.stdout)
        self.assert_failed_report()

    def test_the_smoke_step_of_full_needs_every_test_to_pass(self) -> None:
        # The whole full mode would run these tests again, so only its last step runs here.
        script = 'source tools/local_ci.sh full; mkdir -p "$REPORT_DIR"; run_ui_smoke'
        for passed, expected in ((3, 0), (2, 1)):
            with self.subTest(passed=passed):
                self.stub_summary(passed=passed)
                result = self.run_script("/bin/bash", "-c", script, ALIKE_BUILD_DESTINATION="id=sim")
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
                self.assertEqual(self.calls()[-1].count("-only-testing:AlikeUITests/UITests/"), 3)


if __name__ == "__main__":
    unittest.main()
