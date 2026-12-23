#!/usr/bin/env python3
"""Regression tests for tools/check_release_binary_flags.py.

Run:
  python3 tools/check_release_binary_flags_test.py
"""
from __future__ import annotations

import contextlib
import importlib
import io
import pathlib
import re
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
check = importlib.import_module("check_release_binary_flags")

MARKER = b"-ShowLifetimeOption"
TAB1_MARKER = b"-ShowTab1NextStep"
FAKE_MARKER = b"AlikeFake"
CLEAN_BINARY = b"\xcf\xfa\xed\xfe" + b"\0" * 64 + b"PaywallFeatureFlags" + b"\0" * 64
FLAGGED_BINARY = CLEAN_BINARY + MARKER + b"\0"
TAB1_BINARY = CLEAN_BINARY + TAB1_MARKER + b"\0"
BOTH_BINARY = CLEAN_BINARY + MARKER + b"\0" + TAB1_MARKER + b"\0"
FAKE_BINARY = CLEAN_BINARY + b"AlikeFakeLibrary\0"


def make_archive(root: pathlib.Path, files: dict[str, bytes]) -> pathlib.Path:
    archive = root / "Alike.xcarchive"
    app = archive / "Products" / "Applications" / "Alike.app"
    app.mkdir(parents=True)
    for name, data in files.items():
        path = app / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    return archive


def make_ipa(root: pathlib.Path, files: dict[str, bytes]) -> pathlib.Path:
    ipa = root / "Alike.ipa"
    with zipfile.ZipFile(ipa, "w") as bundle:
        for name, data in files.items():
            bundle.writestr(f"Payload/Alike.app/{name}", data)
    return ipa


def run(*argv: str) -> tuple[int, str]:
    output = io.StringIO()
    with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
        code = check.main(list(argv))
    return code, output.getvalue()


