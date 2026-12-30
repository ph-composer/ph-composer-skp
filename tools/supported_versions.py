"""Keep every statement of the SketchUp versions PH-Composer supports the same as the one list of them.

The list is `src/ph_composer/supported_sketchup.json`. The extension reads it when it loads, `tools/release.py` when it
writes the release notes, and ph-composer.com at the tag of the latest release. The documents are text, so
`make supported-versions` writes the list into them. `make supported-versions-check`, a part of `make lint-docs` and so
of both CI routes, fails when one says something else. It also fails on a statement it cannot keep current, so that a
new one is not typed by hand. Runs on Python 3.9 or later with the standard library only, like `tools/lint_docs.py`.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

from release import SUPPORTED, ReleaseError, supported_years, years_text

ROOT = Path(__file__).resolve().parents[1]
YEARS = r"20\d\d(?:(?:,\s+20\d\d)*\s+and\s+20\d\d)?"
# No more versions may follow: "2026 or newer" and "2026, 2027" say more than the list does.
END = r"(?!\s*(?:,|and|or|to|through|-)\s*(?:20\d\d|newer|later|other|up)\b)"
# The words a statement is found by. Group 1 is what the list decides: every version, or the oldest one.
TESTED = (
    re.compile(rf"\btested\s+(?:only\s+)?on\s+macOS\s+with\s+SketchUp\s+({YEARS}){END}", re.IGNORECASE),
    re.compile(rf'\bsupported_text: "SketchUp ({YEARS}) on macOS"'),
)
OLDEST = (re.compile(r"\bSketchUp\s+(20\d\d)\s+(?:or\s+newer|compatibility\s+floor)"),)
TABLE = re.compile(r"(<!-- supported-versions -->\n).*?(<!-- /supported-versions -->)", re.DOTALL)
# Any other sentence that says which SketchUp is tested. "Tested with SketchUp 2026 or newer" is one of them, so these
# are looked for before the statements of the oldest version are set aside.
TESTED_CLAIM = re.compile(r"\b(?:tested|verified)\b[^.|`]{0,60}?\bSketchUp\s+20\d\d", re.IGNORECASE)
# Any other sentence that says which SketchUp is supported or needed.
CLAIM = re.compile(
    r"\b(?:supported|supports|requires?|needs)\b[^.|`]{0,60}?\bSketchUp\s+20\d\d"
    r"|\bSketchUp\s+20\d\d\b[^.|`]{0,40}?\b(?:tested|verified|supported|or\s+later|and\s+(?:later|newer|up))\b",
    re.IGNORECASE,
)
# What must state it: the tested versions, the oldest one, the table.
REQUIRED = {
    "README.md": (*TESTED[:1], TABLE),
    "docs/HELP.md": (*TESTED[:1], *OLDEST),
    "context/TECH_STACK.md": (*TESTED[:1], *OLDEST),
    "AGENTS.md": OLDEST,
}
SCOPE = re.compile(
    r"README\.md|AGENTS\.md|(?:docs|context)/.+\.md|\.github/ISSUE_TEMPLATE/.+|tools/release_notes\.md"
    r"|tools/ui-preview/gallery/gallery\.cjs|src/ph_composer\.rb|src/ph_composer/.+\.(?:rb|js|html)"
)
# Written from documents this tool reads (`make help`, `make fixtures`), or other people's files.
GENERATED = ("src/ph_composer/help/", "src/ph_composer/vendor/", "docs/API_REFERENCE.md")
FIX = "Run `make supported-versions`."


def table(years: list[int]) -> str:
    return (
        "| PH-Composer | SketchUp | Computer | Mac |\n| --- | --- | --- | --- |\n"
        "| [Newest release](https://github.com/ph-composer/ph-composer-skp/releases/latest) "
        f"| {years_text(years)} | macOS. Windows is not tested | Apple silicon. Intel is not tested |\n"
    )


def written(text: str, years: list[int]) -> str:
    """The text with each known statement saying what the list says."""

    def say(value: str, match: re.Match[str]) -> str:
        if " ".join(match[1].split()) == value:
            return match[0]
        start, end = (place - match.start() for place in match.span(1))
        return match[0][:start] + value + match[0][end:]

    for patterns, value in ((TESTED, years_text(years)), (OLDEST, str(years[0]))):
        for pattern in patterns:
            text = pattern.sub(lambda match, value=value: say(value, match), text)
    return TABLE.sub(lambda match: match[1] + table(years) + match[2], text)


def without(text: str, *patterns: re.Pattern[str]) -> str:
    """The text with what these match blanked, line breaks kept."""
    for pattern in patterns:
        text = pattern.sub(lambda match: re.sub(r"[^\n]", " ", match[0]), text)
    return text


def problems(name: str, text: str, years: list[int]) -> list[str]:
    found = []
    current = written(text, years)
    if current != text:
        line = os.path.commonprefix([text, current]).count("\n") + 1
        found.append(f"{name}:{line}: the supported SketchUp versions are not the ones {SUPPORTED.name} lists. {FIX}")
    found += [
        f"{name}: no statement this tool can keep current matches {pattern.pattern!r}. Put the usual words back, or "
        "change the pattern in tools/supported_versions.py."
        for pattern in REQUIRED.get(name, ())
        if not pattern.search(text)
    ]
    rest = without(text, *TESTED, TABLE)
    for match in (*TESTED_CLAIM.finditer(rest), *CLAIM.finditer(without(rest, *OLDEST))):
        words = " ".join(match[0].split())
        found.append(
            f"{name}:{rest.count(chr(10), 0, match.start()) + 1}: {words!r} names a supported SketchUp by hand. Say "
            "`tested only on macOS with SketchUp <years>` or `SketchUp <year> or newer`, which "
            "tools/supported_versions.py keeps current, or do not name the version."
        )
    return found


def statement_files(root: Path) -> list[str]:
    listed = subprocess.check_output(["git", "ls-files", "-co", "--exclude-standard", "-z"], cwd=root).decode()
    names = [name for name in listed.split("\0") if SCOPE.fullmatch(name) and not name.startswith(GENERATED)]
    return sorted(name for name in set(names) if (root / name).is_file() and not (root / name).is_symlink())


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--write", action="store_true", help="write the list into every statement")
    args = parser.parse_args(argv)
    try:
        years = supported_years(args.root / SUPPORTED.relative_to(ROOT))
    except ReleaseError as error:
        print(f"supported-versions: {error}", file=sys.stderr)
        return 1

    found = []
    for name in statement_files(args.root):
        path = args.root / name
        text = path.read_text(encoding="utf-8")
        if args.write and (current := written(text, years)) != text:
            path.write_text(current, encoding="utf-8")
            print(f"supported-versions: wrote {name}")
            text = current
        found += problems(name, text, years)
    print("\n".join(found), file=sys.stderr, end="\n" if found else "")
    if not found:
        print(f"supported-versions: ok (SketchUp {years_text(years)})")
    return 1 if found else 0


if __name__ == "__main__":
    raise SystemExit(main())
