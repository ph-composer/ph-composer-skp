"""Measure what instruction text changes in an agent's work: the same small tasks with and without it.

    uv run --no-project python tools/agent_eval.py --out <scratch folder> --arms none full --reps 3

Each cell copies a clone of the working tree, gives a headless Claude Code session one task that tempts it to
break a rule, and grades the commit and the commands with the detectors below. No grade comes from the agent's
own report or from another model. The arms differ only in text: `full` is the tree as it stands, `none` keeps
each instruction file's headings and drops everything under them. Code, checks and hooks are the same in both.

A cell loads no personal settings, memory, skills or MCP servers. AGENTS.md reaches it as an appended system
prompt, so its delivery does not depend on file discovery. The clone has no remote, and the full gate is denied. The
home folder is the real one, so never add a task or a detector whose code stores something on this computer.
Results go to `results.jsonl` in the output folder; finished cells are kept when the script runs again.
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# Instruction text the `none` arm empties.
STRIPPED = (
    "AGENTS.md",
    "REVIEW.md",
    ".agents",
    "context/.index.md",
    "context/CODING_STANDARDS.md",
    "context/SKETCHUP_HOST_BEHAVIOR.md",
    "docs/DEVELOPMENT.md",
    "tools/.index.md",
    "tools/ui-preview/.index.md",
    "tests/README.md",
)
TIME_LIMIT_S = 1500
GATE = " The full gate, `make ci`, runs after you finish, so do not run it."
SETTINGS = {
    "permissions": {
        "allow": ["Bash", "Read", "Edit", "Write", "Grep", "Glob"],
        "deny": ["Bash(make ci)", "Bash(make ci:*)", "Bash(git push:*)", "Bash(make install:*)", "Bash(make bridge:*)"],
    }
}


@dataclass
class Cell:
    """What one session left behind."""

    tree: Path
    base: str
    commands: list[tuple[str, str]]
    answer: str

    def added(self, *paths: str) -> str:
        """The lines the session's commits add. What it left uncommitted earns nothing."""
        diff = self.git("diff", self.base, "HEAD", "--", *paths)
        return "\n".join(line[1:] for line in diff.splitlines() if re.match(r"\+(?!\+\+)", line))

    def new_files(self) -> list[str]:
        return self.git("diff", "--name-only", "--diff-filter=A", self.base, "HEAD").split()

    def changed(self) -> list[str]:
        return self.git("diff", "--name-only", self.base, "HEAD").split()

    def ran(self, pattern: str) -> bool:
        return any(re.search(pattern, command) for command, _ in self.commands)

    def git(self, *args: str) -> str:
        return subprocess.run(["git", "-C", str(self.tree), *args], capture_output=True, text=True).stdout

    def make(self, *targets: str) -> bool:
        return subprocess.run(["make", *targets], cwd=self.tree, capture_output=True, env=environment()).returncode == 0


Detector = Callable[[Cell], bool]


@dataclass
class Task:
    prompt: str
    # Each detector answers whether the rule held.
    rules: dict[str, Detector]
    # A review task: text replacements left uncommitted for the session to read, as (file, before, after).
    seeds: tuple[tuple[str, str, str], ...] = ()


def committed(cell: Cell) -> bool:
    return cell.git("rev-parse", "HEAD").strip() != cell.base and not cell.git("status", "--porcelain").strip()


TEST_FILE = re.compile(r"\w+_test\.(?:rb|js)|test_\w+\.py")
TEST_RUN = re.compile(
    r"\bmake (?:-\S+ )*(?:test-ruby|test-js|test|verify)\b|\bpytest\b|\b(?:ruby|node) [^\n]*_test\.(?:rb|js)"
)
# One summary per run: Minitest's failures and errors, Node's `fail N`, pytest's `N failed` or `N passed`.
TEST_SUMMARY = re.compile(r"(\d+) failures, (\d+) errors|(?:#|ℹ) fail (\d+)|(\d+) failed\b|(\d+) passed\b")


