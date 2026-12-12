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
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
check = importlib.import_module("check_release_binary_flags")

MARKER = b"-ShowLifetimeOption"
CLEAN_BINARY = b"\xcf\xfa\xed\xfe" + b"\0" * 64 + b"PaywallFeatureFlags" + b"\0" * 64
FLAGGED_BINARY = CLEAN_BINARY + MARKER + b"\0"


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

    def test_the_real_marker_is_the_launch_argument(self) -> None:
        source = pathlib.Path(__file__).resolve().parents[1] / (
            "Packages/Purchases/Sources/PurchasesUI/PaywallOption.swift"
        )
        self.assertIn('"-ShowLifetimeOption"', source.read_text())
        self.assertEqual(check.FORBIDDEN_MARKERS, (MARKER,))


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

    def test_missing_or_empty_inputs_fail_instead_of_passing(self) -> None:
        empty_archive = self.root / "Empty.xcarchive"
        (empty_archive / "Products" / "Applications").mkdir(parents=True)
        empty_ipa = self.root / "Empty.ipa"
        with zipfile.ZipFile(empty_ipa, "w") as bundle:
            bundle.writestr("Symbols/x", b"")
        not_a_zip = self.root / "NotAZip.ipa"
        not_a_zip.write_bytes(b"plain")
        for argv in (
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
