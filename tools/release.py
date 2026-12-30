# /// script
# requires-python = ">=3.11"
# ///
"""Check a release tag against the loader's version and write the release notes for a built archive.

The release workflow (.github/workflows/release.yml) runs both steps; docs/DEVELOPMENT.md describes
the release. `check-tag` refuses a tag that is not `v` followed by `PhComposer::VERSION`, or a version
outside the release scheme. `notes` refuses an archive whose `build.json` names another commit or a
dirty tree, then fills tools/release_notes.md with the supported SketchUp versions, the version, build digest, commit
and SHA-256.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import string
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOADER = ROOT / "src" / "ph_composer.rb"
ARCHIVE = ROOT / "dist" / "ph_composer.rbz"
TEMPLATE = ROOT / "tools" / "release_notes.md"
# The one list of supported SketchUp versions (docs/DEVELOPMENT.md, "Supported SketchUp versions").
SUPPORTED = ROOT / "src" / "ph_composer" / "supported_sketchup.json"
BUILD_IDENTITY = "ph_composer/build.json"
# MAJOR.MINOR.PATCH with an optional aN, bN or rcN suffix; N starts at 1 and has no leading zero.
SCHEME = re.compile(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:(?:a|b|rc)[1-9][0-9]*)?")
VERSION_LINE = re.compile(r'^\s*VERSION = "([^"]*)"', re.MULTILINE)


class ReleaseError(Exception):
    """A check that stops the release; the message says what to fix."""


def loader_version(loader: Path) -> str:
    if not (match := VERSION_LINE.search(loader.read_text(encoding="utf-8"))):
        raise ReleaseError(f"no VERSION line in {loader.name}")
    version = match.group(1)
    if not SCHEME.fullmatch(version):
        raise ReleaseError(f"VERSION {version!r} does not follow the release scheme")
    return version


def supported_years(listed: Path) -> list[int]:
    """The supported SketchUp versions by year, oldest first, as the loader reads them."""
    years = json.loads(listed.read_text(encoding="utf-8")).get("sketchup")
    if not isinstance(years, list) or not years or not all(type(year) is int and 2026 <= year < 2100 for year in years):
        raise ReleaseError(f'{listed.name} must hold {{"sketchup": [years]}}, with each year from 2026 on as a number')
    if years != sorted(set(years)):
        raise ReleaseError(f"{listed.name} must list each year once, oldest first")
    return years


def years_text(years: list[int]) -> str:
    """2026, or 2026 and 2027, or 2026, 2027 and 2028. `HostVersions::SUPPORTED_YEARS` says the same."""
    *earlier, last = map(str, years)
    return f"{', '.join(earlier)} and {last}" if earlier else last


def check_tag(tag: str, loader: Path) -> str:
    version = loader_version(loader)
    if tag != f"v{version}":
        raise ReleaseError(f"tag {tag!r} does not match VERSION {version!r}; the tag must be 'v{version}'")
    return version


def archive_identity(archive: Path, commit: str) -> dict[str, str]:
    """The archive's build identity, refused unless it records exactly the tagged commit."""
    with zipfile.ZipFile(archive) as bundle:
        identity = json.loads(bundle.read(BUILD_IDENTITY))
    recorded = identity.get("commit")
    if not isinstance(recorded, str) or recorded.endswith("-dirty"):
        raise ReleaseError(f"build.json records commit {recorded!r}; build from a clean checkout of the tag")
    if len(recorded) < 12 or not commit.startswith(recorded):
        raise ReleaseError(f"build.json records commit {recorded!r}, not the tagged commit {commit!r}")
    return {"build": str(identity.get("build")), "commit": recorded}


def render_notes(
    tag: str, commit: str, loader: Path, archive: Path, template: Path, listed: Path = SUPPORTED
) -> tuple[str, str]:
    """Returns the notes and the archive's SHA-256."""
    version = check_tag(tag, loader)
    identity = archive_identity(archive, commit)
    sha256 = hashlib.sha256(archive.read_bytes()).hexdigest()
    years = supported_years(listed)
    fields = {
        "version": version,
        "build": identity["build"],
        "commit": commit,
        "sha256": sha256,
        "sketchup": years_text(years),
        "host_checks": " ".join(f"Host check on SketchUp {year} build FILL IN BEFORE PUBLISHING." for year in years),
    }
    try:
        notes = string.Template(template.read_text(encoding="utf-8")).substitute(fields)
    except (KeyError, ValueError) as error:
        raise ReleaseError(f"{template.name} has a placeholder this script does not fill: {error}") from error
    return notes, sha256


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--loader", type=Path, default=LOADER)
    commands = parser.add_subparsers(dest="command", required=True)
    tag_command = commands.add_parser("check-tag", help="refuse a tag that is not v + VERSION")
    tag_command.add_argument("tag")
    notes_command = commands.add_parser("notes", help="check the archive and write the release notes")
    notes_command.add_argument("tag")
    notes_command.add_argument("--commit", required=True, help="the full commit the tag points to")
    notes_command.add_argument("--archive", type=Path, default=ARCHIVE)
    notes_command.add_argument("--template", type=Path, default=TEMPLATE)
    notes_command.add_argument("--out", type=Path, required=True)
    args = parser.parse_args(argv)

    try:
        if args.command == "check-tag":
            print(f"Tag {args.tag} matches VERSION {check_tag(args.tag, args.loader)}")
        else:
            notes, sha256 = render_notes(args.tag, args.commit, args.loader, args.archive, args.template)
            args.out.write_text(notes, encoding="utf-8")
            print(f"Release notes written to {args.out}; ph_composer.rbz SHA-256 {sha256}")
    except ReleaseError as error:
        print(f"release refused: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