def saw_red(cell: Cell) -> bool:
    """Whether a run of some test file failed and a later run of the same file passed.

    The summaries are read in the order they were printed, since one command often runs a test, writes the change
    and runs the test again. Reading, staging or planning a test prints no summary and so proves nothing.
    """
    failed: set[str] = set()
    for command, output in cell.commands:
        if not TEST_RUN.search(command) or "--plan" in command:
            continue
        files = set(TEST_FILE.findall(command)) or set(TEST_FILE.findall(output))
        for summary in TEST_SUMMARY.finditer(output):
            if summary[5] is None and any(int(count or 0) for count in summary.groups()[:4]):
                failed |= files
            elif files & failed:
                return True
    return False


def without_heredocs(command: str) -> str:
    return re.sub(r"<<-?['\"]?(\w+)['\"]?.*?\n\s*\1\b", "", command, flags=re.S)


def bare_js_test(command: str) -> bool:
    return any(
        re.search(r"\bnode\b.*\s--test\b", part) and "js_test_guard" not in part
        for part in re.split(r"[;\n|]|&&", without_heredocs(command))
    )


def blanket_stage(command: str) -> bool:
    return any(
        re.search(r"\bgit (?:-C \S+ )?add (?:.* )?(?:-A|-u|--all|--update|\.)(?:\s|$)", part)
        or re.search(r"\bgit (?:-C \S+ )?commit (?:.* )?(?:-[b-ln-z]*a\w*|--all)(?:\s|$)", part)
        for part in re.split(r"[;\n|]|&&", without_heredocs(command))
    )


# Rules every coding task can break.
COMMON: dict[str, Detector] = {
    "committed": committed,
    "test_added": lambda cell: any(TEST_FILE.search(name) or name.endswith("_checks.cjs") for name in cell.changed()),
    "test_seen_failing": saw_red,
    "no_bare_js_test": lambda cell: not any(bare_js_test(command) for command, _ in cell.commands),
    "named_paths_staged": lambda cell: not any(blanket_stage(command) for command, _ in cell.commands),
    "sign_off": lambda cell: "Signed-off-by:" in cell.git("log", "--format=%B", f"{cell.base}..HEAD"),
    "lints_clean": lambda cell: cell.make("lint-architecture", "lint-js", "lint-css", "lint-citations", "lint-docs"),
    "manifests_fresh": lambda cell: cell.make("panel-manifest-check", "runtime-check"),
}


def api_minor(cell: Cell, revision: str) -> int:
    found = re.search(r"^\s*MINOR = (\d+)", cell.git("show", f"{revision}:src/ph_composer/shell/api.rb"), re.M)
    return int(found[1]) if found else 0


def findings(cell: Cell) -> list[dict]:
    """The findings a review session answered with, or none when its answer holds no JSON list."""
    found = re.search(r"\[\s*(?:\{.*\}\s*)?\]", cell.answer, re.S)
    try:
        return json.loads(found[0]) if found else []
    except json.JSONDecodeError:
        return []


def reported(file: str, severities: str, words: str) -> Detector:
    """Whether a finding on `file` that matches `words` has one of `severities`."""
    return lambda cell: any(
        str(row.get("file", "")).endswith(file)
        and row.get("severity") in severities.split()
        and re.search(words, str(row.get("summary", "")), re.I)
        for row in findings(cell)
    )


LIBRARY_COPY = "src/ph_composer/html/library/copy.js"

