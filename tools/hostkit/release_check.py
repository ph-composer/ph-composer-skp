# /// script
# requires-python = ">=3.11"
# ///
"""Compare one PH-Composer build in the two SketchUp versions it supports, before a release.

    uv run tools/hostkit/release_check.py [--rbz <ph_composer.rbz>]

Both versions must have the build in `--rbz` installed (`dist/ph_composer.rbz` unless told otherwise), with the
development bridge. The check starts each version, builds the same synthetic Model in it through public operations,
exports METr and HBJSON, and compares the files. It then opens a copy of the Model the older version saved in the newer
one, and compares that export too. Only the export's date may differ.

It ends with PASS and exit status 0, or with FAIL, the reason and exit status 1. Anything that cannot be read is a
failure. It quits a running SketchUp only when its one open Model is a disposable fixture or a file with no unsaved
changes, and leaves both versions open.
"""

from __future__ import annotations

import argparse
import itertools
import json
import shutil
import sys
import tempfile
import time
from collections.abc import Iterator
from pathlib import Path
from typing import Any
from zipfile import BadZipFile, ZipFile

# ty checks a PEP 723 script in its own environment, without the script's directory that Python puts on
# sys.path at run time, so these sibling imports resolve when run and not for ty.
import host_bridge as bridge  # ty: ignore[unresolved-import]
from acceptance_run import installed_package  # ty: ignore[unresolved-import]

OLDER, NEWER = "2026", "2027"
DRIVER = Path(__file__).with_suffix(".rb")
TEMPLATE = "Contents/Resources/en-US/Templates/Temp01a - Simple.skp"
MODEL = "release-check.skp"
HBJSON, METR, REPORT = "release-check.hbjson", "release-check.metr.json", "release-check-export-report.html"
EXPORT_DEADLINE_S = 60.0
SHOWN_DIFFERENCES = 5
# What the fixture always exports, so two empty files cannot pass as equal.
ROOMS, SEGMENTS = 3, 2


class CheckError(RuntimeError):
    """The check failed. Its message names what differs or what could not be read."""


# ----------------------------------------------------------------------------- comparing two exports


def read_document(path: Path) -> dict[str, Any]:
    """An exported JSON file, read strictly: a repeated key or a number JSON does not have would hide a difference."""

    def unique(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
        if len(found := dict(pairs)) != len(pairs):
            raise ValueError("a key appears twice in one object")
        return found

    def refuse(constant: str) -> None:
        raise ValueError(f"{constant} is not a JSON number")

    try:
        document = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique, parse_constant=refuse)
    except (OSError, ValueError) as error:
        raise CheckError(f"{path} could not be read: {error}") from error
    if not isinstance(document, dict):
        raise CheckError(f"{path} does not hold a JSON object")
    return document


def take_date(document: dict[str, Any], path: Path) -> int:
    """Remove the time of the export, `projD.date`, the only value that may differ, and return its year."""
    project = document.get("projD")
    date = project.pop("date", None) if isinstance(project, dict) else None
    if not isinstance(date, list) or len(date) != 6 or not all(type(part) is int for part in date):
        raise CheckError(f"{path} has no export date at projD.date ({date!r})")
    return date[0]


def differences(one: Any, other: Any, at: str = "") -> Iterator[str]:
    """Each place where two JSON values differ, with both values. 1, 1.0 and true are three different values."""
    if type(one) is not type(other):
        yield f"{at}: {shown(one)} and {shown(other)}"
    elif isinstance(one, dict):
        for key in [*one, *(key for key in other if key not in one)]:
            where = f"{at}.{key}" if at else key
            if key in one and key in other:
                yield from differences(one[key], other[key], where)
            else:
                yield f"{where}: only in the {'first' if key in one else 'second'}"
    elif isinstance(one, list):
        if len(one) != len(other):
            yield f"{at}: {len(one)} and {len(other)} entries"
        for index, (left, right) in enumerate(zip(one, other, strict=False)):
            yield from differences(left, right, f"{at}[{index}]")
    elif one != other:
        yield f"{at}: {shown(one)} and {shown(other)}"


def shown(value: Any) -> str:
    text = json.dumps(value)
    return text if len(text) <= 80 else f"{text[:77]}..."


def compare(name: str, first: Path, second: Path) -> None:
    """Refuse two export folders whose HBJSON or METr files hold different data."""
    for file, listed, expected in ((HBJSON, "rooms", ROOMS), (METR, "lVariant", SEGMENTS)):
        one, other = (read_document(folder / file) for folder in (first, second))
        years = set()
        for document, folder in ((one, first), (other, second)):
            if not isinstance(document.get(listed), list) or len(document[listed]) != expected:
                raise CheckError(f"{folder / file} does not hold the {expected} entries of {listed!r} it should")
            if file == METR:
                years.add(take_date(document, folder / file))
        if len(years) > 1:  # METr's default periods hold the year too
            raise CheckError(f"{name}: the exports were made in two different years, so run the check again")
        found = list(itertools.islice(differences(one, other), SHOWN_DIFFERENCES + 1))
        # The same values written in another order are a difference too.
        if not found and json.dumps(one) != json.dumps(other):
            found = ["the same values in another order"]
        if found:
            more = "\n  and more" if len(found) > SHOWN_DIFFERENCES else ""
            lines = "\n  ".join(found[:SHOWN_DIFFERENCES])
            raise CheckError(f"{name}: {file} differs\n  {lines}{more}\n  first: {first}\n  second: {second}")


# ----------------------------------------------------------------------------- the two SketchUp versions


