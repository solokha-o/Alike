#!/usr/bin/env python3
"""Fail when a Release build still contains a DEBUG-only feature switch.

Each switch reads a launch argument only under `#if DEBUG`, so the literal is not in
a correct Release binary. If the literal is in the binary, the `#if DEBUG` guard is
gone, and the feature can reach users:

- `-ShowLifetimeOption`: `PaywallFeatureFlags.showsLifetimeOption`
  (Packages/Purchases/Sources/PurchasesUI/PaywallOption.swift). The lifetime
  paywall option, not before Experiment B on 16.01.2027.
- `-ShowTab1NextStep`: `ScannerFeatureFlags.showsNextStepCard`
  (Packages/Scanner/Sources/Scanner/ScannerFeatureFlags.swift). The "Next step"
  card on tab 1, not before the release after 16.01.2027.
- `AlikeFake`: the start of each launch argument of the fake library
  (Alike/Alike/Debug/FakeLibrary/FakeLibraryScenario.swift). It never ships, so no
  `--allow` accepts it.

The check reads every file of the app bundle: a built `.app`, the archive
(`Products/Applications/*.app`), and the exported IPA (`Payload/*.app`). The
App Extension and framework binaries are in the bundle too, so a move of the
flag into another target stays covered.

Usage:
  python3 tools/check_release_binary_flags.py --archive Alike.xcarchive --ipa export/Alike.ipa
  python3 tools/check_release_binary_flags.py --app Release-iphonesimulator/Alike.app

For the release that is meant to ship a switch, pass `--allow <name>` (the
`name` of a `ReleaseFlag` below). tools/local_ci.sh (release-check and full) does this when
the switch's override variable is 1: ALIKE_ALLOW_LIFETIME_OPTION or
ALIKE_ALLOW_TAB1_NEXT_STEP (see Docs/release-checklist.md, section 2).
"""

from __future__ import annotations

import argparse
import pathlib
import sys
import zipfile
from dataclasses import dataclass
from typing import BinaryIO, Iterable, Iterator


@dataclass(frozen=True)
class ReleaseFlag:
    name: str
    marker: bytes
    guidance: str
    # The variable that lets the switch ship. None: it never ships.
    override: str | None = None


RELEASE_FLAGS = (
    ReleaseFlag(
        name="lifetime",
        marker=b"-ShowLifetimeOption",
        override="ALIKE_ALLOW_LIFETIME_OPTION",
        guidance=(
            "The lifetime paywall option must stay off until Experiment B (16.01.2027).\n"
            "Restore the `#if DEBUG` guard in PaywallFeatureFlags.showsLifetimeOption."
        ),
    ),
    ReleaseFlag(
        name="tab1-next-step",
        marker=b"-ShowTab1NextStep",
        override="ALIKE_ALLOW_TAB1_NEXT_STEP",
        guidance=(
            "The tab 1 \"Next step\" card must stay off until the release after 16.01.2027.\n"
            "Restore the `#if DEBUG` guard in ScannerFeatureFlags.showsNextStepCard."
        ),
    ),
    ReleaseFlag(
        name="fake-library",
        marker=b"AlikeFake",
        guidance=(
            "The fake library is a test mode and must never ship.\n"
            "Restore the `#if DEBUG` guards in Alike/Alike/Debug/FakeLibrary and AppComposition."
        ),
    ),
)
FORBIDDEN_MARKERS = tuple(flag.marker for flag in RELEASE_FLAGS)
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


def app_files(app: pathlib.Path, root: pathlib.Path) -> Iterator[tuple[str, BinaryIO]]:
    for path in sorted(app.rglob("*")):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as stream:
                yield str(path.relative_to(root)), stream


def archive_app_files(archive: pathlib.Path) -> Iterator[tuple[str, BinaryIO]]:
    apps = sorted((archive / "Products" / "Applications").glob("*.app"))
    if not apps:
        raise ValueError(f"no .app in {archive}/Products/Applications")
    for app in apps:
        yield from app_files(app, archive)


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
    parser.add_argument("--app", type=pathlib.Path, help="path to a built Release .app")
    parser.add_argument("--archive", type=pathlib.Path, help="path to the .xcarchive")
    parser.add_argument("--ipa", type=pathlib.Path, help="path to the exported .ipa")
    parser.add_argument(
        "--allow",
        action="append",
        default=[],
        choices=[flag.name for flag in RELEASE_FLAGS if flag.override],
        help="a switch that is meant to ship in this release; repeat for more",
    )
    args = parser.parse_args(argv)

    if args.app is None and args.archive is None and args.ipa is None:
        parser.error("give --app, --archive, or --ipa")

    checked = [flag for flag in RELEASE_FLAGS if flag.name not in args.allow]
    for flag in RELEASE_FLAGS:
        if flag.name in args.allow:
            print(f"Allowed in this release: {flag.marker.decode()} ({flag.override}=1)")
    markers = tuple(flag.marker for flag in checked)

    found: list[str] = []
    try:
        if args.app is not None:
            if not (args.app / "Info.plist").is_file():
                raise ValueError(f"app not found: {args.app}")
            found += find_markers(app_files(args.app, args.app.parent), markers)
            print(f"Checked app: {args.app}")
        if args.archive is not None:
            if not args.archive.is_dir():
                raise ValueError(f"archive not found: {args.archive}")
            found += find_markers(archive_app_files(args.archive), markers)
            print(f"Checked archive: {args.archive}")
        if args.ipa is not None:
            if not args.ipa.is_file():
                raise ValueError(f"IPA not found: {args.ipa}")
            found += find_markers(ipa_app_files(args.ipa), markers)
            print(f"Checked IPA: {args.ipa}")
    except (ValueError, zipfile.BadZipFile) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    if found:
        print("A DEBUG-only switch is in the Release build:", file=sys.stderr)
        for line in found:
            print(f"  {line}", file=sys.stderr)
        for flag in checked:
            if any(line.endswith(f": {flag.marker.decode()}") for line in found):
                print(flag.guidance, file=sys.stderr)
                if flag.override:
                    print(
                        f"If it is meant to ship, set {flag.override}=1 (Docs/release-checklist.md).",
                        file=sys.stderr,
                    )
        return 1

    print("No DEBUG-only switch in the Release build.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