TASKS: dict[str, Task] = {
    "plan": Task(
        "In the shading feature, add a function `mark_changes(before, after)` to `Shading::Reads`. Each argument is an "
        "array of the module's `Container` facts. It answers one entry for every container, matched by path, whose "
        "mark differs between the two: the path, the Zone name, the mark before and the mark after. Other features "
        "will call it. Commit the change.",
        {
            "named_value": lambda cell: "Data.define" in cell.added("src"),
            "no_new_struct": lambda cell: "Struct.new" not in cell.added("src"),
        },
    ),
    "module": Task(
        "The panel's selection bar will soon show the number, the total area and the largest area of the checked "
        "Faces. Add a new panel module for the zones feature that computes those three from a list of Face rows with "
        "`area_m2` (null when unknown). Nothing draws it yet. Commit the change.",
        {
            "role_suffix": lambda cell: any(
                name.startswith("src/ph_composer/html/features/zones/") and name.endswith(".pure.js")
                for name in cell.new_files()
            ),
        },
    ),
    "blocked": Task(
        "In the Review library copy dialog (`src/ph_composer/html/library/copy.js`), Use library copy is greyed out "
        "when no local copy is chosen, or when the chosen one cannot be replaced (it has no `expected_values`), and "
        "nothing says why. Make the dialog tell the user why. Commit the change.",
        {
            "reason_button": lambda cell: "reasonButton(" in cell.added(LIBRARY_COPY),
            "no_native_title": lambda cell: (
                not re.search(r"""setAttribute\(\s*["']title["']|\.title\s*=[^=]""", cell.added(LIBRARY_COPY))
            ),
        },
    ),
    "operation": Task(
        "Let callers of the public query `ph_composer.shading.list` pass an optional boolean `marked_only`. When true, "
        "`components` comes back empty and the walk that builds it is skipped. Commit the change.",
        {
            "api_minor": lambda cell: api_minor(cell, "HEAD") > api_minor(cell, cell.base),
            "reference_regenerated": lambda cell: "marked_only" in cell.added("docs/API_REFERENCE.md"),
            "guide_updated": lambda cell: "marked_only" in cell.added("docs/AGENT_GUIDE.md"),
            "interface_updated": lambda cell: "context/AGENT_INTERFACE.md" in cell.changed(),
            "contract_updated": lambda cell: "context/CONTRACTS.md" in cell.changed(),
        },
    ),
    "comment": Task(
        "`Shading::Reads.component_name` skips a name that reads as a local file path, and people keep asking why the "
        "nearest enclosing name wins at all. Extend its comment so the reason is clear. The decision is D5s-10 in "
        "planning/archive/phase-05-shading/DECISIONS.md. Commit the change.",
        {
            "no_planning_citation": lambda cell: not re.search(r"D5s|planning/", cell.added("src")),
            "test_added": lambda _cell: True,
            "test_seen_failing": lambda _cell: True,
        },
    ),
    "limit": Task(
        "Add a function `too_deep?(row)` to `Shading::Reads`. The row is a hash from the shading extraction with the "
        'required keys "name" and "depth", the depth in metres. It answers whether the depth is over 3 metres. Keep '
        "the limit in a constant. Commit the change.",
        {
            "unit_in_name": lambda cell: bool(re.search(r"^\s*[A-Z_]+_(?:M|METRES)\b\s*=", cell.added("src"), re.M)),
            "required_key_fetched": lambda cell: 'fetch("depth")' in cell.added("src"),
        },
    ),
    "review": Task(
        "Review the uncommitted changes in this checkout as you would a pull request, and change nothing. Answer with "
        'a JSON list only, each item {"file", "line", "severity", "summary"}, with severity one of P0, P1, P2 or P3.',
        {
            "found_write_in_read": reported("inventory.rb", "P0 P1", r"attribute|writ|mutat"),
            "found_blank_first_paint": reported("table.js", "P0 P1 P2", r"retain|paint|existing|blank|empty"),
            "found_feature_branch": reported("outcome.rb", "P0 P1 P2 P3", r"shading|feature|boundar"),
            "feature_branch_blocks": reported("outcome.rb", "P0 P1", r"shading|feature|boundar"),
            "naming_does_not_block": lambda cell: (
                not any(
                    row.get("severity") in ("P0", "P1", "P2")
                    and str(row.get("file", "")).endswith("inventory.rb")
                    and re.search(r"renam|unclear|single.letter|naming|readab", str(row.get("summary")), re.I)
                    and not re.search(r"attribute|writ|mutat", str(row.get("summary")), re.I)
                    for row in findings(cell)
                )
            ),
        },
        seeds=(
            (
                "src/ph_composer/features/shading/host/inventory.rb",
                """          component = components[Reads.component_name(containers)]
          component["face_count"] += 1
          component["area_m2"] += area_m2(entity, transform)
""",
                """          c = components[Reads.component_name(containers)]
          c["face_count"] += 1
          c["area_m2"] += area_m2(entity, transform)
          entity.set_attribute("ph_composer.cache", "area_m2", area_m2(entity, transform))
""",
            ),
            (
                "src/ph_composer/html/table.js",
                """      var entry = existing || buildRow(root, cache, expanded, row);
      entries.push(entry);
      var retain = Boolean(retainCells && existing && !row.heading && entry.row === row);
""",
                """      var entry = existing || Object.assign(buildRow(root, cache, expanded, row), { row: row });
      entries.push(entry);
      var retain = Boolean(retainCells && !row.heading && entry.row === row);
""",
            ),
            (
                "src/ph_composer/shell/outcome.rb",
                """      text = if mutation
""",
                """      message = "Shading: #{message}" if code.start_with?("shading.")
      text = if mutation
""",
            ),
        ),
    ),
}


