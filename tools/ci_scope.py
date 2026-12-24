"""Select CI checks from the Git diff and validate simple documentation changes."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from collections.abc import Iterator
from pathlib import Path
from urllib.parse import unquote, urlsplit

# Help and the Agent Guide ship generated copies. The API reference and Contracts are test inputs.
FULL_CI_DOCS = {"docs/HELP.md", "docs/AGENT_GUIDE.md", "docs/API_REFERENCE.md", "context/CONTRACTS.md"}
PROSE = re.compile(r"(?:docs|context|planning)/.+\.md|README\.md|AGENTS\.md|REVIEW\.md")
SKILL = re.compile(r"\.agents/skills/([a-z0-9-]+)/(?:SKILL\.md|agents/openai\.yaml)")
MIRROR = re.compile(r"\.claude/skills/([a-z0-9-]+)")
FENCE = re.compile(r" {0,3}(`{3,}|~{3,})")
INLINE_CODE = re.compile(r"(`+).*?\1(?!`)")
INLINE_LINK = re.compile(r"(?<!\\)\]\(\s*(?:<([^>\n]+)>|([^\s()<>]+))(?=\s|\))")


def git(*args: str) -> bytes:
    return subprocess.check_output(["git", *args], stderr=subprocess.PIPE)


def docs_entry(path: str, status: str, old_mode: str, new_mode: str) -> bool:
    """Whether one changed path keeps a diff on the docs route: an added or edited plain prose or skill file,
    or a skill mirror that is a symlink. The pre-push hook applies the same rule to a direct push."""
    if status not in {"A", "M"} or path in FULL_CI_DOCS or path.startswith("planning/native-acceptance/"):
        return False
    if PROSE.fullmatch(path) or SKILL.fullmatch(path):
        expected_mode = "100644"
    elif MIRROR.fullmatch(path):
        expected_mode = "120000"
    else:
        return False
    return new_mode == expected_mode and (status != "M" or old_mode == expected_mode)


def docs_changes(base: str) -> dict[Path, str] | None:
    """Return the added or edited docs and their Git status, or select full CI."""
    if not base or base.startswith("-"):
        return None
    try:
        # Raw NUL-delimited output preserves spaces and exposes executable and symlink modes.
        fields = git("diff", "--raw", "--no-renames", "-z", base, "HEAD", "--").split(b"\0")[:-1]
    except subprocess.CalledProcessError:
        return None

    changes: dict[Path, str] = {}
    for header, name in zip(fields[::2], fields[1::2], strict=True):
        old_mode, new_mode, _, _, status = header[1:].decode("ascii").split()
        path = os.fsdecode(name)
        if not docs_entry(path, status, old_mode, new_mode):
            return None
        changes[Path(path)] = status
    return changes or None


def prose(markdown: str) -> Iterator[tuple[int, str]]:
    fence = ""
    for number, line in enumerate(markdown.splitlines(), 1):
        marker = FENCE.match(line)
        if fence:
            if marker and marker[1].startswith(fence) and not line[marker.end() :].strip():
                fence = ""
        elif marker:
            fence = marker[1]
        elif not line.startswith(("    ", "\t")):
            yield number, line


def anchors(markdown: str) -> set[str]:
    seen: set[str] = set()
    for _, line in prose(markdown):
        match = re.match(r"^ {0,3}#{1,6}\s+(.+)", line)
        if match:
            title = re.sub(r"\[([^]]+)\]\([^)]+\)", r"\1", match[1]).strip()
            slug = re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-")
            candidate, suffix = slug, 0
            while candidate in seen:
                suffix += 1
                candidate = f"{slug}-{suffix}"
            seen.add(candidate)
        seen.update(re.findall(r"""<a\s+(?:id|name)=["']([^"']+)["']""", line))
    return seen


def local_links(markdown: str) -> dict[tuple[str, str], int]:
    links = {}
    for number, line in prose(markdown):
        for angle, plain in INLINE_LINK.findall(INLINE_CODE.sub("", line)):
            target = angle or plain
            if target.startswith("/") or re.match(r"[a-zA-Z][a-zA-Z0-9+.-]*:", target):
                continue
            url = urlsplit(target)
            if url.path or url.fragment:
                links[unquote(url.path), unquote(url.fragment)] = number
    return links


def check_links(base: str, changed: set[str]) -> list[str]:
    """Check new links and broken incoming references, leaving legacy failures alone."""
    root = Path.cwd()
    tracked = set(os.fsdecode(git("ls-files", "-z")).split("\0"))
    tracked.discard("")
    tracked.update(str(parent) for name in list(tracked) for parent in Path(name).parents)
    prior = set(os.fsdecode(git("ls-tree", "-rz", "--name-only", base)).split("\0"))
    prior.discard("")
    removed = (prior | {str(parent) for name in prior for parent in Path(name).parents}) - tracked
    changed_docs = {name for name in changed if name.endswith(".md")}
    if not (removed or changed_docs):
        return []
    old_anchors: dict[str, set[str]] = {}
    current: dict[str, set[str]] = {}
    for name in changed_docs & prior:
        old_anchors[name] = anchors(git("show", f"{base}:{name}").decode())
    # A same-directory rename retains relative destinations and any pre-existing broken links.
    renames = iter(os.fsdecode(git("diff", "--name-status", "-z", "-M", "--diff-filter=R", base, "HEAD")).split("\0"))
    previous = {
        new: old for _, old, new in zip(renames, renames, renames, strict=False) if Path(old).parent == Path(new).parent
    }
    for new, old in previous.items():
        if old in old_anchors:
            old_anchors[new] = old_anchors[old]
    errors = []
    for name in sorted(tracked):
        path = Path(name)
        if path.suffix != ".md" or path.is_symlink() or not path.is_file():
            continue
        links = local_links(path.read_text(encoding="utf-8"))
        before = links
        if name in changed:
            original = previous.get(name, name)
            before = local_links(git("show", f"{base}:{original}").decode()) if original in prior else {}
        for (link, fragment), number in links.items():
            target = os.path.normpath(path.parent / link) if link else name
            added = (link, fragment) not in before
            if not added and target not in removed and fragment not in old_anchors.get(target, set()):
                continue
            destination = Path(target)
            if target not in tracked or not destination.exists() or not destination.resolve().is_relative_to(root):
                errors.append(f"{name}:{number}: missing local link target {target}")
            elif fragment and destination.suffix == ".md" and destination.is_file():
                if target not in current:
                    current[target] = anchors(destination.read_text(encoding="utf-8"))
                if fragment not in current[target]:
                    errors.append(f"{name}:{number}: missing heading {target}#{fragment}")
    return errors


def check_docs(changes: dict[Path, str]) -> list[str]:
    """Check the entry point behind changed skill metadata or mirrors."""
    errors = []
    for path in changes:
        if mirror := MIRROR.fullmatch(path.as_posix()):
            name = mirror[1]
            target = Path(".agents/skills") / name / "SKILL.md"
            if os.readlink(path) != f"../../.agents/skills/{name}" or not target.is_file() or target.is_symlink():
                errors.append(f"{path}: expected a link to the repository skill {name}")
        elif path.name == "openai.yaml":
            entry = path.parent.parent / "SKILL.md"
            if not entry.is_file() or entry.is_symlink():
                errors.append(f"{path}: missing skill entry point {entry}")
    return errors


def main(base: str) -> int:
    changes = docs_changes(base)
    if (
        not base
        or base.startswith("-")
        or subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", base + "^{commit}"], stdout=subprocess.DEVNULL, check=False
        ).returncode
    ):
        print("full")
        return 0
    paths = set(os.fsdecode(git("diff", "--name-only", "--no-renames", "-z", base, "HEAD")).split("\0"))
    errors = check_links(base, paths)
    if changes:
        errors.extend(check_docs(changes))
    ledger = "planning/native-acceptance/results.jsonl"
    if ledger in paths and git("ls-tree", base, "--", ledger):
        original = git("show", f"{base}:{ledger}")
        if not Path(ledger).is_file() or not Path(ledger).read_bytes().startswith(original):
            errors.append(f"{ledger}: results are append-only")
        else:
            from hostkit.acceptance_ledger import read_catalog, validate_recovery

            cases = read_catalog(Path.cwd())
            for line in Path(ledger).read_bytes()[len(original) :].splitlines():
                row = json.loads(line)
                try:
                    validate_recovery(cases[row["case_id"]], row)
                except ValueError as error:
                    errors.append(f"{ledger}: {row['case_id']}: {error}")
    for name in sorted(paths):
        if not Path(name).is_file():
            continue
        if name.lower().endswith(
            (".skp", ".xls", ".xlsx", ".xlsm", ".xlsb", ".3dm", ".phpp", ".metr.json", ".wufi.xml")
        ):
            print(f"Review source and licensing before publication: {name!r}", file=sys.stderr)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print("docs" if changes else "full")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1]))
