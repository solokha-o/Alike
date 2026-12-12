#!/usr/bin/env python3
"""Fail when a Release build still contains a DEBUG-only feature switch.

`PaywallFeatureFlags.showsLifetimeOption` (Packages/Purchases/Sources/PurchasesUI/
PaywallOption.swift) reads the launch argument `-ShowLifetimeOption` only under
`#if DEBUG`. The Release `#else` branch returns `false`, so the literal is not in
a correct Release binary. If the literal is in the binary, the `#if DEBUG` guard
is gone, and the lifetime paywall option can show before Experiment B starts on
16.01.2027.

The check reads every file of the app bundle: in the archive
(`Products/Applications/*.app`) and in the exported IPA (`Payload/*.app`). The
App Extension and framework binaries are in the bundle too, so a move of the
flag into another target stays covered.

Usage:
  python3 tools/check_release_binary_flags.py --archive Alike.xcarchive --ipa export/Alike.ipa

To retire the check when the option is meant to ship, set
ALIKE_ALLOW_LIFETIME_OPTION=1 for tools/local_ci.sh release-check
(see Docs/release-checklist.md, section 2).
"""

from __future__ import annotations

import argparse
import pathlib
import sys
import zipfile
from typing import BinaryIO, Iterable, Iterator

FORBIDDEN_MARKERS = (b"-ShowLifetimeOption",)
CHUNK_SIZE = 8 * 1024 * 1024


def markers_in_stream(stream: BinaryIO, markers: tuple[bytes, ...]) -> list[bytes]:
    """Read a stream once, in chunks; the overlap finds a marker across two chunks."""
    overlap = max(len(marker) for marker in markers) - 1
    found: list[bytes] = []
    tail = b""
    while True:
        chunk = stream.read(CHUNK_SIZE)
        if not chunk:
            return found
        window = tail + chunk
        found += [marker for marker in markers if marker not in found and marker in window]
        tail = window[-overlap:] if overlap else b""


def archive_app_files(archive: pathlib.Path) -> Iterator[tuple[str, BinaryIO]]:
    apps = sorted((archive / "Products" / "Applications").glob("*.app"))
    if not apps:
        raise ValueError(f"no .app in {archive}/Products/Applications")
    for app in apps:
        for path in sorted(app.rglob("*")):
            if path.is_file() and not path.is_symlink():
                with path.open("rb") as stream:
                    yield str(path.relative_to(archive)), stream


def ipa_app_files(ipa: pathlib.Path) -> Iterator[tuple[str, BinaryIO]]:
    with zipfile.ZipFile(ipa) as bundle:
        members = [
            info for info in bundle.infolist()
            if info.filename.startswith("Payload/") and ".app/" in info.filename and not info.is_dir()
        ]
        if not members:
            raise ValueError(f"no Payload/*.app in {ipa}")
        for info in members:
            with bundle.open(info) as stream:
                yield info.filename, stream


def find_markers(files: Iterable[tuple[str, BinaryIO]], markers: Iterable[bytes] = FORBIDDEN_MARKERS) -> list[str]:
    """Return one "<file>: <marker>" line for each marker in each file."""
    markers = tuple(markers)
    return [
        f"{name}: {marker.decode()}"
        for name, stream in files
        for marker in markers_in_stream(stream, markers)
    ]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--archive", type=pathlib.Path, help="path to the .xcarchive")
    parser.add_argument("--ipa", type=pathlib.Path, help="path to the exported .ipa")
    args = parser.parse_args(argv)

    if args.archive is None and args.ipa is None:
        parser.error("give --archive, --ipa, or both")

    found: list[str] = []
    try:
        if args.archive is not None:
            if not args.archive.is_dir():
                raise ValueError(f"archive not found: {args.archive}")
            found += find_markers(archive_app_files(args.archive))
            print(f"Checked archive: {args.archive}")
        if args.ipa is not None:
            if not args.ipa.is_file():
                raise ValueError(f"IPA not found: {args.ipa}")
            found += find_markers(ipa_app_files(args.ipa))
            print(f"Checked IPA: {args.ipa}")
    except (ValueError, zipfile.BadZipFile) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    if found:
        print("A DEBUG-only switch is in the Release build:", file=sys.stderr)
        for line in found:
            print(f"  {line}", file=sys.stderr)
        print(
            "The lifetime paywall option must stay off until Experiment B (16.01.2027).\n"
            "Restore the `#if DEBUG` guard in PaywallFeatureFlags.showsLifetimeOption.\n"
            "If the option is meant to ship, set ALIKE_ALLOW_LIFETIME_OPTION=1 (Docs/release-checklist.md).",
            file=sys.stderr,
        )
        return 1

    print("No DEBUG-only switch in the Release build.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