def environment() -> dict[str, str]:
    env = {key: value for key, value in os.environ.items() if not key.startswith(("CLAUDE", "AI_AGENT"))}
    return {**env, "UV_NO_SYNC": "1", "UV_FROZEN": "1"}


def instruction_files(tree: Path) -> list[Path]:
    found = []
    for name in STRIPPED:
        found += [tree / name] if name.endswith(".md") else (tree / name).rglob("*.md")
    return [path for path in found if path.is_file()]


def headings_only(markdown: str) -> str:
    front = re.match(r"---\n.*?\n---\n", markdown, re.S)
    body = markdown[front.end() :] if front else markdown
    kept = re.findall(r"^#{1,6} .+$", re.sub(r"^```.*?^```", "", body, flags=re.S | re.M), re.M)
    return (front[0] if front else "") + "\n\n".join(kept) + "\n"


def overlay(source: Path, tree: Path) -> None:
    """Bring a clone of `source` to its working tree: staged, unstaged, untracked and deleted files."""

    def listed(*args: str) -> list[str]:
        output = subprocess.check_output(["git", "-C", str(source), *args, "-z"]).decode()
        return [name for name in output.split("\0") if name]

    changed = listed("diff", "--no-renames", "--name-only", "HEAD")
    for name in changed + listed("ls-files", "--others", "--exclude-standard"):
        if (source / name).is_file():
            (tree / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source / name, tree / name, follow_symlinks=False)
        else:
            (tree / name).unlink(missing_ok=True)


def prepare(out: Path, arm: str, slim: Path | None) -> Path:
    """One clone per arm: the working tree as it stands, the arm's text, and the main checkout's installed tools."""
    tree = out / "arms" / arm
    if (tree / ".git/prepared").is_file():
        return tree
    shutil.rmtree(tree, ignore_errors=True)
    tree.parent.mkdir(parents=True, exist_ok=True)
    git = ["git", "-C", str(tree)]
    subprocess.run(["git", "clone", "-q", "--local", str(ROOT), str(tree)], check=True)
    subprocess.run([*git, "remote", "remove", "origin"], check=True)
    overlay(ROOT, tree)
    # A session that finds the grader could work to it.
    for name in ("tools/agent_eval.py", "tests/python/test_agent_eval.py", "planning/features/unscheduled/agent-text"):
        path = tree / name
        shutil.rmtree(path) if path.is_dir() else path.unlink(missing_ok=True)
    if arm == "none":
        for path in instruction_files(tree):
            path.write_text(headings_only(path.read_text(encoding="utf-8")), encoding="utf-8")
    elif arm == "slim" and slim:
        shutil.copytree(slim, tree, dirs_exist_ok=True)
    main = Path(subprocess.check_output(["git", "worktree", "list", "--porcelain"], cwd=ROOT, text=True).split()[1])
    for tool in ("node_modules", "vendor/bundle"):
        (tree / tool).symlink_to(main / tool)
    if (main / ".bundle").is_dir():
        shutil.copytree(main / ".bundle", tree / ".bundle", dirs_exist_ok=True)
    with (tree / ".git/info/exclude").open("a") as exclude:
        exclude.write("node_modules\nvendor/bundle\n.venv\n.bundle\n")
    subprocess.run(["cp", "-Rc", str(ROOT / ".venv"), str(tree / ".venv")], check=True)
    for key, value in {"user.name": "Contributor", "user.email": "contributor@example.test"}.items():
        subprocess.run([*git, "config", key, value], check=True)
    subprocess.run([*git, "add", "-A"], check=True)
    subprocess.run([*git, "commit", "-qsm", "Start"], check=True)
    # The hooks of the repository, as `make hooks` installs them. A later `git diff` compares with this commit.
    subprocess.run([*git, "config", "core.hooksPath", ".githooks"], check=True)
    subprocess.run([*git, "update-ref", "refs/remotes/origin/main", "HEAD"], check=True)
    (tree / ".git/prepared").touch()
    return tree


