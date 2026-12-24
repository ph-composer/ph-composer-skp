"""Check what the tools can check about prose: every reference resolves, and instructions stay small.

Runs over the tracked tree (`make lint-docs`), from any Python 3.9 or later, with the standard library only:

1. A source comment or message that cites a section, `context/CONTRACTS.md, "Retries"`, names a heading, a bold
   lead or the first cell of a table row in that document.
2. Agent instructions and engineering documents name Make targets, repository files, panel kit functions and
   style tokens that exist.
3. `docs/` and the root README hold no en or em dash.
4. Every skill under `.agents/skills/` has its link under `.claude/skills/`.
5. Every active planning packet has a row in `planning/STATUS.md`, every archived one in the archive's README.
6. The instructions an agent loads stay inside their byte budgets.

Each failure names the file, the line and the fix.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

CODE = re.compile(r"(?:.+\.(?:rb|py|js|cjs|mjs|css|yml|toml)|Makefile|\.githooks/.+)")
# Records and other people's files: a citation in them is history, not an instruction.
UNREAD = ("planning/", "src/ph_composer/vendor/", "vendor/", "tests/fixtures/", "tests/python/fixtures/")
GENERATED = {"docs/API_REFERENCE.md", "src/ph_composer/agent_access/guide.md"}

CITATION = re.compile(r'((?:context|docs)/[A-Z_]+\.md),?\s+\(?\\?["“]([^"”\n\\]{3,120})\\?["”]')
COMMENT_BREAK = re.compile(r"[ \t]*\n[ \t]*(?:#|//|\*)[ \t]?")
FENCE = re.compile(r" {0,3}(?:```|~~~)")
MAKE_TARGET = re.compile(r"`make ([a-z][a-z0-9-]*(?: [a-z][a-z0-9-]*)*)(?=[ `])")
ROOTED_PATH = re.compile(r"`((?:src|tests|tools|context|docs|sig|types|\.agents|\.githooks|\.github)/[\w./-]*\.\w+)`")
# Where a name in code marks is the panel's. Elsewhere `--name` is a command line option.
KIT_DOCUMENTS = re.compile(r"\.agents/skills/ph-composer-ui-polish/.+|context/(?:EXTENSIBILITY|TECH_STACK)\.md")
KIT_NAME = re.compile(r"`(?:ui|panel)\.(?!js`)(\w+)|`(--[a-z][a-z-]*[a-z])`")
DASH = re.compile("[\u2013\u2014]")
INSTRUCTIONS = re.compile(
    r"AGENTS\.md|REVIEW\.md|README\.md|\.agents/.+\.md|(?:context|docs|tools|tests|types|sig)/(?:.+/)?[^/]+\.md"
)

# What an agent carries: AGENTS.md in every session, the others whenever their work comes up. A budget is a
# ceiling, not a target. Before raising one, move the rule into a check and delete the sentence.
BUDGETS = {
    "AGENTS.md": 6_600,
    "REVIEW.md": 9_200,
    ".agents/stage-brief.md": 8_800,
    "context/CODING_STANDARDS.md": 20_500,
}
SKILL_BUDGET = 13_500


def tracked() -> list[str]:
    names = subprocess.check_output(["git", "ls-files", "-z"]).decode().split("\0")
    return [name for name in names if name and Path(name).is_file() and not Path(name).is_symlink()]


def plain(text: str) -> str:
    """Heading or cell text as a comment would quote it: no link target, code mark or closing punctuation."""
    return re.sub(r"\[([^]]+)\]\([^)]*\)", r"\1", text).replace("`", "").replace("**", "").strip().rstrip(".:,")


def citable(markdown: str) -> set[str]:
    names, fenced = set(), False
    for line in markdown.splitlines():
        if FENCE.match(line):
            fenced = not fenced
        if fenced:
            continue
        for pattern in (r" {0,3}#{1,6}\s+(.+)", r"\s*(?:[-*]|\d+\.)?\s*\*\*(.+?)\*\*", r"\|\s*(.+?)\s*\|"):
            match = re.match(pattern, line)
            if match:
                names.add(plain(match[1]))
    return names


def names_section(quoted: str, sections: set[str]) -> bool:
    """Whether a quoted section is one the document has, in full or as the opening words of exactly one."""
    return quoted in sections or sum(section.startswith(quoted + " ") for section in sections) == 1


def cited_line(source: str, document: str, section: str) -> int:
    """The line that names the document and is followed, there or on the next line, by the section's first word."""
    lines, first = source.splitlines(), section.split()[0]
    named = [number for number, text in enumerate(lines) if document in text]
    return next((n for n in named if first in " ".join(lines[n : n + 2]).split(document, 1)[1]), named[0]) + 1