class StreamTests(unittest.TestCase):
    def test_marker_across_a_chunk_border_is_found(self) -> None:
        original = check.CHUNK_SIZE
        check.CHUNK_SIZE = 16
        try:
            for offset in range(len(MARKER) + 2):
                data = b"x" * (16 - offset) + MARKER + b"y" * 20
                with self.subTest(offset=offset):
                    self.assertEqual(check.markers_in_stream(io.BytesIO(data), (MARKER,)), [MARKER])
        finally:
            check.CHUNK_SIZE = original

    def test_clean_stream_has_no_marker(self) -> None:
        self.assertEqual(check.markers_in_stream(io.BytesIO(CLEAN_BINARY), (MARKER,)), [])

    def test_the_real_markers_are_the_launch_arguments(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        sources = {
            MARKER: root / "Packages/Purchases/Sources/PurchasesUI/PaywallOption.swift",
            TAB1_MARKER: root / "Packages/Scanner/Sources/Scanner/ScannerFeatureFlags.swift",
        }
        for marker, source in sources.items():
            with self.subTest(marker=marker):
                self.assertIn(f'"{marker.decode()}"', source.read_text())
        self.assertEqual(check.FORBIDDEN_MARKERS, (MARKER, TAB1_MARKER, FAKE_MARKER))

    def test_every_fake_library_argument_is_covered(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        source = (root / "Alike/Alike/Debug/FakeLibrary/FakeLibraryScenario.swift").read_text()
        keys = re.findall(r'static let \w*[lL]aunchArgumentKey = "(\w+)"', source)
        self.assertEqual(len(keys), 4)
        for key in keys:
            with self.subTest(key=key):
                self.assertTrue(key.startswith(FAKE_MARKER.decode()))
                # Swift puts a literal of up to 15 bytes into the code, where no scan finds it.
                self.assertGreater(len(key.encode()), 15)

    def test_each_switch_has_its_own_override(self) -> None:
        overrides = {flag.name: flag.override for flag in check.RELEASE_FLAGS}
        self.assertEqual(overrides, {
            "lifetime": "ALIKE_ALLOW_LIFETIME_OPTION",
            "tab1-next-step": "ALIKE_ALLOW_TAB1_NEXT_STEP",
            "fake-library": None,
        })


class CommandTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp.name)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_clean_release_build_passes(self) -> None:
        files = {"Alike": CLEAN_BINARY, "PlugIns/Widget.appex/Widget": CLEAN_BINARY}
        code, output = run(
            "--archive", str(make_archive(self.root, files)),
            "--ipa", str(make_ipa(self.root, files)),
        )
        self.assertEqual(code, 0, output)

    def test_flag_in_the_main_binary_fails(self) -> None:
        code, output = run("--archive", str(make_archive(self.root, {"Alike": FLAGGED_BINARY})))
        self.assertEqual(code, 1)
        self.assertIn("Products/Applications/Alike.app/Alike: -ShowLifetimeOption", output)
        self.assertIn("ALIKE_ALLOW_LIFETIME_OPTION", output)

    def test_flag_in_a_debug_dylib_of_the_ipa_fails(self) -> None:
        ipa = make_ipa(self.root, {"Alike": CLEAN_BINARY, "Alike.debug.dylib": FLAGGED_BINARY})
        code, output = run("--ipa", str(ipa))
        self.assertEqual(code, 1)
        self.assertIn("Payload/Alike.app/Alike.debug.dylib: -ShowLifetimeOption", output)

    def test_tab1_flag_in_the_main_binary_fails(self) -> None:
        code, output = run("--archive", str(make_archive(self.root, {"Alike": TAB1_BINARY})))
        self.assertEqual(code, 1)
        self.assertIn("Products/Applications/Alike.app/Alike: -ShowTab1NextStep", output)
        self.assertIn("ALIKE_ALLOW_TAB1_NEXT_STEP", output)
        self.assertNotIn("ALIKE_ALLOW_LIFETIME_OPTION", output)

    def test_allowing_one_switch_still_catches_the_other(self) -> None:
        ipa = make_ipa(self.root, {"Alike": BOTH_BINARY})
        code, output = run("--ipa", str(ipa), "--allow", "lifetime")
        self.assertEqual(code, 1)
        self.assertIn("Payload/Alike.app/Alike: -ShowTab1NextStep", output)
        self.assertNotIn("Payload/Alike.app/Alike: -ShowLifetimeOption", output)

    def test_allowed_switch_passes(self) -> None:
        code, output = run(
            "--archive", str(make_archive(self.root, {"Alike": TAB1_BINARY})),
            "--allow", "tab1-next-step",
        )
        self.assertEqual(code, 0, output)
        self.assertIn("Allowed in this release: -ShowTab1NextStep", output)

    def test_every_allowed_switch_still_leaves_the_fake_library_forbidden(self) -> None:
        for binary, expected in ((BOTH_BINARY, 0), (BOTH_BINARY + FAKE_BINARY, 1)):
            with self.subTest(expected=expected):
                code, output = run(
                    "--ipa", str(make_ipa(self.root, {"Alike": binary})),
                    "--allow", "lifetime", "--allow", "tab1-next-step",
                )
                self.assertEqual(code, expected, output)

    def test_fake_library_in_a_built_app_fails_without_an_override_hint(self) -> None:
        app = make_archive(self.root, {"Info.plist": b"", "Alike": FAKE_BINARY}) / "Products/Applications/Alike.app"
        code, output = run("--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("Alike.app/Alike: AlikeFake", output)
        self.assertNotIn("If it is meant to ship", output)

    def test_clean_built_app_passes(self) -> None:
        app = make_archive(self.root, {"Info.plist": b"", "Alike": CLEAN_BINARY}) / "Products/Applications/Alike.app"
        code, output = run("--app", str(app))
        self.assertEqual(code, 0, output)

    def test_unknown_or_forbidden_switch_name_is_a_usage_error(self) -> None:
        for name in ("nope", "fake-library"):
            with self.subTest(name=name), self.assertRaises(SystemExit) as raised:
                run("--ipa", "x.ipa", "--allow", name)
            self.assertEqual(raised.exception.code, 2)

    def test_missing_or_empty_inputs_fail_instead_of_passing(self) -> None:
        empty_archive = self.root / "Empty.xcarchive"
        (empty_archive / "Products" / "Applications").mkdir(parents=True)
        empty_ipa = self.root / "Empty.ipa"
        with zipfile.ZipFile(empty_ipa, "w") as bundle:
            bundle.writestr("Symbols/x", b"")
        not_a_zip = self.root / "NotAZip.ipa"
        not_a_zip.write_bytes(b"plain")
        for argv in (
            ("--app", str(self.root / "Missing.app")),
            ("--app", str(self.root)),
            ("--archive", str(self.root / "Missing.xcarchive")),
            ("--ipa", str(self.root / "Missing.ipa")),
            ("--archive", str(empty_archive)),
            ("--ipa", str(empty_ipa)),
            ("--ipa", str(not_a_zip)),
        ):
            with self.subTest(argv=argv):
                code, _ = run(*argv)
                self.assertEqual(code, 2)

    def test_no_input_is_a_usage_error(self) -> None:
        with self.assertRaises(SystemExit) as raised:
            run()
        self.assertEqual(raised.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