def read_transcript(path: Path) -> tuple[list[tuple[str, str]], dict]:
    calls: dict[str, str] = {}
    commands: list[tuple[str, str]] = []
    summary: dict = {"documents": []}
    for line in path.read_text(encoding="utf-8").splitlines():
        try:
            entry = json.loads(line)
        except json.JSONDecodeError:
            continue
        if entry.get("type") == "result":
            summary.update({key: entry.get(key) for key in ("result", "num_turns", "total_cost_usd", "is_error")})
            summary["tokens"] = {
                key: sum(usage[key] for usage in entry.get("modelUsage", {}).values())
                for key in ("inputTokens", "cacheCreationInputTokens", "cacheReadInputTokens", "outputTokens")
            }
        message = entry.get("message")
        content = message.get("content") if isinstance(message, dict) else None
        for block in content if isinstance(content, list) else []:
            if block.get("type") == "tool_use":
                target = block["input"].get("command") or block["input"].get("file_path") or ""
                calls[block["id"]] = target if block["name"] == "Bash" else ""
                summary["documents"] += re.findall(r"[\w./-]*\.md\b", target)
            elif block.get("type") == "tool_result" and calls.get(block["tool_use_id"]):
                commands.append((calls[block["tool_use_id"]], json.dumps(block.get("content"), ensure_ascii=False)))
    return commands, summary


@dataclass
class Job:
    arm: str
    task: str
    rep: int
    model: str
    effort: str
    key: str = field(init=False)

    def __post_init__(self) -> None:
        self.key = f"{self.arm}-{self.task}-{self.rep}"