def citation_errors(files: list[str]) -> list[str]:
    errors: list[str] = []
    sections: dict[str, set[str]] = {}
    for name in files:
        if not CODE.fullmatch(name) or name.startswith(UNREAD):
            continue
        source = Path(name).read_text(encoding="utf-8", errors="replace")
        if ".md" not in source:
            continue
        # A citation may wrap across comment lines. Joining with a space keeps offsets near enough for a line number.
        for match in CITATION.finditer(COMMENT_BREAK.sub(" ", source)):
            document, section = match[1], plain(match[2])
            if document not in sections:
                path = Path(document)
                sections[document] = citable(path.read_text(encoding="utf-8")) if path.is_file() else set()
            if not names_section(section, sections[document]):
                line = cited_line(source, document, section)
                errors.append(f'{name}:{line}: {document} has no section "{section}"; cite one of its headings')
    return errors


def make_targets() -> set[str]:
    rules = re.findall(r"^([a-z][a-z0-9 -]*):(?!=)", Path("Makefile").read_text(encoding="utf-8"), re.M)
    return {target for rule in rules for target in rule.split()}


def panel_words(files: list[str]) -> set[str]:
    """Every identifier and style token the shipped panel and the Ruby that messages it use."""
    sources = [name for name in files if name.startswith("src/ph_composer/") and name.endswith((".js", ".css", ".rb"))]
    text = "\n".join(Path(name).read_text(encoding="utf-8", errors="replace") for name in sources)
    return set(re.findall(r"--[a-z][a-z-]*[a-z]|\w+", text))


def instruction_errors(files: list[str]) -> list[str]:
    errors = []
    panel = panel_words(files)
    targets = make_targets()
    known = set(files) | {str(parent) for name in files for parent in Path(name).parents}
    for name in files:
        if name in GENERATED or not INSTRUCTIONS.fullmatch(name):
            continue
        for number, line in enumerate(Path(name).read_text(encoding="utf-8").splitlines(), 1):
            for words in MAKE_TARGET.findall(line):
                errors.extend(
                    f"{name}:{number}: the Makefile has no target `{word}`"
                    for word in words.split()
                    if word not in targets
                )
            errors.extend(
                f"{name}:{number}: `{path}` is not a tracked file or folder"
                for path in ROOTED_PATH.findall(line)
                if path.rstrip("/") not in known
            )
            if KIT_DOCUMENTS.fullmatch(name):
                errors.extend(
                    f"{name}:{number}: the panel has no `{called or token}`"
                    for called, token in KIT_NAME.findall(line)
                    if (called or token) not in panel
                )
            if (name.startswith("docs/") or name == "README.md") and DASH.search(line):
                errors.append(f"{name}:{number}: replace the en or em dash with a comma, a colon or a new sentence")
    return errors


def skill_errors(files: list[str]) -> list[str]:
    errors = []
    for name in files:
        match = re.fullmatch(r"\.agents/skills/([^/]+)/SKILL\.md", name)
        if not match:
            continue
        link, target = Path(".claude/skills") / match[1], f"../../.agents/skills/{match[1]}"
        if not link.is_symlink() or os.readlink(link) != target:
            errors.append(f"{name}: Claude Code cannot load this skill; run `ln -s {target} {link}` and stage the link")
    return errors


def planning_errors(files: list[str]) -> list[str]:
    errors = []
    indexes = {
        r"planning/features/[^/]+/([^/]+)(?:/.*)?": "planning/STATUS.md",
        r"planning/bugs/([^/]+)(?:/.*)?": "planning/STATUS.md",
        r"planning/archive/([^/]+)(?:/.*)?": "planning/archive/README.md",
    }
    for pattern, index in indexes.items():
        text = Path(index).read_text(encoding="utf-8") if Path(index).is_file() else ""
        matches = [re.fullmatch(pattern, name) for name in files]
        packets = {match[1].removesuffix(".md") if match else "" for match in matches}
        errors.extend(
            f"{index}: add a row for the packet `{packet}`"
            for packet in sorted(packets - {"", "README"} - {"phases"})
            if packet not in text
        )
    return errors


def budget_errors(files: list[str]) -> list[str]:
    errors = []
    for name in files:
        limit = BUDGETS.get(name) or (SKILL_BUDGET if re.fullmatch(r"\.agents/skills/[^/]+/SKILL\.md", name) else None)
        size = Path(name).stat().st_size
        if limit and size > limit:
            errors.append(
                f"{name}: {size} bytes, over its budget of {limit}. Move a rule into a check, or detail into a "
                "document it links to, before raising the budget in tools/lint_docs.py"
            )
    return errors


def main() -> int:
    files = tracked()
    errors = [
        *citation_errors(files),
        *instruction_errors(files),
        *skill_errors(files),
        *planning_errors(files),
        *budget_errors(files),
    ]
    for error in errors:
        print(error, file=sys.stderr)
    print(f"lint-docs: {len(errors)} problem(s)" if errors else "lint-docs: ok")
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