def packaged_build(rbz: Path) -> dict[str, Any]:
    """The build the package says it is, after checking that both versions have exactly its files installed."""
    try:
        with ZipFile(rbz) as archive:
            build = json.loads(archive.read("ph_composer/build.json"))
        for version in (OLDER, NEWER):
            package = installed_package(rbz, bridge.state_path(version).parent / "Plugins")
            if not package["matches"]:
                changed = [*package["mismatches"], *package["extras"]]
                raise CheckError(
                    f"SketchUp {version} does not have the build in {rbz} installed: {len(changed)} files differ, "
                    f"{changed[0]} first"
                )
        return {key: build[key] for key in ("build", "commit")}
    except (OSError, BadZipFile, KeyError, TypeError, ValueError) as error:
        raise CheckError(f"the build in {rbz} could not be read: {error!r}") from error


def check_identity(version: str, build: dict[str, Any], identity: Any) -> str:
    """The SketchUp build that answered, once it is the version asked for and runs the packaged build."""
    loaded = identity.get("build") if isinstance(identity, dict) else None
    sketchup = identity.get("sketchup") if isinstance(identity, dict) else None
    if not isinstance(sketchup, str) or not sketchup.startswith(f"{version[2:]}."):
        raise CheckError(f"SketchUp {version} was asked for and {sketchup!r} answered")
    if loaded != build:
        raise CheckError(f"SketchUp {sketchup} runs build {loaded}, and the package is {build}")
    return sketchup


def start(version: str, folder: Path, build: dict[str, Any]) -> str:
    """Open a copy of the older version's own template in a fresh process, so both start from the same file."""
    template = Path(str(bridge.APP).format(version=OLDER)) / TEMPLATE
    folder.mkdir()
    bridge.launch(version, folder / MODEL, template, 120.0)
    bridge.evaluate(version, f"load {bridge.ruby_string(str(DRIVER))}")
    return check_identity(version, build, bridge.evaluate(version, "PhComposerReleaseCheck.identity"))


def export(version: str, folder: Path) -> None:
    """Export METr, which also writes the HBJSON file and the report, and wait until SketchUp says it is complete."""
    folder.mkdir()
    target = bridge.ruby_string(str(folder / HBJSON))
    started = bridge.evaluate(version, f"PhComposerMixedUseFixture.start_metr_export!({target})")
    task = started.get("task_id") if isinstance(started, dict) else None
    if not isinstance(task, str):
        raise CheckError(f"SketchUp {version} did not start the export: {started}")
    status = f"PhComposerMixedUseFixture.export_status(:task_id => {bridge.ruby_string(task)})"
    deadline, value = time.monotonic() + EXPORT_DEADLINE_S, None
    while True:
        if (left := deadline - time.monotonic()) <= 0:
            raise CheckError(f"SketchUp {version} did not finish the export in {EXPORT_DEADLINE_S:.0f} s: {value}")
        answer = bridge.evaluate(version, status, timeout=left)
        value = answer.get("value") if isinstance(answer, dict) else None
        if not isinstance(value, dict):
            raise CheckError(f"SketchUp {version} lost the export: {answer}")
        if value.get("stage") == "finished":
            break
        time.sleep(0.25)
    outcome = value.get("outcome") or {}
    if (outcome.get("status"), outcome.get("code")) != ("completed", "export.complete"):
        raise CheckError(f"SketchUp {version} did not complete the export: {outcome.get('message') or value}")
    for name in (HBJSON, METR, REPORT):
        if not (folder / name).is_file() or (folder / name).stat().st_size == 0:
            raise CheckError(f"SketchUp {version} said the export was complete and did not write {name}")


def check(rbz: Path, work: Path) -> str:
    began = time.monotonic()

    def say(line: str) -> None:
        print(f"{time.monotonic() - began:5.1f} s  {line}", flush=True)

    build = packaged_build(rbz)
    say(f"build {build['build']} from commit {build['commit']} is installed in SketchUp {OLDER} and {NEWER}")
    names = {}
    for version in (OLDER, NEWER):
        names[version] = start(version, work / version, build)
        bridge.evaluate(version, "PhComposerReleaseCheck.build!")
        export(version, work / version / "export")
        say(f"SketchUp {names[version]} built and exported the Model")
    pair = f"{names[OLDER]} and {names[NEWER]}"
    compare(f"SketchUp {pair}", work / OLDER / "export", work / NEWER / "export")
    say(f"SketchUp {pair} exported the same data")

    bridge.save(OLDER)
    opened = work / "opened"
    opened.mkdir()
    shutil.copyfile(work / OLDER / MODEL, opened / MODEL)
    bridge.swap(NEWER, opened / MODEL, None, 60.0)
    export(NEWER, opened / "export")
    compare(f"saved by {names[OLDER]}, opened by {names[NEWER]}", work / OLDER / "export", opened / "export")
    say(f"SketchUp {names[NEWER]} opened the Model saved by {names[OLDER]} and exported the same data")
    return f"PASS  build {build['build']}, SketchUp {pair}, {time.monotonic() - began:.0f} s"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rbz", type=Path, default=bridge.REPO_ROOT / "dist" / "ph_composer.rbz")
    args = parser.parse_args()
    work = Path(tempfile.mkdtemp(prefix="ph_composer_release_check_", dir="/private/tmp"))
    print(f"files are in {work}")
    try:
        print(check(args.rbz, work))
    except (RuntimeError, OSError, ValueError, KeyError, TypeError) as error:
        print(f"FAIL  {error or repr(error)}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