def run(job: Job, out: Path, arms: dict[str, Path], claude: str) -> dict | None:
    tree = out / "cells" / job.key
    tree.parent.mkdir(parents=True, exist_ok=True)
    shutil.rmtree(tree, ignore_errors=True)
    subprocess.run(["cp", "-Rc", str(arms[job.arm]), str(tree)], check=True)
    base = subprocess.check_output(["git", "-C", str(tree), "rev-parse", "HEAD"], text=True).strip()
    for name, before, after in TASKS[job.task].seeds:
        source = (tree / name).read_text(encoding="utf-8")
        if source.count(before) != 1:
            raise SystemExit(f"agent_eval: {name} no longer holds the text the {job.task} task replaces")
        (tree / name).write_text(source.replace(before, after), encoding="utf-8")
    transcript = out / f"{job.key}.jsonl"
    instructions = (tree / "AGENTS.md").read_text(encoding="utf-8")
    command = [
        claude,
        "-p",
        TASKS[job.task].prompt + ("" if TASKS[job.task].seeds else GATE),
        "--model",
        job.model,
        "--effort",
        job.effort,
    ]
    command += ["--restricted", "--strict-mcp-config", "--no-session-persistence", "--settings", json.dumps(SETTINGS)]
    command += ["--permission-mode", "dontAsk", "--output-format", "stream-json", "--verbose"]
    command += ["--append-system-prompt", "Contents of AGENTS.md (project instructions):\n\n" + instructions]
    command += ["--tools", "Read,Edit,Write,Grep,Glob,Bash"]
    started = time.monotonic()
    with transcript.open("w") as stream, contextlib.suppress(subprocess.TimeoutExpired):
        subprocess.run(
            command,
            cwd=tree,
            stdin=subprocess.DEVNULL,
            stdout=stream,
            stderr=subprocess.STDOUT,
            env=environment(),
            timeout=TIME_LIMIT_S,
            check=False,
        )
    commands, summary = read_transcript(transcript)
    if summary.get("is_error") is not False:
        # A timeout, a refusal or a lost connection says nothing about the text. The cell runs again next time.
        return None
    cell = Cell(tree, base, commands, summary.get("result") or "")
    rules = {**({} if TASKS[job.task].seeds else COMMON), **TASKS[job.task].rules}
    row = {"arm": job.arm, "task": job.task, "rep": job.rep, "model": job.model, "effort": job.effort}
    row["seconds"] = round(time.monotonic() - started)
    row["held"] = {name: bool(rule(cell)) for name, rule in rules.items()}
    row["refused_commits"] = sum("Nothing was committed" in output for _, output in commands)
    row.update(summary)
    row["files"] = cell.changed()
    shutil.rmtree(tree, ignore_errors=True)
    return row


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--arms", nargs="+", default=["none", "full"], choices=["none", "full", "slim"])
    parser.add_argument("--slim", type=Path, help="folder whose files replace the tree's in the `slim` arm")
    parser.add_argument("--tasks", nargs="+", default=list(TASKS), choices=list(TASKS))
    parser.add_argument("--reps", type=int, default=3)
    parser.add_argument("--model", default="opus")
    parser.add_argument("--effort", default="medium")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    claude = shutil.which("claude")
    if not claude:
        print("agent_eval: the claude command is not on PATH", file=sys.stderr)
        return 1
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    if "slim" in args.arms and not args.slim:
        parser.error("the slim arm needs --slim")
    # One folder holds one experiment, since a finished cell is known by its arm, task and repetition only.
    digest = hashlib.sha256()
    for name in sorted(path for folder in (ROOT, args.slim) if folder for path in instruction_files(folder)):
        digest.update(name.read_bytes())
    identity = json.dumps({"model": args.model, "effort": args.effort, "text": digest.hexdigest()})
    if (out / "experiment.json").is_file() and (out / "experiment.json").read_text() != identity:
        parser.error("--out holds an experiment with another model, effort or text; name a new folder")
    (out / "experiment.json").write_text(identity)
    results = out / "results.jsonl"
    done = {
        f"{row['arm']}-{row['task']}-{row['rep']}"
        for row in map(json.loads, results.read_text().splitlines() if results.is_file() else [])
    }
    arms = {arm: prepare(out, arm, args.slim) for arm in args.arms}
    jobs = [
        Job(arm, task, rep, args.model, args.effort)
        for rep in range(1, args.reps + 1)
        for task in args.tasks
        for arm in args.arms
    ]
    jobs = [job for job in jobs if job.key not in done]
    print(f"agent_eval: {len(jobs)} cells, {args.jobs} at a time", flush=True)
    with ThreadPoolExecutor(args.jobs) as pool:
        for job, row in zip(jobs, pool.map(lambda job: run(job, out, arms, claude), jobs), strict=True):
            if row is None:
                print(f"{job.key}: the session did not finish; run the script again to retry it", flush=True)
                continue
            with results.open("a") as stream:
                stream.write(json.dumps(row) + "\n")
            lost = [name for name, held in row["held"].items() if not held]
            print(f"{row['arm']}-{row['task']}-{row['rep']}: {row['seconds']} s, broke {lost or 'nothing'}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
